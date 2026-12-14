import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import '../models/app_update.dart';
import 'update_rules.dart';

/// Live byte progress while downloading a KURO release APK inside the app.
class ApkDownloadProgress {
  const ApkDownloadProgress({
    required this.receivedBytes,
    this.totalBytes,
  });

  final int receivedBytes;
  final int? totalBytes;

  /// Progress in `0.0..1.0`, or null when the server did not report total size.
  double? get fraction {
    final total = totalBytes;
    if (total == null || total <= 0) return null;
    return (receivedBytes / total).clamp(0.0, 1.0);
  }

  /// Rounded `0..100` percentage, or null when indeterminate.
  int? get percent {
    final f = fraction;
    if (f == null) return null;
    return (f * 100).round().clamp(0, 100);
  }
}

/// Cancellation handle for an in-flight APK download.
class ApkDownloadToken {
  bool _cancelled = false;
  final List<VoidCallback> _onCancel = [];

  bool get isCancelled => _cancelled;

  void onCancel(VoidCallback callback) {
    if (_cancelled) {
      callback();
    } else {
      _onCancel.add(callback);
    }
  }

  void cancel() {
    if (_cancelled) return;
    _cancelled = true;
    final callbacks = List<VoidCallback>.of(_onCancel);
    _onCancel.clear();
    for (final cb in callbacks) {
      try {
        cb();
      } catch (_) {}
    }
  }
}

/// What happened when downloading and handing an APK to Android's installer.
enum ApkInstallOutcome {
  /// Android's system "Do you want to update this app?" prompt was launched.
  launched,

  /// Android opened "Install unknown apps" settings for KURO; the downloaded
  /// APK remains cached ready to install as soon as permission is granted.
  needsPermission,

  /// The listener cancelled the download or closed the sheet mid-transfer.
  cancelled,

  /// Download failed, file was corrupt, or the installer intent failed.
  failed,
}

/// Result of an in-app update attempt, carrying [apkPath] once downloaded.
class ApkUpdateResult {
  const ApkUpdateResult({
    required this.outcome,
    this.apkPath,
  });

  final ApkInstallOutcome outcome;
  final String? apkPath;
}

/// Downloads a KURO release `.apk` directly inside the app and triggers
/// Android's native system package installer via `KuroUpdateFileProvider`.
class ApkUpdater {
  ApkUpdater({
    http.Client Function()? clientFactory,
    Future<Directory> Function()? updateDirResolver,
    Future<ApkInstallOutcome> Function(String apkPath)? installer,
    Future<bool> Function()? canInstallChecker,
    bool Function()? supportedPlatform,
  }) : _clientFactory = clientFactory,
       _updateDirResolver = updateDirResolver,
       _installer = installer,
       _canInstallChecker = canInstallChecker,
       _supportedPlatform = supportedPlatform;

  /// Shared instance used by the app; tests can replace or inject a custom one.
  static ApkUpdater shared = ApkUpdater();

  static const MethodChannel channel = MethodChannel('com.music.kuro/updater');

  static const Duration _connectTimeout = Duration(seconds: 20);
  static const Duration _chunkInactivityTimeout = Duration(seconds: 30);

  final http.Client Function()? _clientFactory;
  final Future<Directory> Function()? _updateDirResolver;
  final Future<ApkInstallOutcome> Function(String apkPath)? _installer;
  final Future<bool> Function()? _canInstallChecker;
  final bool Function()? _supportedPlatform;

  /// True on Android builds where native APK package installation exists.
  bool get isSupported {
    final custom = _supportedPlatform;
    if (custom != null) return custom();
    return !kIsWeb && defaultTargetPlatform == TargetPlatform.android;
  }

  /// Canonical cached filename for [version] inside `kuro_updates/`.
  static String fileNameFor(String version) {
    final clean = version.trim().replaceAll(RegExp(r'[^a-zA-Z0-9._+-]'), '_');
    return 'kuro-update-$clean.apk';
  }

  /// Extracts `<version>` from `kuro-update-<version>.apk`, or null.
  static String? versionFromFileName(String name) {
    if (!name.startsWith('kuro-update-') || !name.endsWith('.apk')) {
      return null;
    }
    final inner = name.substring(
      'kuro-update-'.length,
      name.length - '.apk'.length,
    );
    return inner.isEmpty ? null : inner;
  }

