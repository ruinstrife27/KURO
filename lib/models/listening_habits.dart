import 'dart:convert';

import 'album_metadata.dart';
import 'song_model.dart';

/// One song's plays in one month.
class MonthSong {
  const MonthSong(this.song, this.plays);

  final SongModel song;
  final int plays;
}

/// The earliest song recorded in a calendar year on this device.
class FirstYearSong {
  const FirstYearSong({required this.song, required this.playedAt});

  final SongModel song;
  final DateTime playedAt;
}

/// The top songs of each month, and the hours of the day music is played.
/// Kept on the device only. Both started counting when this was added, so
/// earlier months and hours are empty.
class ListeningHabits {
  ListeningHabits({
    Map<String, Map<String, MonthSong>>? months,
    List<int>? hourSeconds,
    Map<int, List<int>>? hourSecondsByYear,
    Map<int, FirstYearSong>? firstSongs,
  }) : _months = months ?? {},
       hourSeconds = hourSeconds != null && hourSeconds.length == 24
           ? hourSeconds
           : List<int>.filled(24, 0),
       _hourSecondsByYear = hourSecondsByYear ?? {},
       _firstSongs = firstSongs ?? {};

  /// Months kept, this one included.
  static const int keepMonths = 12;

  /// Songs kept per month (the most played).
  static const int songsPerMonth = 10;

  /// While a month is going on, more are kept so a song climbing late can
  /// still reach the top.
  static const int songsWhileCounting = 60;

  final Map<String, Map<String, MonthSong>> _months;
  final Map<int, FirstYearSong> _firstSongs;
  final Map<int, List<int>> _hourSecondsByYear;

  /// Seconds listened in each hour of the day, 0 (midnight) to 23.
  final List<int> hourSeconds;

  bool get isEmpty =>
      _months.isEmpty &&
      _firstSongs.isEmpty &&
      hourSeconds.every((seconds) => seconds == 0) &&
      _hourSecondsByYear.isEmpty;

  /// The earliest recorded song for calendar [year], or null if not captured.
  FirstYearSong? firstSongForYear(int year) => _firstSongs[year];

  /// Records [song] at [playedAt] as the earliest song for [year] when no
  /// earlier play exists. Returns true if the stored earliest song changed.
  bool backfillFirstSong(int year, SongModel song, DateTime playedAt) {
    if (song.id.isEmpty || playedAt.year != year) return false;
    final first = _firstSongs[year];
    if (first == null || playedAt.isBefore(first.playedAt)) {
      _firstSongs[year] = FirstYearSong(song: song, playedAt: playedAt);
      return true;
    }
    return false;
  }

  static String monthKey(DateTime at) =>
      '${at.year.toString().padLeft(4, '0')}-${at.month.toString().padLeft(2, '0')}';

  /// [song] was played at [at].
  void recordPlay(SongModel song, DateTime at) {
    if (song.id.isEmpty) return;
    final first = _firstSongs[at.year];
    if (first != null && first.song.id == song.id) {
      _firstSongs[at.year] = FirstYearSong(
        song: AlbumMetadata.mergeRicher(song, first.song),
        playedAt: first.playedAt,
      );
    } else {
      backfillFirstSong(at.year, song, at);
    }
    final key = monthKey(at);
    final month = _months.putIfAbsent(key, () => {});
    final old = month[song.id];
    month[song.id] = MonthSong(
      AlbumMetadata.mergeRicher(song, old?.song),
      (old?.plays ?? 0) + 1,
    );
    if (month.length > songsWhileCounting) _trim(month, songsWhileCounting);
    _prune(at);
  }

  /// Backfills missing album names across monthly buckets and first songs.
  /// Returns true when any entry changed.
  bool repairAlbums(Map<String, String> albumBySongId) {
    if (albumBySongId.isEmpty) return false;
    var changed = false;
    for (final entry in _firstSongs.entries.toList()) {
      final album = AlbumMetadata.cleanTitle(albumBySongId[entry.value.song.id]);
      if (album != null && !AlbumMetadata.isRealTitle(entry.value.song.album)) {
        _firstSongs[entry.key] = FirstYearSong(
          song: entry.value.song.copyWith(album: album),
          playedAt: entry.value.playedAt,
        );
        changed = true;
      }
    }
    for (final month in _months.values) {
      for (final entry in month.entries.toList()) {
        final album = AlbumMetadata.cleanTitle(albumBySongId[entry.key]);
        if (album != null &&
            !AlbumMetadata.isRealTitle(entry.value.song.album)) {
          month[entry.key] = MonthSong(
            entry.value.song.copyWith(album: album),
            entry.value.plays,
          );
          changed = true;
        }
      }
    }
    return changed;
  }

