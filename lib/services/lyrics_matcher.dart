import '../models/lyrics_result.dart';

/// What is known about the song that plays, which is often little: the title as
/// uploaded ("Artist - Title (Official Video)") and the channel's name, which is
/// the artist only for official uploads.
class SongQuery {
  const SongQuery({required this.title, required this.artist, this.duration, this.hintArtists = const []});

  final String title;
  final String artist;

  /// How long the playing song is; null or very short when unknown.
  final Duration? duration;

  /// Artists the listener plays, follows or has queued: they settle a title
  /// that several artists share when nothing else says who sings it.
  final List<String> hintArtists;

  /// The length, or null when it is a placeholder.
  Duration? get knownDuration => duration != null && duration!.inSeconds > 10 ? duration : null;
}

/// A title and artist to look for.
typedef NamePair = ({String title, String artist});

/// The ways a [SongQuery] can be read: titles and artists it may mean, and the
/// pairs worth searching for.
class QueryTerms {
  const QueryTerms({required this.titles, required this.artists, required this.pairs, required this.wholeTitle});

  /// Normalized titles the song may have.
  final List<String> titles;

  /// Normalized artists the song may be by.
  final List<String> artists;

  /// Title and artist as they should be sent to a search (tidied, not normalized).
  final List<NamePair> pairs;

  /// The whole uploaded title, normalized, for finding an artist written in it.
  final String wholeTitle;
}

/// A [LrcCandidate] with how well it fits.
class ScoredCandidate {
  const ScoredCandidate(this.candidate, this.score, {required this.accepted, this.lengthGap});

  final LrcCandidate candidate;
  final double score;

  /// True when it is judged to be this song: title and artist fit, and its
  /// length is close to the playing one's.
  final bool accepted;

  /// How far its length is from the playing song's, when both are known.
  final Duration? lengthGap;
}

/// Decides which listings of the lyrics source are the song that plays. Pure.
///
/// The same song is listed many times with lengths from a few seconds apart to
/// a minute (live, sped up, a video with an intro). Timing only fits the
/// listing whose length is close to the playing song's, so length weighs most.
class LyricsMatcher {
  const LyricsMatcher._();

  /// How far a listing's length may be from the playing song's.
  static const maxLengthGap = Duration(seconds: 15);

  /// A gap this small is the same recording.
  static const sameRecording = Duration(seconds: 2);

  static const _noiseWords =
      r'official|lyrics?|lyric\s+video|music\s+video|video|audio|visuali[sz]er|hd|hq|4k|mv|m\/v|full\s+version';

  static final _brackets = RegExp(r'[\(\[\{【（「『][^\)\]\}】）」』]*[\)\]\}】）」』]');
  static final _featured = RegExp(r'\b(feat|ft|featuring)\b\.?.*$');
  static final _noise = RegExp('\\b($_noiseWords)\\b');
  static final _nonWord = RegExp(r'[^\p{L}\p{N}]+', unicode: true);

  /// Lowercase, without bracketed notes, featured artists, "official video" style
  /// words and punctuation, single-spaced.
  static String normalize(String text) {
    var t = text.toLowerCase();
    t = t.replaceAll(_brackets, ' ');
    t = t.replaceAll(_featured, ' ');
    t = t.replaceAll(_noise, ' ');
    t = t.replaceAll(_nonWord, ' ');
    return t.replaceAll(RegExp(r'\s+'), ' ').trim();
  }

  /// [text] with notes in brackets and trailing "feat." dropped, but case and
  /// punctuation kept: what is sent to a search.
  static String tidy(String text) {
    var t = text.replaceAll(_brackets, ' ');
    t = t.replaceAll(RegExp(r'\s+(feat|ft|featuring)\b\.?.*$', caseSensitive: false), '');
    t = t.replaceAll(RegExp('\\b($_noiseWords)\\s*\$', caseSensitive: false), '');
    return t.replaceAll(RegExp(r'\s+'), ' ').trim();
  }

