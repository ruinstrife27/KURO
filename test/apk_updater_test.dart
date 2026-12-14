import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:kuro_music/models/app_update.dart';
import 'package:kuro_music/services/apk_updater.dart';

/// A fake `http.BaseClient` that streams custom byte chunks for testing live
/// APK progress and mid-stream cancellation.
class _StreamingFakeClient extends http.BaseClient {
  _StreamingFakeClient(this._handler);

  final Future<http.StreamedResponse> Function(http.BaseRequest request)
  _handler;
  bool closed = false;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) =>
      _handler(request);

  @override
  void close() {
    closed = true;
    super.close();
  }
}

/// Valid 16-byte payload starting with the ZIP/APK magic header `PK\x03\x04`.
const List<int> _fakeValidApkBytes = [
  0x50, 0x4B, 0x03, 0x04, // PK\x03\x04
  0x14, 0x00, 0x00, 0x00,
  0x08, 0x00, 0x01, 0x02,
  0x03, 0x04, 0x05, 0x06,
];

AppUpdate _sampleUpdate({
  String version = '1.2.0',
  int? apkSizeBytes = 16,
  String? apkUrl =
      'https://github.com/ruinstrife27/KURO/releases/download/v1.2.0/KURO-v1.2.0.apk',
}) => AppUpdate(
  version: version,
  title: 'KURO $version',
  notes: '- Direct in-app installer',
  pageUrl: 'https://github.com/ruinstrife27/KURO/releases/tag/v$version',
  apkUrl: apkUrl,
  apkSizeBytes: apkSizeBytes,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('kuro_apk_updater_test_');
  });

  tearDown(() async {
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  test('streams APK chunks with live 0%..100% progress and launches installer', () async {
    final progressEvents = <ApkDownloadProgress>[];
    String? installedPath;

    final updater = ApkUpdater(
      supportedPlatform: () => true,
      updateDirResolver: () async => tempDir,
      clientFactory: () => _StreamingFakeClient((request) async {
        final stream = Stream<List<int>>.fromIterable([
          _fakeValidApkBytes.sublist(0, 8),
          _fakeValidApkBytes.sublist(8, 16),
        ]);
        return http.StreamedResponse(
          stream,
          200,
          contentLength: _fakeValidApkBytes.length,
        );
      }),
      installer: (path) async {
        installedPath = path;
        return ApkInstallOutcome.launched;
      },
    );

    final result = await updater.downloadAndInstall(
      _sampleUpdate(),
      onProgress: progressEvents.add,
    );

    expect(result.outcome, ApkInstallOutcome.launched);
    expect(installedPath, isNotNull);
    expect(await File(installedPath!).exists(), isTrue);
    expect(progressEvents.first.percent, 0);
    expect(progressEvents.map((e) => e.percent), contains(50));
    expect(progressEvents.last.percent, 100);
  });

  test('reuses an already-downloaded valid APK without making a second HTTP request', () async {
    var networkCalls = 0;
    final cachedFile = File(
      '${tempDir.path}${Platform.pathSeparator}${ApkUpdater.fileNameFor('1.2.0')}',
    );
    await cachedFile.writeAsBytes(_fakeValidApkBytes);

    final updater = ApkUpdater(
      supportedPlatform: () => true,
      updateDirResolver: () async => tempDir,
      clientFactory: () => _StreamingFakeClient((_) async {
        networkCalls++;
        throw StateError('Should not fetch over network when cached APK matches');
      }),
      installer: (_) async => ApkInstallOutcome.needsPermission,
    );

    final result = await updater.downloadAndInstall(_sampleUpdate());
    expect(networkCalls, 0);
    expect(result.outcome, ApkInstallOutcome.needsPermission);
    expect(result.apkPath, cachedFile.path);
  });

  test('rejects corrupt non-ZIP responses and deletes temporary .part file', () async {
    final htmlErrorBytes = '<!DOCTYPE html>Error</html>'.codeUnits;
    final updater = ApkUpdater(
      supportedPlatform: () => true,
      updateDirResolver: () async => tempDir,
      clientFactory: () => _StreamingFakeClient((_) async {
        return http.StreamedResponse(
          Stream.value(htmlErrorBytes),
          200,
          contentLength: htmlErrorBytes.length,
        );
      }),
      installer: (_) async => ApkInstallOutcome.launched,
    );

    final result = await updater.downloadAndInstall(
      _sampleUpdate(apkSizeBytes: htmlErrorBytes.length),
    );
    expect(result.outcome, ApkInstallOutcome.failed);
    expect(await tempDir.list().toList(), isEmpty);
  });

  test('mid-stream cancellation aborts transfer and cleans up .part file', () async {
    final controller = StreamController<List<int>>();
    final token = ApkDownloadToken();

    final updater = ApkUpdater(
      supportedPlatform: () => true,
      updateDirResolver: () async => tempDir,
      clientFactory: () => _StreamingFakeClient((_) async {
        return http.StreamedResponse(
          controller.stream,
          200,
          contentLength: _fakeValidApkBytes.length,
        );
      }),
      installer: (_) async => ApkInstallOutcome.launched,
    );

    final future = updater.downloadAndInstall(
      _sampleUpdate(),
      token: token,
      onProgress: (p) {
        if (p.receivedBytes >= 8) {
          token.cancel();
          unawaited(controller.close());
        }
      },
    );

    controller.add(_fakeValidApkBytes.sublist(0, 8));
    final result = await future;

    expect(result.outcome, ApkInstallOutcome.cancelled);
    expect(await tempDir.list().toList(), isEmpty);
  });

  test('cleanStaleApks deletes installed or older APKs and .part files while keeping newer ones', () async {
    final oldApk = File('${tempDir.path}/kuro-update-1.1.0.apk');
    final currentApk = File('${tempDir.path}/kuro-update-1.1.1.apk');
    final futureApk = File('${tempDir.path}/kuro-update-1.2.0.apk');
    final leftoverPart = File('${tempDir.path}/kuro-update-1.2.0.apk.part');

    for (final f in [oldApk, currentApk, futureApk, leftoverPart]) {
      await f.writeAsBytes(_fakeValidApkBytes);
    }

    final updater = ApkUpdater(
      supportedPlatform: () => true,
      updateDirResolver: () async => tempDir,
    );
    await updater.cleanStaleApks(currentVersion: '1.1.1');

    expect(await oldApk.exists(), isFalse);
    expect(await currentApk.exists(), isFalse);
    expect(await leftoverPart.exists(), isFalse);
    expect(await futureApk.exists(), isTrue);
  });

  test('MethodChannel bridge maps native outcomes cleanly', () async {
    String? requestedPath;
    var nativeStatus = 'launched';

    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(ApkUpdater.channel, (call) async {
          switch (call.method) {
            case 'canInstallPackages':
              return true;
            case 'installApk':
              requestedPath = (call.arguments as Map)['path'] as String?;
              return nativeStatus;
            default:
              return null;
          }
        });
    addTearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(ApkUpdater.channel, null);
    });

    final updater = ApkUpdater(supportedPlatform: () => true);
    expect(await updater.canInstallPackages(), isTrue);

    expect(
      await updater.installDownloadedApk('/cache/kuro_updates/test.apk'),
      ApkInstallOutcome.launched,
    );
    expect(requestedPath, '/cache/kuro_updates/test.apk');

    nativeStatus = 'needs_permission';
    expect(
      await updater.installDownloadedApk('/cache/kuro_updates/test.apk'),
      ApkInstallOutcome.needsPermission,
    );
  });
}
