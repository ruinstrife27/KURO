// MusicService implementation for KURO Music App
// Provides song search, similar recommendations, and audio stream resolution.
// Simplified and syntax-corrected version.

import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:youtube_explode_dart/youtube_explode_dart.dart' hide SearchFilter;

import '../models/audio_stream_spec.dart';
import '../models/song_model.dart';
import '../models/queue_result.dart';
import '../models/similar_recommendation.dart';
import 'alternate_version.dart';
import 'network_kind.dart';
import 'rate_aware_youtube_http_client.dart';
import 'render_backend_service.dart';
import 'storage_service.dart';
import 'stream_fetch.dart';
import 'stream_quality.dart';
import 'trending_songs.dart';
import 'web_remix_player_client.dart';
import 'yt_music_next_client.dart';
import '../models/search_results.dart';
import 'debug_log_service.dart';
import 'youtube_access.dart';
import 'youtube_ejs_solver.dart';
import '../utils/constants.dart';

/// A resolved stream URL tagged with the YouTube client that produced it and
/// whether it plays, seeks, and downloads end-to-end without YouTube's ~1 MB
/// adaptive cap.
class StreamCandidate {
  const StreamCandidate({
    required this.url,
    required this.client,
    required this.isFullLength,
    this.spec,
  });

  final String url;
  final String client;
  final bool isFullLength;
  final AudioStreamSpec? spec;

  bool get isCapped => !isFullLength;
  bool get isLocal => url.startsWith('file://');
  bool get isWebRemix => client.startsWith('WEB_REMIX');

  /// Infers candidate metadata from a raw URL (e.g. test hooks or fallbacks).
  factory StreamCandidate.infer(String url, {String? client}) {
    if (url.startsWith('file://')) {
      final path = url.replaceFirst('file://', '');
      return StreamCandidate(
        url: url,
        client: client ?? 'LOCAL',
        isFullLength: true,
        spec: AudioStreamSpec.fromLocalFile(path),
      );
    }
    final uri = Uri.tryParse(url);
    final c = uri?.queryParameters['c']?.toUpperCase();
    final itag = uri?.queryParameters['itag'];
    final itagNum = itag == null ? null : int.tryParse(itag);
    final mime = (uri?.queryParameters['mime'] ?? '').toLowerCase();
    final clen = int.tryParse(uri?.queryParameters['clen'] ?? '');
    if (c == 'WEB_REMIX' && (itag == '18' || mime.startsWith('video/'))) {
      return StreamCandidate(
        url: url,
        client: client ?? 'WEB_REMIX itag ${itag ?? '18'}',
        isFullLength: true,
        spec: AudioStreamSpec.fromItagAndMime(
          itag: itagNum ?? 18,
          mimeType: mime,
          isAudioOnly: false,
          fileSizeBytes: clen,
        ),
      );
    }
    if (c == 'ANDROID' ||
        c == 'IOS' ||
        c == 'ANDROID_VR' ||
        c == 'ANDROID_SDKLESS') {
      return StreamCandidate(
        url: url,
        client: client ?? '$c${itag != null ? ' itag $itag' : ''}',
        isFullLength: false,
        spec: AudioStreamSpec.fromItagAndMime(
          itag: itagNum,
          mimeType: mime,
          fileSizeBytes: clen,
        ),
      );
    }
    const adaptiveAudioItags = {'139', '140', '141', '249', '250', '251', '774'};
    if (uri != null &&
        uri.host.endsWith('googlevideo.com') &&
        (mime.startsWith('audio/') || adaptiveAudioItags.contains(itag))) {
      return StreamCandidate(
        url: url,
        client:
            client ??
            '${c ?? 'ADAPTIVE'}${itag != null ? ' itag $itag' : ''}',
        isFullLength: false,
        spec: AudioStreamSpec.fromItagAndMime(
          itag: itagNum,
          mimeType: mime,
          isAudioOnly: true,
          fileSizeBytes: clen,
        ),
      );
    }
    return StreamCandidate(
      url: url,
      client: client ?? (itag != null ? 'itag $itag' : 'DIRECT'),
      isFullLength: true,
      spec: itagNum == null && mime.isEmpty
          ? null
          : AudioStreamSpec.fromItagAndMime(
              itag: itagNum,
              mimeType: mime,
              fileSizeBytes: clen,
            ),
    );
  }
}

class _StreamCacheEntry {
  final List<StreamCandidate> candidates;
  final DateTime expiresAt;
  _StreamCacheEntry(this.candidates, this.expiresAt);
  bool get isValid => DateTime.now().isBefore(expiresAt);
}

/// Why a song could not be streamed.
enum StreamFailureKind {
  /// YouTube asks for a signed-in adult account to play it.
  ageRestricted,

  /// YouTube will not give a stream (removed, blocked in the region, private...).
  unavailable,
}

/// What is known about a song that has no stream.
class StreamFailure {
  const StreamFailure(this.kind, this.detail);

  final StreamFailureKind kind;

  /// The service's own words, for the debug log.
  final String detail;

  /// The kind, read from the service's words.
  factory StreamFailure.fromMessage(String message) {
    final text = message.toLowerCase();
    final age = RegExp(r'\bage\b').hasMatch(text) || text.contains('inappropriate');
    return StreamFailure(age ? StreamFailureKind.ageRestricted : StreamFailureKind.unavailable, message);
  }
}

class MusicService {
  // Singleton pattern
  static final MusicService _instance = MusicService._internal();
  factory MusicService() => _instance;

  MusicService._internal()
      : _storageService = StorageService(),
        _monitor = YoutubeAccessMonitor.instance,
        _clock = DateTime.now,
        _searchClient = null,
        _youtubeFactory = null,
        _webRemixOverride = null;

  // Testable constructor for dependency injection
  MusicService.testable({
    YoutubeAccessMonitor? accessMonitor,
    DateTime Function()? clock,
    YtMusicNextClient? searchClient,
    YoutubeExplode Function(RateAwareYoutubeHttpClient client)? youtubeFactory,
    RateAwareYoutubeHttpClient? httpClient,
    WebRemixPlayerClient? webRemixClient,
  })  : _storageService = StorageService(),
        _monitor = accessMonitor ?? YoutubeAccessMonitor(),
        _clock = clock ?? DateTime.now,
        _searchClient = searchClient,
        _youtubeFactory = youtubeFactory,
        _ytHttp = httpClient,
        _webRemixOverride = webRemixClient;