  Future<Directory> _resolveUpdateDir() async {
    final custom = _updateDirResolver;
    if (custom != null) {
      final dir = await custom();
      await dir.create(recursive: true);
      return dir;
    }
    try {
      final nativePath = await channel.invokeMethod<String>(
        'getUpdateCacheDir',
      );
      if (nativePath != null && nativePath.trim().isNotEmpty) {
        final dir = Directory(nativePath);
        await dir.create(recursive: true);
        return dir;
      }
    } catch (_) {}
    final temp = await getTemporaryDirectory();
    final fallback = Directory('${temp.path}/kuro_updates');
    await fallback.create(recursive: true);
    return fallback;
  }

  /// Whether KURO already holds Android's "Install unknown apps" permission.
  Future<bool> canInstallPackages() async {
    if (!isSupported) return false;
    final custom = _canInstallChecker;
    if (custom != null) return custom();
    try {
      return await channel.invokeMethod<bool>('canInstallPackages') ?? false;
    } catch (_) {
      return false;
    }
  }

  /// Hands an already-downloaded [apkPath] to Android's native installer.
  Future<ApkInstallOutcome> installDownloadedApk(String apkPath) async {
    if (!isSupported) return ApkInstallOutcome.failed;
    final custom = _installer;
    if (custom != null) return custom(apkPath);
    try {
      final status = await channel.invokeMethod<String>(
        'installApk',
        {'path': apkPath},
      );
      return switch (status) {
        'launched' => ApkInstallOutcome.launched,
        'needs_permission' => ApkInstallOutcome.needsPermission,
        _ => ApkInstallOutcome.failed,
      };
    } catch (_) {
      return ApkInstallOutcome.failed;
    }
  }

  /// Downloads [update.apkUrl] into `kuro_updates/` (or reuses an intact cached
  /// copy) while streaming [onProgress], then invokes Android's installer.
  Future<ApkUpdateResult> downloadAndInstall(
    AppUpdate update, {
    void Function(ApkDownloadProgress progress)? onProgress,
    ApkDownloadToken? token,
  }) async {
    final rawUrl = update.apkUrl?.trim();
    final uri = rawUrl == null || rawUrl.isEmpty ? null : Uri.tryParse(rawUrl);
    if (!isSupported || uri == null) {
      return const ApkUpdateResult(outcome: ApkInstallOutcome.failed);
    }

    Directory dir;
    try {
      dir = await _resolveUpdateDir();
    } catch (_) {
      return const ApkUpdateResult(outcome: ApkInstallOutcome.failed);
    }

    final targetName = fileNameFor(update.version);
    final apkFile = File('${dir.path}${Platform.pathSeparator}$targetName');
    final partFile = File('${apkFile.path}.part');

    // Fast path: if this exact APK was already downloaded and verified, skip
    // re-downloading 70+ MB and launch the system installer immediately.
    if (await _isValidApkFile(apkFile, expectedBytes: update.apkSizeBytes)) {
      final len = await apkFile.length();
      onProgress?.call(
        ApkDownloadProgress(receivedBytes: len, totalBytes: len),
      );
      if (token?.isCancelled == true) {
        return const ApkUpdateResult(outcome: ApkInstallOutcome.cancelled);
      }
      final outcome = await installDownloadedApk(apkFile.path);
      return ApkUpdateResult(outcome: outcome, apkPath: apkFile.path);
    }

    // Clear older cached APKs or leftover partial files before downloading.
    await _deleteOtherFiles(dir, keepName: '');

    final client = (_clientFactory ?? http.Client.new)();
    token?.onCancel(client.close);
    IOSink? sink;

    try {
      if (token?.isCancelled == true) {
        return const ApkUpdateResult(outcome: ApkInstallOutcome.cancelled);
      }

      final request = http.Request('GET', uri)
        ..headers['User-Agent'] = 'KURO-Music';
      final response = await client.send(request).timeout(_connectTimeout);

      if (response.statusCode != 200) {
        return const ApkUpdateResult(outcome: ApkInstallOutcome.failed);
      }

      final headerLength = response.contentLength;
      final expectedBytes = (headerLength != null && headerLength > 0)
          ? headerLength
          : update.apkSizeBytes;

      onProgress?.call(
        ApkDownloadProgress(receivedBytes: 0, totalBytes: expectedBytes),
      );

      final activeSink = partFile.openWrite();
      sink = activeSink;
      var received = 0;

      await for (final chunk in response.stream.timeout(
        _chunkInactivityTimeout,
      )) {
        if (token?.isCancelled == true) {
          sink = null;
          await activeSink.close();
          await _safeDelete(partFile);
          return const ApkUpdateResult(outcome: ApkInstallOutcome.cancelled);
        }
        activeSink.add(chunk);
        received += chunk.length;
        onProgress?.call(
          ApkDownloadProgress(
            receivedBytes: received,
            totalBytes: expectedBytes,
          ),
        );
      }

      await activeSink.flush();
      sink = null;
      await activeSink.close();

      if (token?.isCancelled == true) {
        await _safeDelete(partFile);
        return const ApkUpdateResult(outcome: ApkInstallOutcome.cancelled);
      }

      if (!await _isValidApkFile(partFile, expectedBytes: expectedBytes)) {
        await _safeDelete(partFile);
        return const ApkUpdateResult(outcome: ApkInstallOutcome.failed);
      }

      await _safeDelete(apkFile);
      await partFile.rename(apkFile.path);

      final outcome = await installDownloadedApk(apkFile.path);
      return ApkUpdateResult(outcome: outcome, apkPath: apkFile.path);
    } catch (_) {
      try {
        await sink?.close();
      } catch (_) {}
      await _safeDelete(partFile);
      if (token?.isCancelled == true) {
        return const ApkUpdateResult(outcome: ApkInstallOutcome.cancelled);
      }
      return const ApkUpdateResult(outcome: ApkInstallOutcome.failed);
    } finally {
      client.close();
    }
  }

