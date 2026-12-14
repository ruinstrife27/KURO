import 'dart:convert';
import 'dart:math' as math;
import 'dart:ui' show Color;

import '../services/artist_key.dart';
import 'album_metadata.dart';
import 'followed_artist.dart';
import 'listening_habits.dart';
import 'listening_stats.dart';
import 'play_counts.dart';
import 'playlist_model.dart';
import 'song_model.dart';
import 'wrapped_genre_classifier.dart';

/// Cached portrait metadata for an artist so Wrapped and Profile cards render
/// artist photography instantly and survive offline viewing.
class CachedArtistPortrait {
  const CachedArtistPortrait({
    this.browseId,
    this.photoUrl,
    this.audience,
    this.cachedAtMs = 0,
  });

  final String? browseId;
  final String? photoUrl;
  final String? audience;
  final int cachedAtMs;

  bool get hasPhoto => photoUrl != null && photoUrl!.isNotEmpty;

  bool isFresh(DateTime now, {Duration ttl = const Duration(days: 30)}) {
    if (cachedAtMs <= 0) return false;
    return now.millisecondsSinceEpoch - cachedAtMs < ttl.inMilliseconds;
  }

  Map<String, Object?> toMap() => {
    if (browseId != null && browseId!.isNotEmpty) 'b': browseId,
    if (photoUrl != null && photoUrl!.isNotEmpty) 'p': photoUrl,
    if (audience != null && audience!.isNotEmpty) 'a': audience,
    't': cachedAtMs,
  };

  static CachedArtistPortrait? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final photo = raw['p'];
    final browse = raw['b'];
    final aud = raw['a'];
    final ts = raw['t'];
    return CachedArtistPortrait(
      browseId: browse is String && browse.isNotEmpty ? browse : null,
      photoUrl: photo is String && photo.isNotEmpty ? photo : null,
      audience: aud is String && aud.isNotEmpty ? aud : null,
      cachedAtMs: ts is int ? ts : 0,
    );
  }
}

/// One top artist in a listener's Year Wrapped.
class WrappedArtist {
  const WrappedArtist({
    required this.key,
    required this.name,
    required this.seconds,
    required this.plays,
    this.sharePercent = 0,
    this.browseId,
    this.imageUrl,
    this.audience,
    this.fallbackSongThumbUrl,
    this.daysListened = 0,
    this.firstHeard,
    this.topSongTitle,
    this.topSongThumbUrl,
    this.topSong,
  });

  final String key;
  final String name;
  final int seconds;
  final int plays;

  /// Share of total artist listening time (0–100).
  final double sharePercent;
  final String? browseId;
  final String? imageUrl;
  final String? audience;

  /// Artwork from this artist's top played song, used if no portrait could be
  /// fetched (for example offline).
  final String? fallbackSongThumbUrl;

  /// Distinct days on which this artist was played during the Wrapped period.
  final int daysListened;

  /// Earliest day this artist was heard during the period, if recorded.
  final DateTime? firstHeard;

  /// This artist's top played track title during the period, if known.
  final String? topSongTitle;

  /// Cover URL for [topSongTitle], if known.
  final String? topSongThumbUrl;

  /// This artist's top played track during the period, if known.
  final SongModel? topSong;

  /// Best available image URL: artist portrait first, then song/album cover.
  String? get displayImageUrl {
    for (final candidate in [
      imageUrl,
      fallbackSongThumbUrl,
      topSongThumbUrl,
      topSong?.thumbnailUrl,
    ]) {
      if (candidate != null && candidate.isNotEmpty) return candidate;
    }
    return null;
  }

  /// Local 0–1000 devotion index combining minutes, plays, active days, and
  /// share of total listening time.
  int get devotionScore {
    final timeScore = (seconds / 60).clamp(0, 2000) / 2000 * 420;
    final playScore = plays.clamp(0, 120) / 120 * 240;
    final dayScore = daysListened.clamp(0, 60) / 60 * 190;
    final shareScore = sharePercent.clamp(0, 100) / 100 * 150;
    return (timeScore + playScore + dayScore + shareScore).round().clamp(1, 999);
  }

  WrappedArtist copyWith({
    String? browseId,
    String? imageUrl,
    String? audience,
    String? fallbackSongThumbUrl,
    int? daysListened,
    DateTime? firstHeard,
    String? topSongTitle,
    String? topSongThumbUrl,
    SongModel? topSong,
  }) => WrappedArtist(
    key: key,
    name: name,
    seconds: seconds,
    plays: plays,
    sharePercent: sharePercent,
    browseId: browseId ?? this.browseId,
    imageUrl: imageUrl ?? this.imageUrl,
    audience: audience ?? this.audience,
    fallbackSongThumbUrl: fallbackSongThumbUrl ?? this.fallbackSongThumbUrl,
    daysListened: daysListened ?? this.daysListened,
    firstHeard: firstHeard ?? this.firstHeard,
    topSongTitle: topSongTitle ?? this.topSongTitle,
    topSongThumbUrl: topSongThumbUrl ?? this.topSongThumbUrl,
    topSong: topSong ?? this.topSong,
  );

  Map<String, Object?> toMap() => {
    'k': key,
    'n': name,
    's': seconds,
    'p': plays,
    'sh': sharePercent,
    if (browseId != null) 'b': browseId,
    if (imageUrl != null) 'i': imageUrl,
    if (audience != null) 'a': audience,
    if (fallbackSongThumbUrl != null) 'f': fallbackSongThumbUrl,
    if (daysListened > 0) 'dl': daysListened,
    if (firstHeard != null) 'fh': ListeningStats.dayKey(firstHeard!),
    if (topSongTitle != null) 'tst': topSongTitle,
    if (topSongThumbUrl != null) 'tsu': topSongThumbUrl,
    if (topSong != null) 'ts': topSong!.toMap(),
  };

  static WrappedArtist? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final key = raw['k'];
    final name = raw['n'];
    if (key is! String || name is! String || name.isEmpty) return null;
    final fhRaw = raw['fh'];
    final tsRaw = raw['ts'];
    final parsedTopSong = tsRaw is Map
        ? SongModel.fromMap(Map<String, dynamic>.from(tsRaw))
        : null;
    return WrappedArtist(
      key: key,
      name: name,
      seconds: raw['s'] is int ? raw['s'] as int : 0,
      plays: raw['p'] is int ? raw['p'] as int : 0,
      sharePercent: raw['sh'] is num ? (raw['sh'] as num).toDouble() : 0,
      browseId: raw['b'] is String ? raw['b'] as String : null,
      imageUrl: raw['i'] is String ? raw['i'] as String : null,
      audience: raw['a'] is String ? raw['a'] as String : null,
      fallbackSongThumbUrl: raw['f'] is String ? raw['f'] as String : null,
      daysListened: raw['dl'] is int ? raw['dl'] as int : 0,
      firstHeard: fhRaw is String ? DateTime.tryParse(fhRaw) : null,
      topSongTitle: raw['tst'] is String ? raw['tst'] as String : null,
      topSongThumbUrl: raw['tsu'] is String ? raw['tsu'] as String : null,
      topSong: parsedTopSong != null && parsedTopSong.id.isNotEmpty
          ? parsedTopSong
          : null,
    );
  }
}

/// One top song in a listener's Year Wrapped.
class WrappedSong {
  const WrappedSong({
    required this.song,
    required this.plays,
    this.estimatedMinutes = 0,
    this.firstHeard,
  });

  final SongModel song;
  final int plays;
  final int estimatedMinutes;
  final DateTime? firstHeard;

  Map<String, Object?> toMap() => {
    's': song.toMap(),
    'p': plays,
    'm': estimatedMinutes,
    if (firstHeard != null) 'fh': ListeningStats.dayKey(firstHeard!),
  };

