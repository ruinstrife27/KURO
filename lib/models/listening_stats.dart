import '../services/artist_key.dart';

/// What was played on one day.
class DayStats {
  DayStats({
    this.plays = 0,
    this.seconds = 0,
    Map<String, int>? artists,
    Map<String, int>? artistSeconds,
    Map<String, String>? names,
    Map<String, int>? playlists,
    Map<String, int>? playlistSeconds,
    Map<String, String>? playlistNames,
  }) : artists = artists ?? {},
       artistSeconds = artistSeconds ?? {},
       names = names ?? {},
       playlists = playlists ?? {},
       playlistSeconds = playlistSeconds ?? {},
       playlistNames = playlistNames ?? {};

  /// Songs played for at least [PlayerProvider.skipThreshold].
  int plays;

  /// Seconds actually listened to.
  int seconds;

  /// Plays by artist key (see [primaryArtistKey]).
  final Map<String, int> artists;

  /// Seconds listened by artist key. What the top artist is decided by.
  final Map<String, int> artistSeconds;

  /// How each artist key was written, for showing it.
  final Map<String, String> names;

  /// Plays by lowercased playlist label key.
  final Map<String, int> playlists;

  /// Seconds listened by lowercased playlist label key.
  final Map<String, int> playlistSeconds;

  /// Display title recorded for each playlist key.
  final Map<String, String> playlistNames;

  /// Keeps only the [keep] artists and playlists listened to most (by time,
  /// then plays) so old daily records stay small.
  void compact(int keep) {
    _compactBuckets(artists, artistSeconds, names, keep);
    _compactBuckets(playlists, playlistSeconds, playlistNames, keep);
  }

  static void _compactBuckets(
    Map<String, int> playMap,
    Map<String, int> secMap,
    Map<String, String> nameMap,
    int keep,
  ) {
    final keys = {...playMap.keys, ...secMap.keys};
    if (keys.length <= keep) return;
    final ranked = keys.toList()
      ..sort((a, b) {
        final bySeconds = (secMap[b] ?? 0).compareTo(secMap[a] ?? 0);
        if (bySeconds != 0) return bySeconds;
        final byPlays = (playMap[b] ?? 0).compareTo(playMap[a] ?? 0);
        return byPlays != 0 ? byPlays : a.compareTo(b);
      });
    final drop = ranked.skip(keep).toSet();
    playMap.removeWhere((key, _) => drop.contains(key));
    secMap.removeWhere((key, _) => drop.contains(key));
    nameMap.removeWhere((key, _) => drop.contains(key));
  }

  static Map<String, int> _intMap(Object? raw) => {
    if (raw is Map)
      for (final e in raw.entries)
        if (e.key is String && e.value is int) e.key as String: e.value as int,
  };

  static Map<String, String> _strMap(Object? raw) => {
    if (raw is Map)
      for (final e in raw.entries)
        if (e.key is String && e.value is String)
          e.key as String: e.value as String,
  };

  Map<String, Object?> toMap() => {
    'p': plays,
    's': seconds,
    'a': artists,
    'x': artistSeconds,
    'n': names,
    if (playlists.isNotEmpty) 'lp': playlists,
    if (playlistSeconds.isNotEmpty) 'ls': playlistSeconds,
    if (playlistNames.isNotEmpty) 'ln': playlistNames,
  };

  static DayStats? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final plays = raw['p'], seconds = raw['s'];
    return DayStats(
      plays: plays is int ? plays : 0,
      seconds: seconds is int ? seconds : 0,
      artists: _intMap(raw['a']),
      artistSeconds: _intMap(raw['x']),
      names: _strMap(raw['n']),
      playlists: _intMap(raw['lp']),
      playlistSeconds: _intMap(raw['ls']),
      playlistNames: _strMap(raw['ln']),
    );
  }
}

/// One artist in the week's ranking.
class ArtistTime {
  const ArtistTime({
    required this.name,
    required this.seconds,
    required this.plays,
    this.daysListened = 0,
    this.firstHeard,
  });

  final String name;

  /// Time listened, in seconds (0 for weeks kept before time was counted).
  final int seconds;
  final int plays;

  /// Distinct days on which this artist was heard in the queried period.
  final int daysListened;