  final StorageService _storageService;
  final YoutubeAccessMonitor _monitor;
  final DateTime Function() _clock;
  final YtMusicNextClient? _searchClient;
  final YoutubeExplode Function(RateAwareYoutubeHttpClient client)? _youtubeFactory;
  final WebRemixPlayerClient? _webRemixOverride;

  RateAwareYoutubeHttpClient? _ytHttp;
  RateAwareYoutubeHttpClient get _httpClient =>
      _ytHttp ??= RateAwareYoutubeHttpClient(clock: _clock);

  WebRemixPlayerClient? _webRemix;
  WebRemixPlayerClient get webRemixClient =>
      _webRemix ??=
          _webRemixOverride ?? WebRemixPlayerClient(httpClient: _httpClient);

  YoutubeExplode? _yt;
  YoutubeExplode get yt => _yt ??=
      _youtubeFactory?.call(_httpClient) ??
      YoutubeExplode(
        httpClient: _httpClient,
        jsSolver: YoutubeEjsSolver.shared,
      );

  /// True while anonymous YouTube stream lookups are in a rate-limit cooldown.
  bool get isRateLimited => _httpClient.isAnonymousRateLimited;

  /// Clears any active YouTube rate-limit cooldown (e.g. after switching networks).
  void clearRateLimitCooldown() => _httpClient.clearCooldowns();

  void _resetYoutubeClient() {
    final previous = _ytHttp;
    _yt?.close();
    _yt = null;
    _webRemix = null;
    _ytHttp = RateAwareYoutubeHttpClient(
      clock: _clock,
      inheritFrom: previous,
    );
  }

  // In‑memory cache for stream candidates (valid 4h)
  final Map<String, _StreamCacheEntry> _streamCache = {};

  /// Returns the primary resolved stream URL for [videoId] if still cached,
  /// allowing background caching to reuse it without another YouTube lookup.
  /// When [fullLengthOnly] is true, ignores capped `c=ANDROID`/adaptive URLs.
  String? peekCachedStreamUrl(String videoId, {bool fullLengthOnly = false}) {
    final entry = _streamCache[videoId];
    if (entry == null || !entry.isValid || entry.candidates.isEmpty) {
      return null;
    }
    if (!fullLengthOnly) return entry.candidates.first.url;
    for (final c in entry.candidates) {
      if (c.isFullLength) return c.url;
    }
    return null;
  }

  /// Returns cached tagged stream candidates for [videoId] if still valid.
  List<StreamCandidate>? peekCachedCandidates(String videoId) {
    final entry = _streamCache[videoId];
    if (entry == null || !entry.isValid || entry.candidates.isEmpty) {
      return null;
    }
    return entry.candidates;
  }

  /// Whether [videoId] already has valid stream candidates cached in memory.
  bool hasCachedStream(String videoId) {
    final cached = _streamCache[videoId];
    return cached != null && cached.isValid && cached.candidates.isNotEmpty;
  }

  /// Songs that had no stream, by video id, and why. Cleared when one plays.
  final Map<String, StreamFailure> _failures = {};

  /// Most recent block kind encountered during direct lookup, by video id.
  final Map<String, YoutubeBlockKind> _lastDirectBlocks = {};

  /// Songs played from another upload: the original's id and the upload's.
  final Map<String, SongModel> _alternates = {};

  /// Why [videoId] could not be streamed the last time, or null if it could (or
  /// was never tried).
  StreamFailure? failureFor(String videoId) => _failures[videoId];

  /// Why direct lookup for [videoId] was blocked on the last attempt, or null.
  YoutubeBlockKind? lastBlockFor(String videoId) => _lastDirectBlocks[videoId];

  /// The upload being played in place of [videoId], or null.
  SongModel? alternateOf(String videoId) => _alternates[videoId];

  /// Replaces the search for another upload. For tests.
  @visibleForTesting
  Future<List<SongModel>> Function(String query)? alternateSearchForTesting;

  /// Replaces the stream lookup of one video. For tests.
  @visibleForTesting
  Future<List<String>> Function(String id)? directResolveForTesting;

  /// The sign-in headers of the listener's YouTube account, made for
  /// `https://www.youtube.com` (the player's site), or null when they are
  /// signed out or have not allowed their account for age-restricted songs.
  /// Set once by the app; the headers go to YouTube's player and nowhere else.
  Future<Map<String, String>?> Function()? accountHeaders;

  /// Optional sign-in headers used only when an anonymous direct stream
  /// lookup is rate-limited or blocked by YouTube, or null when signed out
  /// or switched off.
  Future<Map<String, String>?> Function()? fallbackAccountHeaders;

  /// Replaces the lookup made as the signed-in listener. For tests.
  @visibleForTesting
  Future<List<String>> Function(String id)? accountResolveForTesting;

  // Helper for retries with exponential back‑off
  Future<T?> _withRetries<T>(Future<T> Function() fn,
      {int retries = 2, Duration initialDelay = const Duration(milliseconds: 250)}) async {
    var attempt = 0;
    var delay = initialDelay;
    while (true) {
      try {
        return await fn();
      } catch (e) {
        attempt++;
        if (attempt > retries) {
          DebugLogService().network('MusicService', 'Retry exhausted after $attempt attempts: $e');
          return null;
        }
        await Future.delayed(delay);
        delay *= 2;
      }
    }
  }

  // ---------- Song Data ----------

  // Curated tracks (static list)
  final List<SongModel> _curatedTracks = [
    SongModel(
      id: 'L215z9C4Zd8',
      title: 'Dilaw',
      artist: 'Maki',
      thumbnailUrl: 'https://i.ytimg.com/vi/L215z9C4Zd8/hqdefault.jpg',
      duration: const Duration(minutes: 3, seconds: 12),
    ),
    SongModel(
      id: 'vPAmIya47dQ',
      title: 'Babaero',
      artist: 'Hev Abi',
      thumbnailUrl: 'https://i.ytimg.com/vi/vPAmIya47dQ/hqdefault.jpg',
      duration: const Duration(minutes: 3, seconds: 35),
    ),
    // Add other curated tracks as needed (truncated for brevity)
  ];

  List<SongModel> get curatedTracks => List.unmodifiable(_curatedTracks);