  static WrappedSong? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final rawSong = raw['s'];
    if (rawSong is! Map) return null;
    final song = SongModel.fromMap(Map<String, dynamic>.from(rawSong));
    if (song.id.isEmpty) return null;
    final fhRaw = raw['fh'];
    return WrappedSong(
      song: song,
      plays: raw['p'] is int ? raw['p'] as int : 0,
      estimatedMinutes: raw['m'] is int ? raw['m'] as int : 0,
      firstHeard: fhRaw is String ? DateTime.tryParse(fhRaw) : null,
    );
  }
}

/// A locally derived listening identity for the year.
class WrappedPersona {
  const WrappedPersona({
    required this.id,
    required this.title,
    required this.tagline,
    required this.badge,
  });

  final String id;
  final String title;
  final String tagline;
  final String badge;

  static const empty = WrappedPersona(
    id: 'listener',
    title: 'Music Listener',
    tagline: 'Play a little more to uncover your listening persona.',
    badge: 'Getting started',
  );

  Map<String, Object?> toMap() => {
    'id': id,
    't': title,
    'g': tagline,
    'b': badge,
  };

  static WrappedPersona fromMap(Object? raw) {
    if (raw is! Map) return empty;
    final id = raw['id'];
    final title = raw['t'];
    final tagline = raw['g'];
    final badge = raw['b'];
    if (id is! String || title is! String) return empty;
    return WrappedPersona(
      id: id,
      title: title,
      tagline: tagline is String ? tagline : '',
      badge: badge is String ? badge : '',
    );
  }

  /// Derives a persona purely from local listening habits and totals.
  static WrappedPersona derive({
    required List<int> partMinutes,
    required int? busiestHour,
    required int uniqueArtists,
    required int longestStreak,
    required double topArtistSharePercent,
    required int totalMinutes,
  }) {
    final totalPart = partMinutes.fold<int>(0, (a, b) => a + b);
    final nightEvening =
        totalPart > 0 ? (partMinutes[0] + partMinutes[3]) / totalPart : 0.0;
    final morning = totalPart > 0 ? partMinutes[1] / totalPart : 0.0;
    final afternoon = totalPart > 0 ? partMinutes[2] / totalPart : 0.0;

    if (topArtistSharePercent >= 35 && totalMinutes >= 30) {
      return WrappedPersona(
        id: 'devoted_repeat',
        title: 'Devoted Repeat',
        tagline:
            'When an artist clicks with you, you really live inside their discography.',
        badge: '${topArtistSharePercent.round()}% on your #1 artist',
      );
    }
    if (nightEvening >= 0.55 && totalPart >= 15) {
      return const WrappedPersona(
        id: 'night_owl',
        title: 'Night Owl',
        tagline:
            'Your best sessions came after sundown, turning late hours into a soundtrack.',
        badge: 'After-hours listener',
      );
    }
    if (morning >= 0.38 && totalPart >= 15) {
      return const WrappedPersona(
        id: 'dawn_listener',
        title: 'Dawn Setter',
        tagline:
            'You kicked off your mornings with music, setting the pace before noon.',
        badge: 'Morning regular',
      );
    }
    if (uniqueArtists >= 20) {
      return WrappedPersona(
        id: 'sound_explorer',
        title: 'Sound Explorer',
        tagline:
            'You roamed across $uniqueArtists distinct artists without staying in one lane.',
        badge: '$uniqueArtists artists heard',
      );
    }
    if (longestStreak >= 7) {
      return WrappedPersona(
        id: 'daily_ritual',
        title: 'Daily Ritualist',
        tagline:
            'Music was woven into your routine—with a $longestStreak-day streak to prove it.',
        badge: '$longestStreak-day streak',
      );
    }
    if (afternoon >= 0.35 && totalPart >= 15) {
      return const WrappedPersona(
        id: 'daylight_groove',
        title: 'Daylight Groove',
        tagline:
            'Midday momentum kept your speakers warm throughout the afternoon.',
        badge: 'Afternoon energy',
      );
    }
    return WrappedPersona(
      id: 'curated_listener',
      title: 'Curated Listener',
      tagline: busiestHour == null
          ? 'Steady, intentional sessions built around the songs you genuinely love.'
          : 'You kept a balanced rhythm all year, peaking when the mood felt right.',
      badge: uniqueArtists > 0 ? '$uniqueArtists artists heard' : 'In rotation',
    );
  }
}

/// Earliest song recorded during a Wrapped period.
class WrappedFirstSong {
  const WrappedFirstSong({required this.song, required this.playedAt});

  final SongModel song;
  final DateTime playedAt;

  Map<String, Object?> toMap() => {
    's': song.toMap(),
    't': playedAt.millisecondsSinceEpoch,
  };

  static WrappedFirstSong? fromMap(Object? raw) {
    if (raw is! Map || raw['s'] is! Map || raw['t'] is! int) return null;
    final song = SongModel.fromMap(Map<String, dynamic>.from(raw['s'] as Map));
    if (song.id.isEmpty) return null;
    return WrappedFirstSong(
      song: song,
      playedAt: DateTime.fromMillisecondsSinceEpoch(raw['t'] as int),
    );
  }
}

/// An album aggregated from tracks played during the Wrapped year.
class WrappedAlbum {
  const WrappedAlbum({
    required this.title,
    required this.artistName,
    required this.coverUrl,
    required this.plays,
    this.estimatedMinutes = 0,
    this.trackCount = 1,
    this.topTrackTitle,
    this.topTrackPlays = 0,
    this.monthsSpanned = 0,
    this.topSong,
  });

  final String title;
  final String artistName;
  final String coverUrl;
  final int plays;
  final int estimatedMinutes;
  final int trackCount;
  final String? topTrackTitle;
  final int topTrackPlays;
  final int monthsSpanned;
  final SongModel? topSong;

  Map<String, Object?> toMap() => {
    't': title,
    'a': artistName,
    'c': coverUrl,
    'p': plays,
    'm': estimatedMinutes,
    'tc': trackCount,
    if (topTrackTitle != null) 'tt': topTrackTitle,
    if (topTrackPlays > 0) 'ttp': topTrackPlays,
    if (monthsSpanned > 0) 'ms': monthsSpanned,
    if (topSong != null) 'ts': topSong!.toMap(),
  };

  static WrappedAlbum? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final title = raw['t'];
    final artist = raw['a'];
    if (title is! String || title.isEmpty || artist is! String) return null;
    if (!AlbumMetadata.isRealTitle(title)) return null;
    final rawSong = raw['ts'];
    final parsedSong = rawSong is Map
        ? SongModel.fromMap(Map<String, dynamic>.from(rawSong))
        : null;
    return WrappedAlbum(
      title: title,
      artistName: artist,
      coverUrl: raw['c'] is String ? raw['c'] as String : '',
      plays: raw['p'] is int ? raw['p'] as int : 0,
      estimatedMinutes: raw['m'] is int ? raw['m'] as int : 0,
      trackCount: raw['tc'] is int ? raw['tc'] as int : 1,
      topTrackTitle: raw['tt'] is String ? raw['tt'] as String : null,
      topTrackPlays: raw['ttp'] is int ? raw['ttp'] as int : 0,
      monthsSpanned: raw['ms'] is int ? raw['ms'] as int : 0,
      topSong: parsedSong != null && parsedSong.id.isNotEmpty ? parsedSong : null,
    );
  }
}

/// Aggregated listening stats and representative tracks for one music genre
/// inside Year Wrapped.
class WrappedGenre {
  const WrappedGenre({
    required this.name,
    required this.plays,
    required this.estimatedMinutes,
    this.songs = const [],
  });

  final String name;
  final int plays;
  final int estimatedMinutes;
  final List<SongModel> songs;

  Map<String, Object?> toMap() => {
    'n': name,
    'p': plays,
    'm': estimatedMinutes,
    if (songs.isNotEmpty) 's': [for (final s in songs) s.toMap()],
  };

