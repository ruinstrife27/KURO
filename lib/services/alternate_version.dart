import '../models/song_model.dart';

/// Finds another upload of the same recording for a song that cannot be played
/// (for example an age-restricted audio-only entry whose official video is open
/// to everyone). Pure: no network, no clock.
class AlternateVersion {
  const AlternateVersion._();

  /// Longest gap between the two lengths for them to be the same recording.
  static const Duration maxLengthGap = Duration(seconds: 6);

  /// Words that say a recording is not the plain original. A candidate may have
  /// one only if the original has it too.
  static const Set<String> _variants = {
    'slowed',
    'sped',
    'speed',
    'reverb',
    'remix',
    'live',
    'cover',
    'instrumental',
    'acoustic',
    'nightcore',
    '8d',
    'mashup',
    'karaoke',
    'edit',
    'bootleg',
    'flip',
    'rework',
    'mix',
  };

  /// Words about the upload, not the song.
  static const Set<String> _noise = {
    'official',
    'video',
    'audio',
    'visualizer',
    'visualiser',
    'lyric',
    'lyrics',
    'music',
    'hd',
    'hq',
    '4k',
    'mv',
    'topic',
    'full',
    'version',
    'explicit',
    'clean',
    'out',
    'now',
  };

  static final RegExp _brackets = RegExp(r'[\(\[\{][^\)\]\}]*[\)\]\}]');
  static final RegExp _splitter = RegExp(r'[^\p{L}\p{N}]+', unicode: true);

  static List<String> _words(String text) => [
    for (final w in text.toLowerCase().split(_splitter))
      if (w.isNotEmpty) w,
  ];

  /// What a recording is called, once the artists, the upload words and the
  /// bracketed notes are taken away.
  static List<String> core(String title, Set<String> artistWords) {
    final plain = title.replaceAll(_brackets, ' ');
    final words = _words(plain);
    final kept = [
      for (final w in words)
        if (!artistWords.contains(w) && !_noise.contains(w)) w,
    ];
    return kept.isEmpty ? words : kept;
  }

  static Set<String> _variantsIn(String title) => {
    for (final w in _words(title))
      if (_variants.contains(w)) w,
  };

  /// The words that name the artists of [artist] ("A & B", "A, B feat. C").
  static Set<String> artistWords(String artist) => {
    for (final w in _words(artist))
      if (w.length > 1 && w != 'feat' && w != 'ft' && w != 'and') w,
  };

  /// True when [candidate] is another upload of [original].
  static bool isSameRecording(SongModel original, SongModel candidate) {
    if (candidate.id.isEmpty || candidate.id == original.id) return false;

    // A candidate may be a variant (slowed, remix, live...) only if the original is.
    final allowed = _variantsIn(original.title);
    if (!_variantsIn(candidate.title).every(allowed.contains)) return false;

    final artists = artistWords(original.artist);
    if (artists.isEmpty) return false;

    // Someone in the credits must be named in the candidate.
    final named = {..._words(candidate.title), ..._words(candidate.artist)};
    if (!artists.any(named.contains)) return false;

    // Strip every credited name, including the uploader's.
    final strip = {...artists, ...artistWords(candidate.artist)};
    final wanted = core(original.title, artists);
    final found = core(candidate.title, strip);
    if (wanted.join(' ') != found.join(' ')) return false;

    final a = original.duration;
    final b = candidate.duration;
    if (a > Duration.zero && b > Duration.zero) {
      if ((a - b).abs() > maxLengthGap) return false;
    }
    return true;
  }

  /// The ids to try, best first: official uploads before others, then the
  /// nearest length, then the order the search gave. Ids in [skip] are left out.
  static List<SongModel> rank(
    SongModel original,
    Iterable<SongModel> candidates, {
    Set<String> skip = const {},
  }) {
    final seen = <String>{};
    final matches = <({SongModel song, double score, int order})>[];
    var order = 0;
    for (final c in candidates) {
      order++;
      if (skip.contains(c.id) || !seen.add(c.id)) continue;
      if (!isSameRecording(original, c)) continue;
      final words = _words(c.title).toSet();
      var score = 0.0;
      if (words.contains('official')) score += 3;
      if (words.contains('audio') ||
          words.contains('visualizer') ||
          words.contains('visualiser') ||
          words.contains('lyric') ||
          words.contains('lyrics') ||
          words.contains('topic')) {
        score += 2;
      }
      final a = original.duration;
      final b = c.duration;
      if (a > Duration.zero && b > Duration.zero) {
        score -= (a - b).abs().inSeconds * 0.1;
      }
      matches.add((song: c, score: score, order: order));
    }
    matches.sort((x, y) {
      final byScore = y.score.compareTo(x.score);
      return byScore != 0 ? byScore : x.order.compareTo(y.order);
    });
    return [for (final m in matches) m.song];
  }

  /// The searches worth making for [song], most likely first.
  static List<String> queries(SongModel song) {
    final artist = _words(song.artist).join(' ');
    final title = _words(song.title.replaceAll(_brackets, ' ')).join(' ');
    return [
      '$title $artist'.trim(),
      '$artist $title'.trim(),
      if (artist.isNotEmpty) '${_words(song.artist).first} $title'.trim(),
    ];
  }
}

/// Searches for another upload of a song and tests that it can be played.
/// The search and the test are given, so this runs the same in the app and in
/// tests.
class AlternateFinder {
  AlternateFinder({required this.search, required this.resolve});

  /// Songs and videos matching a text.
  final Future<List<SongModel>> Function(String query) search;

  /// The stream addresses of a video, empty when it cannot be played.
  final Future<List<String>> Function(String id) resolve;

  /// Most uploads tried for one song, so a hopeless search ends quickly.
  static const int maxTries = 3;

  /// Another playable upload of [original], or null.
  Future<({SongModel song, List<String> urls})?> find(
    SongModel original, {
    Set<String> skip = const {},
  }) async {
    final tried = <String>{...skip, original.id};
    var attempts = 0;
    for (final query in AlternateVersion.queries(original)) {
      List<SongModel> found;
      try {
        found = await search(query);
      } catch (_) {
        continue;
      }
      final ranked = AlternateVersion.rank(original, found, skip: tried);
      for (final candidate in ranked) {
        if (attempts >= maxTries) return null;
        attempts++;
        tried.add(candidate.id);
        try {
          final urls = await resolve(candidate.id);
          if (urls.isNotEmpty) return (song: candidate, urls: urls);
        } catch (_) {
          // Not playable either: try the next one.
        }
      }
    }
    return null;
  }
}