  // Fresh release tracks
  final List<SongModel> _freshReleaseTracks = [
    SongModel(
      id: 'L215z9C4Zd8',
      title: 'Dilaw (Acoustic)',
      artist: 'Maki',
      thumbnailUrl: 'https://i.ytimg.com/vi/L215z9C4Zd8/hqdefault.jpg',
      duration: const Duration(minutes: 3, seconds: 12),
    ),
    SongModel(
      id: 'uIt9-k3Fc5M',
      title: 'Pantropiko',
      artist: 'BINI',
      thumbnailUrl: 'https://i.ytimg.com/vi/uIt9-k3Fc5M/hqdefault.jpg',
      duration: const Duration(minutes: 3, seconds: 44),
    ),
    // Additional fresh tracks can be added here.
  ];

  List<SongModel> get freshReleaseTracks => List.unmodifiable(_freshReleaseTracks);

  /// What is popular right now, from live searches (see [TrendingSongs]). A
  /// search that fails or takes too long is skipped; with none left the list
  /// is empty and Home leaves the row out. [search] is for tests.
  Future<List<SongModel>> getTrendingTracks({
    int limit = TrendingSongs.homeLimit,
    Future<List<SongModel>> Function(String query)? search,
  }) async {
    final find = search ?? searchSongs;
    Future<List<SongModel>> ask(String query) async {
      try {
        return await find(query).timeout(const Duration(seconds: 8));
      } catch (_) {
        return const <SongModel>[];
      }
    }

    final found = await Future.wait(TrendingSongs.queries.map(ask));
    return TrendingSongs.merge(found, limit: limit);
  }

  // ---------- Utility ----------
  SongModel _normalizeSong(SongModel song) {
    final artwork = song.thumbnailUrl.trim().isNotEmpty
        ? song.thumbnailUrl
        : (song.id.isNotEmpty ? 'https://i.ytimg.com/vi/${song.id}/hqdefault.jpg' : AppConstants.defaultArtUrl);
    return song.copyWith(thumbnailUrl: artwork);
  }

  // ---------- Search & Similar ----------
  Future<List<SongModel>> searchSongs(String query, {String? renderBaseUrl}) async {
    final effectiveRenderUrl = renderBaseUrl ?? AppConstants.defaultRenderUrl;
    // Web fallback via Render backend
    if (kIsWeb) {
      final results = await RenderBackendService().searchTracks(query, effectiveRenderUrl);
      if (results.isNotEmpty) return results.map(_normalizeSong).toList();
    }
    // Primary: YouTube Music InnerTube JSON search (avoids HTML scraping)
    try {
      final ytm = await (_searchClient ?? YtMusicNextClient.shared)
          .search(query, filter: SearchFilter.songs);
      final hits = ytm.songs.isNotEmpty ? ytm.songs : ytm.videos;
      if (hits.isNotEmpty) return hits.map(_normalizeSong).toList();
    } catch (_) {}
    // Secondary: Direct YouTube search (skip when rate-limited/blocked)
    if (!_httpClient.isAnonymousRateLimited &&
        _monitor.state != YoutubeAccess.blocked) {
      try {
        final searchList = await yt.search.search(query);
        final songs = <SongModel>[];
        for (final item in searchList) {
          if (item.duration != null && item.duration!.inSeconds > 0) {
            songs.add(SongModel(
              id: item.id.value,
              title: item.title,
              artist: item.author,
              thumbnailUrl: item.thumbnails.highResUrl,
              duration: item.duration ?? Duration.zero,
            ));
          }
        }
        if (songs.isNotEmpty) return songs.map(_normalizeSong).toList();
      } catch (e) {
        _monitor.checkError('YouTube search', e);
        // Reset client on error while keeping rate-limit cooldown state
        _resetYoutubeClient();
      }
    }
    // Render fallback
    final fallback = await RenderBackendService().searchTracks(query, effectiveRenderUrl);
    if (fallback.isNotEmpty) return fallback.map(_normalizeSong).toList();
    // Local curated fallback
    return _curatedTracks
        .where((s) => s.title.toLowerCase().contains(query.toLowerCase()) || s.artist.toLowerCase().contains(query.toLowerCase()))
        .map(_normalizeSong)
        .toList();
  }

  /// The video behind [songId]: its description and dates (for the year a
  /// song came out).
  Future<Video> videoDetails(String songId) =>
      yt.videos.get(VideoId(songId)).timeout(const Duration(seconds: 12));

  Future<List<SimilarRecommendation>> fetchSimilarSongs(String seedId) async {
    // 1️⃣ Spotify stub (ignored)
    try {
      final token = await _storageService.getSpotifyAccessToken();
      if (token != null && token.isNotEmpty) {
        // TODO: real Spotify call.
      }
    } catch (_) {}
    // 2️⃣ Obtain seed video info
    String seedTitle = '';
    String seedArtist = '';
    try {
      final seedVideo = await yt.videos.get(VideoId(seedId));
      seedTitle = seedVideo.title;
      seedArtist = seedVideo.author;
    } catch (_) {}
    // 3️⃣ Related videos
    final seenIds = <String>{};
    final recommendations = <SimilarRecommendation>[];
    try {
      final video = await yt.videos.get(VideoId(seedId));
      final related = await yt.videos.getRelatedVideos(video);
      final relatedList = related?.take(15) ?? [];
      for (final v in relatedList) {
        final videoId = v.id.value;
        if (videoId == seedId) continue;
        if (seenIds.add(videoId)) {
          final song = SongModel(
            id: videoId,
            title: v.title,
            artist: v.author,
            thumbnailUrl: v.thumbnails.highResUrl,
            duration: v.duration ?? Duration.zero,
          );
          recommendations.add(SimilarRecommendation(song: _normalizeSong(song), reason: 'YouTube related'));
        }
      }
    } catch (_) {}
    // 4️⃣ Search fallback using title/artist
    if (recommendations.length < 8 && seedTitle.isNotEmpty) {
      try {
        final searchQuery = "$seedTitle $seedArtist";
        final searchList = await yt.search.search(searchQuery);
        for (final item in searchList) {
          if (item.duration != null && item.duration!.inSeconds > 0 && seenIds.add(item.id.value)) {
            final song = SongModel(
              id: item.id.value,
              title: item.title,
              artist: item.author,
              thumbnailUrl: item.thumbnails.highResUrl,
              duration: item.duration ?? Duration.zero,
            );
            recommendations.add(SimilarRecommendation(song: _normalizeSong(song), reason: 'YouTube search'));
            if (recommendations.length >= 10) break;
          }
        }
      } catch (_) {}
    }
    // 5️⃣ Curated fallback
    if (recommendations.length < 8) {
      final additional = _curatedTracks
          .where((s) => s.id != seedId)
          .take(8 - recommendations.length)
          .map((s) => SimilarRecommendation(song: s, reason: 'Curated similar'));
      recommendations.addAll(additional);
    }
    // Shuffle for variety
    recommendations.shuffle();
    return recommendations.take(10).toList();
  }