  static WrappedGenre? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final name = raw['n'];
    if (name is! String || name.trim().isEmpty) return null;
    return WrappedGenre(
      name: name,
      plays: raw['p'] is int ? raw['p'] as int : 0,
      estimatedMinutes: raw['m'] is int ? raw['m'] as int : 0,
      songs: [
        if (raw['s'] is List)
          for (final item in raw['s'] as List)
            if (item is Map)
              SongModel.fromMap(Map<String, dynamic>.from(item)),
      ],
    );
  }
}

/// Playlist engagement spotlight for Year Wrapped (live playlist plays
/// blended with saved-playlist affinity in the same year).
class WrappedPlaylist {
  const WrappedPlaylist({
    required this.title,
    this.playlistId,
    required this.plays,
    required this.estimatedMinutes,
    this.trackCount = 0,
    this.coverUrl = '',
    this.songs = const [],
  });

  final String title;
  final String? playlistId;
  final int plays;
  final int estimatedMinutes;
  final int trackCount;
  final String coverUrl;
  final List<SongModel> songs;

  Map<String, Object?> toMap() => {
    't': title,
    if (playlistId != null) 'id': playlistId,
    'p': plays,
    'm': estimatedMinutes,
    'tc': trackCount,
    if (coverUrl.isNotEmpty) 'c': coverUrl,
    if (songs.isNotEmpty) 's': [for (final s in songs) s.toMap()],
  };

  static WrappedPlaylist? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final title = raw['t'];
    if (title is! String || title.trim().isEmpty) return null;
    return WrappedPlaylist(
      title: title,
      playlistId: raw['id'] is String ? raw['id'] as String : null,
      plays: raw['p'] is int ? raw['p'] as int : 0,
      estimatedMinutes: raw['m'] is int ? raw['m'] as int : 0,
      trackCount: raw['tc'] is int ? raw['tc'] as int : 0,
      coverUrl: raw['c'] is String ? raw['c'] as String : '',
      songs: [
        if (raw['s'] is List)
          for (final item in raw['s'] as List)
            if (item is Map)
              SongModel.fromMap(Map<String, dynamic>.from(item)),
      ],
    );
  }
}

/// Peak month spotlight pairing the month's total listening minutes with
/// that month's #1 track, its play count, and estimated track minutes.
class WrappedPeakMonth {
  const WrappedPeakMonth({
    required this.month,
    required this.minutes,
    required this.topSong,
    required this.plays,
    this.songMinutes = 0,
  });

  final DateTime month;
  final int minutes;
  final SongModel topSong;
  final int plays;
  final int songMinutes;

  Map<String, Object?> toMap() => {
    'y': month.year,
    'mo': month.month,
    'm': minutes,
    's': topSong.toMap(),
    'p': plays,
    if (songMinutes > 0) 'sm': songMinutes,
  };

  static WrappedPeakMonth? fromMap(Object? raw) {
    if (raw is! Map ||
        raw['y'] is! int ||
        raw['mo'] is! int ||
        raw['s'] is! Map) {
      return null;
    }
    final song = SongModel.fromMap(Map<String, dynamic>.from(raw['s'] as Map));
    if (song.id.isEmpty) return null;
    return WrappedPeakMonth(
      month: DateTime(raw['y'] as int, raw['mo'] as int),
      minutes: raw['m'] is int ? raw['m'] as int : 0,
      topSong: song,
      plays: raw['p'] is int ? raw['p'] as int : 0,
      songMinutes: raw['sm'] is int ? raw['sm'] as int : 0,
    );
  }
}

/// One track spotlighted in the Phases ("The Sprint vs. The Anchor") chapter.
class WrappedPhaseSpotlight {
  const WrappedPhaseSpotlight({
    required this.song,
    required this.plays,
    required this.peakMonth,
    this.peakMonthPlays = 0,
    this.monthsActive = 1,
    this.lastHeard,
  });

  final SongModel song;
  final int plays;
  final DateTime peakMonth;
  final int peakMonthPlays;
  final int monthsActive;
  final DateTime? lastHeard;

  Map<String, Object?> toMap() => {
    's': song.toMap(),
    'p': plays,
    'y': peakMonth.year,
    'mo': peakMonth.month,
    if (peakMonthPlays > 0) 'pmp': peakMonthPlays,
    if (monthsActive > 0) 'ma': monthsActive,
    if (lastHeard != null) 'lh': ListeningStats.dayKey(lastHeard!),
  };

  static WrappedPhaseSpotlight? fromMap(Object? raw) {
    if (raw is! Map ||
        raw['s'] is! Map ||
        raw['y'] is! int ||
        raw['mo'] is! int) {
      return null;
    }
    final song = SongModel.fromMap(Map<String, dynamic>.from(raw['s'] as Map));
    if (song.id.isEmpty) return null;
    final lhRaw = raw['lh'];
    return WrappedPhaseSpotlight(
      song: song,
      plays: raw['p'] is int ? raw['p'] as int : 0,
      peakMonth: DateTime(raw['y'] as int, raw['mo'] as int),
      peakMonthPlays: raw['pmp'] is int ? raw['pmp'] as int : 0,
      monthsActive: raw['ma'] is int ? raw['ma'] as int : 1,
      lastHeard: lhRaw is String ? DateTime.tryParse(lhRaw) : null,
    );
  }
}

/// Listening milestone badge unlocked as the listener's minutes climb.
enum WrappedTier {
  warmingUp('Warming Up', Color(0xFF94A3B8)),
  dialedIn('Dialed In', Color(0xFF38BDF8)),
  lockedIn('Locked In', Color(0xFF6AF688)),
  unstoppable('Unstoppable', Color(0xFFFF7A59)),
  obsessed('Pure Devotion', Color(0xFFFFD166));

  const WrappedTier(this.label, this.color);

  final String label;
  final Color color;

  static WrappedTier forMinutes(int minutes) {
    if (minutes >= 10000) return obsessed;
    if (minutes >= 3500) return unstoppable;
    if (minutes >= 1000) return lockedIn;
    if (minutes >= 250) return dialedIn;
    return warmingUp;
  }
}

/// Complete Wrapped summary for a calendar year (or rolling 12-month window).
class YearWrappedSummary {
  const YearWrappedSummary({
    required this.year,
    this.isRolling = false,
    this.minutes = 0,
    this.plays = 0,
    this.activeDays = 0,
    this.longestStreak = 0,
    this.uniqueArtists = 0,
    this.uniqueSongs = 0,
    this.busiestDay,
    this.busiestDayMinutes = 0,
    this.months = const [],
    this.partMinutes = const [0, 0, 0, 0],
    this.hourMinutes = const [],
    this.weekdayMinutes = const [],
    this.busiestHour,
    this.topArtists = const [],
    this.topSongs = const [],
    this.persona = WrappedPersona.empty,
    this.since,
    this.firstSong,
    this.mosaicCoverUrls = const [],
    this.topAlbums = const [],
    this.topGenres = const [],
    this.topPlaylists = const [],
    this.peakMonths = const [],
    this.sprintSong,
    this.anchorSong,
    this.preferredVibes = const [],
    this.listenerName,
  });

  final int year;
  final bool isRolling;
  final int minutes;
  final int plays;
  final int activeDays;
  final int longestStreak;
  final int uniqueArtists;
  final int uniqueSongs;
  final DateTime? busiestDay;
  final int busiestDayMinutes;
  final List<MonthMinutes> months;

  /// Night (0–5), Morning (6–11), Afternoon (12–17), Evening (18–23).
  final List<int> partMinutes;

  /// Minutes listened by hour of day (`0`..`23`), when recorded.
  final List<int> hourMinutes;

  /// Minutes listened by ISO weekday (`0` = Mon .. `6` = Sun), when recorded.
  final List<int> weekdayMinutes;
  final int? busiestHour;
  final List<WrappedArtist> topArtists;
  final List<WrappedSong> topSongs;
  final WrappedPersona persona;
  final DateTime? since;
  final WrappedFirstSong? firstSong;
  final List<String> mosaicCoverUrls;
  final List<WrappedAlbum> topAlbums;
  final List<WrappedGenre> topGenres;
  final List<WrappedPlaylist> topPlaylists;
  final List<WrappedPeakMonth> peakMonths;
  final WrappedPhaseSpotlight? sprintSong;
  final WrappedPhaseSpotlight? anchorSong;
  final List<String> preferredVibes;
  final String? listenerName;