  /// Removes cached update APKs whose version is `<= currentVersion`, plus any
  /// leftover `.part` downloads, freeing storage once an update has installed.
  Future<void> cleanStaleApks({required String currentVersion}) async {
    if (!isSupported) return;
    try {
      final dir = await _resolveUpdateDir();
      if (!await dir.exists()) return;
      await for (final entity in dir.list()) {
        if (entity is! File) continue;
        final name = entity.uri.pathSegments.isEmpty
            ? ''
            : entity.uri.pathSegments.last;
        if (name.endsWith('.part')) {
          await _safeDelete(entity);
          continue;
        }
        final fileVersion = versionFromFileName(name);
        if (fileVersion == null ||
            !UpdateRules.isNewer(fileVersion, currentVersion)) {
          await _safeDelete(entity);
        }
      }
    } catch (_) {}
  }

  static Future<void> _deleteOtherFiles(
    Directory dir, {
    required String keepName,
  }) async {
    try {
      if (!await dir.exists()) return;
      await for (final entity in dir.list()) {
        if (entity is! File) continue;
        final name = entity.uri.pathSegments.isEmpty
            ? ''
            : entity.uri.pathSegments.last;
        if (name != keepName) {
          await _safeDelete(entity);
        }
      }
    } catch (_) {}
  }

  static Future<void> _safeDelete(File file) async {
    try {
      if (await file.exists()) await file.delete();
    } catch (_) {}
  }

  /// Verifies [file] is non-empty, matches [expectedBytes] when known, and
  /// begins with the 4-byte ZIP/APK magic signature (`PK\x03\x04`).
  static Future<bool> _isValidApkFile(
    File file, {
    int? expectedBytes,
  }) async {
    try {
      if (!await file.exists()) return false;
      final length = await file.length();
      if (length < 4) return false;
      if (expectedBytes != null && expectedBytes > 0 && length != expectedBytes) {
        return false;
      }
      final header = <int>[];
      await for (final chunk in file.openRead(0, 4)) {
        header.addAll(chunk);
        if (header.length >= 4) break;
      }
      return header.length >= 4 &&
          header[0] == 0x50 &&
          header[1] == 0x4B &&
          header[2] == 0x03 &&
          header[3] == 0x04;
    } catch (_) {
      return false;
    }
  }
}