  // ---------- Stream Resolution ----------
  /// Lookups that are running right now, by video id. A second request for the
  /// same song joins the first instead of repeating the network work, so a
  /// preload that is still running is not duplicated when the song is played.
  final Map<String, Future<List<StreamCandidate>>> _resolving = {};
  final Map<String, Future<List<String>>> _resolvingUrls = {};

  /// Resolves tagged stream candidates (with client + full-length metadata),
  /// full-length streams ordered before capped `c=ANDROID` / adaptive URLs.
  Future<List<StreamCandidate>> resolveStreamCandidates(
    String videoId, {
    String? renderBaseUrl,
    String? title,
    String? artist,
    Duration? duration,
    bool allowAlternate = true,
    bool allowProbeWhenRateLimited = false,
    bool bypassCache = false,
    SolverPriority priority = SolverPriority.playback,
  }) {
    if (!bypassCache) {
      final running = _resolving[videoId];
      if (running != null) return running;
    }
    final lookup = _resolveUncached(
      videoId,
      renderBaseUrl: renderBaseUrl,
      title: title,
      artist: artist,
      duration: duration,
      allowAlternate: allowAlternate,
      allowProbeWhenRateLimited: allowProbeWhenRateLimited,
      bypassCache: bypassCache,
      priority: priority,
    ).whenComplete(() {
      if (!bypassCache) {
        _resolving.remove(videoId);
      }
    });
    if (!bypassCache) {
      _resolving[videoId] = lookup;
    }
    return lookup;
  }

  Future<List<String>> resolveAudioStreamCandidates(
    String videoId, {
    String? renderBaseUrl,
    String? title,
    String? artist,
    Duration? duration,
    bool allowAlternate = true,
    bool allowProbeWhenRateLimited = false,
    bool bypassCache = false,
    SolverPriority priority = SolverPriority.playback,
  }) {
    if (!bypassCache) {
      final running = _resolvingUrls[videoId];
      if (running != null) return running;
    }
    final lookup = resolveStreamCandidates(
      videoId,
      renderBaseUrl: renderBaseUrl,
      title: title,
      artist: artist,
      duration: duration,
      allowAlternate: allowAlternate,
      allowProbeWhenRateLimited: allowProbeWhenRateLimited,
      bypassCache: bypassCache,
      priority: priority,
    ).then((tagged) => [for (final c in tagged) c.url]).whenComplete(() {
      // Block body so whenComplete does not return remove()'s own Future.
      if (!bypassCache) {
        _resolvingUrls.remove(videoId);
      }
    });
    if (!bypassCache) {
      _resolvingUrls[videoId] = lookup;
    }
    return lookup;
  }

  /// Queries `WEB_REMIX` directly for a full-length progressive (`itag 18`)
  /// stream, bypassing `_streamCache` (used to upgrade a capped playback stream).
  Future<StreamCandidate?> resolveFullLengthCandidate(
    String videoId, {
    SolverPriority priority = SolverPriority.playback,
  }) async {
    if (kIsWeb) return null;
    if (_youtubeFactory != null && _webRemixOverride == null) return null;
    final remix = await webRemixClient.resolve(videoId, priority: priority);
    if (remix.muxed.isEmpty) return null;
    final ordered = StreamQuality.playOrder<WebRemixStream>(
      openable: remix.muxed,
      soundOnly: const [],
      quality: await _quality(),
      bitsPerSecond: (s) => s.bitrate,
    );
    if (ordered.isEmpty) return null;
    final best = ordered.first;
    final full = StreamCandidate(
      url: best.url.toString(),
      client: 'WEB_REMIX itag ${best.tag}',
      isFullLength: true,
      spec: best.toSpec(source: 'Direct'),
    );
    final existing = _streamCache[videoId];
    final updated = <StreamCandidate>[
      full,
      if (existing != null)
        ...existing.candidates.where((c) => c.url != full.url),
    ];
    _streamCache[videoId] = _StreamCacheEntry(
      List.unmodifiable(updated),
      DateTime.now().add(const Duration(hours: 4)),
    );
    return full;
  }