  bool get isEmpty => plays == 0 && minutes == 0;

  bool get hasRhythmData => hourMinutes.any((m) => m > 0);

  bool get hasPhases =>
      sprintSong != null &&
      anchorSong != null &&
      sprintSong!.song.id != anchorSong!.song.id;

  /// ISO weekday index (`0` = Mon .. `6` = Sun) with the highest minutes, or null.
  int? get busiestWeekday {
    if (weekdayMinutes.length != 7) return null;
    var best = -1;
    for (var i = 0; i < 7; i++) {
      if (weekdayMinutes[i] > 0 &&
          (best < 0 || weekdayMinutes[i] > weekdayMinutes[best])) {
        best = i;
      }
    }
    return best < 0 ? null : best;
  }

  /// Ratio of average weekend daily minutes (`Sat`–`Sun`) to average weekday
  /// daily minutes (`Mon`–`Fri`), or null when weekday data is missing/zero.
  double? get weekendBoostRatio {
    if (weekdayMinutes.length != 7) return null;
    final weekdayAvg =
        weekdayMinutes.take(5).fold<int>(0, (a, b) => a + b) / 5.0;
    final weekendAvg = (weekdayMinutes[5] + weekdayMinutes[6]) / 2.0;
    if (weekdayAvg <= 0 || weekendAvg <= 0) return null;
    return weekendAvg / weekdayAvg;
  }

  /// True once the listener has enough history for a dedicated Home spotlight.
  bool get hasEnoughForBanner => plays >= 5 || minutes >= 10;

  WrappedTier get intensityTier => WrappedTier.forMinutes(minutes);

  /// 0 = After Dark, 1 = Morning, 2 = Afternoon.
  int get dominantDayPartIndex {
    final afterDark = partMinutes[0] + partMinutes[3];
    final morning = partMinutes[1];
    final afternoon = partMinutes[2];
    if (morning >= afternoon && morning >= afterDark) return 1;
    if (afternoon >= morning && afternoon >= afterDark) return 2;
    return 0;
  }

  String get dominantDayPartLabel => switch (dominantDayPartIndex) {
    1 => 'Morning',
    2 => 'Afternoon',
    _ => 'After Dark',
  };

  /// Primary listening genre when known, else onboarding preference or derived
  /// local persona title.
  String get topSoundLabel {
    if (topGenres.isNotEmpty) return topGenres.first.name;
    if (preferredVibes.isNotEmpty) return preferredVibes.first;
    return persona.title;
  }

  MonthMinutes? get busiestMonth {
    MonthMinutes? best;
    for (final m in months) {
      if (m.minutes > 0 && (best == null || m.minutes > best.minutes)) {
        best = m;
      }
    }
    return best;
  }

  YearWrappedSummary copyWith({
    List<WrappedArtist>? topArtists,
    List<WrappedSong>? topSongs,
    List<WrappedAlbum>? topAlbums,
    List<WrappedGenre>? topGenres,
    List<WrappedPlaylist>? topPlaylists,
    String? listenerName,
    bool clearListenerName = false,
  }) => YearWrappedSummary(
    year: year,
    isRolling: isRolling,
    minutes: minutes,
    plays: plays,
    activeDays: activeDays,
    longestStreak: longestStreak,
    uniqueArtists: uniqueArtists,
    uniqueSongs: uniqueSongs,
    busiestDay: busiestDay,
    busiestDayMinutes: busiestDayMinutes,
    months: months,
    partMinutes: partMinutes,
    hourMinutes: hourMinutes,
    weekdayMinutes: weekdayMinutes,
    busiestHour: busiestHour,
    topArtists: topArtists ?? this.topArtists,
    topSongs: topSongs ?? this.topSongs,
    persona: persona,
    since: since,
    firstSong: firstSong,
    mosaicCoverUrls: mosaicCoverUrls,
    topAlbums: topAlbums ?? this.topAlbums,
    topGenres: topGenres ?? this.topGenres,
    topPlaylists: topPlaylists ?? this.topPlaylists,
    peakMonths: peakMonths,
    sprintSong: sprintSong,
    anchorSong: anchorSong,
    preferredVibes: preferredVibes,
    listenerName: clearListenerName ? null : (listenerName ?? this.listenerName),
  );

  YearWrappedSummary withListenerName(String? name) {
    final clean = name?.trim();
    return copyWith(
      listenerName: (clean != null && clean.isNotEmpty) ? clean : null,
      clearListenerName: clean == null || clean.isEmpty,
    );
  }

  YearWrappedSummary withArtistPortraits(
    Map<String, CachedArtistPortrait> portraits,
  ) {
    if (portraits.isEmpty || topArtists.isEmpty) return this;
    final updated = [
      for (final a in topArtists)
        portraits[a.key] == null
            ? a
            : a.copyWith(
                browseId: a.browseId ?? portraits[a.key]!.browseId,
                imageUrl: portraits[a.key]!.photoUrl ?? a.imageUrl,
                audience: portraits[a.key]!.audience ?? a.audience,
              ),
    ];
    return copyWith(topArtists: updated);
  }

  /// Backfills missing artist song-cover fallbacks and top-track references
  /// from [topSongs], [topAlbums], [peakMonths], and [librarySongs].
  YearWrappedSummary withFallbackArtistArtwork(
    Iterable<SongModel> librarySongs,
  ) {
    if (topArtists.isEmpty) return this;
    final thumbByKey = <String, String>{};
    final songByKey = <String, SongModel>{};

    void recordSong(SongModel s) {
      final k = primaryArtistKey(s.artist);
      if (k.isEmpty) return;
      songByKey.putIfAbsent(k, () => s);
      if (s.thumbnailUrl.isNotEmpty) {
        thumbByKey.putIfAbsent(k, () => s.thumbnailUrl);
      }
    }

    for (final s in topSongs) {
      recordSong(s.song);
    }
    for (final p in peakMonths) {
      recordSong(p.topSong);
    }
    for (final a in topAlbums) {
      final k = primaryArtistKey(a.artistName);
      if (k.isNotEmpty && a.coverUrl.isNotEmpty) {
        thumbByKey.putIfAbsent(k, () => a.coverUrl);
      }
    }
    for (final s in librarySongs) {
      recordSong(s);
    }

    var changed = false;
    final updated = <WrappedArtist>[];
    for (final a in topArtists) {
      final needThumb = a.displayImageUrl == null;
      final needSong = a.topSong == null;
      final thumb = needThumb ? thumbByKey[a.key] : null;
      final fallbackSong = needSong ? songByKey[a.key] : null;
      if ((thumb != null && thumb.isNotEmpty) || fallbackSong != null) {
        changed = true;
        updated.add(
          a.copyWith(
            fallbackSongThumbUrl:
                thumb ?? a.fallbackSongThumbUrl,
            topSong: a.topSong ?? fallbackSong,
            topSongTitle: a.topSongTitle ?? fallbackSong?.title,
            topSongThumbUrl: a.topSongThumbUrl ?? fallbackSong?.thumbnailUrl,
          ),
        );
      } else {
        updated.add(a);
      }
    }
    return changed ? copyWith(topArtists: updated) : this;
  }

