import 'dart:async';
import 'dart:math' as math;

import '../models/search_results.dart';
import '../models/song_model.dart';
import '../models/spotify_playlist_data.dart';
import 'yt_music_next_client.dart';

/// Allows a running playlist import to stop cleanly between track lookups.
class SpotifyImportCancelToken {
  bool _cancelled = false;

  bool get isCancelled => _cancelled;

  void cancel() {
    _cancelled = true;
  }
}

/// Live progress snapshot emitted as Spotify tracks are matched to YouTube Music.
class SpotifyMatchProgress {
  const SpotifyMatchProgress({
    required this.processed,
    required this.matched,
    required this.total,
    required this.currentTitle,
  });

  final int processed;
  final int matched;
  final int total;
  final String currentTitle;

  double get fraction => total <= 0 ? 0 : (processed / total).clamp(0.0, 1.0);
}

/// Outcome of matching a Spotify playlist's tracks against YouTube Music.
class SpotifyBatchMatchResult {
  const SpotifyBatchMatchResult({
    required this.songs,
    required this.unmatched,
    required this.cancelled,
  });

  /// Matched YouTube Music songs in their original Spotify playlist order,
  /// deduplicated by video ID.
  final List<SongModel> songs;

  /// Spotify tracks for which no trustworthy YouTube Music match was found.
  final List<SpotifyTrackEntry> unmatched;

  /// True if the listener cancelled before every track was checked.
  final bool cancelled;
}

typedef SongSearchFn = Future<List<SongModel>> Function(String query);

/// Matches Spotify track metadata to playable YouTube Music [SongModel] entries.
///
/// Pure scoring methods ([queriesFor], [pickBest]) are separated from network
/// calls so matching rules can be unit-tested offline.
class SpotifyTrackMatcher {
  SpotifyTrackMatcher({
    SongSearchFn? searchSongs,
    this.concurrency = 4,
  }) : _searchSongs =
           searchSongs ??
           ((query) async {
             final res = await YtMusicNextClient.shared.search(
               query,
               filter: SearchFilter.songs,
             );
             return res.songs;
           });

  final SongSearchFn _searchSongs;
  final int concurrency;

  /// Words that signify a distinct take or edition of a song. Both sides must
  /// carry the same take markers for a candidate to be accepted.
  static const Set<String> _takeMarkers = {
    'remix',
    'live',
    'acoustic',
    'instrumental',
    'karaoke',
    'slowed',
    'sped',
    'reverb',
    'nightcore',
    '8d',
    'cover',
    'unplugged',
    'mashup',
    'acapella',
    'demo',
  };

  /// Upload or release packaging words that do not change the underlying audio.
  static const Set<String> _noiseWords = {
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
    'remaster',
    'remastered',
    'deluxe',
    'edition',
    'bonus',
    'explicit',
    'clean',
    'version',
    'ver',
    'original',
    'motion',
    'picture',
    'soundtrack',
    'ost',
  };

  static final RegExp _brackets = RegExp(
    r'[\(\[\{【（「『][^\)\]\}】）」』]*[\)\]\}】）」』]',
  );

  static final RegExp _hyphenPackaging = RegExp(
    r'\s+[-–—]\s+(?:(?:\d{4}\s+)?remaster(?:ed)?(?:\s+\d{4})?|from\s+.+|feat\.?\s+.+|ft\.?\s+.+|deluxe.*|bonus\s+track.*|single\s+version.*|album\s+version.*|radio\s+edit.*)$',
    caseSensitive: false,
  );

  static final RegExp _featuredTail = RegExp(
    r'\s+\b(?:feat|ft|featuring)\b\.?\s+.*$',
    caseSensitive: false,
  );

  static final RegExp _artistSplit = RegExp(
    r'\s*(?:,|&|/|\band\b|\bx\b|\bfeat\.?|\bft\.?|\bfeaturing\b|\bwith\b)\s*',
    caseSensitive: false,
  );

  static final RegExp _titleDash = RegExp(r'\s+[-–—]\s+');
  static final RegExp _nonWord = RegExp(r'[^\p{L}\p{N}]+', unicode: true);

