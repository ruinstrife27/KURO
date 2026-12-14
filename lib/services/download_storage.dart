import '../models/playlist_model.dart';
import '../providers/library_provider.dart';
import 'debug_log_service.dart';
import 'storage_service.dart';

/// How much of the phone one playlist's downloads take.
class PlaylistStorage {
  const PlaylistStorage({
    required this.playlist,
    required this.songs,
    required this.bytes,
  });

  final PlaylistModel playlist;

  /// How many of its songs are downloaded.
  final int songs;

  /// The size of those songs (a song in two playlists counts in both).
  final int bytes;
}

/// The playlists that have downloads, biggest first.
List<PlaylistStorage> playlistStorage(
  Iterable<PlaylistModel> playlists, {
  required Set<String> downloaded,
  required Map<String, int> sizes,
}) {
  final rows = <PlaylistStorage>[];
  for (final p in playlists) {
    var songs = 0;
    var bytes = 0;
    final seen = <String>{};
    for (final s in p.songs) {
      if (!downloaded.contains(s.id) || !seen.add(s.id)) continue;
      songs++;
      bytes += sizes[s.id] ?? 0;
    }
    if (songs > 0) {
      rows.add(PlaylistStorage(playlist: p, songs: songs, bytes: bytes));
    }
  }
  rows.sort((a, b) => b.bytes.compareTo(a.bytes));
  return rows;
}

/// Which downloads to delete so the rest fit under a storage limit.
///
/// The least played go first, and among songs played equally often the oldest.
/// Songs in [protectedIds] (the playlists kept offline, what is playing) and in
/// [recentIds] (saved a moment ago) are never chosen, so the result may still be
/// over the limit. Pure: no disk, no library.
List<String> chooseEvictions({
  required int capBytes,
  required Map<String, int> sizes,
  required Map<String, int> plays,
  required List<String> newestFirst,
  Set<String> protectedIds = const {},
  Set<String> recentIds = const {},
}) {
  if (capBytes <= 0) return const [];
  var used = 0;
  for (final b in sizes.values) {
    used += b;
  }
  if (used <= capBytes) return const [];

  final age = {for (var i = 0; i < newestFirst.length; i++) newestFirst[i]: i};
  final candidates = [
    for (final id in sizes.keys)
      if (!protectedIds.contains(id) && !recentIds.contains(id)) id,
  ];
  candidates.sort((a, b) {
    final c = (plays[a] ?? 0).compareTo(plays[b] ?? 0);
    if (c != 0) return c;
    // A larger position in the list is an older download.
    return (age[b] ?? 0).compareTo(age[a] ?? 0);
  });

  final chosen = <String>[];
  for (final id in candidates) {
    if (used <= capBytes) break;
    chosen.add(id);
    used -= sizes[id] ?? 0;
  }
  return chosen;
}

/// Measures the downloads and keeps them under the storage limit.
class DownloadStorage {
  DownloadStorage(
    this.library, {
    StorageService? storage,
    this.recentFor = const Duration(days: 1),
    DateTime Function()? clock,
  }) : _storage = storage ?? StorageService(),
       _clock = clock ?? DateTime.now;

  final LibraryProvider library;
  final StorageService _storage;

  /// Songs saved more recently than this are not deleted to make room.
  final Duration recentFor;
  final DateTime Function() _clock;

  /// The size of every downloaded song's file.
  Future<Map<String, int>> sizes() =>
      _storage.savedFileSizes(library.downloadedSongIds.toList());

  /// How much the downloads take altogether.
  Future<int> usedBytes() async {
    var total = 0;
    for (final b in (await sizes()).values) {
      total += b;
    }
    return total;
  }

  /// Deletes the least played downloads until the rest fit under the limit
  /// set in the settings. Does nothing with no limit. Returns the ids deleted.
  /// [keep] are songs to leave alone, such as the one playing.
  Future<List<String>> enforceCap({Set<String> keep = const {}}) async {
    final capMB = await _storage.getDownloadCapMB();
    if (capMB <= 0) return const [];
    final sizes = await this.sizes();
    final times = await _storage.savedFileTimes(sizes.keys);
    final now = _clock();
    final recent = {
      for (final e in times.entries)
        if (now.difference(e.value) < recentFor) e.key,
    };
    final chosen = chooseEvictions(
      capBytes: capMB * 1024 * 1024,
      sizes: sizes,
      plays: {for (final id in sizes.keys) id: library.playCount(id)},
      newestFirst: [for (final s in library.downloadedSongs) s.id],
      protectedIds: {...library.keptOfflineSongIds, ...keep},
      recentIds: recent,
    );
    if (chosen.isEmpty) return const [];
    // They are remembered, so the sync does not fetch them straight back.
    await library.deleteDownloads(chosen, remember: true);
    DebugLogService().storage(
      'DownloadStorage',
      'Over the $capMB MB limit: removed ${chosen.length} least played downloads',
    );
    return chosen;
  }
}