  Map<String, Object?> toMap() => {
    'y': year,
    'r': isRolling,
    'm': minutes,
    'p': plays,
    'ad': activeDays,
    'ls': longestStreak,
    'ua': uniqueArtists,
    'us': uniqueSongs,
    if (busiestDay != null) 'bd': ListeningStats.dayKey(busiestDay!),
    'bm': busiestDayMinutes,
    'mo': [
      for (final m in months)
        {'y': m.month.year, 'mo': m.month.month, 'm': m.minutes},
    ],
    'pm': partMinutes,
    if (hourMinutes.isNotEmpty) 'hm': hourMinutes,
    if (weekdayMinutes.isNotEmpty) 'wm': weekdayMinutes,
    if (busiestHour != null) 'bh': busiestHour,
    'ta': [for (final a in topArtists) a.toMap()],
    'ts': [for (final s in topSongs) s.toMap()],
    'pe': persona.toMap(),
    if (since != null) 'si': ListeningStats.dayKey(since!),
    if (firstSong != null) 'fs': firstSong!.toMap(),
    if (mosaicCoverUrls.isNotEmpty) 'mc': mosaicCoverUrls,
    if (topAlbums.isNotEmpty) 'al': [for (final a in topAlbums) a.toMap()],
    if (topGenres.isNotEmpty) 'gn': [for (final g in topGenres) g.toMap()],
    if (topPlaylists.isNotEmpty) 'pl': [for (final p in topPlaylists) p.toMap()],
    if (peakMonths.isNotEmpty) 'pk': [for (final p in peakMonths) p.toMap()],
    if (sprintSong != null) 'sp': sprintSong!.toMap(),
    if (anchorSong != null) 'an': anchorSong!.toMap(),
    if (preferredVibes.isNotEmpty) 'pv': preferredVibes,
    if (listenerName != null && listenerName!.isNotEmpty) 'ln': listenerName,
  };

  static YearWrappedSummary? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final year = raw['y'];
    if (year is! int) return null;

    DateTime? parseDay(Object? v) {
      if (v is! String || v.length < 10) return null;
      return DateTime.tryParse(v);
    }

    final months = <MonthMinutes>[];
    if (raw['mo'] is List) {
      for (final item in raw['mo'] as List) {
        if (item is Map &&
            item['y'] is int &&
            item['mo'] is int &&
            item['m'] is int) {
          months.add(
            MonthMinutes(
              DateTime(item['y'] as int, item['mo'] as int),
              item['m'] as int,
            ),
          );
        }
      }
    }

    final pmRaw = raw['pm'];
    final partMinutes = pmRaw is List && pmRaw.length == 4
        ? [for (final v in pmRaw) v is int ? v : 0]
        : const [0, 0, 0, 0];
    final hmRaw = raw['hm'];
    final hourMinutes = hmRaw is List && hmRaw.length == 24
        ? [for (final v in hmRaw) v is int ? v : 0]
        : const <int>[];
    final wmRaw = raw['wm'];
    final weekdayMinutes = wmRaw is List && wmRaw.length == 7
        ? [for (final v in wmRaw) v is int ? v : 0]
        : const <int>[];

    return YearWrappedSummary(
      year: year,
      isRolling: raw['r'] == true,
      minutes: raw['m'] is int ? raw['m'] as int : 0,
      plays: raw['p'] is int ? raw['p'] as int : 0,
      activeDays: raw['ad'] is int ? raw['ad'] as int : 0,
      longestStreak: raw['ls'] is int ? raw['ls'] as int : 0,
      uniqueArtists: raw['ua'] is int ? raw['ua'] as int : 0,
      uniqueSongs: raw['us'] is int ? raw['us'] as int : 0,
      busiestDay: parseDay(raw['bd']),
      busiestDayMinutes: raw['bm'] is int ? raw['bm'] as int : 0,
      months: months,
      partMinutes: partMinutes,
      hourMinutes: hourMinutes,
      weekdayMinutes: weekdayMinutes,
      busiestHour: raw['bh'] is int ? raw['bh'] as int : null,
      topArtists: [
        if (raw['ta'] is List)
          for (final item in raw['ta'] as List) ?WrappedArtist.fromMap(item),
      ],
      topSongs: [
        if (raw['ts'] is List)
          for (final item in raw['ts'] as List) ?WrappedSong.fromMap(item),
      ],
      persona: WrappedPersona.fromMap(raw['pe']),
      since: parseDay(raw['si']),
      firstSong: WrappedFirstSong.fromMap(raw['fs']),
      mosaicCoverUrls: [
        if (raw['mc'] is List)
          for (final u in raw['mc'] as List)
            if (u is String && u.isNotEmpty) u,
      ],
      topAlbums: [
        if (raw['al'] is List)
          for (final item in raw['al'] as List) ?WrappedAlbum.fromMap(item),
      ],
      topGenres: [
        if (raw['gn'] is List)
          for (final item in raw['gn'] as List) ?WrappedGenre.fromMap(item),
      ],
      topPlaylists: [
        if (raw['pl'] is List)
          for (final item in raw['pl'] as List) ?WrappedPlaylist.fromMap(item),
      ],
      peakMonths: [
        if (raw['pk'] is List)
          for (final item in raw['pk'] as List) ?WrappedPeakMonth.fromMap(item),
      ],
      sprintSong: WrappedPhaseSpotlight.fromMap(raw['sp']),
      anchorSong: WrappedPhaseSpotlight.fromMap(raw['an']),
      preferredVibes: [
        if (raw['pv'] is List)
          for (final v in raw['pv'] as List)
            if (v is String && v.isNotEmpty) v,
      ],
      listenerName: raw['ln'] is String ? raw['ln'] as String : null,
    );
  }
}

/// Seasonal release rules controlling when the annual Home spotlight and local
/// Wrapped notification appear (Dec 1 through Jan 7 of the following year).
class WrappedSchedule {
  const WrappedSchedule._();

  /// True during the seasonal Wrapped release window (Dec 1 – Jan 7).
  static bool isDropWindow(DateTime now) =>
      now.month == DateTime.december ||
      (now.month == DateTime.january && now.day <= 7);

  /// The Wrapped calendar year highlighted on [now] (Dec -> `now.year`,
  /// Jan 1–7 -> `now.year - 1`).
  static int targetYear(DateTime now) =>
      now.month == DateTime.january && now.day <= 7 ? now.year - 1 : now.year;

  /// True when Home should spotlight [summary] via the Wrapped banner.
  static bool isHomeVisible({
    required DateTime now,
    required YearWrappedSummary summary,
    int? dismissedYear,
  }) {
    if (!isDropWindow(now)) return false;
    final target = targetYear(now);
    if (summary.year != target) return false;
    if (!summary.hasEnoughForBanner) return false;
    return dismissedYear != target;
  }
}

/// Encodes and decodes persisted past-year Wrapped snapshots.
class WrappedArchive {
  const WrappedArchive._();

  static Map<int, YearWrappedSummary> decode(String? raw) {
    if (raw == null || raw.isEmpty) return {};
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return {};
      final out = <int, YearWrappedSummary>{};
      for (final entry in decoded.entries) {
        final summary = YearWrappedSummary.fromMap(entry.value);
        if (summary != null && !summary.isEmpty) {
          out[summary.year] = summary;
        }
      }
      return out;
    } catch (_) {
      return {};
    }
  }

  static String encode(Map<int, YearWrappedSummary> archive) => jsonEncode({
    for (final e in archive.entries) '${e.key}': e.value.toMap(),
  });
}

/// Builds a [YearWrappedSummary] purely from local listening data.
class YearWrappedBuilder {
  const YearWrappedBuilder._();