  /// Builds up to two search queries for [track], most specific first.
  ///
  /// The second (title-only) query is only needed when the first query produces
  /// no confident match, such as film soundtracks where Spotify credits singers
  /// while YouTube Music credits the composer or label.
  static List<String> queriesFor(SpotifyTrackEntry track) {
    final searchTitle = _searchableTitle(track.title);
    if (searchTitle.isEmpty) return const [];

    final primary = _primaryArtistDisplay(track.artist);
    final out = <String>[];
    if (primary.isNotEmpty) {
      out.add('$searchTitle $primary'.trim());
    }
    if (out.isEmpty || out.first.toLowerCase() != searchTitle.toLowerCase()) {
      out.add(searchTitle);
    }
    return out;
  }

  /// Picks the best matching [SongModel] from [candidates] for [target], or
  /// null when none of the candidates is a trustworthy match.
  static SongModel? pickBest(
    SpotifyTrackEntry target,
    Iterable<SongModel> candidates,
  ) {
    final targetTakes = _takesIn(target.title);
    final targetArtists = _artistNames(target.artist, extraFromTitle: target.title);
    final targetArtistWords = _artistTokens(targetArtists);
    final targetCore = _coreWords(target.title, targetArtistWords);
    if (targetCore.isEmpty) return null;

    final targetDuration =
        target.duration != null && target.duration!.inSeconds > 10
        ? target.duration
        : null;
    final targetAlbumNorm = target.album == null ? '' : _fold(target.album!);

    SongModel? bestStrict;
    var bestStrictScore = -1.0;

    SongModel? bestRelaxed;
    var bestRelaxedScore = -1.0;

    var index = 0;
    final seenIds = <String>{};
    for (final candidate in candidates) {
      final rank = index++;
      if (candidate.id.isEmpty || !seenIds.add(candidate.id)) continue;

      final candTakes = _takesIn(candidate.title);
      if (!_sameSet(targetTakes, candTakes)) continue;

      final candArtists = _artistNames(
        _cleanChannel(candidate.artist),
        extraFromTitle: candidate.title,
      );
      final candArtistWords = _artistTokens(candArtists);
      final combinedArtistWords = {...targetArtistWords, ...candArtistWords};

      final titleScore = _scoreTitle(
        targetCore: targetCore,
        candidateTitle: candidate.title,
        stripArtistWords: combinedArtistWords,
      );
      if (titleScore <= 0) continue;

      final artistScore = _scoreArtist(
        targetArtists: targetArtists,
        targetWords: targetArtistWords,
        candArtists: candArtists,
        candWords: candArtistWords,
        candTitleFolded: _fold(candidate.title),
      );

      final candDuration = candidate.duration.inSeconds > 10
          ? candidate.duration
          : null;
      final gapSec = (targetDuration != null && candDuration != null)
          ? (targetDuration - candDuration).abs().inSeconds
          : null;

      final durationScore = _scoreDuration(gapSec);
      final albumBonus =
          (targetAlbumNorm.isNotEmpty &&
              candidate.album.isNotEmpty &&
              _fold(candidate.album) == targetAlbumNorm)
          ? 8.0
          : 0.0;
      final rankBonus = math.max(0, 6 - rank).toDouble();

      final totalScore =
          titleScore + artistScore + durationScore + albumBonus + rankBonus;

      // Strict pass: close runtime and either shared artist credit or an exact
      // title + near-identical runtime (<= 3s) for soundtrack credit differences.
      final durationStrictOk = gapSec == null || gapSec <= 25;
      final artistOrExactTiming =
          artistScore >= 20 ||
          (titleScore >= 45 && gapSec != null && gapSec <= 3) ||
          targetArtists.isEmpty;

      if (durationStrictOk && artistOrExactTiming && titleScore >= 18) {
        if (totalScore > bestStrictScore) {
          bestStrictScore = totalScore;
          bestStrict = candidate;
        }
      } else if (titleScore >= 30 &&
          (artistScore >= 20 || targetArtists.isEmpty) &&
          (gapSec == null || gapSec <= 60)) {
        // Relaxed fallback for radio-edit vs album-cut duration differences
        // when title, artist, and take markers all agree.
        if (totalScore > bestRelaxedScore) {
          bestRelaxedScore = totalScore;
          bestRelaxed = candidate;
        }
      }
    }

    return bestStrict ?? bestRelaxed;
  }