  /// The channel name as an artist: without "- Topic", "VEVO" and "Official".
  static String channelArtist(String raw) => raw
      .replaceAll(RegExp(r'\s*-\s*Topic$', caseSensitive: false), '')
      .replaceAll(RegExp(r'VEVO$', caseSensitive: false), '')
      .replaceAll(RegExp(r'\s*\bOfficial\b', caseSensitive: false), '')
      .trim();

  static final _credits = RegExp(r'\s*(?:,|&|\band\b|\bx\b|\bfeat\.?|\bft\.?|\bwith\b)\s*', caseSensitive: false);

  static List<String> _artistNames(String raw) =>
      [for (final part in raw.split(_credits)) if (normalize(part).isNotEmpty) normalize(part)];

  /// A separator between artist and title: a dash with spaces round it, or a bar.
  static final _titleSplit = RegExp(r'\s+[-–—]\s+|\s*[–—]\s*|\s+\|\s+');

  /// Reads a [SongQuery] every way it could mean.
  static QueryTerms terms(SongQuery query) {
    final channel = channelArtist(query.artist);
    final parts = [
      for (final p in query.title.split(_titleSplit))
        if (tidy(p).isNotEmpty) p.trim(),
    ];

    final titles = <String>[];
    final artists = <String>[..._artistNames(channel)];
    final pairs = <NamePair>[];

    void addTitle(String t) {
      final n = normalize(t);
      if (n.isNotEmpty && !titles.contains(n)) titles.add(n);
    }

    void addArtists(String raw) {
      for (final a in _artistNames(raw)) {
        if (!artists.contains(a)) artists.add(a);
      }
    }

    addTitle(query.title);
    if (parts.length >= 2) {
      // "Artist - Title" is the usual order, "Title - Artist" happens.
      final left = parts[0];
      final right = parts[1];
      addTitle(right);
      addTitle(left);
      addArtists(left);
      addArtists(right);
      pairs
        ..add((title: tidy(right), artist: tidy(left)))
        ..add((title: tidy(left), artist: tidy(right)));
    }
    final whole = tidy(query.title);
    if (whole.isNotEmpty) pairs.add((title: whole, artist: channel));
    if (whole.isNotEmpty && channel.isNotEmpty && parts.length < 2) pairs.add((title: whole, artist: ''));

    final seen = <String>{};
    final unique = [
      for (final p in pairs)
        if (p.title.isNotEmpty && seen.add('${normalize(p.title)}|${normalize(p.artist)}')) p,
    ];
    return QueryTerms(titles: titles, artists: artists, pairs: unique, wholeTitle: normalize(query.title));
  }

  /// How well titles [wanted] fit the listing's title: 1 equal, 0.7 one holds the
  /// other as whole words and they are of similar length, else 0.
  static double _titleScore(List<String> wanted, LrcCandidate c) {
    final artist = normalize(c.artistName);
    final raw = normalize(c.trackName);
    final variants = <String>{raw};
    if (artist.isNotEmpty && raw.startsWith('$artist ')) variants.add(raw.substring(artist.length).trim());
    for (final p in c.trackName.split(_titleSplit)) {
      final n = normalize(p);
      if (n.isNotEmpty) variants.add(n);
    }

    var best = 0.0;
    for (final w in wanted) {
      for (final v in variants) {
        if (w.isEmpty || v.isEmpty) continue;
        if (w == v) return 1;
        final short = w.length <= v.length ? w : v;
        final long = w.length <= v.length ? v : w;
        if (short.length >= 4 && short.length >= long.length * 0.6 && ' $long '.contains(' $short ')) best = 0.7;
      }
    }
    return best;
  }

