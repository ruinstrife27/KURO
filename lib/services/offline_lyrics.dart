import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import '../models/lyrics_result.dart';
import '../models/song_model.dart';
import 'debug_log_service.dart';
import 'lyrics_service.dart';
import 'network_probe.dart';
import 'storage_service.dart';

/// The lyrics of downloaded songs, kept on the phone so they show with no
/// network.
///
/// One small file per song, `<song id>.json`, in the `kuro_lyrics` folder. The
/// folder is read once into memory, so [has] answers at once. A song with no
/// lyrics out there is remembered too (a marker with the date), so the app does
/// not ask for it again at every start; it asks again after [recheckAfter].
class OfflineLyrics {
  OfflineLyrics({
    Future<Directory?> Function()? directory,
    Future<LyricsResult> Function(SongModel song)? fetch,
    DateTime Function()? now,
    Future<bool> Function()? reachable,
  }) : _directory = directory ?? _defaultDirectory,
       _fetch = fetch ?? _fromService,
       _now = now ?? DateTime.now,
       _reachable = reachable ?? _hasNetwork;

  /// The app's own store.
  static OfflineLyrics shared = OfflineLyrics();

  /// How long a "no lyrics found" answer is believed.
  static const recheckAfter = Duration(days: 14);

  /// How long one lookup may take before it is given up.
  static const lookupTimeout = Duration(seconds: 20);

  final Future<Directory?> Function() _directory;
  final Future<LyricsResult> Function(SongModel song) _fetch;
  final DateTime Function() _now;
  final Future<bool> Function() _reachable;

  static Future<bool> _hasNetwork() =>
      NetworkProbe.canReachMusicService(attempts: 1);

  /// Song ids that have lyrics saved.
  final Set<String> _have = {};

  /// When each song with no lyrics was last looked up.
  final Map<String, DateTime> _missing = {};
  Future<void>? _loading;

  static Future<Directory?> _defaultDirectory() async {
    if (kIsWeb) return null;
    try {
      final root = await getApplicationDocumentsDirectory();
      final dir = Directory('${root.path}/kuro_lyrics');
      if (!await dir.exists()) await dir.create(recursive: true);
      return dir;
    } catch (_) {
      return null;
    }
  }

  /// The service, using the listing the listener chose for the song before.
  static Future<LyricsResult> _fromService(SongModel song) async {
    final pref = await StorageService().loadLyricsPref(song.id);
    return LyricsService().fetch(
      trackName: song.title,
      artistName: song.artist,
      songId: song.id,
      duration: song.duration,
      preferredId: pref.listingId,
    );
  }

  /// Reads the folder. Safe to call again; it reads once.
  Future<void> load() => _loading ??= _load();

  Future<void> _load() async {
    final dir = await _directory();
    if (dir == null) return;
    try {
      await for (final entity in dir.list(recursive: false)) {
        if (entity is! File || !entity.path.endsWith('.json')) continue;
        final id = entity.uri.pathSegments.last.split('.').first;
        try {
          final data = jsonDecode(await entity.readAsString());
          if (data is Map && data['none'] == true) {
            final at = DateTime.tryParse('${data['checkedAt']}');
            _missing[id] = at ?? DateTime.fromMillisecondsSinceEpoch(0);
          } else if (LyricsResult.fromJson(data) != null) {
            _have.add(id);
          }
        } catch (_) {
          // A damaged file is skipped; the lyrics are looked up again.
        }
      }
    } catch (_) {}
  }

  /// Whether lyrics are saved for [songId].
  bool has(String songId) => _have.contains(songId);

  /// The saved lyrics of [songId], or null.
  Future<LyricsResult?> read(String songId) async {
    try {
      await load();
      if (!_have.contains(songId)) return null;
      final dir = await _directory();
      if (dir == null) return null;
      final file = File('${dir.path}/$songId.json');
      if (!await file.exists()) return null;
      return LyricsResult.fromJson(jsonDecode(await file.readAsString()));
    } catch (_) {
      return null;
    }
  }