  /// First recorded day in the queried period for this artist, if known.
  final DateTime? firstHeard;
}

/// The last seven days, today included.
class WeekSummary {
  const WeekSummary({
    required this.plays,
    required this.minutes,
    this.topArtist,
    this.topArtistPlays = 0,
    this.topArtistSeconds = 0,
    this.topArtists = const [],
  });

  final int plays;
  final int minutes;

  /// The artist listened to longest this week (by time, not by number of
  /// songs), or null when nothing was played. Weeks recorded before time was
  /// kept per artist fall back to the most played.
  final String? topArtist;
  final int topArtistPlays;

  /// How long that artist was listened to, in seconds; 0 when only plays are
  /// known.
  final int topArtistSeconds;

  /// The artists listened to longest, longest first (at most [topCount]).
  final List<ArtistTime> topArtists;

  static const topCount = 5;

  bool get isEmpty => plays == 0 && minutes == 0;
}

/// Minutes listened in one calendar month.
class MonthMinutes {
  const MonthMinutes(this.month, this.minutes);

  /// The first day of the month.
  final DateTime month;
  final int minutes;
}

/// One playlist in a queried period ranking.
class PlaylistTime {
  const PlaylistTime({
    required this.title,
    required this.seconds,
    required this.plays,
  });

  final String title;
  final int seconds;
  final int plays;
}

/// Aggregated listening metrics for a year or rolling period, used by
/// [YearWrappedBuilder] to produce a full Year Wrapped summary.
class WrappedPeriodStats {
  const WrappedPeriodStats({
    required this.minutes,
    required this.plays,
    required this.activeDays,
    required this.longestStreak,
    required this.uniqueArtists,
    required this.totalArtistSeconds,
    required this.busiestDay,
    required this.busiestDayMinutes,
    required this.months,
    this.weekdayMinutes = const [0, 0, 0, 0, 0, 0, 0],
    required this.topArtists,
    this.topPlaylists = const [],
    required this.since,
  });

  final int minutes;
  final int plays;
  final int activeDays;
  final int longestStreak;
  final int uniqueArtists;
  final int totalArtistSeconds;
  final DateTime? busiestDay;
  final int busiestDayMinutes;
  final List<MonthMinutes> months;

  /// Minutes listened by ISO weekday (`0` = Monday .. `6` = Sunday).
  final List<int> weekdayMinutes;
  final List<ArtistTime> topArtists;
  final List<PlaylistTime> topPlaylists;
  final DateTime? since;
}

/// The listener's year in numbers, from the days kept on the device.
class RecapSummary {
  const RecapSummary({
    this.minutes = 0,
    this.plays = 0,
    this.activeDays = 0,
    this.longestStreak = 0,
    this.busiestDay,
    this.busiestDayMinutes = 0,
    this.months = const [],
    this.topArtists = const [],
    this.since,
  });

  final int minutes;
  final int plays;

  /// Days something was played.
  final int activeDays;

  /// The most days in a row something was played.
  final int longestStreak;

  /// The day with the most listening, and how long.
  final DateTime? busiestDay;
  final int busiestDayMinutes;

  /// The last twelve months, the oldest first and this month last.
  final List<MonthMinutes> months;

  /// The artists listened to longest, longest first.
  final List<ArtistTime> topArtists;

  /// The first day with anything played in the period.
  final DateTime? since;

  bool get isEmpty => plays == 0 && minutes == 0;

  /// The month with the most listening, or null when nothing was played.
  MonthMinutes? get busiestMonth {
    MonthMinutes? best;
    for (final m in months) {
      if (m.minutes > 0 && (best == null || m.minutes > best.minutes)) best = m;
    }
    return best;
  }
}

/// Counts of what the listener plays, kept on the device only: songs and
/// minutes by day, and plays by artist. It keeps [keepDays] days and nothing
/// else (no song titles), and is cleared with the listening history. Days older
/// than [fullDetailDays] keep their totals and only their top [oldArtists]
/// artists, so a year stays small.
class ListeningStats {
  ListeningStats({Map<String, DayStats>? days}) : _days = days ?? {};

  static const keepDays = 366;
  static const fullDetailDays = 60;
  static const oldArtists = 8;

  /// The days "favourites" and the like are worked out from.
  static const recentDays = 90;

  final Map<String, DayStats> _days;