  /// Resolves a single [track] against YouTube Music search.
  Future<SongModel?> matchOne(
    SpotifyTrackEntry track, {
    Map<String, Future<List<SongModel>>>? queryCache,
  }) async {
    final queries = queriesFor(track);
    if (queries.isEmpty) return null;

    var allCandidates = <SongModel>[];
    for (final query in queries) {
      final key = query.toLowerCase();
      List<SongModel> found;
      try {
        if (queryCache != null) {
          found = await queryCache.putIfAbsent(key, () => _searchSongs(query));
        } else {
          found = await _searchSongs(query);
        }
      } catch (_) {
        continue;
      }
      if (found.isEmpty) continue;
      final match = pickBest(track, found);
      if (match != null) return match;
      allCandidates = [...allCandidates, ...found];
    }

    return allCandidates.isEmpty ? null : pickBest(track, allCandidates);
  }

  /// Matches [tracks] in parallel using at most [concurrency] active searches,
  /// preserving original playlist order.
  Future<SpotifyBatchMatchResult> matchTracks(
    List<SpotifyTrackEntry> tracks, {
    SpotifyImportCancelToken? cancelToken,
    void Function(SpotifyMatchProgress progress)? onProgress,
    void Function(List<SongModel> orderedSongsSoFar)? onPartialSongs,
    int partialSaveInterval = 12,
  }) async {
    if (tracks.isEmpty) {
      return const SpotifyBatchMatchResult(
        songs: [],
        unmatched: [],
        cancelled: false,
      );
    }

    final total = tracks.length;
    final matchedAt = List<SongModel?>.filled(total, null);
    final unmatchedAt = List<SpotifyTrackEntry?>.filled(total, null);
    final queryCache = <String, Future<List<SongModel>>>{};

    var nextIndex = 0;
    var processed = 0;
    var matchedCount = 0;
    var lastPartialAt = 0;

    List<SongModel> collectOrderedUnique() {
      final seen = <String>{};
      return [
        for (final song in matchedAt)
          if (song != null && seen.add(song.id)) song,
      ];
    }

    Future<void> worker() async {
      while (true) {
        if (cancelToken?.isCancelled == true) return;
        final i = nextIndex;
        if (i >= total) return;
        nextIndex++;

        final track = tracks[i];
        final song = await matchOne(track, queryCache: queryCache);
        if (cancelToken?.isCancelled == true && song == null) return;

        if (song != null) {
          matchedAt[i] = song;
          matchedCount++;
        } else {
          unmatchedAt[i] = track;
        }
        processed++;

        onProgress?.call(
          SpotifyMatchProgress(
            processed: processed,
            matched: matchedCount,
            total: total,
            currentTitle: track.title,
          ),
        );

        if (onPartialSongs != null &&
            matchedCount > 0 &&
            processed - lastPartialAt >= partialSaveInterval) {
          lastPartialAt = processed;
          onPartialSongs(collectOrderedUnique());
        }
      }
    }

    final workerCount = math.max(1, math.min(concurrency, total));
    await Future.wait([for (var w = 0; w < workerCount; w++) worker()]);

    final cancelled = cancelToken?.isCancelled == true;
    final songs = collectOrderedUnique();
    final unmatched = [
      for (var i = 0; i < total; i++)
        if (unmatchedAt[i] != null) unmatchedAt[i]!,
    ];

    return SpotifyBatchMatchResult(
      songs: songs,
      unmatched: unmatched,
      cancelled: cancelled,
    );
  }