  /// How well the artists wanted fit the listing's: 1 equal, 0.85 one holds the
  /// other, 0.8 the listing's artist is written in the uploaded title, else 0.
  static double _artistScore(QueryTerms terms, LrcCandidate c) {
    final listed = _artistNames(c.artistName);
    var best = 0.0;
    for (final b in listed) {
      for (final a in terms.artists) {
        if (a == b) return 1;
        final short = a.length <= b.length ? a : b;
        final long = a.length <= b.length ? b : a;
        if (short.length >= 3 && ' $long '.contains(' $short ')) best = best < 0.85 ? 0.85 : best;
      }
      if (b.length >= 3 && ' ${terms.wholeTitle} '.contains(' $b ')) best = best < 0.8 ? 0.8 : best;
    }
    return best;
  }

  /// The artist names every listing in [pool] has in common (empty when they are
  /// by different artists). "Song, Arthur Nery" and "Arthur Nery" share one.
  static Set<String> _sharedArtists(List<ScoredCandidate> pool) {
    Set<String>? shared;
    for (final s in pool) {
      final names = _artistNames(s.candidate.artistName).toSet();
      shared = shared == null ? names : shared.intersection(names);
    }
    return shared ?? {};
  }

  static double _lengthScore(Duration? gap) {
    if (gap == null) return 0.5;
    final s = gap.inMilliseconds / 1000;
    if (s <= 2) return 1;
    if (s <= 4) return 0.8;
    if (s <= 8) return 0.5;
    if (s <= 15) return 0.25;
    return 0;
  }

  /// Every listing in [candidates] scored for [query], best first. Those judged
  /// to be the song have [ScoredCandidate.accepted] set; the rest stay in the
  /// list, after them, so they can be offered as a choice. Listings with no
  /// lyrics, and repeats, are left out.
  static List<ScoredCandidate> rank(SongQuery query, Iterable<LrcCandidate> candidates) {
    final t = terms(query);
    final played = query.knownDuration;

    final seen = <int>{};
    final scored = <ScoredCandidate>[];
    final titleExact = <ScoredCandidate>[];
    for (final c in candidates) {
      if (c.instrumental || !c.hasLyrics || !seen.add(c.id)) continue;
      final title = _titleScore(t.titles, c);
      final artist = _artistScore(t, c);
      final gap = played != null && c.duration != null ? (c.duration! - played).abs() : null;
      final length = _lengthScore(gap);
      final lengthOk = gap == null || gap <= maxLengthGap;

      final fits = title >= 0.7 && artist >= 0.8 && lengthOk;
      final score = title * 0.35 + artist * 0.25 + length * 0.4 + (c.hasSynced ? 0.05 : 0);
      final entry = ScoredCandidate(c, score, accepted: fits, lengthGap: gap);
      scored.add(entry);
      if (title == 1 && gap != null && gap <= sameRecording) titleExact.add(entry);
    }

    // Nothing says who the artist is (a fan channel, a title without a name),
    // but the title is exact and the length the same: take it when all such
    // listings are by one artist (or one the listener knows), so a common title
    // cannot pick the wrong song.
    if (!scored.any((s) => s.accepted) && titleExact.isNotEmpty) {
      var pool = titleExact;
      if (_sharedArtists(pool).isEmpty) {
        // Several artists share the title: the one the listener already knows,
        // if the listings of it are by one artist.
        final hints = {for (final h in query.hintArtists) ..._artistNames(h)};
        pool = [for (final s in pool) if (_artistNames(s.candidate.artistName).any(hints.contains)) s];
      }
      if (pool.isNotEmpty && _sharedArtists(pool).isNotEmpty) {
        for (final s in pool) {
          final i = scored.indexOf(s);
          scored[i] = ScoredCandidate(s.candidate, s.score, accepted: true, lengthGap: s.lengthGap);
        }
      }
    }

    scored.sort((a, b) {
      if (a.accepted != b.accepted) return a.accepted ? -1 : 1;
      final byScore = b.score.compareTo(a.score);
      if (byScore != 0) return byScore;
      return (a.lengthGap ?? maxLengthGap).compareTo(b.lengthGap ?? maxLengthGap);
    });
    return scored;
  }
}