  bool get isEmpty => _days.isEmpty;

  /// The key of [day]: its local date as yyyy-mm-dd.
  static String dayKey(DateTime day) =>
      '${day.year.toString().padLeft(4, '0')}-${day.month.toString().padLeft(2, '0')}-${day.day.toString().padLeft(2, '0')}';

  DayStats _day(DateTime now) => _days.putIfAbsent(dayKey(now), DayStats.new);

  static const Set<String> _ignoredQueueLabels = {
    '',
    'quick picks',
    'listen again',
    'from your youtube music',
    'your library',
    'recent',
    'recently played',
    'search',
    'queue',
    'up next',
    'radio',
    'trending',
    'charts',
    'discover',
    'downloads',
    'downloaded',
  };

  /// Returns true when [label] identifies an actual playlist or curated mix
  /// rather than a generic shelf, search list, or single-artist screen.
  static bool isTrackablePlaylistLabel(String? label, {String? songArtist}) {
    if (label == null) return false;
    final trimmed = label.trim();
    if (trimmed.isEmpty) return false;
    if (_ignoredQueueLabels.contains(trimmed.toLowerCase())) return false;
    if (songArtist != null &&
        songArtist.trim().isNotEmpty &&
        primaryArtistKey(trimmed) == primaryArtistKey(songArtist) &&
        trimmed.toLowerCase() != 'favorites') {
      return false;
    }
    return true;
  }

  /// A song counted as played, by [artist]. Optionally records [playlistTitle]
  /// when played inside a real playlist context.
  void recordPlay(String artist, DateTime now, {String? playlistTitle}) {
    final day = _day(now);
    day.plays++;
    final key = primaryArtistKey(artist);
    if (key.isNotEmpty) {
      day.artists[key] = (day.artists[key] ?? 0) + 1;
      day.names.putIfAbsent(key, () => artist.split(',').first.trim());
    }
    if (isTrackablePlaylistLabel(playlistTitle, songArtist: artist)) {
      final clean = playlistTitle!.trim();
      final pKey = clean.toLowerCase();
      day.playlists[pKey] = (day.playlists[pKey] ?? 0) + 1;
      day.playlistNames.putIfAbsent(pKey, () => clean);
    }
    _prune(now);
  }

  /// Time spent listening, to [artist] and/or [playlistTitle] when known.
  void recordListened(
    Duration listened,
    DateTime now, {
    String? artist,
    String? playlistTitle,
  }) {
    if (listened <= Duration.zero) return;
    final day = _day(now);
    day.seconds += listened.inSeconds;
    final key = artist == null ? '' : primaryArtistKey(artist);
    if (key.isNotEmpty) {
      day.artistSeconds[key] = (day.artistSeconds[key] ?? 0) + listened.inSeconds;
      day.names.putIfAbsent(key, () => artist!.split(',').first.trim());
    }
    if (isTrackablePlaylistLabel(playlistTitle, songArtist: artist)) {
      final clean = playlistTitle!.trim();
      final pKey = clean.toLowerCase();
      day.playlistSeconds[pKey] =
          (day.playlistSeconds[pKey] ?? 0) + listened.inSeconds;
      day.playlistNames.putIfAbsent(pKey, () => clean);
    }
  }

  void _prune(DateTime now) {
    final oldest = dayKey(now.subtract(const Duration(days: keepDays)));
    _days.removeWhere((key, _) => key.compareTo(oldest) < 0);
    final detailed = dayKey(now.subtract(const Duration(days: fullDetailDays)));
    for (final entry in _days.entries) {
      if (entry.key.compareTo(detailed) < 0) entry.value.compact(oldArtists);
    }
  }