  Future<List<StreamCandidate>> _resolveUncached(
    String videoId, {
    String? renderBaseUrl,
    String? title,
    String? artist,
    Duration? duration,
    bool allowAlternate = true,
    bool allowProbeWhenRateLimited = false,
    bool bypassCache = false,
    SolverPriority priority = SolverPriority.playback,
  }) async {
    final effectiveRenderUrl = renderBaseUrl ?? AppConstants.defaultRenderUrl;
    final candidates = <StreamCandidate>[];
    // Tier 0: Local cache
    if (!bypassCache) {
      final localPath = await StorageService().getLocalCachedPath(videoId);
      if (localPath != null) {
        final localSpec = await StorageService().resolveLocalStreamSpec(
          videoId,
          duration: duration,
        );
        return [
          StreamCandidate(
            url: 'file://$localPath',
            client: 'LOCAL',
            isFullLength: true,
            spec: localSpec,
          ),
        ];
      }
      // Tier 0.5: In‑memory cache
      final cached = _streamCache[videoId];
      if (cached != null && cached.isValid && cached.candidates.isNotEmpty) {
        return cached.candidates;
      }
    }
    // Tier 1: Web via Render proxy
    if (kIsWeb) {
      final proxy = await RenderBackendService().getStreamUrl(videoId, effectiveRenderUrl);
      if (proxy != null) {
        candidates.add(
          StreamCandidate(url: proxy, client: 'RENDER', isFullLength: true),
        );
      }
      return candidates;
    }
    // Tier 2: Direct YouTubeExplode / WEB_REMIX
    candidates.addAll(
      await _direct(
        videoId,
        bypassCooldown: allowProbeWhenRateLimited,
        priority: priority,
      ),
    );
    final directBlock = _lastDirectBlocks[videoId];
    final ageRestricted = _failures[videoId]?.kind == StreamFailureKind.ageRestricted;

    // Tier 2.4: Signed-in listener fallback.
    // - Age-restricted songs use [accountHeaders].
    // - Rate-limited or blocked direct lookups use [fallbackAccountHeaders].
    if (candidates.isEmpty && ageRestricted) {
      candidates.addAll(
        await _viaAccount(
          videoId,
          headerProvider: accountHeaders,
          reason: 'age-restricted',
          priority: priority,
        ),
      );
    } else if (candidates.isEmpty && directBlock != null) {
      candidates.addAll(
        await _viaAccount(
          videoId,
          headerProvider: fallbackAccountHeaders,
          reason: directBlock.title,
          priority: priority,
        ),
      );
    }

    // Tier 2.5: the song needs a sign-in (age-restricted) or is unavailable:
    // look for another upload of the same recording. Skip when YouTube is
    // blocking/rate-limiting requests so we do not amplify the block.
    if (allowAlternate &&
        candidates.isEmpty &&
        directBlock == null &&
        _failures.containsKey(videoId) &&
        title != null &&
        title.trim().isNotEmpty) {
      final original = SongModel(
        id: videoId,
        title: title,
        artist: artist ?? '',
        thumbnailUrl: '',
        duration: duration ?? Duration.zero,
      );
      final found = await _findAlternate(original);
      if (found != null) {
        // The failure stays on record: it says why the other upload plays.
        _alternates[videoId] = found.song;
        candidates.addAll([
          for (final u in found.urls) StreamCandidate.infer(u),
        ]);
        DebugLogService().network('MusicService', '$videoId cannot be streamed; playing ${found.song.id} instead');
      }
    }
    // An age check stops every other route too: do not spend a minute on them.
    if (candidates.isEmpty && ageRestricted) {
      return candidates;
    }
    // Tier 3: Invidious mirrors
    if (candidates.isEmpty) {
      const mirrors = ['https://inv.nadeko.net', 'https://invidious.f5.si', 'https://vid.puffyan.us'];
      for (final mirror in mirrors) {
        try {
          final res = await _withRetries<http.Response>(
              () => http.get(Uri.parse('$mirror/api/v1/videos/$videoId')).timeout(const Duration(milliseconds: 2500)),
              retries: 0);
          if (res != null && res.statusCode == 200) {
            final data = jsonDecode(res.body) as Map<String, dynamic>;
            final adaptive = (data['adaptiveFormats'] as List<dynamic>? ?? []);
            final audio = adaptive.where((f) => (f['type'] as String? ?? '').startsWith('audio/')).toList();
            if (audio.isNotEmpty) {
              final itag140 = audio.where((f) => f['itag'] == 140).firstOrNull;
              final chosen = itag140 ?? audio.first;
              final url = chosen['url'] as String?;
              if (url != null && url.isNotEmpty) {
                candidates.add(
                  StreamCandidate(
                    url: url,
                    client: 'INVIDIOUS',
                    isFullLength: false,
                  ),
                );
                break;
              }
            }
          }
        } catch (_) {}
      }
    }
    // Tier 4: Render cloud fallback
    if (candidates.isEmpty) {
      try {
        final fallback = await _withRetries<String?>(
            () => RenderBackendService().getStreamUrl(videoId, effectiveRenderUrl), retries: 0);
        if (fallback != null) {
          candidates.add(
            StreamCandidate(
              url: fallback,
              client: 'RENDER',
              isFullLength: true,
            ),
          );
        }
      } catch (e, st) {
        DebugLogService().error('MusicService', 'Render fallback failed for $videoId', error: e, stackTrace: st);
      }
    }
    // Tier 5: Self‑healing search fallback (disabled when YouTube is blocking us)
    final isBlocked = directBlock != null ||
        _monitor.state == YoutubeAccess.blocked ||
        _httpClient.isAnonymousRateLimited;
    if (candidates.isEmpty && !isBlocked && title != null && title.trim().isNotEmpty) {
      try {
        final query = '$title ${artist ?? ''}'.trim();
        final altResults = await searchSongs(query);
        var tried = 0;
        for (final alt in altResults) {
          if (alt.id != videoId && alt.id.isNotEmpty) {
            if (tried >= 3) break;
            tried++;
            final altCandidates = await resolveStreamCandidates(
              alt.id,
              renderBaseUrl: effectiveRenderUrl,
              allowAlternate: false,
              bypassCache: bypassCache,
              priority: priority,
            );
            if (altCandidates.isNotEmpty) {
              candidates.addAll(altCandidates);
              break;
            }
          }
        }
      } catch (e, st) {
        DebugLogService().error('MusicService', 'Self‑healing failed for $videoId', error: e, stackTrace: st);
      }
    }
    // Default: order full-length candidates ahead of capped URLs for instant,
    // uninterrupted playback. When the listener explicitly turns on "Prefer
    // pure audio streams", keep WEB_REMIX audio-only candidates ahead of muxed
    // itag 18 (PlayerProvider hot-swaps to full-length if an adaptive stream
    // ever hits a mid-stream cap).
    final preferPure = await _storageService.getPreferPureAudio();
    final ordered = preferPure
        ? [
            for (final c in candidates)
              if (c.isFullLength || c.isWebRemix) c,
            for (final c in candidates)
              if (!c.isFullLength && !c.isWebRemix) c,
          ]
        : [
            for (final c in candidates)
              if (c.isFullLength) c,
            for (final c in candidates)
              if (!c.isFullLength) c,
          ];
    // Cache result
    if (ordered.isNotEmpty) {
      if (!_alternates.containsKey(videoId)) _failures.remove(videoId);
      _lastDirectBlocks.remove(videoId);
      DebugLogService().network(
        'MusicService',
        'Stream lookup for $videoId via ${ordered.first.client} '
        '(${ordered.first.isFullLength ? 'full-length' : 'capped'}, ${ordered.length} candidates)',
      );
      _streamCache[videoId] = _StreamCacheEntry(
        List.unmodifiable(ordered),
        DateTime.now().add(const Duration(hours: 4)),
      );
      if (_streamCache.length > 50) _streamCache.remove(_streamCache.keys.first);
    }
    return ordered;
  }