  static String _searchableTitle(String rawTitle) {
    final takes = _takesIn(rawTitle);
    var cleaned = rawTitle.replaceAll(_brackets, ' ');
    cleaned = cleaned.replaceAll(_hyphenPackaging, '');
    cleaned = cleaned.replaceAll(_featuredTail, '');
    // Also remove bare "- Acoustic" / "- Live" before re-attaching canonical takes
    if (cleaned.contains(_titleDash)) {
      final parts = cleaned.split(_titleDash);
      if (parts.length >= 2) {
        final tailWords = _tokenize(parts.last);
        if (tailWords.isNotEmpty &&
            tailWords.every(
              (w) => _takeMarkers.contains(w) || _noiseWords.contains(w),
            )) {
          cleaned = parts.sublist(0, parts.length - 1).join(' - ');
        }
      }
    }
    cleaned = cleaned.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (cleaned.isEmpty) {
      cleaned = rawTitle.replaceAll(RegExp(r'\s+'), ' ').trim();
    }

    final existingLower = _tokenize(cleaned).toSet();
    final missingTakes = [
      for (final t in takes)
        if (!existingLower.contains(t)) t,
    ];
    if (missingTakes.isNotEmpty) {
      cleaned = '$cleaned ${missingTakes.join(' ')}'.trim();
    }
    return cleaned;
  }

  static String _primaryArtistDisplay(String rawArtist) {
    if (rawArtist.trim().isEmpty) return '';
    for (final part in rawArtist.split(_artistSplit)) {
      final trimmed = part.trim();
      if (trimmed.isNotEmpty) return trimmed;
    }
    return rawArtist.trim();
  }

  static String _cleanChannel(String raw) => raw
      .replaceAll(RegExp(r'\s*-\s*Topic$', caseSensitive: false), '')
      .replaceAll(RegExp(r'VEVO$', caseSensitive: false), '')
      .replaceAll(RegExp(r'\s*\bOfficial\b', caseSensitive: false), '')
      .trim();

  static List<String> _artistNames(String rawArtist, {String extraFromTitle = ''}) {
    final out = <String>[];
    void addFrom(String source) {
      for (final part in source.split(_artistSplit)) {
        final folded = _fold(part);
        if (folded.isNotEmpty && !out.contains(folded)) {
          out.add(folded);
        }
      }
    }

    addFrom(rawArtist);

    final featMatch = RegExp(
      r'\b(?:feat|ft|featuring)\b\.?\s+([^\)\]\}]+)',
      caseSensitive: false,
    ).firstMatch(extraFromTitle);
    if (featMatch != null) {
      addFrom(featMatch.group(1)!);
    }
    return out;
  }

  static Set<String> _artistTokens(List<String> artistNames) => {
    for (final name in artistNames)
      for (final token in name.split(' '))
        if (token.length > 1 && token != 'the' && token != 'and') token,
  };

  static Set<String> _takesIn(String title) {
    final words = _tokenize(title);
    final found = <String>{};
    for (final w in words) {
      if (_takeMarkers.contains(w)) found.add(w);
    }
    return found;
  }

  static List<String> _coreWords(String title, Set<String> artistWords) {
    var plain = title.replaceAll(_brackets, ' ');
    plain = plain.replaceAll(_hyphenPackaging, ' ');
    plain = plain.replaceAll(_featuredTail, ' ');
    final allWords = _tokenize(plain);
    final filtered = [
      for (final w in allWords)
        if (!_noiseWords.contains(w) && !_takeMarkers.contains(w)) w,
    ];
    if (filtered.isEmpty) return allWords;

    // Only strip artist tokens when other words remain, so self-titled tracks
    // (e.g. "Radiohead" or "Bad Company") do not collapse to empty.
    final withoutArtists = [
      for (final w in filtered)
        if (!artistWords.contains(w)) w,
    ];
    return withoutArtists.isNotEmpty ? withoutArtists : filtered;
  }

  static double _scoreTitle({
    required List<String> targetCore,
    required String candidateTitle,
    required Set<String> stripArtistWords,
  }) {
    final wanted = targetCore.join(' ');
    if (wanted.isEmpty) return 0;

    final variants = <List<String>>[
      _coreWords(candidateTitle, stripArtistWords),
      _coreWords(candidateTitle, const {}),
    ];
    if (candidateTitle.contains(_titleDash)) {
      for (final part in candidateTitle.split(_titleDash)) {
        final w = _coreWords(part, stripArtistWords);
        if (w.isNotEmpty) variants.add(w);
      }
    }

    var best = 0.0;
    final targetSet = targetCore.toSet();
    for (final vWords in variants) {
      if (vWords.isEmpty) continue;
      final candidateJoined = vWords.join(' ');
      if (candidateJoined == wanted) return 45;

      final vSet = vWords.toSet();
      if (_sameSet(targetSet, vSet)) {
        best = math.max(best, 38);
        continue;
      }

      final shorter = wanted.length <= candidateJoined.length
          ? wanted
          : candidateJoined;
      final longer = wanted.length <= candidateJoined.length
          ? candidateJoined
          : wanted;
      if (shorter.length >= 3 &&
          shorter.length >= longer.length * 0.62 &&
          ' $longer '.contains(' $shorter ')) {
        best = math.max(best, 30);
        continue;
      }

      final shared = targetSet.intersection(vSet).length;
      final union = targetSet.union(vSet).length;
      if (union > 0 && shared / union >= 0.6) {
        best = math.max(best, 20);
      }
    }
    return best;
  }