  /// The year that ends today (the last [days] days).
  RecapSummary recap(DateTime now, {int days = 365}) {
    final today = DateTime(now.year, now.month, now.day);
    DateTime dayAt(int back) =>
        DateTime(today.year, today.month, today.day - back);
    var seconds = 0, plays = 0, active = 0, run = 0, longest = 0;
    var busiestSeconds = 0;
    DateTime? busiest, since;
    final monthSeconds = <String, int>{};
    // Oldest day first, so a run of played days can be followed.
    for (var back = days - 1; back >= 0; back--) {
      final date = dayAt(back);
      final day = _days[dayKey(date)];
      final played = day != null && (day.plays > 0 || day.seconds >= 30);
      if (day == null) {
        run = 0;
        continue;
      }
      seconds += day.seconds;
      plays += day.plays;
      final monthKey = dayKey(DateTime(date.year, date.month)).substring(0, 7);
      monthSeconds[monthKey] = (monthSeconds[monthKey] ?? 0) + day.seconds;
      if (played) {
        active++;
        run++;
        if (run > longest) longest = run;
        since ??= date;
      } else {
        run = 0;
      }
      if (day.seconds > busiestSeconds) {
        busiestSeconds = day.seconds;
        busiest = date;
      }
    }
    return RecapSummary(
      minutes: (seconds / 60).round(),
      plays: plays,
      activeDays: active,
      longestStreak: longest,
      busiestDay: busiest,
      busiestDayMinutes: (busiestSeconds / 60).round(),
      months: [
        for (var back = 11; back >= 0; back--)
          MonthMinutes(
            DateTime(today.year, today.month - back),
            ((monthSeconds[dayKey(
                          DateTime(today.year, today.month - back),
                        ).substring(0, 7)] ??
                        0) /
                    60)
                .round(),
          ),
      ],
      topArtists: topArtists(limit: 5, days: days, now: today),
      since: since,
    );
  }

  /// Calendar years that have recorded listening data, newest first.
  List<int> availableYears() {
    final years = <int>{};
    for (final entry in _days.entries) {
      if (entry.value.plays == 0 && entry.value.seconds == 0) continue;
      if (entry.key.length < 4) continue;
      final year = int.tryParse(entry.key.substring(0, 4));
      if (year != null) years.add(year);
    }
    final sorted = years.toList()..sort((a, b) => b.compareTo(a));
    return sorted;
  }

  /// Year Wrapped metrics scoped to calendar [year] (Jan 1 – Dec 31), ranking
  /// artists by time listened.
  WrappedPeriodStats wrappedYearStats(int year, {int artistLimit = 10}) {
    final start = DateTime(year, 1, 1);
    final totalDays = DateTime(year + 1, 1, 1).difference(start).inDays;
    final dates = [
      for (var i = 0; i < totalDays; i++) DateTime(year, 1, 1 + i),
    ];
    final monthBuckets = [
      for (var m = 1; m <= 12; m++) DateTime(year, m),
    ];
    return _aggregateWrappedPeriod(
      dates,
      monthBuckets,
      artistLimit: artistLimit,
    );
  }

  /// Year Wrapped metrics over the rolling [days] ending at [now].
  WrappedPeriodStats wrappedRollingStats(
    DateTime now, {
    int days = 365,
    int artistLimit = 10,
  }) {
    final today = DateTime(now.year, now.month, now.day);
    final dates = [
      for (var back = days - 1; back >= 0; back--)
        DateTime(today.year, today.month, today.day - back),
    ];
    final monthBuckets = [
      for (var back = 11; back >= 0; back--)
        DateTime(today.year, today.month - back),
    ];
    return _aggregateWrappedPeriod(
      dates,
      monthBuckets,
      artistLimit: artistLimit,
    );
  }