  static YearWrappedSummary build({
    required int year,
    required ListeningStats stats,
    required ListeningHabits habits,
    required PlayCounts playCounts,
    Iterable<FollowedArtist> followed = const [],
    Map<String, CachedArtistPortrait> cachedPortraits = const {},
    DateTime? now,
    bool rolling = false,
    String? listenerName,
    List<String> preferredVibes = const [],
    List<PlaylistModel> playlists = const [],
    List<SongModel> favorites = const [],
  }) {
    final clock = now ?? DateTime.now();
    final period = rolling
        ? stats.wrappedRollingStats(clock)
        : stats.wrappedYearStats(year);

    final followedByKey = <String, FollowedArtist>{
      for (final a in followed)
        if (primaryArtistKey(a.name).isNotEmpty) primaryArtistKey(a.name): a,
    };

    // Merge song plays for this year from ListeningHabits + PlayCounts.
    final songPlays = <String, ({SongModel song, int plays})>{};
    final habitsTop = rolling
        ? habits.topSongsOverall(limit: 50)
        : habits.topSongsForYear(year, limit: 50);
    for (final m in habitsTop) {
      songPlays[m.song.id] = (song: m.song, plays: m.plays);
    }

    var uniqueSongs = songPlays.length;
    final seenSongsForYear = <String>{...songPlays.keys};
    PlayTally? earliestTally;
    for (final tally in playCounts.tallies) {
      final inYear =
          rolling ||
          tally.last?.year == year ||
          tally.first?.year == year;
      if (!inYear) continue;
      if (tally.first != null &&
          (rolling || tally.first!.year == year) &&
          (earliestTally == null ||
              tally.first!.isBefore(earliestTally.first!))) {
        earliestTally = tally;
      }
      seenSongsForYear.add(tally.song.id);
      final existing = songPlays[tally.song.id];
      final strictlyInYear =
          tally.first?.year == year && tally.last?.year == year;
      if (existing == null && (rolling || strictlyInYear || tally.last?.year == year)) {
        songPlays[tally.song.id] = (song: tally.song, plays: tally.count);
      } else if (strictlyInYear && existing != null && tally.count > existing.plays) {
        songPlays[tally.song.id] = (
          song: existing.song,
          plays: tally.count,
        );
      }
    }
    uniqueSongs = math.max(uniqueSongs, seenSongsForYear.length);

    final sortedSongs = songPlays.values.toList()
      ..sort((a, b) {
        final byPlays = b.plays.compareTo(a.plays);
        return byPlays != 0 ? byPlays : a.song.title.compareTo(b.song.title);
      });

    final fallbackThumbByArtist = <String, String>{};
    final topSongByArtist = <String, SongModel>{};
    for (final entry in sortedSongs) {
      final k = primaryArtistKey(entry.song.artist);
      if (k.isNotEmpty) {
        topSongByArtist.putIfAbsent(k, () => entry.song);
        if (entry.song.thumbnailUrl.isNotEmpty) {
          fallbackThumbByArtist.putIfAbsent(k, () => entry.song.thumbnailUrl);
        }
      }
    }

    final topSongs = <WrappedSong>[
      for (final item in sortedSongs.take(20))
        () {
          final tally = playCounts.tallyOf(item.song.id);
          final firstHeard =
              tally?.first != null && (rolling || tally!.first!.year == year)
                  ? tally!.first
                  : null;
          return WrappedSong(
            song: item.song,
            plays: item.plays,
            estimatedMinutes: item.song.duration > Duration.zero
                ? ((item.song.duration.inSeconds * item.plays) / 60).round()
                : 0,
            firstHeard: firstHeard,
          );
        }(),
    ];

    final mosaicCovers = <String>[];
    final seenCovers = <String>{};
    for (final entry in sortedSongs) {
      final url = entry.song.thumbnailUrl;
      if (url.isNotEmpty && seenCovers.add(url)) {
        mosaicCovers.add(url);
        if (mosaicCovers.length >= 20) break;
      }
    }

    // Aggregate top genuine albums from played songs (filtering single-track
    // self-titled band names and single-title artifacts).
    final albumBuckets =
        <
          String,
          ({
            String title,
            String artist,
            String cover,
            int plays,
            int seconds,
            Set<String> tracks,
            String? topTrackTitle,
            int topTrackPlays,
            SongModel topSong,
          })
        >{};
    for (final item in sortedSongs) {
      final rawAlbum = AlbumMetadata.cleanTitle(item.song.album);
      if (rawAlbum == null) continue;
      final artistKey = primaryArtistKey(item.song.artist);
      final key = '${rawAlbum.toLowerCase()}|$artistKey';
      final durSec = item.song.duration > Duration.zero
          ? item.song.duration.inSeconds * item.plays
          : item.plays * 180;
      final existing = albumBuckets[key];
      if (existing == null) {
        albumBuckets[key] = (
          title: rawAlbum,
          artist: item.song.artist,
          cover: item.song.thumbnailUrl,
          plays: item.plays,
          seconds: durSec,
          tracks: {item.song.id},
          topTrackTitle: item.song.title,
          topTrackPlays: item.plays,
          topSong: item.song,
        );
      } else {
        existing.tracks.add(item.song.id);
        final beatTop = item.plays > existing.topTrackPlays;
        albumBuckets[key] = (
          title: existing.title,
          artist: existing.artist,
          cover: existing.cover.isNotEmpty ? existing.cover : item.song.thumbnailUrl,
          plays: existing.plays + item.plays,
          seconds: existing.seconds + durSec,
          tracks: existing.tracks,
          topTrackTitle: beatTop ? item.song.title : existing.topTrackTitle,
          topTrackPlays: beatTop ? item.plays : existing.topTrackPlays,
          topSong: beatTop ? item.song : existing.topSong,
        );
      }
    }
    bool isLikelySingleOrArtistArtifact(
      ({
        String title,
        String artist,
        String cover,
        int plays,
        int seconds,
        Set<String> tracks,
        String? topTrackTitle,
        int topTrackPlays,
        SongModel topSong,
      })
      b,
    ) {
      if (b.tracks.length > 1) return false;
      final albumNorm = b.title.trim().toLowerCase();
      final trackNorm = (b.topTrackTitle ?? '').trim().toLowerCase();
      final albumArtistKey = primaryArtistKey(b.title);
      final artistKey = primaryArtistKey(b.artist);
      if (trackNorm.isNotEmpty && albumNorm == trackNorm) return true;
      if (albumNorm == b.artist.trim().toLowerCase() ||
          (artistKey.isNotEmpty && albumArtistKey == artistKey)) {
        return true;
      }
      return false;
    }

    final filteredAlbums = [
      for (final b in albumBuckets.values)
        if (!isLikelySingleOrArtistArtifact(b)) b,
    ];
    final albumEntries = filteredAlbums
      ..sort((a, b) {
        // Multi-track albums take priority over 1-track releases.
        final byMulti = (b.tracks.length > 1 ? 1 : 0).compareTo(
          a.tracks.length > 1 ? 1 : 0,
        );
        if (byMulti != 0) return byMulti;
        final byPlays = b.plays.compareTo(a.plays);
        return byPlays != 0 ? byPlays : b.seconds.compareTo(a.seconds);
      });
    final topAlbums = [
      for (final b in albumEntries.take(5))
        WrappedAlbum(
          title: b.title,
          artistName: b.artist,
          coverUrl: b.cover,
          plays: b.plays,
          estimatedMinutes: (b.seconds / 60).round(),
          trackCount: b.tracks.length,
          topTrackTitle: b.topTrackTitle,
          topTrackPlays: b.topTrackPlays,
          monthsSpanned: habits.monthsActiveForSongs(
            b.tracks,
            year: rolling ? null : year,
          ),
          topSong: b.topSong,
        ),
    ];

    // Pair highest-minute months with each month's top song for Crate fallback.
    final monthMinByKey = <String, int>{
      for (final m in period.months)
        '${m.month.year}-${m.month.month.toString().padLeft(2, '0')}': m.minutes,
    };
    final peakMonthEntries = <WrappedPeakMonth>[];
    final leaders = rolling
        ? [
            for (final (m, list) in habits.topByMonth(limit: 1))
              if (list.isNotEmpty) (month: m, top: list.first),
          ]
        : habits.monthlyLeadersForYear(year);
    for (final leader in leaders) {
      final key =
          '${leader.month.year}-${leader.month.month.toString().padLeft(2, '0')}';
      final songMins = leader.top.song.duration > Duration.zero
          ? ((leader.top.song.duration.inSeconds * leader.top.plays) / 60)
              .round()
          : 0;
      peakMonthEntries.add(
        WrappedPeakMonth(
          month: leader.month,
          minutes: monthMinByKey[key] ?? 0,
          topSong: leader.top.song,
          plays: leader.top.plays,
          songMinutes: songMins,
        ),
      );
    }
    peakMonthEntries.sort((a, b) {
      final byMin = b.minutes.compareTo(a.minutes);
      return byMin != 0 ? byMin : b.plays.compareTo(a.plays);
    });

    final habitFirst = rolling ? null : habits.firstSongForYear(year);
    final habitCandidate = habitFirst == null
        ? null
        : WrappedFirstSong(
            song: habitFirst.song,
            playedAt: habitFirst.playedAt,
          );
    final tallyCandidate = earliestTally?.first != null &&
            (rolling || earliestTally!.first!.year == year)
        ? WrappedFirstSong(
            song: earliestTally!.song,
            playedAt: earliestTally.first!,
          )
        : null;
    final firstSong = switch ((habitCandidate, tallyCandidate)) {
      (final h?, final t?) => t.playedAt.isBefore(h.playedAt) ? t : h,
      (final h?, null) => h,
      (null, final t?) => t,
      (null, null) => null,
    };

    final totalArtistSeconds = period.totalArtistSeconds;
    final topArtists = <WrappedArtist>[];
    for (final a in period.topArtists.take(5)) {
      final key = primaryArtistKey(a.name);
      final follow = followedByKey[key];
      final cached = cachedPortraits[key];
      final artistTopSong = topSongByArtist[key];
      final share = totalArtistSeconds > 0
          ? (a.seconds * 100.0 / totalArtistSeconds)
          : (period.plays > 0 ? (a.plays * 100.0 / period.plays) : 0.0);
      topArtists.add(
        WrappedArtist(
          key: key,
          name: follow?.name ?? a.name,
          seconds: a.seconds,
          plays: a.plays,
          sharePercent: share,
          browseId: follow?.browseId ?? cached?.browseId,
          imageUrl: (follow?.hasImage ?? false)
              ? follow!.imageUrl
              : cached?.photoUrl,
          audience: follow?.audience ?? cached?.audience,
          fallbackSongThumbUrl: fallbackThumbByArtist[key],
          daysListened: a.daysListened,
          firstHeard: a.firstHeard,
          topSongTitle: artistTopSong?.title,
          topSongThumbUrl: artistTopSong?.thumbnailUrl,
          topSong: artistTopSong,
        ),
      );
    }

    final effectiveYear = rolling ? null : year;
    final partMinutes = habits.partMinutes(year: effectiveYear);
    final hourMinutes = habits.hourMinutesForYear(effectiveYear);
    final busiestHour = habits.busiestHourForYear(effectiveYear);
    final phases = _derivePhases(
      habits: habits,
      playCounts: playCounts,
      songPlays: songPlays,
      year: effectiveYear,
      now: clock,
    );
    final persona = WrappedPersona.derive(
      partMinutes: partMinutes,
      busiestHour: busiestHour,
      uniqueArtists: period.uniqueArtists,
      longestStreak: period.longestStreak,
      topArtistSharePercent:
          topArtists.isEmpty ? 0 : topArtists.first.sharePercent,
      totalMinutes: period.minutes,
    );

    final trimmedName = listenerName?.trim();
    final topGenres = _buildTopGenres(
      sortedSongs: sortedSongs,
      playlists: playlists,
      preferredVibes: preferredVibes,
    );
    final topPlaylists = _buildTopPlaylists(
      period: period,
      songPlays: songPlays,
      sortedSongs: sortedSongs,
      playlists: playlists,
      favorites: favorites,
    );

    return YearWrappedSummary(
      year: year,
      isRolling: rolling,
      minutes: period.minutes,
      plays: period.plays,
      activeDays: period.activeDays,
      longestStreak: period.longestStreak,
      uniqueArtists: period.uniqueArtists,
      uniqueSongs: uniqueSongs,
      busiestDay: period.busiestDay,
      busiestDayMinutes: period.busiestDayMinutes,
      months: period.months,
      partMinutes: partMinutes,
      hourMinutes: hourMinutes,
      weekdayMinutes: period.weekdayMinutes,
      busiestHour: busiestHour,
      topArtists: topArtists,
      topSongs: topSongs,
      persona: persona,
      since: period.since,
      firstSong: firstSong,
      mosaicCoverUrls: mosaicCovers,
      topAlbums: topAlbums,
      topGenres: topGenres,
      topPlaylists: topPlaylists,
      peakMonths: peakMonthEntries.take(5).toList(),
      sprintSong: phases.sprint,
      anchorSong: phases.anchor,
      preferredVibes: preferredVibes,
      listenerName: trimmedName != null && trimmedName.isNotEmpty
          ? trimmedName
          : null,
    );
  }