  /// Keeps [result] for [songId]. An empty result is kept as "none found".
  /// Never throws.
  Future<bool> save(String songId, LyricsResult result) async {
    try {
      await load();
      final dir = await _directory();
      if (dir == null) return false;
      final file = File('${dir.path}/$songId.json');
      final body = result.isEmpty
          ? {'none': true, 'checkedAt': _now().toIso8601String()}
          : result.toJson();
      final tmp = File('${file.path}.tmp');
      await tmp.writeAsString(jsonEncode(body), flush: true);
      await tmp.rename(file.path);
      if (result.isEmpty) {
        _have.remove(songId);
        _missing[songId] = _now();
      } else {
        _have.add(songId);
        _missing.remove(songId);
      }
      return !result.isEmpty;
    } catch (e) {
      DebugLogService().storage(
        'OfflineLyrics',
        'Could not save the lyrics of $songId: $e',
      );
      return false;
    }
  }

  /// Looks the lyrics of [song] up and keeps them. True when lyrics were found.
  /// Offline or slow, it gives up quietly and the next start tries again.
  Future<bool> fetchAndSave(SongModel song) async {
    try {
      final result = await _fetch(song).timeout(lookupTimeout);
      // A lookup that found nothing may only have had no network, so "none" is
      // written only when the network is there.
      if (result.isEmpty && !await _reachable()) return false;
      return save(song.id, result);
    } catch (_) {
      return false;
    }
  }

  /// Deletes what is saved for [songId].
  Future<void> remove(String songId) async {
    try {
      await load();
      _have.remove(songId);
      _missing.remove(songId);
      final dir = await _directory();
      if (dir == null) return;
      for (final ext in ['json', 'json.tmp']) {
        final file = File('${dir.path}/$songId.$ext');
        if (await file.exists()) await file.delete();
      }
    } catch (_) {}
  }

  /// Deletes the lyrics of songs that are no longer downloaded.
  Future<void> prune(Set<String> keep) async {
    try {
      await load();
      final dir = await _directory();
      if (dir == null) return;
      await for (final entity in dir.list(recursive: false)) {
        if (entity is! File) continue;
        final id = entity.uri.pathSegments.last.split('.').first;
        if (!keep.contains(id)) {
          _have.remove(id);
          _missing.remove(id);
          await entity.delete();
        }
      }
    } catch (_) {}
  }

  /// Looks up the lyrics of every downloaded song that has none yet (songs
  /// saved before lyrics were kept, or whose lookup failed). Songs found to
  /// have none are not asked again before [recheckAfter]. Returns how many were
  /// saved.
  Future<int> backfill(Iterable<SongModel> songs, {int parallel = 2}) async {
    await load();
    final now = _now();
    final todo = [
      for (final s in songs)
        if (!_have.contains(s.id) &&
            (_missing[s.id] == null ||
                now.difference(_missing[s.id]!) >= recheckAfter))
          s,
    ];
    var saved = 0;
    var next = 0;
    Future<void> worker() async {
      while (next < todo.length) {
        final song = todo[next++];
        if (await fetchAndSave(song)) saved++;
      }
    }

    await Future.wait([for (var i = 0; i < parallel; i++) worker()]);
    return saved;
  }

  /// Reads what is saved, drops what is no longer downloaded, and fills in the
  /// lyrics that are missing, once the library has loaded and the first screen
  /// has settled.
  static OfflineLyrics attach({
    required Future<void> loaded,
    required Set<String> Function() ids,
    required List<SongModel> Function() downloaded,
    Duration settle = const Duration(seconds: 20),
    Future<bool> Function()? allowed,
  }) {
    final store = shared;
    unawaited(
      loaded
          .then((_) async {
            await store.load();
            await store.prune(ids());
            await Future<void>.delayed(settle);
            // Not over mobile data when the listener asked for Wi-Fi only;
            // tried again at the next start.
            final ok = allowed ?? StorageService().downloadsAllowedNow;
            if (!await ok()) return;
            await store.backfill(downloaded());
          })
          .catchError((_) {}),
    );
    return store;
  }
}