  WrappedPeriodStats _aggregateWrappedPeriod(
    List<DateTime> dates,
    List<DateTime> monthBuckets, {
    required int artistLimit,
  }) {
    var seconds = 0, plays = 0, active = 0, run = 0, longest = 0;
    var busiestSeconds = 0;
    DateTime? busiest, since;
    final monthSeconds = <String, int>{};
    final weekdaySeconds = List<int>.filled(7, 0);
    final artistPlays = <String, int>{};
    final artistSec = <String, int>{};
    final artistNames = <String, String>{};
    final artistDays = <String, int>{};
    final artistFirstDay = <String, DateTime>{};
    final playlistPlays = <String, int>{};
    final playlistSec = <String, int>{};
    final playlistNames = <String, String>{};

    for (final date in dates) {
      final day = _days[dayKey(date)];
      if (day == null) {
        run = 0;
        continue;
      }
      final played = day.plays > 0 || day.seconds >= 30;
      seconds += day.seconds;
      plays += day.plays;
      weekdaySeconds[date.weekday - 1] += day.seconds;
      final monthKey = dayKey(DateTime(date.year, date.month)).substring(0, 7);
      monthSeconds[monthKey] = (monthSeconds[monthKey] ?? 0) + day.seconds;
      day.artists.forEach(
        (key, n) => artistPlays[key] = (artistPlays[key] ?? 0) + n,
      );
      day.artistSeconds.forEach(
        (key, s) => artistSec[key] = (artistSec[key] ?? 0) + s,
      );
      day.playlists.forEach(
        (key, n) => playlistPlays[key] = (playlistPlays[key] ?? 0) + n,
      );
      day.playlistSeconds.forEach(
        (key, s) => playlistSec[key] = (playlistSec[key] ?? 0) + s,
      );
      playlistNames.addAll(day.playlistNames);
      for (final key in {...day.artists.keys, ...day.artistSeconds.keys}) {
        if ((day.artists[key] ?? 0) > 0 || (day.artistSeconds[key] ?? 0) > 0) {
          artistDays[key] = (artistDays[key] ?? 0) + 1;
          artistFirstDay.putIfAbsent(key, () => date);
        }
      }
      artistNames.addAll(day.names);

      if (played) {
        active++;
        run++;
        if (run > longest) longest = run;
        since ??= date;
      } else {
        run = 0;
      }
      if (day.seconds > busiestSeconds) {
        busiestSeconds = day.seconds;
        busiest = date;
      }
    }

    final keys = {...artistPlays.keys, ...artistSec.keys}.toList()
      ..sort((a, b) {
        final bySeconds = (artistSec[b] ?? 0).compareTo(artistSec[a] ?? 0);
        if (bySeconds != 0) return bySeconds;
        final byPlays = (artistPlays[b] ?? 0).compareTo(artistPlays[a] ?? 0);
        return byPlays != 0 ? byPlays : a.compareTo(b);
      });

    final totalArtistSeconds = artistSec.values.fold<int>(0, (a, b) => a + b);

    return WrappedPeriodStats(
      minutes: (seconds / 60).round(),
      plays: plays,
      activeDays: active,
      longestStreak: longest,
      uniqueArtists: keys.length,
      totalArtistSeconds: totalArtistSeconds,
      busiestDay: busiest,
      busiestDayMinutes: (busiestSeconds / 60).round(),
      months: [
        for (final m in monthBuckets)
          MonthMinutes(
            m,
            ((monthSeconds[dayKey(m).substring(0, 7)] ?? 0) / 60).round(),
          ),
      ],
      weekdayMinutes: [for (final s in weekdaySeconds) (s / 60).round()],
      topArtists: [
        for (final key in keys.take(artistLimit))
          ArtistTime(
            name: artistNames[key] ?? key,
            seconds: artistSec[key] ?? 0,
            plays: artistPlays[key] ?? 0,
            daysListened: artistDays[key] ?? 0,
            firstHeard: artistFirstDay[key],
          ),
      ],
      topPlaylists: _rankedPlaylists(playlistPlays, playlistSec, playlistNames),
      since: since,
    );
  }

  static List<PlaylistTime> _rankedPlaylists(
    Map<String, int> plays,
    Map<String, int> seconds,
    Map<String, String> names,
  ) {
    final keys = {...plays.keys, ...seconds.keys}.toList()
      ..sort((a, b) {
        final bySec = (seconds[b] ?? 0).compareTo(seconds[a] ?? 0);
        if (bySec != 0) return bySec;
        final byPlays = (plays[b] ?? 0).compareTo(plays[a] ?? 0);
        return byPlays != 0 ? byPlays : a.compareTo(b);
      });
    return [
      for (final k in keys.take(5))
        PlaylistTime(
          title: names[k] ?? k,
          seconds: seconds[k] ?? 0,
          plays: plays[k] ?? 0,
        ),
    ];
  }

