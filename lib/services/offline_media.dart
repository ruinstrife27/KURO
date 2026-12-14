import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import '../models/song_model.dart';
import 'debug_log_service.dart';
import 'storage_service.dart';
import 'yt_image.dart';

/// What a downloaded song keeps next to its sound so it still looks right with
/// no network: its cover picture and a small file of its details (title,
/// artist, album, length, where the cover came from).
///
/// Files live in one folder, `<song id>.jpg` and `<song id>.json`. The folder is
/// read once into memory, so [coverFor] answers at once from any widget. Covers
/// are matched by the picture's identity, not its size, so a list's small
/// picture and the player's large one both find the saved cover.
class OfflineMedia {
  OfflineMedia({
    Future<Directory?> Function()? directory,
    Future<Uint8List?> Function(String url)? fetch,
  }) : _directory = directory ?? _defaultDirectory,
       _fetch = fetch ?? _download;

  /// The app's own store.
  static OfflineMedia shared = OfflineMedia();

  /// The picture is saved this many pixels across: sharp on a phone's player,
  /// and small enough (about 60 kB) for a big library.
  static const int coverPixels = 720;

  final Future<Directory?> Function() _directory;
  final Future<Uint8List?> Function(String url) _fetch;

  /// Cover files by picture identity.
  final Map<String, String> _byKey = {};

  /// The song ids that have a cover saved.
  final Set<String> _withCover = {};
  Future<void>? _loading;

  static Future<Directory?> _defaultDirectory() async {
    if (kIsWeb) return null;
    try {
      final root = await getApplicationDocumentsDirectory();
      final dir = Directory('${root.path}/kuro_offline');
      if (!await dir.exists()) await dir.create(recursive: true);
      return dir;
    } catch (_) {
      return null;
    }
  }

  static Future<Uint8List?> _download(String url) async {
    final response = await http
        .get(Uri.parse(url))
        .timeout(const Duration(seconds: 15));
    if (response.statusCode != 200) return null;
    return response.bodyBytes;
  }

  /// Reads the folder. Safe to call again; it reads once.
  Future<void> load() => _loading ??= _load();

  Future<void> _load() async {
    final dir = await _directory();
    if (dir == null) return;
    try {
      await for (final entity in dir.list(recursive: false)) {
        if (entity is! File || !entity.path.endsWith('.json')) continue;
        try {
          final map =
              jsonDecode(await entity.readAsString()) as Map<String, dynamic>;
          final id = map['id'] as String?;
          final url = map['thumbnailUrl'] as String?;
          if (id == null) continue;
          final cover = File('${dir.path}/$id.jpg');
          if (url != null && url.isNotEmpty && await cover.exists()) {
            _byKey[YtImage.identity(url)] = cover.path;
            _withCover.add(id);
          }
        } catch (_) {
          // A damaged details file is skipped; the song still plays.
        }
      }
    } catch (_) {
      // No folder yet: nothing is saved.
    }
  }

  /// The saved cover file for the picture at [url], or null.
  String? coverFor(String? url) {
    if (url == null || url.isEmpty || _byKey.isEmpty) return null;
    return _byKey[YtImage.identity(url)];
  }

  /// Whether [songId] has its cover saved.
  bool hasCover(String songId) => _withCover.contains(songId);