  /// The stream addresses of one video from the direct lookup, best first.
  /// Empty when there are none. A video YouTube refuses to stream is noted in
  /// [failureFor] and not asked for again.
  Future<List<StreamCandidate>> _direct(
    String videoId, {
    bool bypassCooldown = false,
    SolverPriority priority = SolverPriority.playback,
  }) async {
    _lastDirectBlocks.remove(videoId);
    if (!bypassCooldown && _httpClient.isAnonymousRateLimited) {
      _lastDirectBlocks[videoId] = YoutubeBlockKind.rateLimited;
      DebugLogService().network(
        'MusicService',
        'Skipping direct lookup for $videoId (rate-limit cooldown active)',
      );
      return const [];
    }
    if (bypassCooldown) {
      _httpClient.allowOneFreshAnonymousProbe();
    }
    final hook = directResolveForTesting;
    if (hook != null) {
      try {
        final urls = await hook(videoId);
        if (urls.isNotEmpty) {
          _lastDirectBlocks.remove(videoId);
          _monitor.recordSuccess('Stream lookup');
        }
        return [for (final u in urls) StreamCandidate.infer(u)];
      } on VideoUnplayableException catch (e) {
        final block = _monitor.checkError('Stream lookup', e);
        if (block != null) {
          _lastDirectBlocks[videoId] = block;
          return const [];
        }
        _failures[videoId] = StreamFailure.fromMessage(e.message);
        return const [];
      } catch (e) {
        final block = _monitor.checkError('Stream lookup', e);
        if (block != null) {
          _lastDirectBlocks[videoId] = block;
          if (block == YoutubeBlockKind.rateLimited) {
            _httpClient.armAnonymousCooldown();
          }
          return const [];
        }
        rethrow;
      }
    }

    bool isFinalError(Object error) =>
        error is VideoUnplayableException ||
        error is ArgumentError ||
        BlockDetector.fromError(error) != null;

    // Prefer WEB_REMIX + on-device EJS when available: progressive muxed
    // streams (itag 18) play and seek end-to-end without the adaptive 403 cutoff.
    if (_youtubeFactory == null || _webRemixOverride != null) {
      final remix = await webRemixClient.resolve(
        videoId,
        bypassCooldown: bypassCooldown,
        priority: priority,
      );
      if (remix.block != null) {
        _lastDirectBlocks[videoId] = remix.block!;
        if (remix.block == YoutubeBlockKind.rateLimited) {
          _httpClient.armAnonymousCooldown();
        }
        return const [];
      }
      if (remix.isAgeRestricted) {
        _failures[videoId] = StreamFailure(
          StreamFailureKind.ageRestricted,
          remix.reason ?? 'Age-restricted on YouTube Music',
        );
        return const [];
      }
      final preferPure = await _storageService.getPreferPureAudio();
      final codecPref = await _storageService.getPreferredAudioCodec();
      final orderedRemix = StreamQuality.playOrder<WebRemixStream>(
        openable: remix.muxed,
        soundOnly: remix.audioOnly,
        quality: await _quality(),
        bitsPerSecond: (s) => s.bitrate,
        preferPureAudio: preferPure,
        isPreferredCodec: (s) =>
            codecPref == AudioCodecPreference.aac ? !s.isOpus : s.isOpus,
      );
      if (orderedRemix.isNotEmpty) {
        _lastDirectBlocks.remove(videoId);
        _monitor.recordSuccess('Stream lookup');
        return [
          for (final s in orderedRemix)
            StreamCandidate(
              url: s.url.toString(),
              client: s.isFullLength
                  ? 'WEB_REMIX itag ${s.tag}'
                  : 'WEB_REMIX itag ${s.tag} (adaptive)',
              isFullLength: s.isFullLength,
              spec: s.toSpec(source: 'Direct'),
            ),
        ];
      }
    }

    final out = <StreamCandidate>[];
    var delay = const Duration(milliseconds: 250);
    StreamManifest? manifest;
    for (var attempt = 0; attempt <= 1; attempt++) {
      try {
        // Explicit ytClients prevents youtube_explode_dart from recursing into
        // a second WatchPage client on 429; fast skips the watch page first.
        manifest = attempt == 0
            ? await fastThenFull<StreamManifest>(
                fast: () => yt.videos.streamsClient.getManifest(
                  videoId,
                  ytClients: [YoutubeApiClient.androidSdkless],
                  requireWatchPage: false,
                ),
                full: () {
                  if (!bypassCooldown && _httpClient.isAnonymousRateLimited) {
                    throw RequestLimitExceededException(
                      'Skipped fallback WatchPage lookup during rate-limit cooldown.',
                    );
                  }
                  return yt.videos.streamsClient.getManifest(
                    videoId,
                    ytClients: [YoutubeApiClient.ios],
                    requireWatchPage: false,
                  );
                },
                fastLimit: const Duration(seconds: 6),
                isFinal: isFinalError,
              )
            : await yt.videos.streamsClient.getManifest(
                videoId,
                ytClients: [YoutubeApiClient.androidSdkless],
                requireWatchPage: false,
              );
        _lastDirectBlocks.remove(videoId);
        _monitor.recordSuccess('Stream lookup');
        break;
      } on VideoUnplayableException catch (e, st) {
        // A bot check is YouTube turning this connection away, not the song
        // being unplayable: it is reported as a block and not remembered.
        final block = _monitor.checkError('Stream lookup', e);
        if (block != null) {
          _lastDirectBlocks[videoId] = block;
          return out;
        }
        // Asking again changes nothing.
        _failures[videoId] = StreamFailure.fromMessage(e.message);
        DebugLogService().error('MusicService', 'Direct manifest refused for $videoId', error: e, stackTrace: st);
        return out;
      } on ArgumentError catch (e, st) {
        DebugLogService().error('MusicService', 'Direct manifest failed for $videoId', error: e, stackTrace: st);
        return out;
      } catch (e, st) {
        // Stop immediately on rate-limit / 403 / bot-check blocks so we never
        // deepen an IP block with back-to-back retries.
        final block = _monitor.checkError('Stream lookup', e);
        if (block != null) {
          _lastDirectBlocks[videoId] = block;
          if (block == YoutubeBlockKind.rateLimited) {
            _httpClient.armAnonymousCooldown();
          }
          return out;
        }
        if (attempt == 1) {
          DebugLogService().error('MusicService', 'Direct manifest failed for $videoId', error: e, stackTrace: st);
          return out;
        }
        await Future.delayed(delay);
        delay *= 2;
      }
    }
    if (manifest == null) return out;
    final quality = await _quality();
    // The stream the player can open at once goes first. Sound-only streams
    // answer the player's plain request with HTTP 403 and it retries each for
    // seconds before trying the next, which is what made Next slow.
    final preferPure = await _storageService.getPreferPureAudio();
    final codecPref = await _storageService.getPreferredAudioCodec();
    final ordered = StreamQuality.playOrder<StreamInfo>(
      openable: manifest.muxed,
      soundOnly: manifest.audioOnly,
      quality: quality,
      bitsPerSecond: (s) => s.bitrate.bitsPerSecond,
      preferPureAudio: preferPure,
      isPreferredCodec: (s) {
        final isOpus =
            s.codec.subtype.toLowerCase().contains('webm') ||
            s.codec.toString().toLowerCase().contains('opus') ||
            const {249, 250, 251, 774}.contains(s.tag);
        return codecPref == AudioCodecPreference.aac ? !isOpus : isOpus;
      },
    );
    for (final s in ordered) {
      final url = s.url.toString();
      final uri = Uri.tryParse(url);
      final clientParam = uri?.queryParameters['c']?.toUpperCase() ?? 'ANDROID';
      out.add(
        StreamCandidate(
          url: url,
          client: '$clientParam itag ${s.tag}',
          // Mobile adaptive/androidSdkless/iOS clients are capped around ~1 MB.
          isFullLength: false,
          spec: AudioStreamSpec.fromItagAndMime(
            itag: s.tag,
            mimeType: s.codec.toString(),
            bitrateBps: s.bitrate.bitsPerSecond,
            isAudioOnly: s is AudioOnlyStreamInfo,
            source: 'Direct',
            fileSizeBytes: s.size.totalBytes,
          ),
        ),
      );
    }
    return out;
  }

