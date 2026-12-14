import 'dart:convert';

import 'album_metadata.dart';
import 'song_model.dart';

/// How many times each song was played, kept with the song itself so it can be
/// fetched again. It decides which downloads go first when the storage limit is
/// reached, and which songs "Download my most played" keeps.
///
/// Only the [maxSongs] most played are kept, so it stays small.
class PlayCounts {
  PlayCounts({Map<String, PlayTally>? tallies}) : _tallies = tallies ?? {};

  static const int maxSongs = 400;

  final Map<String, PlayTally> _tallies;

  int get length => _tallies.length;

  /// Times [songId] was played; 0 when unknown.
  int countOf(String songId) => _tallies[songId]?.count ?? 0;

  /// Every song counted, in the order first counted.
  Iterable<PlayTally> get tallies => _tallies.values;

  /// Everything known about the plays of [songId], or null.
  PlayTally? tallyOf(String songId) => _tallies[songId];

  /// Counts one more play of [song], played [at]. The first play keeps its
  /// time; a song counted before times were kept keeps its first play
  /// unknown, since it really was played earlier.
  void record(SongModel song, {DateTime? at}) {
    if (song.id.isEmpty) return;
    final old = _tallies[song.id];
    final enriched = AlbumMetadata.mergeRicher(song, old?.song);
    _tallies[song.id] = PlayTally(
      enriched,
      (old?.count ?? 0) + 1,
      first: old == null ? at : old.first,
      last: at ?? old?.last,
    );
    if (_tallies.length > maxSongs) _trim();
  }

  /// Backfills missing album names for recorded tallies from [albumBySongId].
  /// Returns true when any tally was updated.
  bool repairAlbums(Map<String, String> albumBySongId) {
    if (albumBySongId.isEmpty) return false;
    var changed = false;
    for (final entry in albumBySongId.entries) {
      final album = AlbumMetadata.cleanTitle(entry.value);
      if (album == null) continue;
      final existing = _tallies[entry.key];
      if (existing == null) continue;
      if (AlbumMetadata.isRealTitle(existing.song.album)) continue;
      _tallies[entry.key] = PlayTally(
        existing.song.copyWith(album: album),
        existing.count,
        first: existing.first,
        last: existing.last,
      );
      changed = true;
    }
    return changed;
  }

  // Drops the least played (ties: whichever was counted first).
  void _trim() {
    final ids = _tallies.keys.toList();
    ids.sort((a, b) => _tallies[a]!.count.compareTo(_tallies[b]!.count));
    for (final id in ids.take(_tallies.length - maxSongs)) {
      _tallies.remove(id);
    }
  }

  /// The [limit] most played songs, most played first, that were played at
  /// least [minPlays] times. Ties keep the order the songs were first counted.
  List<SongModel> top(int limit, {int minPlays = 2}) {
    if (limit <= 0) return const [];
    final entries = [
      for (final t in _tallies.values)
        if (t.count >= minPlays) t,
    ];
    final order = {for (var i = 0; i < entries.length; i++) entries[i]: i};
    entries.sort((a, b) {
      final c = b.count.compareTo(a.count);
      return c != 0 ? c : order[a]!.compareTo(order[b]!);
    });
    return [for (final t in entries.take(limit)) t.song];
  }

  void clear() => _tallies.clear();

  String toJson() => jsonEncode([
    for (final t in _tallies.values)
      {
        'c': t.count,
        's': t.song.toMap(),
        if (t.first != null) 'f': t.first!.millisecondsSinceEpoch,
        if (t.last != null) 'l': t.last!.millisecondsSinceEpoch,
      },
  ]);

  factory PlayCounts.fromJson(String? source) {
    if (source == null || source.isEmpty) return PlayCounts();
    try {
      final tallies = <String, PlayTally>{};
      for (final e in jsonDecode(source) as List<dynamic>) {
        final map = Map<String, dynamic>.from(e as Map);
        final song = SongModel.fromMap(Map<String, dynamic>.from(map['s']));
        final count = (map['c'] as num).toInt();
        DateTime? time(Object? v) =>
            v is num ? DateTime.fromMillisecondsSinceEpoch(v.toInt()) : null;
        if (song.id.isNotEmpty && count > 0) {
          tallies[song.id] = PlayTally(
            song,
            count,
            first: time(map['f']),
            last: time(map['l']),
          );
        }
      }
      return PlayCounts(tallies: tallies);
    } catch (_) {
      return PlayCounts();
    }
  }
}

/// A song and how often it was played, with its first and last play when
/// known.
class PlayTally {
  const PlayTally(this.song, this.count, {this.first, this.last});

  final SongModel song;
  final int count;
  final DateTime? first;
  final DateTime? last;
}