  /// [listened] of music, ending at [at], counted in the hour it was heard.
  void recordListened(Duration listened, DateTime at) {
    if (listened <= Duration.zero) return;
    hourSeconds[at.hour] += listened.inSeconds;
    final yearly = _hourSecondsByYear.putIfAbsent(
      at.year,
      () => List<int>.filled(24, 0),
    );
    yearly[at.hour] += listened.inSeconds;
  }

  void _prune(DateTime now) {
    final keep = <String>{
      for (var i = 0; i < keepMonths; i++)
        monthKey(DateTime(now.year, now.month - i)),
    };
    _months.removeWhere((key, _) => !keep.contains(key));
    final current = monthKey(now);
    for (final e in _months.entries) {
      if (e.key != current && e.value.length > songsPerMonth) {
        _trim(e.value, songsPerMonth);
      }
    }
  }

  static void _trim(Map<String, MonthSong> month, int keep) {
    final ranked = _ranked(month);
    final drop = ranked.skip(keep).map((m) => m.song.id).toSet();
    month.removeWhere((id, _) => drop.contains(id));
  }

  /// Most played first; ties keep the order first played.
  static List<MonthSong> _ranked(Map<String, MonthSong> month) {
    final list = month.values.toList();
    final order = {for (var i = 0; i < list.length; i++) list[i].song.id: i};
    list.sort((a, b) {
      final c = b.plays.compareTo(a.plays);
      return c != 0 ? c : order[a.song.id]!.compareTo(order[b.song.id]!);
    });
    return list;
  }

  /// The months with plays, newest first, each with its top songs.
  List<(DateTime, List<MonthSong>)> topByMonth({int limit = 5}) {
    final keys = _months.keys.where((k) => _months[k]!.isNotEmpty).toList()
      ..sort((a, b) => b.compareTo(a));
    return [
      for (final key in keys)
        (
          DateTime(int.parse(key.substring(0, 4)), int.parse(key.substring(5))),
          _ranked(_months[key]!).take(limit).toList(),
        ),
    ];
  }

  /// Aggregates top played songs across all months belonging to calendar [year].
  List<MonthSong> topSongsForYear(int year, {int limit = 10}) {
    final prefix = '${year.toString().padLeft(4, '0')}-';
    return _aggregateSongs(
      [for (final e in _months.entries) if (e.key.startsWith(prefix)) e.value],
      limit: limit,
    );
  }

  /// All recorded songs per month of calendar [year] (or across all retained
  /// months when [year] is null), oldest month first, ranked most-played first.
  List<({DateTime month, List<MonthSong> songs})> monthlySnapshots({int? year}) {
    final prefix = year == null ? null : '${year.toString().padLeft(4, '0')}-';
    final keys = [
      for (final e in _months.entries)
        if ((prefix == null || e.key.startsWith(prefix)) && e.value.isNotEmpty)
          e.key,
    ]..sort();
    return [
      for (final key in keys)
        (
          month: DateTime(
            int.parse(key.substring(0, 4)),
            int.parse(key.substring(5)),
          ),
          songs: _ranked(_months[key]!),
        ),
    ];
  }

  /// For each month of calendar [year] that has recorded plays, returns the
  /// most played song and its play count, oldest month first.
  List<({DateTime month, MonthSong top})> monthlyLeadersForYear(int year) => [
    for (final snap in monthlySnapshots(year: year))
      (month: snap.month, top: snap.songs.first),
  ];

  /// Aggregates top played songs across all retained months.
  List<MonthSong> topSongsOverall({int limit = 10}) =>
      _aggregateSongs(_months.values, limit: limit);

  List<MonthSong> _aggregateSongs(
    Iterable<Map<String, MonthSong>> buckets, {
    required int limit,
  }) {
    final combined = <String, MonthSong>{};
    for (final bucket in buckets) {
      for (final entry in bucket.values) {
        final prev = combined[entry.song.id];
        combined[entry.song.id] = MonthSong(
          entry.song,
          (prev?.plays ?? 0) + entry.plays,
        );
      }
    }
    return _ranked(combined).take(limit).toList();
  }

  List<int> _hoursFor(int? year) {
    if (year != null) {
      final bucket = _hourSecondsByYear[year];
      if (bucket != null) return bucket;
      // Only fall back to legacy cumulative array if no year-scoped hours exist.
      if (_hourSecondsByYear.isNotEmpty) return List<int>.filled(24, 0);
    }
    return hourSeconds;
  }