  /// The week that ends today.
  WeekSummary week(DateTime now) {
    var plays = 0;
    var seconds = 0;
    final byArtist = <String, int>{};
    final bySeconds = <String, int>{};
    final names = <String, String>{};
    for (var back = 0; back < 7; back++) {
      final day = _days[dayKey(DateTime(now.year, now.month, now.day - back))];
      if (day == null) continue;
      plays += day.plays;
      seconds += day.seconds;
      day.artists.forEach(
        (key, count) => byArtist[key] = (byArtist[key] ?? 0) + count,
      );
      day.artistSeconds.forEach(
        (key, s) => bySeconds[key] = (bySeconds[key] ?? 0) + s,
      );
      names.addAll(day.names);
    }
    // By time listened. Plays only decide when no time was kept per artist
    // (stats saved by an older version).
    final ranking = bySeconds.isNotEmpty ? bySeconds : byArtist;
    String? top;
    for (final entry in ranking.entries) {
      if (top == null ||
          entry.value > ranking[top]! ||
          (entry.value == ranking[top] && entry.key.compareTo(top) < 0)) {
        top = entry.key;
      }
    }
    final ranked = ranking.keys.toList()
      ..sort((a, b) {
        final c = ranking[b]!.compareTo(ranking[a]!);
        return c != 0 ? c : a.compareTo(b);
      });
    return WeekSummary(
      plays: plays,
      minutes: (seconds / 60).round(),
      topArtist: top == null ? null : (names[top] ?? top),
      topArtistPlays: top == null ? 0 : (byArtist[top] ?? 0),
      topArtistSeconds: top == null ? 0 : (bySeconds[top] ?? 0),
      topArtists: [
        for (final key in ranked.take(WeekSummary.topCount))
          ArtistTime(
            name: names[key] ?? key,
            seconds: bySeconds[key] ?? 0,
            plays: byArtist[key] ?? 0,
          ),
      ],
    );
  }

  /// The artists played most over every day kept (up to [keepDays]), most
  /// played first; ties go to the one listened to longer, then by name. Weeks
  /// are too short to say who a listener's favourites are.
  List<ArtistTime> topArtists({
    int limit = 20,
    int days = recentDays,
    DateTime? now,
  }) {
    final plays = <String, int>{};
    final seconds = <String, int>{};
    final names = <String, String>{};
    // Without a date every day kept counts.
    final from = now == null
        ? null
        : dayKey(now.subtract(Duration(days: days)));
    for (final entry in _days.entries) {
      if (from != null && entry.key.compareTo(from) < 0) continue;
      final day = entry.value;
      day.artists.forEach((key, n) => plays[key] = (plays[key] ?? 0) + n);
      day.artistSeconds.forEach(
        (key, s) => seconds[key] = (seconds[key] ?? 0) + s,
      );
      names.addAll(day.names);
    }
    final keys = {...plays.keys, ...seconds.keys}.toList()
      ..sort((a, b) {
        final byPlays = (plays[b] ?? 0).compareTo(plays[a] ?? 0);
        if (byPlays != 0) return byPlays;
        final bySeconds = (seconds[b] ?? 0).compareTo(seconds[a] ?? 0);
        return bySeconds != 0 ? bySeconds : a.compareTo(b);
      });
    return [
      for (final key in keys.take(limit))
        ArtistTime(
          name: names[key] ?? key,
          seconds: seconds[key] ?? 0,
          plays: plays[key] ?? 0,
        ),
    ];
  }

  /// Minutes listened on each of the last seven days, the oldest first and
  /// today last.
  List<int> weekMinutes(DateTime now) => [
    for (var back = 6; back >= 0; back--)
      ((_days[dayKey(DateTime(now.year, now.month, now.day - back))]?.seconds ??
                  0) /
              60)
          .round(),
  ];

  /// How many days in a row something was played, up to today. A day that has
  /// not been listened to yet does not break it: it counts from yesterday.
  int streak(DateTime now) {
    bool played(int back) {
      final day = _days[dayKey(DateTime(now.year, now.month, now.day - back))];
      return day != null && (day.plays > 0 || day.seconds >= 30);
    }

    var back = played(0) ? 0 : 1;
    var count = 0;
    while (back < keepDays && played(back)) {
      count++;
      back++;
    }
    return count;
  }

  Map<String, Object?> toMap() => {
    for (final e in _days.entries) e.key: e.value.toMap(),
  };

  static ListeningStats fromMap(Object? raw) {
    if (raw is! Map) return ListeningStats();
    final days = <String, DayStats>{};
    for (final e in raw.entries) {
      final day = DayStats.fromMap(e.value);
      if (e.key is String && day != null) days[e.key as String] = day;
    }
    return ListeningStats(days: days);
  }
}