  static ({WrappedPhaseSpotlight? sprint, WrappedPhaseSpotlight? anchor})
  _derivePhases({
    required ListeningHabits habits,
    required PlayCounts playCounts,
    required Map<String, ({SongModel song, int plays})> songPlays,
    required int? year,
    required DateTime now,
  }) {
    final snapshots = habits.monthlySnapshots(year: year);
    if (snapshots.length < 2) return (sprint: null, anchor: null);

    final agg =
        <
          String,
          ({
            SongModel song,
            int snapshotPlays,
            int monthsActive,
            DateTime peakMonth,
            int peakMonthPlays,
            DateTime lastSnapshotMonth,
          })
        >{};

    for (final snap in snapshots) {
      for (final ms in snap.songs) {
        if (ms.song.id.isEmpty || ms.plays <= 0) continue;
        final old = agg[ms.song.id];
        if (old == null) {
          agg[ms.song.id] = (
            song: ms.song,
            snapshotPlays: ms.plays,
            monthsActive: 1,
            peakMonth: snap.month,
            peakMonthPlays: ms.plays,
            lastSnapshotMonth: snap.month,
          );
        } else {
          final beatPeak = ms.plays > old.peakMonthPlays;
          agg[ms.song.id] = (
            song: AlbumMetadata.mergeRicher(ms.song, old.song),
            snapshotPlays: old.snapshotPlays + ms.plays,
            monthsActive: old.monthsActive + 1,
            peakMonth: beatPeak ? snap.month : old.peakMonth,
            peakMonthPlays: beatPeak ? ms.plays : old.peakMonthPlays,
            lastSnapshotMonth: snap.month,
          );
        }
      }
    }

    if (agg.length < 2) return (sprint: null, anchor: null);

    final anchorCandidates = [
      for (final item in agg.values)
        if (item.monthsActive >= 2) item,
    ];
    if (anchorCandidates.isEmpty) return (sprint: null, anchor: null);

    int totalPlaysFor(String id, int snapshotPlays) {
      final merged = songPlays[id]?.plays ?? 0;
      return merged > snapshotPlays ? merged : snapshotPlays;
    }

    anchorCandidates.sort((a, b) {
      final byMonths = b.monthsActive.compareTo(a.monthsActive);
      if (byMonths != 0) return byMonths;
      final byPlays = totalPlaysFor(
        b.song.id,
        b.snapshotPlays,
      ).compareTo(totalPlaysFor(a.song.id, a.snapshotPlays));
      if (byPlays != 0) return byPlays;
      return a.song.title.compareTo(b.song.title);
    });
    final anchorEntry = anchorCandidates.first;
    final anchorTally = playCounts.tallyOf(anchorEntry.song.id);
    final anchor = WrappedPhaseSpotlight(
      song: anchorEntry.song,
      plays: totalPlaysFor(anchorEntry.song.id, anchorEntry.snapshotPlays),
      peakMonth: anchorEntry.peakMonth,
      peakMonthPlays: anchorEntry.peakMonthPlays,
      monthsActive: anchorEntry.monthsActive,
      lastHeard: anchorTally?.last,
    );

    final latestMonth = snapshots.last.month;
    final sprintCandidates = [
      for (final item in agg.values)
        if (item.song.id != anchorEntry.song.id &&
            item.peakMonthPlays >= 3 &&
            (item.monthsActive <= 2 ||
                item.monthsActive < anchorEntry.monthsActive))
          item,
    ];
    if (sprintCandidates.isEmpty) return (sprint: null, anchor: null);

    double sprintScore(
      ({
        SongModel song,
        int snapshotPlays,
        int monthsActive,
        DateTime peakMonth,
        int peakMonthPlays,
        DateTime lastSnapshotMonth,
      })
      item,
    ) {
      final tally = playCounts.tallyOf(item.song.id);
      final leftBehind = item.lastSnapshotMonth.isBefore(latestMonth);
      final staleDays = tally?.last != null
          ? now.difference(tally!.last!).inDays
          : 0;
      return (leftBehind ? 40.0 : 0.0) +
          (item.monthsActive == 1 ? 25.0 : 0.0) +
          (staleDays >= 21 ? 15.0 : 0.0) +
          item.peakMonthPlays * 3.0 -
          item.monthsActive * 4.0;
    }

    sprintCandidates.sort((a, b) {
      final byScore = sprintScore(b).compareTo(sprintScore(a));
      if (byScore != 0) return byScore;
      final byPeak = b.peakMonthPlays.compareTo(a.peakMonthPlays);
      return byPeak != 0 ? byPeak : a.song.title.compareTo(b.song.title);
    });

    final sprintEntry = sprintCandidates.first;
    final sprintTally = playCounts.tallyOf(sprintEntry.song.id);
    final sprint = WrappedPhaseSpotlight(
      song: sprintEntry.song,
      plays: totalPlaysFor(sprintEntry.song.id, sprintEntry.snapshotPlays),
      peakMonth: sprintEntry.peakMonth,
      peakMonthPlays: sprintEntry.peakMonthPlays,
      monthsActive: sprintEntry.monthsActive,
      lastHeard: sprintTally?.last,
    );
    return (sprint: sprint, anchor: anchor);
  }