  /// The streams of [videoId] asked for as the signed-in listener, or none when
  /// they are signed out, have not allowed it, or YouTube still refuses. Never throws.
  Future<List<StreamCandidate>> _viaAccount(
    String videoId, {
    Future<Map<String, String>?> Function()? headerProvider,
    String reason = 'age-restricted',
    SolverPriority priority = SolverPriority.playback,
  }) async {
    final hook = accountResolveForTesting;
    try {
      final List<StreamCandidate> candidates;
      if (hook != null) {
        if (headerProvider != null) {
          final headers = await headerProvider();
          if (headers == null || headers.isEmpty) return const [];
        }
        final urls = await hook(videoId);
        candidates = [for (final u in urls) StreamCandidate.infer(u)];
        if (candidates.isNotEmpty && reason != 'age-restricted') {
          _lastDirectBlocks.remove(videoId);
          _monitor.recordSuccess('Stream lookup');
        }
      } else {
        final headers = await headerProvider?.call();
        if (headers == null || headers.isEmpty) return const [];
        candidates = await _asAccount(videoId, headers, priority: priority);
      }
      if (candidates.isNotEmpty) {
        // The song is playable after all: it is no longer on record as refused.
        _failures.remove(videoId);
        final why = reason == 'age-restricted'
            ? 'is age-restricted'
            : 'direct lookup was blocked ($reason)';
        DebugLogService().network('MusicService', '$videoId $why; playing it with your YouTube account');
      }
      return candidates;
    } catch (e) {
      _monitor.checkError('Stream lookup', e);
      DebugLogService().network('MusicService', 'Your account could not open $videoId either: $e');
      return const [];
    }
  }

  Future<List<StreamCandidate>> _asAccount(
    String videoId,
    Map<String, String> headers, {
    SolverPriority priority = SolverPriority.playback,
  }) async {
    if (_httpClient.isAccountRateLimited) return const [];
    if (_youtubeFactory == null || _webRemixOverride != null) {
      final remix = await webRemixClient.resolve(
        videoId,
        bypassCooldown: true,
        authHeaders: headers,
        priority: priority,
      );
      if (!remix.isEmpty) {
        _lastDirectBlocks.remove(videoId);
        _monitor.recordSuccess('Stream lookup');
        final preferPure = await _storageService.getPreferPureAudio();
        final codecPref = await _storageService.getPreferredAudioCodec();
        final orderedRemix = StreamQuality.playOrder<WebRemixStream>(
          openable: remix.muxed,
          soundOnly: remix.audioOnly,
          quality: await _quality(),
          bitsPerSecond: (s) => s.bitrate,
          preferPureAudio: preferPure,
          isPreferredCodec: (s) =>
              codecPref == AudioCodecPreference.aac ? !s.isOpus : s.isOpus,
        );
        if (orderedRemix.isNotEmpty) {
          return [
            for (final s in orderedRemix)
              StreamCandidate(
                url: s.url.toString(),
                client: s.isFullLength
                    ? 'WEB_REMIX (auth) itag ${s.tag}'
                    : 'WEB_REMIX (auth) itag ${s.tag} (adaptive)',
                isFullLength: s.isFullLength,
                spec: s.toSpec(source: 'Account'),
              ),
          ];
        }
      }
    }
    // The TV player opens restricted and rate-limited streams for an account.
    // Its request carries the listener's sign-in, so no watch page is fetched.
    final base = YoutubeApiClient.tv;
    final client = YoutubeApiClient(base.payload, base.apiUrl, headers: {...base.headers, ...headers, 'Origin': 'https://www.youtube.com'});
    final manifest = await yt.videos.streamsClient.getManifest(videoId, ytClients: [client], requireWatchPage: false);
    _lastDirectBlocks.remove(videoId);
    _monitor.recordSuccess('Stream lookup');
    final ordered = StreamQuality.playOrder<StreamInfo>(
      openable: manifest.muxed,
      soundOnly: manifest.audioOnly,
      quality: await _quality(),
      bitsPerSecond: (s) => s.bitrate.bitsPerSecond,
    );
    return [
      for (final s in ordered)
        StreamCandidate(
          url: s.url.toString(),
          client: 'TV itag ${s.tag}',
          isFullLength: s is MuxedStreamInfo,
        ),
    ];
  }

  /// A fresh direct lookup of one video, skipping the addresses kept for reuse.
  /// For the debug checks: it shows what the service says right now.
  Future<List<String>> lookupFresh(String videoId) async {
    final cands = await _direct(videoId, bypassCooldown: true);
    return [for (final c in cands) c.url];
  }