  static double _scoreArtist({
    required List<String> targetArtists,
    required Set<String> targetWords,
    required List<String> candArtists,
    required Set<String> candWords,
    required String candTitleFolded,
  }) {
    if (targetArtists.isEmpty) return 15;
    for (final a in targetArtists) {
      for (final b in candArtists) {
        if (a == b) return 30;
        final short = a.length <= b.length ? a : b;
        final long = a.length <= b.length ? b : a;
        if (short.length >= 3 && ' $long '.contains(' $short ')) {
          return 26;
        }
      }
      if (a.length >= 3 && ' $candTitleFolded '.contains(' $a ')) {
        return 22;
      }
    }
    if (targetWords.isNotEmpty &&
        targetWords.intersection(candWords).isNotEmpty) {
      return 20;
    }
    return 0;
  }

  static double _scoreDuration(int? gapSec) {
    if (gapSec == null) return 12;
    if (gapSec <= 2) return 30;
    if (gapSec <= 5) return 24;
    if (gapSec <= 10) return 15;
    if (gapSec <= 20) return 6;
    if (gapSec <= 25) return 1;
    return -20;
  }

  static List<String> _tokenize(String text) {
    final folded = _fold(text);
    if (folded.isEmpty) return const [];
    return folded.split(' ');
  }

  /// Folds case, common Latin diacritics, and apostrophe contractions into
  /// single-spaced Unicode word tokens.
  static String _fold(String input) {
    var s = input.toLowerCase();
    // Join contractions like "don't" -> "dont" before splitting punctuation.
    s = s.replaceAll(RegExp(r"['’‘`]"), '');
    s = _stripLatinAccents(s);
    s = s.replaceAll('lo-fi', 'lofi').replaceAll('8-d', '8d');
    s = s.replaceAll(_nonWord, ' ');
    return s.replaceAll(RegExp(r'\s+'), ' ').trim();
  }

  static String _stripLatinAccents(String s) {
    const map = <String, String>{
      'à': 'a', 'á': 'a', 'â': 'a', 'ã': 'a', 'ä': 'a', 'å': 'a', 'ā': 'a',
      'æ': 'ae',
      'ç': 'c', 'ć': 'c', 'č': 'c',
      'ď': 'd', 'ð': 'd',
      'è': 'e', 'é': 'e', 'ê': 'e', 'ë': 'e', 'ē': 'e', 'ę': 'e', 'ě': 'e',
      'ì': 'i', 'í': 'i', 'î': 'i', 'ï': 'i', 'ī': 'i',
      'ñ': 'n', 'ń': 'n', 'ň': 'n',
      'ò': 'o', 'ó': 'o', 'ô': 'o', 'õ': 'o', 'ö': 'o', 'ø': 'o', 'ō': 'o',
      'œ': 'oe',
      'ř': 'r',
      'ś': 's', 'š': 's', 'ß': 'ss',
      'ť': 't',
      'ù': 'u', 'ú': 'u', 'û': 'u', 'ü': 'u', 'ū': 'u', 'ů': 'u',
      'ý': 'y', 'ÿ': 'y',
      'ź': 'z', 'ż': 'z', 'ž': 'z',
    };
    final buf = StringBuffer();
    for (var i = 0; i < s.length; i++) {
      final ch = s[i];
      buf.write(map[ch] ?? ch);
    }
    return buf.toString();
  }

  static bool _sameSet<T>(Set<T> a, Set<T> b) =>
      a.length == b.length && a.containsAll(b);
}
