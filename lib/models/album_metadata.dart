import 'song_model.dart';

/// Shared normalization and InnerTube run-extraction rules for album metadata
/// so parsers, caches, and Wrapped aggregation agree on what counts as an album.
class AlbumMetadata {
  const AlbumMetadata._();

  static final RegExp _countMeta = RegExp(
    r'^\s*[\d.,]+\s*[kmb]?\+?\s*(views?|plays?|subscribers?|songs?|tracks?|likes?|listeners?|episodes?)\s*$',
    caseSensitive: false,
  );
  static final RegExp _durationMeta = RegExp(r'^\d{1,2}:\d{2}(:\d{2})?$');
  static final RegExp _yearMeta = RegExp(r'^(19|20)\d{2}$');

  static const Set<String> _nonAlbumLiterals = {
    '',
    'single',
    'unknown',
    'unknown album',
    'song',
    'video',
    'ep',
    'album',
    'playlist',
    'track',
    'audio',
    'audio only',
    'podcast',
    'official audio',
    'official video',
    'official music video',
    'music video',
    'lyric video',
    'lyrics',
    'topic',
    'various artists',
    '•',
    '-',
    '—',
  };

  static const Set<String> _leadingKinds = {
    'song',
    'video',
    'single',
    'album',
    'ep',
    'playlist',
  };

  /// Returns true when [raw] is a genuine album/EP title rather than a default
  /// `'Single'` stub, view/play counter, duration, or placeholder.
  static bool isRealTitle(String? raw) => cleanTitle(raw) != null;

  /// Returns trimmed [raw] when it looks like a real album title, else `null`.
  static String? cleanTitle(String? raw) {
    if (raw == null) return null;
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return null;
    final lower = trimmed.toLowerCase();
    if (_nonAlbumLiterals.contains(lower)) return null;
    if (lower.endsWith(' - topic')) return null;
    if (_countMeta.hasMatch(trimmed)) return null;
    if (_durationMeta.hasMatch(trimmed)) return null;
    return trimmed;
  }

  /// Picks the richer of two [SongModel] copies for the same track, preserving a
  /// known real album title, duration, and thumbnail over `'Single'`/empty stubs.
  static SongModel mergeRicher(SongModel incoming, SongModel? existing) {
    if (existing == null) return incoming;
    final incomingAlbum = cleanTitle(incoming.album);
    final existingAlbum = cleanTitle(existing.album);
    final betterAlbum = incomingAlbum ?? existingAlbum;
    final betterDuration = incoming.duration > Duration.zero
        ? incoming.duration
        : existing.duration;
    final betterThumb = incoming.thumbnailUrl.trim().isNotEmpty
        ? incoming.thumbnailUrl
        : existing.thumbnailUrl;
    if (betterAlbum == null &&
        betterDuration == incoming.duration &&
        betterThumb == incoming.thumbnailUrl) {
      return incoming;
    }
    return incoming.copyWith(
      album: betterAlbum ?? incoming.album,
      duration: betterDuration,
      thumbnailUrl: betterThumb,
    );
  }

  /// Extracts an album name from YouTube Music `runs` (e.g. Home subtitles or
  /// Up Next `longBylineText`). Checks explicit `MUSIC_PAGE_TYPE_ALBUM` /
  /// `MPREb_` links first so numeric titles like `"1989"` are preserved, then
  /// falls back to bullet-separated segments after the artist section.
  static String? extractFromRuns(
    dynamic runs, {
    bool allowLeadingKind = false,
    bool isVideo = false,
    String? artistName,
  }) {
    if (runs is! List || runs.isEmpty) return null;

    // 1. Explicit album navigation endpoint always wins.
    for (final run in runs) {
      if (run is! Map) continue;
      final endpoint = _at(run, ['navigationEndpoint', 'browseEndpoint']);
      if (endpoint is! Map) continue;
      final browseId = endpoint['browseId'];
      final pageType = _at(endpoint, [
        'browseEndpointContextSupportedConfigs',
        'browseEndpointContextMusicConfig',
        'pageType',
      ]);
      final isAlbumLink =
          pageType == 'MUSIC_PAGE_TYPE_ALBUM' ||
          (browseId is String && browseId.startsWith('MPREb_'));
      if (!isAlbumLink) continue;
      final text = run['text'];
      if (text is String && text.trim().isNotEmpty) {
        final cleaned = cleanTitle(text);
        if (cleaned != null) return cleaned;
      }
    }

    if (isVideo) return null;

    // 2. Fallback: split by '•' bullet into clean segments.
    final segments = <String>[];
    final current = StringBuffer();
    for (final run in runs) {
      final text = run is Map ? run['text'] : null;
      if (text is! String) continue;
      if (text.trim() == '•') {
        final seg = current.toString().trim();
        if (seg.isNotEmpty) segments.add(seg);
        current.clear();
      } else {
        current.write(text);
      }
    }
    final last = current.toString().trim();
    if (last.isNotEmpty) segments.add(last);
    if (segments.length < 2) return null;

    var artistIndex = 0;
    if (allowLeadingKind &&
        _leadingKinds.contains(segments.first.toLowerCase())) {
      if (segments.first.toLowerCase() == 'video') return null;
      artistIndex = 1;
    }
    if (segments.length <= artistIndex + 1) return null;

    final artistNorm = (artistName ?? segments[artistIndex]).trim().toLowerCase();
    for (var i = artistIndex + 1; i < segments.length; i++) {
      final candidate = segments[i];
      if (_yearMeta.hasMatch(candidate)) continue;
      if (artistNorm.isNotEmpty && candidate.trim().toLowerCase() == artistNorm) {
        continue;
      }
      final cleaned = cleanTitle(candidate);
      if (cleaned != null) return cleaned;
    }
    return null;
  }

  static dynamic _at(dynamic node, List<String> path) {
    var current = node;
    for (final key in path) {
      if (current is! Map) return null;
      current = current[key];
    }
    return current;
  }
}