  /// Saves the cover and the details of [song]. True when the cover is there
  /// afterwards (or the song has no cover to save). Never throws: a download
  /// should not fail because a picture would not load.
  Future<bool> save(SongModel song) async {
    try {
      await load();
      final dir = await _directory();
      if (dir == null) return false;
      final url = song.thumbnailUrl;
      var hasPicture = url.isEmpty;
      final coverFile = File('${dir.path}/${song.id}.jpg');
      if (url.isNotEmpty) {
        if (await coverFile.exists() && await coverFile.length() > 200) {
          hasPicture = true;
        } else {
          final bytes = await _fetch(YtImage.atWidth(url, coverPixels));
          if (bytes != null && bytes.length > 200) {
            final tmp = File('${coverFile.path}.tmp');
            await tmp.writeAsBytes(bytes, flush: true);
            await tmp.rename(coverFile.path);
            hasPicture = true;
          }
        }
      }
      await File('${dir.path}/${song.id}.json').writeAsString(
        jsonEncode({
          'id': song.id,
          'title': song.title,
          'artist': song.artist,
          'album': song.album,
          'durationMs': song.duration.inMilliseconds,
          'thumbnailUrl': url,
          'savedAt': DateTime.now().toIso8601String(),
        }),
        flush: true,
      );
      if (url.isNotEmpty && hasPicture) {
        _byKey[YtImage.identity(url)] = coverFile.path;
        _withCover.add(song.id);
      }
      return hasPicture;
    } catch (e) {
      DebugLogService().storage(
        'OfflineMedia',
        'Could not save the cover of ${song.id}: $e',
      );
      return false;
    }
  }

  /// Deletes what was saved for [songId].
  Future<void> remove(String songId) async {
    try {
      await load();
      final dir = await _directory();
      if (dir == null) return;
      _byKey.removeWhere((_, path) => path.endsWith('/$songId.jpg'));
      _withCover.remove(songId);
      for (final ext in ['jpg', 'json', 'jpg.tmp']) {
        final file = File('${dir.path}/$songId.$ext');
        if (await file.exists()) await file.delete();
      }
    } catch (_) {
      // Leftover files are tiny; the next clean-up finds them.
    }
  }

  /// Deletes the covers and details of songs that are no longer downloaded.
  Future<void> prune(Set<String> keep) async {
    try {
      await load();
      final dir = await _directory();
      if (dir == null) return;
      await for (final entity in dir.list(recursive: false)) {
        if (entity is! File) continue;
        final name = entity.uri.pathSegments.last;
        final id = name.split('.').first;
        if (!keep.contains(id)) {
          _byKey.removeWhere((_, path) => path == entity.path);
          _withCover.remove(id);
          await entity.delete();
        }
      }
    } catch (_) {}
  }

  /// Saves the cover of every downloaded song that has none yet (songs saved
  /// before covers were kept). A few at a time, quietly; offline it saves none
  /// and tries again next start. Returns how many were saved.
  Future<int> backfill(Iterable<SongModel> songs, {int parallel = 3}) async {
    await load();
    final missing = [
      for (final s in songs)
        if (s.thumbnailUrl.isNotEmpty && !_withCover.contains(s.id)) s,
    ];
    var saved = 0;
    var next = 0;
    Future<void> worker() async {
      while (next < missing.length) {
        final song = missing[next++];
        if (await save(song)) saved++;
      }
    }

    await Future.wait([for (var i = 0; i < parallel; i++) worker()]);
    return saved;
  }

  /// Reads what is saved, drops what is no longer downloaded, and fills in the
  /// covers that are missing. [loaded] completes when the library has loaded;
  /// [downloaded] says which songs are on the phone then; [allowed] says
  /// whether the network may be used now (the Wi-Fi only choice).
  static OfflineMedia attach({
    required Future<void> loaded,
    required Set<String> Function() ids,
    required List<SongModel> Function() downloaded,
    Duration settle = const Duration(seconds: 8),
    Future<bool> Function()? allowed,
  }) {
    final media = shared;
    unawaited(
      loaded
          .then((_) async {
            await media.load();
            await media.prune(ids());
            // Let the first screen settle before the network is used.
            await Future<void>.delayed(settle);
            // Pictures for a big library are tens of megabytes: not over
            // mobile data when the listener asked for Wi-Fi only. They are
            // tried again at the next start.
            final ok = allowed ?? StorageService().downloadsAllowedNow;
            if (!await ok()) return;
            await media.backfill(downloaded());
          })
          .catchError((_) {}),
    );
    return media;
  }
}
