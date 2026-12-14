import 'lyric_line.dart';

/// One song as the lyrics source lists it. The same song is often listed many
/// times, by different uploaders, each with its own length and timing.
class LrcCandidate {
  const LrcCandidate({
    required this.id,
    required this.trackName,
    required this.artistName,
    this.albumName = '',
    this.duration,
    this.hasSynced = false,
    this.hasPlain = false,
    this.instrumental = false,
    this.syncedLyrics,
    this.plainLyrics,
  });

  factory LrcCandidate.fromJson(Map<String, dynamic> json) {
    String text(Object? v) => v is String ? v : '';
    final synced = json['syncedLyrics'];
    final plain = json['plainLyrics'];
    final seconds = json['duration'];
    return LrcCandidate(
      id: json['id'] is int ? json['id'] as int : int.tryParse('${json['id']}') ?? 0,
      trackName: text(json['trackName']).isNotEmpty ? text(json['trackName']) : text(json['name']),
      artistName: text(json['artistName']),
      albumName: text(json['albumName']),
      duration: seconds is num && seconds > 0 ? Duration(milliseconds: (seconds * 1000).round()) : null,
      hasSynced: synced is String && synced.trim().isNotEmpty,
      hasPlain: plain is String && plain.trim().isNotEmpty,
      instrumental: json['instrumental'] == true,
      syncedLyrics: synced is String && synced.trim().isNotEmpty ? synced : null,
      plainLyrics: plain is String && plain.trim().isNotEmpty ? plain : null,
    );
  }

  final int id;
  final String trackName;
  final String artistName;
  final String albumName;
  final Duration? duration;
  final bool hasSynced;
  final bool hasPlain;
  final bool instrumental;

  /// The lyrics themselves; present when the search response carried them.
  final String? syncedLyrics;
  final String? plainLyrics;

  bool get hasLyrics => hasSynced || hasPlain;

  /// "Pagsamo · Arthur Nery".
  String get label => artistName.isEmpty ? trackName : '$trackName · $artistName';
}

/// Lyrics found for a song, and where they came from.
class LyricsResult {
  const LyricsResult({
    this.lines = const [],
    this.synced = false,
    this.source,
    this.sourceNote,
    this.alternatives = const [],
  });

  static const none = LyricsResult();

  final List<LyricLine> lines;

  /// True when the lines carry real timings. False for plain lyrics, whose
  /// timings are an estimate spread over the song.
  final bool synced;

  /// The listing the lyrics came from; null for lyrics from other places.
  final LrcCandidate? source;

  /// Where lyrics without a [source] came from ("Captions from the video").
  final String? sourceNote;

  /// Other listings that could be what the listener wants, best first, for a
  /// "wrong lyrics?" choice.
  final List<LrcCandidate> alternatives;

  bool get isEmpty => lines.isEmpty;

  /// What is kept for a downloaded song: the lines, whether they are timed, and
  /// where they came from. The other listings are not kept; they need the
  /// network to be of use.
  Map<String, Object?> toJson() => {
    'synced': synced,
    if (sourceNote != null) 'note': sourceNote,
    if (source != null)
      'source': {
        'id': source!.id,
        'track': source!.trackName,
        'artist': source!.artistName,
        'album': source!.albumName,
        if (source!.duration != null) 'ms': source!.duration!.inMilliseconds,
        'synced': source!.hasSynced,
        'plain': source!.hasPlain,
      },
    'lines': [
      for (final l in lines) [l.timestamp.inMilliseconds, l.text],
    ],
  };

  /// Reads what [toJson] wrote. Null when the data is damaged or has no lines.
  static LyricsResult? fromJson(Object? data) {
    if (data is! Map) return null;
    final raw = data['lines'];
    if (raw is! List) return null;
    final lines = <LyricLine>[];
    for (final item in raw) {
      if (item is! List || item.length < 2) return null;
      final ms = item[0];
      final text = item[1];
      if (ms is! int || text is! String) return null;
      lines.add(LyricLine(timestamp: Duration(milliseconds: ms), text: text));
    }
    if (lines.isEmpty) return null;
    LrcCandidate? source;
    final s = data['source'];
    if (s is Map && s['id'] is int) {
      final ms = s['ms'];
      source = LrcCandidate(
        id: s['id'] as int,
        trackName: s['track'] is String ? s['track'] as String : '',
        artistName: s['artist'] is String ? s['artist'] as String : '',
        albumName: s['album'] is String ? s['album'] as String : '',
        duration: ms is int ? Duration(milliseconds: ms) : null,
        hasSynced: s['synced'] == true,
        hasPlain: s['plain'] == true,
      );
    }
    return LyricsResult(
      lines: lines,
      synced: data['synced'] == true,
      source: source,
      sourceNote: data['note'] is String ? data['note'] as String : null,
    );
  }
}

/// What the listener chose for one song: a listing other than the automatic
/// pick, and a timing shift that makes the words land with the singing.
class LyricsPref {
  const LyricsPref({this.listingId, this.offsetMs = 0});

  static const none = LyricsPref();

  final int? listingId;

  /// Positive shows each line earlier, negative later.
  final int offsetMs;

  bool get isDefault => listingId == null && offsetMs == 0;

  LyricsPref copyWith({int? listingId, int? offsetMs}) =>
      LyricsPref(listingId: listingId ?? this.listingId, offsetMs: offsetMs ?? this.offsetMs);

  Map<String, Object?> toJson() => {if (listingId != null) 'id': listingId, if (offsetMs != 0) 'offset': offsetMs};

  factory LyricsPref.fromJson(Map<String, dynamic> json) => LyricsPref(
        listingId: json['id'] is int ? json['id'] as int : null,
        offsetMs: json['offset'] is int ? json['offset'] as int : 0,
      );
}