  static List<WrappedGenre> _buildTopGenres({
    required List<({SongModel song, int plays})> sortedSongs,
    required List<PlaylistModel> playlists,
    required List<String> preferredVibes,
  }) {
    final buckets =
        <String, ({String name, int plays, int seconds, List<SongModel> songs})>{};

    for (final entry in sortedSongs) {
      final matched = WrappedGenreClassifier.genresForSong(
        entry.song,
        playlists: playlists,
      );
      if (matched.isEmpty) continue;
      final genre = matched.first;
      final key = genre.toLowerCase();
      final sec = entry.song.duration > Duration.zero
          ? entry.song.duration.inSeconds * entry.plays
          : entry.plays * 180;
      final old = buckets[key];
      if (old == null) {
        buckets[key] = (
          name: genre,
          plays: entry.plays,
          seconds: sec,
          songs: [entry.song],
        );
      } else {
        final nextSongs = old.songs.length < 5 &&
                !old.songs.any((s) => s.id == entry.song.id)
            ? [...old.songs, entry.song]
            : old.songs;
        buckets[key] = (
          name: old.name,
          plays: old.plays + entry.plays,
          seconds: old.seconds + sec,
          songs: nextSongs,
        );
      }
    }

    if (buckets.isEmpty && preferredVibes.isNotEmpty) {
      final fallbackSongs = [for (final s in sortedSongs.take(5)) s.song];
      final out = <WrappedGenre>[];
      final seen = <String>{};
      for (final raw in preferredVibes) {
        final normalized = WrappedGenreClassifier.normalizePreferredGenre(raw);
        if (normalized == null || !seen.add(normalized.toLowerCase())) continue;
        out.add(
          WrappedGenre(
            name: normalized,
            plays: 0,
            estimatedMinutes: 0,
            songs: fallbackSongs,
          ),
        );
        if (out.length >= 5) break;
      }
      return out;
    }

    final ranked = buckets.values.toList()
      ..sort((a, b) {
        final byPlays = b.plays.compareTo(a.plays);
        return byPlays != 0 ? byPlays : b.seconds.compareTo(a.seconds);
      });

    return [
      for (final b in ranked.take(5))
        WrappedGenre(
          name: b.name,
          plays: b.plays,
          estimatedMinutes: (b.seconds / 60).round(),
          songs: b.songs,
        ),
    ];
  }

  static List<WrappedPlaylist> _buildTopPlaylists({
    required WrappedPeriodStats period,
    required Map<String, ({SongModel song, int plays})> songPlays,
    required List<({SongModel song, int plays})> sortedSongs,
    required List<PlaylistModel> playlists,
    required List<SongModel> favorites,
  }) {
    final savedByKey = <String, PlaylistModel>{};
    for (final p in playlists) {
      final key = p.title.trim().toLowerCase();
      if (key.isNotEmpty) savedByKey.putIfAbsent(key, () => p);
    }

    final candidates = <String, WrappedPlaylist>{};

    List<SongModel> rankSongs(Iterable<SongModel> list) {
      final unique = <String, SongModel>{};
      for (final s in list) {
        if (s.id.isNotEmpty) unique.putIfAbsent(s.id, () => s);
      }
      final ranked = unique.values.toList()
        ..sort((a, b) {
          final pa = songPlays[a.id]?.plays ?? 0;
          final pb = songPlays[b.id]?.plays ?? 0;
          return pb.compareTo(pa);
        });
      return ranked.take(5).toList();
    }

    String coverFor(PlaylistModel? saved, List<SongModel> list) {
      if (saved?.thumbnailUrl != null && saved!.thumbnailUrl!.trim().isNotEmpty) {
        return saved.thumbnailUrl!;
      }
      for (final s in list) {
        if (s.thumbnailUrl.trim().isNotEmpty) return s.thumbnailUrl;
      }
      return '';
    }

    for (final tracked in period.topPlaylists) {
      final key = tracked.title.trim().toLowerCase();
      final saved = savedByKey[key];
      final sourceSongs = key == 'favorites' && saved == null
          ? favorites
          : (saved?.songs ?? const <SongModel>[]);
      final topTracks = rankSongs(
        sourceSongs.isNotEmpty
            ? sourceSongs
            : [for (final s in sortedSongs.take(5)) s.song],
      );
      candidates[key] = WrappedPlaylist(
        title: saved?.title ?? tracked.title,
        playlistId: saved?.id,
        plays: tracked.plays,
        estimatedMinutes: (tracked.seconds / 60).round(),
        trackCount: sourceSongs.length,
        coverUrl: coverFor(saved, topTracks),
        songs: topTracks,
      );
    }

    void addAffinity(
      String title,
      String? id,
      List<SongModel> songs, {
      String? explicitCover,
    }) {
      if (songs.isEmpty) return;
      final key = title.trim().toLowerCase();
      if (key.isEmpty || candidates.containsKey(key)) return;
      var plays = 0;
      var sec = 0;
      final matched = <SongModel>[];
      for (final track in songs) {
        final playInfo = songPlays[track.id];
        if (playInfo == null || playInfo.plays <= 0) continue;
        plays += playInfo.plays;
        final unit = track.duration > Duration.zero
            ? track.duration.inSeconds
            : 180;
        sec += unit * playInfo.plays;
        matched.add(playInfo.song);
      }
      if (plays <= 0) return;
      final ranked = rankSongs(matched.isNotEmpty ? matched : songs);
      candidates[key] = WrappedPlaylist(
        title: title,
        playlistId: id,
        plays: plays,
        estimatedMinutes: (sec / 60).round(),
        trackCount: songs.length,
        coverUrl: (explicitCover != null && explicitCover.trim().isNotEmpty)
            ? explicitCover
            : coverFor(null, ranked),
        songs: ranked,
      );
    }

    for (final p in playlists) {
      addAffinity(p.title, p.id, p.songs, explicitCover: p.thumbnailUrl);
    }
    if (favorites.isNotEmpty) {
      addAffinity('Favorites', null, favorites);
    }

    final ranked = candidates.values.toList()
      ..sort((a, b) {
        final byMin = b.estimatedMinutes.compareTo(a.estimatedMinutes);
        if (byMin != 0) return byMin;
        return b.plays.compareTo(a.plays);
      });
    return ranked.take(5).toList();
  }
}