  /// Tagged fresh direct lookup, skipping the in-memory cache.
  Future<List<StreamCandidate>> lookupFreshCandidates(
    String videoId, {
    SolverPriority priority = SolverPriority.playback,
  }) => _direct(videoId, bypassCooldown: true, priority: priority);

  /// The saved Stream quality for the active connection (mobile data vs Wi-Fi).
  Future<String> _quality() async {
    try {
      final kind = await NetworkType.current();
      if (kind == NetworkKind.cellular) {
        return StreamQuality.normalise(
          await StorageService().getMobileAudioQuality(),
        );
      }
      return StreamQuality.normalise(await StorageService().getAudioQuality());
    } catch (_) {
      return StreamQuality.high;
    }
  }

  /// Forgets the stream addresses kept for reuse, so the next play asks again.
  /// Used when the Stream quality setting changes.
  void forgetStreams() => _streamCache.clear();

  /// Evicts cached stream addresses for a single [videoId] (e.g. when a cached
  /// URL expires or fails mid-stream).
  void forgetStream(String videoId) => _streamCache.remove(videoId);

  /// Another upload of [original] that can be streamed, from the service's video
  /// and song searches, then a plain search.
  Future<({SongModel song, List<String> urls})?> _findAlternate(SongModel original) {
    final finder = AlternateFinder(
      search: alternateSearchForTesting ?? _searchForAlternates,
      resolve: (id) async => [for (final c in await _direct(id)) c.url],
    );
    return finder
        .find(original, skip: {for (final id in _failures.keys) id})
        .timeout(const Duration(seconds: 20), onTimeout: () => null);
  }

  Future<List<SongModel>> _searchForAlternates(String query) async {
    final found = <SongModel>[];
    try {
      final r = await YtMusicNextClient.shared.search(query, filter: SearchFilter.videos);
      found.addAll(r.videos);
    } catch (_) {}
    try {
      final r = await YtMusicNextClient.shared.search(query, filter: SearchFilter.songs);
      found.addAll(r.songs);
    } catch (_) {}
    if (found.isEmpty) {
      try {
        final list = await yt.search.search(query);
        for (final item in list) {
          final length = item.duration;
          if (length == null || length.inSeconds <= 0) continue;
          found.add(SongModel(
            id: item.id.value,
            title: item.title,
            artist: item.author,
            thumbnailUrl: item.thumbnails.highResUrl,
            duration: length,
          ));
        }
      } catch (_) {}
    }
    return found;
  }

  /// Fast-start candidate tagged with client + full-length metadata.
  Future<StreamCandidate?> getFastStartStreamCandidate(
    String videoId, {
    String? renderBaseUrl,
    String? title,
    String? artist,
  }) async {
    final local = await StorageService().getLocalCachedPath(videoId);
    if (local != null) {
      final localSpec = await StorageService().resolveLocalStreamSpec(videoId);
      return StreamCandidate(
        url: 'file://$local',
        client: 'LOCAL',
        isFullLength: true,
        spec: localSpec,
      );
    }
    final cached = _streamCache[videoId];
    if (cached != null && cached.isValid && cached.candidates.isNotEmpty) {
      return cached.candidates.first;
    }
    if (kIsWeb) {
      final proxy = await RenderBackendService().getStreamUrl(
        videoId,
        renderBaseUrl ?? AppConstants.defaultRenderUrl,
      );
      if (proxy != null) {
        return StreamCandidate(
          url: proxy,
          client: 'RENDER',
          isFullLength: true,
        );
      }
    }
    final running = _resolving[videoId];
    if (running != null) {
      try {
        final joined = await running.timeout(const Duration(milliseconds: 1500));
        if (joined.isNotEmpty) return joined.first;
      } catch (_) {}
    }
    return null;
  }

  Future<String?> getFastStartCandidate(String videoId, {String? renderBaseUrl, String? title, String? artist}) async {
    final candidate = await getFastStartStreamCandidate(
      videoId,
      renderBaseUrl: renderBaseUrl,
      title: title,
      artist: artist,
    );
    return candidate?.url;
  }

  Future<String?> resolveAudioStreamUrl(String videoId, {String? renderBaseUrl}) async {
    final candidates = await resolveAudioStreamCandidates(videoId, renderBaseUrl: renderBaseUrl);
    if (candidates.isNotEmpty) return candidates.first;
    DebugLogService().error('MusicService', 'All stream tiers exhausted for $videoId');
    return null;
  }

  // ---------- Queue ----------
  /// Keeps the first occurrence of each song ID, skips songs without an ID,
  /// and stops at [limit] when given.
  @visibleForTesting
  static List<SongModel> dedupeTracks(Iterable<SongModel> tracks, {int? limit}) {
    final seen = <String>{};
    final unique = <SongModel>[];
    for (final track in tracks) {
      if (track.id.isEmpty || !seen.add(track.id)) continue;
      unique.add(track);
      if (limit != null && unique.length >= limit) break;
    }
    return unique;
  }

  Future<QueueResult> fetchInitialQueue(String query, {int desiredCount = 50}) async {
    // First, perform a normal search to get the seed track (the first result).
    final firstPage = await searchSongs(query);
    List<SongModel> baseTracks = [];
    if (firstPage.isNotEmpty) {
      // Use the first result as a seed for similarity.
      final seedId = firstPage.first.id;
      // Fetch similar songs based on the seed video.
      final similar = await fetchSimilarSongs(seedId);
      // Combine similar recommendations with the original search results.
      baseTracks = List<SongModel>.from(similar.map((r) => r.song))
          ..addAll(firstPage);
    } else {
      // No results – fall back to curated tracks.
      baseTracks = List<SongModel>.from(_curatedTracks);
    }
    // Drop repeats and trim to the requested size. Never pad by repeating
    // tracks: a short queue is better than the same song twice.
    final tracks = dedupeTracks(baseTracks, limit: desiredCount);
    final token = tracks.isNotEmpty ? 'mock-token-${DateTime.now().millisecondsSinceEpoch}' : null;
    return QueueResult(tracks: tracks, continuationToken: token);
  }

  void dispose() {
    _streamCache.clear();
    _yt?.close();
    _yt = null;
    _ytHttp = null;
  }
}