  /// Minutes in each of the day's four parts, for the listening clock.
  /// Night is 0-5, morning 6-11, afternoon 12-17, evening 18-23.
  List<int> partMinutes({int? year}) {
    final hours = _hoursFor(year);
    return [
      for (var part = 0; part < 4; part++)
        (hours.skip(part * 6).take(6).fold<int>(0, (a, b) => a + b) / 60)
            .round(),
    ];
  }

  /// Minutes listened in each hour of the day (`0` = midnight to `23` = 11 PM),
  /// optionally scoped to calendar [year].
  List<int> hourMinutesForYear(int? year) {
    final hours = _hoursFor(year);
    return [for (final s in hours) (s / 60).round()];
  }

  /// The hour with the most listening (optionally scoped to [year]), or null
  /// when none was counted.
  int? busiestHourForYear(int? year) {
    final hours = _hoursFor(year);
    var best = -1;
    for (var h = 0; h < 24; h++) {
      if (hours[h] > 0 && (best < 0 || hours[h] > hours[best])) {
        best = h;
      }
    }
    return best < 0 ? null : best;
  }

  /// The hour with the most listening, or null when none was counted.
  int? get busiestHour => busiestHourForYear(null);

  /// Counts how many distinct months contain a play for any ID in [songIds],
  /// optionally filtered to [year].
  int monthsActiveForSongs(Set<String> songIds, {int? year}) {
    if (songIds.isEmpty) return 0;
    var count = 0;
    for (final e in _months.entries) {
      if (year != null && !e.key.startsWith('$year-')) continue;
      if (e.value.keys.any(songIds.contains)) count++;
    }
    return count;
  }

  void clear() {
    _months.clear();
    _firstSongs.clear();
    _hourSecondsByYear.clear();
    hourSeconds.fillRange(0, 24, 0);
  }

  String toJson() => jsonEncode({
    'h': hourSeconds,
    if (_hourSecondsByYear.isNotEmpty)
      'hy': {
        for (final e in _hourSecondsByYear.entries) '${e.key}': e.value,
      },
    'm': {
      for (final e in _months.entries)
        e.key: [
          for (final m in e.value.values) {'c': m.plays, 's': m.song.toMap()},
        ],
    },
    if (_firstSongs.isNotEmpty)
      'f': {
        for (final e in _firstSongs.entries)
          '${e.key}': {
            't': e.value.playedAt.millisecondsSinceEpoch,
            's': e.value.song.toMap(),
          },
      },
  });

  factory ListeningHabits.fromJson(String? source) {
    if (source == null || source.isEmpty) return ListeningHabits();
    try {
      final raw = jsonDecode(source);
      if (raw is! Map) return ListeningHabits();
      final hours = raw['h'];
      final months = <String, Map<String, MonthSong>>{};
      final rawMonths = raw['m'];
      if (rawMonths is Map) {
        for (final e in rawMonths.entries) {
          if (e.key is! String || e.value is! List) continue;
          final month = <String, MonthSong>{};
          for (final item in e.value as List) {
            if (item is! Map || item['c'] is! int || item['s'] is! Map) {
              continue;
            }
            final song = SongModel.fromMap(
              Map<String, dynamic>.from(item['s'] as Map),
            );
            if (song.id.isEmpty) continue;
            month[song.id] = MonthSong(song, item['c'] as int);
          }
          months[e.key as String] = month;
        }
      }
      final firstSongs = <int, FirstYearSong>{};
      final rawFirst = raw['f'];
      if (rawFirst is Map) {
        for (final e in rawFirst.entries) {
          final year = int.tryParse('${e.key}');
          if (year == null || e.value is! Map) continue;
          final item = e.value as Map;
          if (item['t'] is! int || item['s'] is! Map) continue;
          final song = SongModel.fromMap(
            Map<String, dynamic>.from(item['s'] as Map),
          );
          if (song.id.isEmpty) continue;
          firstSongs[year] = FirstYearSong(
            song: song,
            playedAt: DateTime.fromMillisecondsSinceEpoch(item['t'] as int),
          );
        }
      }
      final hoursByYear = <int, List<int>>{};
      final rawHy = raw['hy'];
      if (rawHy is Map) {
        for (final e in rawHy.entries) {
          final yr = int.tryParse('${e.key}');
          if (yr != null && e.value is List && (e.value as List).length == 24) {
            hoursByYear[yr] = [
              for (final h in e.value as List) h is int ? h : 0,
            ];
          }
        }
      }
      return ListeningHabits(
        months: months,
        firstSongs: firstSongs,
        hourSecondsByYear: hoursByYear,
        hourSeconds: hours is List && hours.length == 24
            ? [for (final h in hours) h is int ? h : 0]
            : null,
      );
    } catch (_) {
      return ListeningHabits();
    }
  }
}
