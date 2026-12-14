import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

import 'off_thread.dart';

/// Keeps a few recently opened pages (artists, albums) as files, so opening
/// one again is instant and a page seen before still opens with no connection.
///
/// Best effort: every failure (no storage, a damaged file) is treated as "not
/// cached" and never reaches the caller.
class PageDiskCache {
  PageDiskCache({Future<Directory> Function()? directory, DateTime Function()? clock, this.maxFiles = 30})
      : _directory = directory ?? _defaultDirectory,
        _clock = clock ?? DateTime.now;

  /// Most pages kept; the least recently written go first.
  final int maxFiles;

  final Future<Directory> Function() _directory;
  final DateTime Function() _clock;

  static Future<Directory> _defaultDirectory() async {
    final base = await getApplicationCacheDirectory();
    return Directory('${base.path}${Platform.pathSeparator}pages');
  }

  /// A file name for [key]: keys hold ids and colons, never path characters.
  static String fileNameFor(String key) => '${key.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_')}.json';

  /// The page saved under [key], or null when there is none, it is older than
  /// [maxAge] (when given), or it cannot be read.
  Future<Map<String, dynamic>?> read(String key, {Duration? maxAge}) async {
    try {
      final file = await _file(key);
      if (!await file.exists()) return null;
      if (maxAge != null && _clock().difference(await file.lastModified()) > maxAge) return null;
      final decoded = await OffThread.decodeJsonString(await file.readAsString());
      return decoded is Map<String, dynamic> ? decoded : null;
    } catch (_) {
      return null;
    }
  }

  Future<void> _writes = Future.value();

  /// Completes when every write started so far has finished.
  Future<void> flush() => _writes;

  /// Saves [page] under [key], then removes the oldest pages above [maxFiles].
  /// The service's per-session data (`responseContext`) is not kept. Writes
  /// run one after another, so pruning never races a write.
  Future<void> write(String key, Map<String, dynamic> page) => _writes = _writes.then((_) => _write(key, page));

  Future<void> _write(String key, Map<String, dynamic> page) async {
    try {
      final dir = await _directory();
      await dir.create(recursive: true);
      final file = File('${dir.path}${Platform.pathSeparator}${fileNameFor(key)}');
      final toSave = Map<String, dynamic>.of(page)..remove('responseContext');
      await file.writeAsString(jsonEncode(toSave), flush: true);
      await _prune(dir);
    } catch (_) {
      // Not cached; the page still opened.
    }
  }

  Future<File> _file(String key) async {
    final dir = await _directory();
    return File('${dir.path}${Platform.pathSeparator}${fileNameFor(key)}');
  }

  Future<void> _prune(Directory dir) async {
    final files = <(File, DateTime)>[];
    await for (final entity in dir.list()) {
      if (entity is File && entity.path.endsWith('.json')) files.add((entity, await entity.lastModified()));
    }
    if (files.length <= maxFiles) return;
    files.sort((a, b) => a.$2.compareTo(b.$2));
    for (final old in files.take(files.length - maxFiles)) {
      try {
        await old.$1.delete();
      } catch (_) {
        // Left for next time.
      }
    }
  }
}
