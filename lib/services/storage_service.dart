import 'network_kind.dart';
import '../models/listening_habits.dart';
import '../models/lyrics_result.dart';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:youtube_explode_dart/youtube_explode_dart.dart';
import '../models/onboarding_profile.dart';
import '../models/artist_suggestion.dart';
import '../models/audio_stream_spec.dart';
import '../models/blocked_content.dart';
import '../models/followed_artist.dart';
import '../models/listening_stats.dart';
import '../models/play_counts.dart';
import '../models/playback_snapshot.dart';
import '../models/song_model.dart';
import '../models/year_wrapped.dart';
import '../models/playlist_model.dart';
import '../utils/constants.dart';
import 'debug_log_service.dart';
import 'download_failure.dart';
import 'download_stats.dart';
import 'library_sort.dart';
import 'manifest_cache.dart';
import 'music_service.dart';
import 'home_layout.dart';
import 'rate_aware_youtube_http_client.dart';
import 'skip_memory.dart';
import 'sleep_timer_rules.dart';
import 'song_fade_rules.dart';
import 'stream_quality.dart';
import 'web_remix_player_client.dart';
import 'youtube_access.dart';
import 'youtube_ejs_solver.dart';
import 'youtube_stream_fetcher.dart';

/// How saving one stream went (see [StorageService.saveStreamResumably]).
enum ResumableOutcome {
  /// All of it is on the phone.
  saved,

  /// Part of it is kept for the next try to carry on from.
  kept,

  /// Nothing was kept.
  failed,
}

class StorageService {
  static final StorageService _instance = StorageService._internal();
  factory StorageService() => _instance;
  StorageService._internal();

  SharedPreferences? _prefs;
  Future<SharedPreferences> get prefs async =>
      _prefs ??= await SharedPreferences.getInstance();

  final Set<String> _knownLocalCacheIds = {};
  bool _cacheIndexed = false;

  /// Bumped whenever recent searches are wiped from Settings so a live Search
  /// tab drops its in-memory copy immediately.
  final ValueNotifier<int> recentSearchesRevision = ValueNotifier<int>(0);

  /// Whether [songId] is known from disk cache / downloads without extra I/O.
  bool hasKnownCachedAudio(String songId) =>
      _knownLocalCacheIds.contains(songId);

  /// Drops the cached SharedPreferences handle. This service is a singleton,
  /// so without a reset every test would keep reading the values an earlier
  /// test wrote, even after SharedPreferences.setMockInitialValues.
  @visibleForTesting
  WebRemixPlayerClient? webRemixClientForTesting;

  @visibleForTesting
  http.Client Function()? httpClientFactoryForTesting;

  @visibleForTesting
  bool allowExternalStreamLookup = true;

  @visibleForTesting
  void resetForTesting() {
    _prefs = null;
    _playbackSaveSeq = 0;
    _knownLocalCacheIds.clear();
    _cacheIndexed = false;
    webRemixClientForTesting = null;
    httpClientFactoryForTesting = null;
    allowExternalStreamLookup = true;
    _remixManifests.clear();
  }

  int _playbackSaveSeq = 0;
  final Set<String> _cachingTracks = {};

  /// Load Favorites
  Future<List<SongModel>> loadFavorites() async {
    final p = await prefs;
    final jsonStr = p.getString(AppConstants.keyFavorites);
    if (jsonStr == null || jsonStr.isEmpty) return [];

    try {
      final list = jsonDecode(jsonStr) as List<dynamic>;
      return list
          .map((e) => SongModel.fromMap(Map<String, dynamic>.from(e)))
          .toList();
    } catch (_) {
      return [];
    }
  }

  /// Save Favorites
  Future<void> saveFavorites(List<SongModel> favorites) async {
    final p = await prefs;
    final jsonStr = jsonEncode(favorites.map((s) => s.toMap()).toList());
    await p.setString(AppConstants.keyFavorites, jsonStr);
  }

  /// The playlist songs were last added to, for the one-tap "add" button.
  Future<String?> loadLastPlaylistId() async {
    final p = await prefs;
    return p.getString(AppConstants.keyLastPlaylistId);
  }

  Future<void> saveLastPlaylistId(String id) async {
    final p = await prefs;
    await p.setString(AppConstants.keyLastPlaylistId, id);
  }

  /// Load Playlists
  Future<List<PlaylistModel>> loadPlaylists() async {
    final p = await prefs;
    final jsonStr = p.getString(AppConstants.keyPlaylists);
    if (jsonStr == null || jsonStr.isEmpty) return [];

    try {
      final list = jsonDecode(jsonStr) as List<dynamic>;
      return list
          .map((e) => PlaylistModel.fromMap(Map<String, dynamic>.from(e)))
          .toList();
    } catch (_) {
      return [];
    }
  }

  /// Save Playlists
  Future<void> savePlaylists(List<PlaylistModel> playlists) async {
    final p = await prefs;
    final jsonStr = jsonEncode(playlists.map((pl) => pl.toMap()).toList());
    await p.setString(AppConstants.keyPlaylists, jsonStr);
  }

  /// Load Playback Queue
  Future<List<SongModel>> loadQueue() async {
    final p = await prefs;
    final jsonStr = p.getString(AppConstants.keyQueue);
    if (jsonStr == null || jsonStr.isEmpty) return [];
    try {
      final list = jsonDecode(jsonStr) as List<dynamic>;
      return list
          .map((e) => SongModel.fromMap(Map<String, dynamic>.from(e)))
          .toList();
    } catch (_) {
      return [];
    }
  }

  /// Save Playback Queue
  Future<void> saveQueue(List<SongModel> queue) async {
    final p = await prefs;
    final jsonStr = jsonEncode(queue.map((s) => s.toMap()).toList());
    await p.setString(AppConstants.keyQueue, jsonStr);
  }

  /// Load complete persisted playback snapshot, or null when none is saved.
  Future<PlaybackSnapshot?> loadPlaybackState() async {
    final p = await prefs;
    return PlaybackSnapshot.fromJson(p.getString(AppConstants.keyPlaybackState));
  }

  /// Persist the complete playback snapshot atomically; ignores stale writes
  /// that finish out of order.
  Future<void> savePlaybackState(PlaybackSnapshot snapshot) async {
    final seq = ++_playbackSaveSeq;
    final p = await prefs;
    if (seq != _playbackSaveSeq) return;
    final jsonStr = snapshot.toJson();
    if (seq != _playbackSaveSeq) return;
    await p.setString(AppConstants.keyPlaybackState, jsonStr);
  }

  Future<List<SongModel>> loadHistory() async {
    final p = await prefs;
    final jsonStr = p.getString(AppConstants.keyHistory);
    if (jsonStr == null || jsonStr.isEmpty) return [];

    try {
      final list = jsonDecode(jsonStr) as List<dynamic>;
      return list
          .map((e) => SongModel.fromMap(Map<String, dynamic>.from(e)))
          .toList();
    } catch (_) {
      return [];
    }
  }

  /// Save History
  Future<void> saveHistory(List<SongModel> history) async {
    final p = await prefs;
    final jsonStr = jsonEncode(history.map((s) => s.toMap()).toList());
    await p.setString(AppConstants.keyHistory, jsonStr);
  }

  /// When each song in the history was last played, as milliseconds since the
  /// epoch by song id. History saved before this existed has no entries.
  Future<Map<String, int>> loadHistoryPlayedAt() async {
    final p = await prefs;
    final raw = p.getString(AppConstants.keyHistoryPlayedAt);
    if (raw == null || raw.isEmpty) return {};
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return {};
      return {
        for (final e in decoded.entries)
          if (e.key is String && e.value is int)
            e.key as String: e.value as int,
      };
    } catch (_) {
      return {};
    }
  }

  Future<void> saveHistoryPlayedAt(Map<String, int> playedAt) async {
    final p = await prefs;
    await p.setString(AppConstants.keyHistoryPlayedAt, jsonEncode(playedAt));
  }

  /// The last row of community playlists: when it was fetched, for which
  /// taste, and the playlists. Null when none was saved or it is unreadable.
  Future<Map<String, Object?>?> loadCommunityCache() async {
    final p = await prefs;
    final raw = p.getString(AppConstants.keyCommunityCache);
    if (raw == null || raw.isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      return decoded is Map ? Map<String, Object?>.from(decoded) : null;
    } catch (_) {
      return null;
    }
  }

  Future<void> saveCommunityCache(Map<String, Object?> cache) async {
    final p = await prefs;
    await p.setString(AppConstants.keyCommunityCache, jsonEncode(cache));
  }

  /// The name the listener gave themselves on the profile page; empty when none.
  Future<String> loadProfileName() async {
    final p = await prefs;
    return p.getString(AppConstants.keyProfileName) ?? '';
  }

  Future<void> saveProfileName(String name) async {
    final p = await prefs;
    await p.setString(AppConstants.keyProfileName, name);
  }

  /// When the profile was first made, as milliseconds since the epoch; null
  /// when it never was.
  Future<int?> loadProfileSince() async {
    final p = await prefs;
    return p.getInt(AppConstants.keyProfileSince);
  }

  Future<void> saveProfileSince(int millis) async {
    final p = await prefs;
    await p.setInt(AppConstants.keyProfileSince, millis);
  }

  /// Where the listener's own picture is kept, or null when they have none.
  Future<String?> loadProfilePicture() async {
    final p = await prefs;
    final path = p.getString(AppConstants.keyProfilePicture);
    return path == null || path.isEmpty ? null : path;
  }

  Future<void> saveProfilePicture(String? path) async {
    final p = await prefs;
    if (path == null || path.isEmpty) {
      await p.remove(AppConstants.keyProfilePicture);
    } else {
      await p.setString(AppConstants.keyProfilePicture, path);
    }
  }

  /// Where the picture across the top of the profile page is kept, or null.
  Future<String?> loadProfileBanner() async {
    final p = await prefs;
    final path = p.getString(AppConstants.keyProfileBanner);
    return path == null || path.isEmpty ? null : path;
  }

  Future<void> saveProfileBanner(String? path) async {
    final p = await prefs;
    if (path == null || path.isEmpty) {
      await p.remove(AppConstants.keyProfileBanner);
    } else {
      await p.setString(AppConstants.keyProfileBanner, path);
    }
  }

  /// Plays and minutes by day (see [ListeningStats]).
  Future<ListeningStats> loadListeningStats() async {
    final p = await prefs;
    final raw = p.getString(AppConstants.keyListeningStats);
    if (raw == null || raw.isEmpty) return ListeningStats();
    try {
      return ListeningStats.fromMap(jsonDecode(raw));
    } catch (_) {
      return ListeningStats();
    }
  }

  Future<void> saveListeningStats(ListeningStats stats) async {
    final p = await prefs;
    await p.setString(AppConstants.keyListeningStats, jsonEncode(stats.toMap()));
  }

  /// Render Backend URL
  Future<String?> getRenderUrl() async {
    final p = await prefs;
    return p.getString(AppConstants.keyRenderUrl) ??
        AppConstants.defaultRenderUrl;
  }

  Future<void> setRenderUrl(String url) async {
    final p = await prefs;
    await p.setString(AppConstants.keyRenderUrl, url);
  }

  /// Stub for Spotify access token – returns null (to be implemented later)
  Future<String?> getSpotifyAccessToken() async => null;

  Future<Directory?> getAudioCacheDirectory() async {
    if (kIsWeb) return null;
    try {
      final appDir = await getApplicationDocumentsDirectory();
      final cacheDir = Directory('${appDir.path}/kuro_cache');
      if (!await cacheDir.exists()) {
        await cacheDir.create(recursive: true);
      }
      return cacheDir;
    } catch (_) {
      return null;
    }
  }

  /// Check if track is cached locally
  Future<String?> getLocalCachedPath(String songId) async {
    if (kIsWeb) return null;
    final dir = await getAudioCacheDirectory();
    if (dir == null) return null;
    final candidates = [
      File('${dir.path}/$songId.m4a'),
      File('${dir.path}/$songId.opus'),
      File('${dir.path}/$songId.mp3'),
    ];

    for (final file in candidates) {
      if (await file.exists() && await file.length() > 1024) {
        _knownLocalCacheIds.add(songId);
        return file.path;
      }
    }
    _knownLocalCacheIds.remove(songId);
    return null;
  }

  /// Indexes cached audio files under `kuro_cache/` once so callers can query
  /// [hasKnownCachedAudio] synchronously without blocking `loadDownloadedSongs`.
  Future<void> warmLocalCacheIndex() async {
    if (kIsWeb || _cacheIndexed) return;
    _cacheIndexed = true;
    try {
      final dir = await getAudioCacheDirectory();
      if (dir == null || !await dir.exists()) return;
      await for (final entity in dir.list(followLinks: false)) {
        if (entity is! File) continue;
        final name = entity.uri.pathSegments.last;
        const suffixes = ['.m4a', '.mp3', '.opus'];
        String? songId;
        for (final ext in suffixes) {
          if (name.endsWith(ext)) {
            songId = name.substring(0, name.length - ext.length);
            break;
          }
        }
        if (songId == null || songId.isEmpty) continue;
        if (await entity.length() > 1024) {
          _knownLocalCacheIds.add(songId);
        }
      }
    } catch (_) {}
  }

  /// Load Downloaded Songs with disk validation (prunes orphaned records)
  Future<List<SongModel>> loadDownloadedSongs() async {
    final p = await prefs;
    final jsonStr = p.getString(AppConstants.keyDownloadedSongs);
    if (jsonStr == null || jsonStr.isEmpty) return [];

    try {
      final list = jsonDecode(jsonStr) as List<dynamic>;
      final songs = list
          .map((e) => SongModel.fromMap(Map<String, dynamic>.from(e)))
          .toList();

      final validSongs = <SongModel>[];
      for (final s in songs) {
        final path = await getLocalCachedPath(s.id);
        if (path != null && File(path).existsSync()) {
          validSongs.add(s.copyWith(isDownloaded: true));
        }
      }

      if (validSongs.length != songs.length) {
        await saveDownloadedSongs(validSongs);
      }
      return validSongs;
    } catch (e, st) {
      DebugLogService().error(
        'StorageService',
        'Failed to load downloaded songs metadata',
        error: e,
        stackTrace: st,
      );
      return [];
    }
  }

  /// Save Downloaded Songs
  Future<void> saveDownloadedSongs(List<SongModel> songs) async {
    final p = await prefs;
    final jsonStr = jsonEncode(songs.map((s) => s.toMap()).toList());
    await p.setString(AppConstants.keyDownloadedSongs, jsonStr);
    DebugLogService().storage(
      'StorageService',
      'Persisted ${songs.length} tracks to offline metadata store',
    );
  }

  /// Add a song to downloaded metadata
  Future<void> addDownloadedSong(SongModel song) async {
    final current = await loadDownloadedSongs();
    final updated = current.where((s) => s.id != song.id).toList();
    updated.insert(0, song.copyWith(isDownloaded: true));
    await saveDownloadedSongs(updated);
  }

  /// Remove a song from downloaded metadata and disk
  Future<bool> removeDownloadedSong(String songId) async {
    final deleted = await deleteCachedTrack(songId);
    await removeDownloadedStreamSpec(songId);
    final current = await loadDownloadedSongs();
    final updated = current.where((s) => s.id != songId).toList();
    await saveDownloadedSongs(updated);
    return deleted;
  }

  /// Saves a song to the audio folder for offline listening. Returns the
  /// file's path, or null when it could not be saved (or [isCancelled] turned
  /// true on the way).
  ///
  /// The song's own streams are tried first, from one fetch of its manifest:
  /// the sound-only stream the Stream quality setting asks for, then the
  /// lightest stream with a picture. Only when none of them works are the plain
  /// addresses from [fallbackUrls] tried, one by one (it is not called before).
  /// [client] is a connection to reuse across songs.
  ///
  /// The song is written under a `.part` name and renamed when it is whole, so
  /// a dropped connection never leaves half a song where playback finds it.
  ///
  /// When nothing worked (and it was not cancelled), [onFailure] is told the
  /// most telling reason any of the tries gave.
  ///
  /// A song already saved whole while it played is kept as it is: nothing is
  /// fetched.
  ///
  /// A song's own stream that loses its connection part-way is kept, and the
  /// next try carries on from the byte it reached (see [saveStreamResumably]).
  /// That needs [httpClient], the connection under [client]; without it every
  /// try starts from the beginning.
  Future<String?> downloadSong({
    required String songId,
    Future<List<String>> Function()? fallbackUrls,
    void Function(double fraction)? onProgress,
    bool Function()? isCancelled,
    YoutubeExplode? client,
    YoutubeHttpClient? httpClient,
    void Function(DownloadFailure reason)? onFailure,
    bool replaceExisting = false,
  }) async {
    DownloadFailure? reason;
    void note(DownloadFailure r) => reason = DownloadFailureRules.worse(reason, r);
    final path = await _downloadSong(
      songId: songId,
      fallbackUrls: fallbackUrls,
      onProgress: onProgress,
      isCancelled: isCancelled ?? () => false,
      client: client,
      httpClient: client == null ? null : httpClient,
      note: note,
      replaceExisting: replaceExisting,
    );
    if (path == null && !(isCancelled?.call() ?? false)) {
      onFailure?.call(reason ?? DownloadFailure.unknown);
    }
    return path;
  }

  Future<String?> _downloadSong({
    required String songId,
    required Future<List<String>> Function()? fallbackUrls,
    required void Function(double fraction)? onProgress,
    required bool Function() isCancelled,
    required YoutubeExplode? client,
    required YoutubeHttpClient? httpClient,
    required void Function(DownloadFailure reason) note,
    bool replaceExisting = false,
  }) async {
    if (kIsWeb) {
      DebugLogService().download(
        'StorageService',
        'Direct file downloads are unsupported on Web platform',
      );
      return null;
    }
    final cancelled = isCancelled;
    DebugLogService().download(
      'StorageService',
      'Starting download for track: $songId',
    );
    File? part;
    try {
      final dir = await getAudioCacheDirectory();
      if (dir == null) {
        DebugLogService().error(
          'StorageService',
          'Could not open or create audio cache directory',
        );
        return null;
      }
      final m4aTarget = File('${dir.path}/$songId.m4a');
      final opusTarget = File('${dir.path}/$songId.opus');
      part = File('${dir.path}/$songId.m4a.part');

      // Played before and saved then: that copy is only ever renamed into
      // place once it is whole, so it can simply be kept unless upgrading.
      if (!replaceExisting) {
        for (final existingTarget in [opusTarget, m4aTarget]) {
          final kept = await _wholeCopy(existingTarget);
          if (kept != null) {
            DownloadStats.shared.reusedCopy(songId, kept);
            DebugLogService().download(
              'StorageService',
              'Kept $songId: already on the phone from playback',
            );
            return existingTarget.path;
          }
        }
      }

      final streams = await _downloadFromStreams(
        songId,
        dir,
        onProgress,
        cancelled,
        client,
        httpClient,
        note,
      );
      if (streams.outcome == ResumableOutcome.saved) {
        final chosenStream = streams.stream;
        final isOpus = chosenStream != null && chosenStream.isOpus;
        final target = isOpus ? opusTarget : m4aTarget;
        final committed = await _commitPart(
          streams.file!,
          target,
          songId,
          'InnerTube',
        );
        if (committed != null) {
          await _deleteOtherExtensions(dir, songId, keepPath: committed);
          if (chosenStream != null) {
            final size = await target.length();
            await saveDownloadedStreamSpec(
              songId,
              chosenStream
                  .toSpec(source: 'Offline')
                  .copyWith(fileSizeBytes: size),
            );
          }
        }
        return committed;
      }
      // Half a song waits for the next try; the plain addresses would start
      // from nothing (and write over it).
      if (cancelled() || streams.outcome == ResumableOutcome.kept) {
        await _deleteQuietly(part);
        return null;
      }

      final urls = fallbackUrls == null
          ? const <String>[]
          : await fallbackUrls();
      for (final url in urls) {
        if (cancelled()) break;
        if (url.startsWith('file://')) continue;
        if (await _downloadOverHttp(url, part, onProgress, cancelled, note)) {
          final committed = await _commitPart(
            part,
            m4aTarget,
            songId,
            'HTTP fallback',
          );
          if (committed != null) {
            await _deleteOtherExtensions(dir, songId, keepPath: committed);
            final inferred = StreamCandidate.infer(url).spec;
            if (inferred != null) {
              final size = await m4aTarget.length();
              await saveDownloadedStreamSpec(
                songId,
                inferred.copyWith(source: 'Offline', fileSizeBytes: size),
              );
            }
          }
          return committed;
        }
        MusicService().forgetStream(songId);
      }
    } catch (e, st) {
      note(DownloadFailureRules.classify(e));
      DebugLogService().error(
        'StorageService',
        'Exception downloading track: $songId',
        error: e,
        stackTrace: st,
      );
    }
    await _deleteQuietly(part);
    return null;
  }

  /// Fetches the song's streams (one manifest) and saves the first that works.
  /// Stops early, with [ResumableOutcome.kept], when a stream lost its
  /// connection part-way: the next try carries on with it.
  Future<({ResumableOutcome outcome, File? file, WebRemixStream? stream})>
  _downloadFromStreams(
    String songId,
    Directory dir,
    void Function(double fraction)? onProgress,
    bool Function() cancelled,
    YoutubeExplode? shared,
    YoutubeHttpClient? sharedHttp,
    void Function(DownloadFailure reason) note,
  ) async {
    const failed = (outcome: ResumableOutcome.failed, file: null, stream: null);
    final quality = await getEffectiveDownloadQuality();
    final codecPref = await getPreferredAudioCodec();

    final canUseWebRemix =
        !kIsWeb &&
        allowExternalStreamLookup &&
        (shared == null ||
            sharedHttp is RateAwareYoutubeHttpClient ||
            webRemixClientForTesting != null) &&
        !MusicService().isRateLimited;
    if (canUseWebRemix) {
      final remixClient =
          webRemixClientForTesting ?? MusicService().webRemixClient;
      final earlyRemix = _remixManifests.take(songId);
      final WebRemixLookupResult remix;
      if (earlyRemix != null) {
        WebRemixLookupResult? prefetched;
        try {
          prefetched = await earlyRemix;
        } catch (_) {
          prefetched = null;
        }
        remix = prefetched ??
            await remixClient.resolve(
              songId,
              priority: SolverPriority.background,
            );
      } else {
        remix = await remixClient.resolve(
          songId,
          priority: SolverPriority.background,
        );
      }
      if (remix.block == YoutubeBlockKind.rateLimited ||
          remix.block == YoutubeBlockKind.botCheck) {
        note(DownloadFailure.blocked);
        return failed;
      }
      if (remix.isAgeRestricted) {
        note(DownloadFailure.ageRestricted);
        return failed;
      }
      if (!remix.isEmpty) {
        final remixOrder = _orderWebRemixDownloads(
          remix,
          quality,
          codecPref: codecPref,
        );
        for (final s in remixOrder) {
          if (cancelled()) return failed;
          final totalBytes =
              s.contentLength ?? await remixClient.probeContentLength(s.url) ?? 0;
          final result = await saveStreamResumably(
            dir: dir,
            songId: songId,
            tag: '${s.tag}',
            totalBytes: totalBytes,
            canResume: totalBytes > 0,
            open: (start) => YoutubeStreamFetcher.fetchBytes(
              s.url,
              start: start,
              totalBytes: totalBytes > 0 ? totalBytes : null,
              clientFactory: httpClientFactoryForTesting,
            ),
            onProgress: onProgress,
            cancelled: cancelled,
            note: note,
          );
          if (result.outcome != ResumableOutcome.failed) {
            return (outcome: result.outcome, file: result.file, stream: s);
          }
          DebugLogService().network(
            'StorageService',
            'Stream ${s.tag} of $songId failed, trying the next',
          );
        }
      }
    }
    return failed;
  }

  /// Saves one stream of [songId] into a file of its own in [dir], named after
  /// the stream ([tag]) and its size, so a later try finds it and asks [open]
  /// only for the rest (`open(start)`, [start] being the bytes already kept).
  ///
  /// [ResumableOutcome.saved]: the file holds all [totalBytes]. [kept]: the
  /// connection let go part-way and the bytes so far wait for the next try
  /// (they are kept for a day). [failed]: nothing worth keeping; the file is
  /// gone. A cancel never keeps anything.
  @visibleForTesting
  Future<({ResumableOutcome outcome, File? file})> saveStreamResumably({
    required Directory dir,
    required String songId,
    required String tag,
    required int totalBytes,
    required bool canResume,
    required Stream<List<int>> Function(int start) open,
    void Function(double fraction)? onProgress,
    required bool Function() cancelled,
    required void Function(DownloadFailure reason) note,
  }) async {
    final file = File('${dir.path}/$songId.m4a.$tag.$totalBytes.part');
    final resumable = canResume && totalBytes > 0;
    var start = 0;
    if (resumable && await file.exists()) {
      final kept = await file.length();
      if (kept == totalBytes) return (outcome: ResumableOutcome.saved, file: file);
      if (kept > 0 && kept < totalBytes) start = kept;
    }
    if (start == 0) {
      await _deleteQuietly(file);
    } else {
      DownloadStats.shared.resumed(songId);
      DebugLogService().download(
        'StorageService',
        'Carrying on with $songId from ${(start * 100 / totalBytes).floor()}%',
      );
    }
    DownloadFailure? reason;
    try {
      final ok = await _writeToPart(
        open(start),
        file,
        totalBytes,
        onProgress,
        cancelled,
        start: start,
      );
      if (ok) return (outcome: ResumableOutcome.saved, file: file);
      // Fewer bytes than the stream promised: the connection let go.
      if (!cancelled()) reason = DownloadFailure.timedOut;
    } catch (e) {
      reason = DownloadFailureRules.classify(e);
    }
    if (cancelled()) {
      await _deleteQuietly(file);
      return (outcome: ResumableOutcome.failed, file: null);
    }
    note(reason ?? DownloadFailure.unknown);
    final length = await file.exists() ? await file.length() : 0;
    final lostConnection =
        reason == DownloadFailure.timedOut || reason == DownloadFailure.offline;
    // Worth carrying on with: some of it, not too much, and either it got
    // further this time or it was the connection that failed (not a refusal).
    if (resumable &&
        length > 0 &&
        length < totalBytes &&
        reason != DownloadFailure.blocked &&
        (length > start || lostConnection)) {
      return (outcome: ResumableOutcome.kept, file: file);
    }
    await _deleteQuietly(file);
    return (outcome: ResumableOutcome.failed, file: null);
  }

  @visibleForTesting
  List<WebRemixStream> orderWebRemixDownloadsForTesting(
    WebRemixLookupResult remix,
    String quality, {
    String codecPref = AudioCodecPreference.opus,
  }) => _orderWebRemixDownloads(remix, quality, codecPref: codecPref);

  List<WebRemixStream> _orderWebRemixDownloads(
    WebRemixLookupResult remix,
    String quality, {
    String codecPref = AudioCodecPreference.opus,
  }) {
    // Try pure audio-only streams (itag 251 Opus / itag 140 AAC) first via
    // bounded byte-range chunks, keeping progressive muxed itag 18 as the final
    // guaranteed fallback if YouTube refuses an adaptive range mid-stream.
    return StreamQuality.downloadOrder<WebRemixStream>(
      soundOnly: remix.audioOnly,
      withPicture: remix.muxed,
      quality: quality,
      bitsPerSecond: (s) => s.bitrate,
      isPreferredCodec: (s) =>
          codecPref == AudioCodecPreference.aac ? !s.isOpus : s.isOpus,
    );
  }

  Future<bool> _downloadOverHttp(
    String url,
    File part,
    void Function(double fraction)? onProgress,
    bool Function() cancelled,
    void Function(DownloadFailure reason) note,
  ) async {
    final uri = Uri.parse(url);
    if (YoutubeStreamFetcher.isChunkedCandidate(uri)) {
      final clen = int.tryParse(uri.queryParameters['clen'] ?? '') ?? 0;
      try {
        final ok = await _writeToPart(
          YoutubeStreamFetcher.fetchBytes(
            uri,
            totalBytes: clen > 0 ? clen : null,
            clientFactory: httpClientFactoryForTesting,
          ),
          part,
          clen,
          onProgress,
          cancelled,
        );
        if (!ok) {
          if (!cancelled()) note(DownloadFailure.timedOut);
          await _deleteQuietly(part);
        }
        return ok;
      } catch (e) {
        note(DownloadFailureRules.classify(e));
        DebugLogService().network('StorageService', 'HTTP download failed: $e');
        await _deleteQuietly(part);
        return false;
      }
    }
    final client = httpClientFactoryForTesting?.call() ?? http.Client();
    try {
      final request = http.Request('GET', uri);
      request.headers['Accept'] = '*/*';
      final response = await client.send(request);
      DebugLogService().network(
        'StorageService',
        'Download HTTP response: ${response.statusCode}',
      );
      if (response.statusCode != 200 && response.statusCode != 206) {
        note(DownloadFailureRules.fromStatus(response.statusCode));
        return false;
      }
      final ok = await _writeToPart(
        response.stream,
        part,
        response.contentLength ?? 0,
        onProgress,
        cancelled,
      );
      if (!ok) {
        if (!cancelled()) note(DownloadFailure.timedOut);
        await _deleteQuietly(part);
      }
      return ok;
    } catch (e) {
      note(DownloadFailureRules.classify(e));
      DebugLogService().network('StorageService', 'HTTP download failed: $e');
      await _deleteQuietly(part);
      return false;
    } finally {
      client.close();
    }
  }

  /// How long a download may receive nothing before it is given up on.
  @visibleForTesting
  static Duration stallTimeout = const Duration(seconds: 30);

  /// Lists of streams looked up ahead of their download.
  final ManifestCache<WebRemixLookupResult> _remixManifests = ManifestCache();

  /// Looks up the streams of [songId] now, on [client], so its download can
  /// start at once when its turn comes.
  void prefetchManifest(String songId, YoutubeExplode client) {
    if (kIsWeb) return;
    if (YoutubeAccessMonitor.instance.state == YoutubeAccess.blocked ||
        MusicService().isRateLimited) {
      return;
    }
    if (allowExternalStreamLookup || webRemixClientForTesting != null) {
      final remixClient =
          webRemixClientForTesting ?? MusicService().webRemixClient;
      _remixManifests.prefetch(
        songId,
        () => remixClient
            .resolve(songId, priority: SolverPriority.background)
            .timeout(const Duration(seconds: 40)),
      );
    }
  }

  /// The length of [target] when it is a whole song already (saved while it
  /// played), else null.
  Future<int?> _wholeCopy(File target) async {
    try {
      if (!await target.exists()) return null;
      final length = await target.length();
      return length >= 10240 ? length : null;
    } catch (_) {
      return null;
    }
  }

  /// Writes [source] to [part]. True when all of it arrived: exactly as many
  /// bytes as [expectedBytes] says (when it says), and not an error page's
  /// worth. With [start] above 0, [part] already holds that many bytes and
  /// [source] is the rest, added after them.
  Future<bool> _writeToPart(
    Stream<List<int>> source,
    File part,
    int expectedBytes,
    void Function(double fraction)? onProgress,
    bool Function() cancelled, {
    int start = 0,
  }) async {
    final sink = part.openWrite(
      mode: start > 0 ? FileMode.append : FileMode.write,
    );
    var received = start;
    try {
      // A connection that goes quiet fails the stream (and the next one is
      // tried) instead of leaving the song hanging.
      await for (final chunk in source.timeout(stallTimeout)) {
        if (cancelled()) return false;
        sink.add(chunk);
        received += chunk.length;
        if (expectedBytes > 0) {
          onProgress?.call((received / expectedBytes).clamp(0.0, 1.0));
        }
      }
      await sink.flush();
    } finally {
      await sink.close();
    }
    if (expectedBytes > 0 && received != expectedBytes) return false;
    return received >= 10240;
  }

  /// Gives the finished [part] its real name.
  Future<String?> _commitPart(
    File part,
    File target,
    String songId,
    String how,
  ) async {
    if (await target.exists()) await target.delete();
    await part.rename(target.path);
    final size = await target.length();
    DownloadStats.shared.saved(songId, size);
    DebugLogService().download(
      'StorageService',
      'Successfully downloaded track: $songId via $how',
      details:
          'Saved to ${target.path} (${(size / (1024 * 1024)).toStringAsFixed(2)} MB)',
    );
    return target.path;
  }

  Future<void> _deleteOtherExtensions(
    Directory dir,
    String songId, {
    required String keepPath,
  }) async {
    for (final ext in ['.opus', '.m4a', '.mp3']) {
      final candidate = File('${dir.path}/$songId$ext');
      if (candidate.path != keepPath) {
        await _deleteQuietly(candidate);
      }
    }
  }

  Future<void> _deleteQuietly(File? file) async {
    try {
      if (file != null && await file.exists()) await file.delete();
    } catch (_) {}
  }

  /// Whether a file in the audio folder is a download still being written.
  /// Anything older than a day is a leftover of an app that was closed.
  bool _isLivePart(File file) {
    if (!file.path.endsWith('.part')) return false;
    try {
      return DateTime.now().difference(file.lastModifiedSync()) <
          const Duration(days: 1);
    } catch (_) {
      return true;
    }
  }

  /// Songs the listener deleted from Downloads although a playlist kept
  /// offline holds them: they are not fetched again behind their back.
  Future<Set<String>> loadOfflineSkipped() async {
    final p = await prefs;
    return (p.getStringList(AppConstants.keyOfflineSkipped) ?? const []).toSet();
  }

  Future<void> saveOfflineSkipped(Set<String> ids) async {
    final p = await prefs;
    if (ids.isEmpty) {
      await p.remove(AppConstants.keyOfflineSkipped);
    } else {
      await p.setStringList(AppConstants.keyOfflineSkipped, ids.toList());
    }
  }

  /// The songs still waiting to download when the app was closed.
  Future<List<SongModel>> loadDownloadQueue() async {
    final p = await prefs;
    final raw = p.getString(AppConstants.keyDownloadQueue);
    if (raw == null || raw.isEmpty) return [];
    try {
      return (jsonDecode(raw) as List<dynamic>)
          .map((e) => SongModel.fromMap(Map<String, dynamic>.from(e)))
          .toList();
    } catch (_) {
      return [];
    }
  }

  Future<void> saveDownloadQueue(List<SongModel> songs) async {
    final p = await prefs;
    if (songs.isEmpty) {
      await p.remove(AppConstants.keyDownloadQueue);
      return;
    }
    await p.setString(
      AppConstants.keyDownloadQueue,
      jsonEncode(songs.map((s) => s.toMap()).toList()),
    );
  }

  /// The songs whose download failed, kept so Retry still works after the app
  /// was closed.
  Future<List<SongModel>> loadFailedDownloads() async {
    final p = await prefs;
    final raw = p.getString(AppConstants.keyFailedDownloads);
    if (raw == null || raw.isEmpty) return [];
    try {
      return (jsonDecode(raw) as List<dynamic>)
          .map((e) => SongModel.fromMap(Map<String, dynamic>.from(e)))
          .toList();
    } catch (_) {
      return [];
    }
  }

  Future<void> saveFailedDownloads(List<SongModel> songs) async {
    final p = await prefs;
    if (songs.isEmpty) {
      await p.remove(AppConstants.keyFailedDownloads);
      return;
    }
    await p.setString(
      AppConstants.keyFailedDownloads,
      jsonEncode(songs.map((s) => s.toMap()).toList()),
    );
  }

  /// The Library's orders and grid choice.
  Future<LibraryView> loadLibraryView() async {
    final p = await prefs;
    final raw = p.getString(AppConstants.keyLibraryView);
    if (raw == null || raw.isEmpty) return const LibraryView();
    try {
      return LibraryView.fromMap(Map<String, dynamic>.from(jsonDecode(raw)));
    } catch (_) {
      return const LibraryView();
    }
  }

  Future<void> saveLibraryView(LibraryView view) async {
    final p = await prefs;
    await p.setString(AppConstants.keyLibraryView, jsonEncode(view.toMap()));
  }

  /// Playlists pinned to the top of the Library, by id.
  Future<Set<String>> loadPinnedPlaylists() async {
    final p = await prefs;
    return (p.getStringList(AppConstants.keyPinnedPlaylists) ?? const [])
        .toSet();
  }

  Future<void> savePinnedPlaylists(Set<String> ids) async {
    final p = await prefs;
    if (ids.isEmpty) {
      await p.remove(AppConstants.keyPinnedPlaylists);
    } else {
      await p.setStringList(AppConstants.keyPinnedPlaylists, ids.toList());
    }
  }

  /// The order and the hidden sections of Home; the usual one when nothing
  /// (or something unreadable) is saved.
  Future<HomeLayout> loadHomeLayout() async {
    final p = await prefs;
    final raw = p.getString(AppConstants.keyHomeLayout);
    if (raw == null || raw.isEmpty) return HomeLayout.standard;
    try {
      return HomeLayout.fromMap(Map<String, dynamic>.from(jsonDecode(raw)));
    } catch (_) {
      return HomeLayout.standard;
    }
  }

  Future<void> saveHomeLayout(HomeLayout layout) async {
    final p = await prefs;
    if (layout.isStandard) {
      await p.remove(AppConstants.keyHomeLayout);
    } else {
      await p.setString(AppConstants.keyHomeLayout, jsonEncode(layout.toMap()));
    }
  }

  /// Why each failed download failed, by song id, so the Downloads page can
  /// still say after a restart. Unknown words are dropped.
  Future<Map<String, DownloadFailure>> loadFailedDownloadReasons() async {
    final p = await prefs;
    final raw = p.getString(AppConstants.keyFailedDownloadReasons);
    if (raw == null || raw.isEmpty) return {};
    try {
      final byName = {for (final f in DownloadFailure.values) f.name: f};
      return {
        for (final e in (jsonDecode(raw) as Map<String, dynamic>).entries)
          if (byName[e.value] != null) e.key: byName[e.value]!,
      };
    } catch (_) {
      return {};
    }
  }

  Future<void> saveFailedDownloadReasons(
    Map<String, DownloadFailure> reasons,
  ) async {
    final p = await prefs;
    if (reasons.isEmpty) {
      await p.remove(AppConstants.keyFailedDownloadReasons);
      return;
    }
    await p.setString(
      AppConstants.keyFailedDownloadReasons,
      jsonEncode({for (final e in reasons.entries) e.key: e.value.name}),
    );
  }

  /// Delete cached track
  Future<bool> deleteCachedTrack(String songId) async {
    if (kIsWeb) return false;
    final dir = await getAudioCacheDirectory();
    if (dir == null) return false;
    final candidates = [
      File('${dir.path}/$songId.m4a'),
      File('${dir.path}/$songId.opus'),
      File('${dir.path}/$songId.mp3'),
    ];
    final results = await Future.wait(
      candidates.map((file) async {
        try {
          if (!await file.exists()) return false;
          await file.delete();
          DebugLogService().storage(
            'StorageService',
            'Deleted cached track file: ${file.path}',
          );
          return true;
        } catch (_) {
          return false;
        }
      }),
    );
    _knownLocalCacheIds.remove(songId);
    return results.any((deleted) => deleted);
  }

  /// Calculate total cached audio size in bytes
  Future<int> getCacheSizeBytes() async {
    if (kIsWeb) return 0;
    try {
      final dir = await getAudioCacheDirectory();
      if (dir == null || !await dir.exists()) return 0;
      int total = 0;
      await for (final entity in dir.list(recursive: false)) {
        if (entity is File) {
          total += await entity.length();
        }
      }
      return total;
    } catch (_) {
      return 0;
    }
  }

  /// Clear all cached audio files
  Future<void> clearAudioCache() async {
    if (kIsWeb) return;
    try {
      final dir = await getAudioCacheDirectory();
      if (dir == null || !await dir.exists()) return;
      // Downloads live in the same folder; they are the listener's, not cache.
      final downloadedIds = (await loadDownloadedSongs())
          .map((s) => s.id)
          .toSet();
      await for (final entity in dir.list(recursive: false)) {
        if (entity is! File) continue;
        if (_isLivePart(entity)) continue;
        final id = entity.uri.pathSegments.last.split('.').first;
        if (downloadedIds.contains(id)) continue;
        await entity.delete();
      }
    } catch (_) {}
  }

  /// Asynchronously cache streamed track to local storage for instant zero-latency future playback
  Future<void> autoCacheTrack(
    String songId, {
    String? preferredStreamUrl,
  }) async {
    if (kIsWeb) return;
    if (YoutubeAccessMonitor.instance.state == YoutubeAccess.blocked ||
        MusicService().isRateLimited) {
      return;
    }
    // One save at a time: this is a courtesy for later, and must never take
    // the connection from the songs being played now.
    if (_cachingTracks.isNotEmpty) return;
    // Caching turned off in Settings ("Cache limit: Off").
    if (await getCacheBudgetMB() < 0) return;
    // Saving a streamed song downloads it again: not on mobile data when the
    // listener asked for Wi-Fi only.
    if (!await downloadsAllowedNow()) return;

    // Check if already on disk
    final existing = await getLocalCachedPath(songId);
    if (existing != null) return;

    _cachingTracks.add(songId);
    DebugLogService().storage(
      'StorageService',
      'Stream-to-Cache: auto-caching track $songId in background',
    );

    try {
      final dir = await getAudioCacheDirectory();
      if (dir == null) return;

      final targetFile = File('${dir.path}/$songId.m4a');
      final tempFile = File('${dir.path}/$songId.m4a.tmp');

      if (await targetFile.exists() && await targetFile.length() > 10240) {
        return;
      }

      Future<bool> saveFromUri(Uri uri, {int? expectedTotal}) async {
        await _deleteQuietly(tempFile);
        final sink = tempFile.openWrite();
        var written = 0;
        try {
          await for (final chunk in YoutubeStreamFetcher.fetchBytes(
            uri,
            totalBytes: expectedTotal,
            clientFactory: httpClientFactoryForTesting,
          ).timeout(stallTimeout)) {
            sink.add(chunk);
            written += chunk.length;
          }
          await sink.flush();
        } finally {
          await sink.close();
        }
        final valid = expectedTotal != null && expectedTotal > 0
            ? written == expectedTotal
            : written >= 10240;
        if (!valid) {
          await _deleteQuietly(tempFile);
          return false;
        }
        if (await targetFile.exists()) {
          await targetFile.delete();
        }
        await tempFile.rename(targetFile.path);
        _knownLocalCacheIds.add(songId);
        DebugLogService().storage(
          'StorageService',
          'Stream-to-Cache: successfully cached $songId (${(written / (1024 * 1024)).toStringAsFixed(2)} MB)',
        );
        await enforceCacheBudget();
        return true;
      }

      // 1. Reuse a full-length URL already resolved for playback so caching does
      // not trigger an extra YouTube stream lookup. Skip capped adaptive URLs.
      final candidateUrl = (preferredStreamUrl != null &&
              StreamCandidate.infer(preferredStreamUrl).isFullLength)
          ? preferredStreamUrl
          : MusicService().peekCachedStreamUrl(songId, fullLengthOnly: true);
      if (candidateUrl != null && candidateUrl.startsWith('http')) {
        try {
          final uri = Uri.parse(candidateUrl);
          final clen = int.tryParse(uri.queryParameters['clen'] ?? '');
          if (await saveFromUri(uri, expectedTotal: clen)) return;
        } catch (e) {
          await _deleteQuietly(tempFile);
          MusicService().forgetStream(songId);
          DebugLogService().storage(
            'StorageService',
            'Stream-to-Cache cached URL failed for $songId: $e',
          );
        }
      }

      if (YoutubeAccessMonitor.instance.state == YoutubeAccess.blocked ||
          MusicService().isRateLimited) {
        return;
      }

      // 2. Resolve fresh via WEB_REMIX + on-device EJS (full-length itag 18 only).
      if (allowExternalStreamLookup || webRemixClientForTesting != null) {
        final remixClient =
            webRemixClientForTesting ?? MusicService().webRemixClient;
        final remix = await remixClient.resolve(
          songId,
          priority: SolverPriority.background,
        );
        if (remix.block == YoutubeBlockKind.rateLimited ||
            remix.block == YoutubeBlockKind.botCheck) {
          YoutubeAccessMonitor.instance.checkError(
            'Auto-cache',
            RequestLimitExceededException(remix.reason ?? 'Blocked'),
          );
          return;
        }
        if (remix.isAgeRestricted) return;
        if (!remix.isEmpty) {
          final order = _orderWebRemixDownloads(
            remix,
            await getAudioQuality(),
          );
          for (final s in order) {
            try {
              final total =
                  s.contentLength ?? await remixClient.probeContentLength(s.url);
              if (await saveFromUri(s.url, expectedTotal: total)) return;
            } catch (_) {
              await _deleteQuietly(tempFile);
            }
          }
        }
      }
    } catch (e) {
      final block = BlockDetector.fromError(e);
      if (block == YoutubeBlockKind.rateLimited ||
          block == YoutubeBlockKind.botCheck) {
        YoutubeAccessMonitor.instance.checkError('Auto-cache', e);
      }
      DebugLogService().storage(
        'StorageService',
        'Stream-to-Cache failed for $songId: $e',
      );
    } finally {
      _cachingTracks.remove(songId);
    }
  }

  /// Get Cache Budget in Megabytes (default 1024 MB = 1 GB; 0 = unlimited)
  Future<int> getCacheBudgetMB() async {
    final p = await prefs;
    return p.getInt(AppConstants.keyCacheBudgetMB) ?? 1024;
  }

  /// Set Cache Budget in Megabytes
  Future<void> setCacheBudgetMB(int mb) async {
    final p = await prefs;
    await p.setInt(AppConstants.keyCacheBudgetMB, mb);
    await enforceCacheBudget();
  }

  /// Get storage size of explicitly downloaded tracks
  Future<int> getDownloadedCacheSizeBytes() async {
    if (kIsWeb) return 0;
    try {
      final dir = await getAudioCacheDirectory();
      if (dir == null || !await dir.exists()) return 0;
      final downloaded = await loadDownloadedSongs();
      final downloadedIds = downloaded.map((s) => s.id).toSet();
      int total = 0;
      await for (final entity in dir.list(recursive: false)) {
        if (entity is File) {
          final filename = entity.uri.pathSegments.last;
          final id = filename.split('.').first;
          if (downloadedIds.contains(id)) {
            total += await entity.length();
          }
        }
      }
      return total;
    } catch (_) {
      return 0;
    }
  }

  /// Get storage size of transient stream cache (excluding explicit downloads)
  Future<int> getStreamCacheSizeBytes() async {
    final total = await getCacheSizeBytes();
    final downloaded = await getDownloadedCacheSizeBytes();
    final streamSize = total - downloaded;
    return streamSize > 0 ? streamSize : 0;
  }

  /// Enforce LRU cache budget by evicting oldest auto-cached tracks (never deletes user downloads)
  Future<void> enforceCacheBudget() async {
    if (kIsWeb) return;
    try {
      final budgetMB = await getCacheBudgetMB();
      if (budgetMB <= 0) return; // 0 = unlimited
      final budgetBytes = budgetMB * 1024 * 1024;

      final dir = await getAudioCacheDirectory();
      if (dir == null || !await dir.exists()) return;

      int totalBytes = 0;
      final autoCachedFiles = <File>[];
      final downloaded = await loadDownloadedSongs();
      final downloadedIds = downloaded.map((s) => s.id).toSet();

      await for (final entity in dir.list(recursive: false)) {
        if (entity is File) {
          final filename = entity.uri.pathSegments.last;
          if (filename.endsWith('.tmp')) {
            await entity.delete();
            continue;
          }
          if (filename.endsWith('.part')) {
            // A download being written is not cache; a leftover is rubbish.
            if (!_isLivePart(entity)) await entity.delete();
            continue;
          }
          final id = filename.split('.').first;
          final len = await entity.length();
          totalBytes += len;

          if (!downloadedIds.contains(id)) {
            autoCachedFiles.add(entity);
          }
        }
      }

      if (totalBytes <= budgetBytes) return;

      autoCachedFiles.sort((a, b) {
        return a.lastModifiedSync().compareTo(b.lastModifiedSync());
      });

      for (final file in autoCachedFiles) {
        if (totalBytes <= budgetBytes) break;
        final size = await file.length();
        await file.delete();
        totalBytes -= size;
        DebugLogService().storage(
          'StorageService',
          'LRU Cache Eviction: purged ${file.path} to stay within budget',
        );
      }
    } catch (e, st) {
      DebugLogService().error(
        'StorageService',
        'Error enforcing cache budget',
        error: e,
        stackTrace: st,
      );
    }
  }

  /// Clear only auto-cached audio files (keeps user downloads intact)
  Future<void> clearStreamCache() async {
    if (kIsWeb) return;
    try {
      final dir = await getAudioCacheDirectory();
      if (dir == null || !await dir.exists()) return;
      final downloaded = await loadDownloadedSongs();
      final downloadedIds = downloaded.map((s) => s.id).toSet();

      await for (final entity in dir.list(recursive: false)) {
        if (entity is File) {
          final filename = entity.uri.pathSegments.last;
          final id = filename.split('.').first;
          if (_isLivePart(entity)) continue;
          if (!downloadedIds.contains(id) || filename.endsWith('.tmp')) {
            await entity.delete();
            if (!downloadedIds.contains(id)) {
              _knownLocalCacheIds.remove(id);
            }
          }
        }
      }
      DebugLogService().storage(
        'StorageService',
        'Cleared all transient stream cache',
      );
    } catch (_) {}
  }

  /// Customization preferences
  Future<int> getThemeModeIndex() async {
    final p = await prefs;
    return p.getInt('kuro_theme_mode') ?? 0;
  }

  Future<void> setThemeModeIndex(int index) async {
    final p = await prefs;
    await p.setInt('kuro_theme_mode', index);
  }

  /// The accent by name; null until the listener has picked one (or it was migrated).
  Future<String?> getAccentColorName() async {
    final p = await prefs;
    return p.getString('kuro_accent_name');
  }

  Future<void> setAccentColorName(String name) async {
    final p = await prefs;
    await p.setString('kuro_accent_name', name);
  }

  /// The position saved by earlier versions, before accents were stored by name.
  Future<int?> getLegacyAccentColorIndex() async {
    final p = await prefs;
    return p.getInt('kuro_accent_color');
  }

  Future<String> getAudioQuality() async {
    final p = await prefs;
    return p.getString(AppConstants.keyAudioQuality) ?? 'standard';
  }

  Future<void> setAudioQuality(String quality) async {
    final p = await prefs;
    await p.setString(AppConstants.keyAudioQuality, quality);
  }

  /// Last Played Song (Single-track Continue Listening Banner)
  Future<void> saveLastPlayedSong(SongModel song, {int positionMs = 0}) async {
    final p = await prefs;
    await p.setString(AppConstants.keyLastPlayedSong, jsonEncode(song.toMap()));
    await p.setInt(AppConstants.keyLastPlayedPositionMs, positionMs);
  }

  Future<SongModel?> loadLastPlayedSong() async {
    final p = await prefs;
    final jsonStr = p.getString(AppConstants.keyLastPlayedSong);
    if (jsonStr == null || jsonStr.isEmpty) return null;
    try {
      final map = jsonDecode(jsonStr) as Map<String, dynamic>;
      return SongModel.fromMap(map);
    } catch (_) {
      return null;
    }
  }

  Future<int> loadLastPlayedPositionMs() async {
    final p = await prefs;
    return p.getInt(AppConstants.keyLastPlayedPositionMs) ?? 0;
  }

  /// Home Screen Instant Hydration Cache
  Future<void> saveHomeCache(Map<String, dynamic> data) async {
    final p = await prefs;
    await p.setString(AppConstants.keyHomeCache, jsonEncode(data));
  }

  Future<Map<String, dynamic>?> loadHomeCache() async {
    final p = await prefs;
    final str = p.getString(AppConstants.keyHomeCache);
    if (str == null || str.isEmpty) return null;
    try {
      return jsonDecode(str) as Map<String, dynamic>;
    } catch (_) {
      return null;
    }
  }

  /// Algorithm & Fluid Animations Preferences
  Future<bool> getSmartRadio() async {
    final p = await prefs;
    return p.getBool(AppConstants.keySmartRadio) ?? true;
  }

  Future<void> setSmartRadio(bool enabled) async {
    final p = await prefs;
    await p.setBool(AppConstants.keySmartRadio, enabled);
  }

  /// Whether radio queues are limited to official artists (default on).
  Future<bool> getRadioOfficialOnly() async {
    final p = await prefs;
    return p.getBool(AppConstants.keyRadioOfficialOnly) ?? true;
  }

  Future<void> setRadioOfficialOnly(bool enabled) async {
    final p = await prefs;
    await p.setBool(AppConstants.keyRadioOfficialOnly, enabled);
  }

  /// How many songs keep a lyrics choice; the oldest are forgotten first.
  static const lyricsPrefsLimit = 300;

  /// The lyrics listing and timing shift the listener chose for [songId].
  Future<LyricsPref> loadLyricsPref(String songId) async {
    final all = await _lyricsPrefs();
    final entry = all[songId];
    return entry is Map<String, dynamic>
        ? LyricsPref.fromJson(entry)
        : LyricsPref.none;
  }

  /// Remembers [pref] for [songId]; a default one clears what was kept.
  Future<void> saveLyricsPref(String songId, LyricsPref pref) async {
    final all = await _lyricsPrefs();
    all.remove(songId);
    if (!pref.isDefault) all[songId] = pref.toJson();
    while (all.length > lyricsPrefsLimit) {
      all.remove(all.keys.first);
    }
    final p = await prefs;
    await p.setString(AppConstants.keyLyricsPrefs, jsonEncode(all));
  }

  Future<Map<String, dynamic>> _lyricsPrefs() async {
    final p = await prefs;
    final raw = p.getString(AppConstants.keyLyricsPrefs);
    if (raw == null || raw.isEmpty) return {};
    try {
      final data = jsonDecode(raw);
      return data is Map<String, dynamic> ? data : {};
    } catch (_) {
      return {};
    }
  }

  /// What the listener searched for, newest first.
  Future<List<String>> loadRecentSearches() async {
    final p = await prefs;
    return p.getStringList(AppConstants.keyRecentSearches) ?? const [];
  }

  Future<void> saveRecentSearches(List<String> searches) async {
    final p = await prefs;
    await p.setStringList(AppConstants.keyRecentSearches, searches);
  }

  /// Artists the listener has been skipping lately.
  Future<SkipMemory> loadSkipMemory() async {
    final p = await prefs;
    return SkipMemory.fromJson(p.getString(AppConstants.keySkipMemory));
  }

  Future<void> saveSkipMemory(SkipMemory memory) async {
    final p = await prefs;
    await p.setString(AppConstants.keySkipMemory, memory.toJson());
  }

  /// Browse ids of artist pages found so far, by artist key, so an artist is
  /// looked up once and not on every launch.
  Future<Map<String, String>> loadArtistIds() async {
    final p = await prefs;
    final raw = p.getString(AppConstants.keyArtistIds);
    if (raw == null || raw.isEmpty) return {};
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return {};
      return {
        for (final e in decoded.entries)
          if (e.key is String && e.value is String)
            e.key as String: e.value as String,
      };
    } catch (_) {
      return {};
    }
  }

  /// Keeps the newest [maxArtistIds] entries.
  static const maxArtistIds = 300;

  Future<void> saveArtistIds(Map<String, String> ids) async {
    final p = await prefs;
    final entries = ids.entries.toList();
    final kept = entries.length > maxArtistIds
        ? entries.sublist(entries.length - maxArtistIds)
        : entries;
    await p.setString(
      AppConstants.keyArtistIds,
      jsonEncode({for (final e in kept) e.key: e.value}),
    );
  }

  /// Artists the listener follows, newest first.
  Future<List<FollowedArtist>> loadFollowedArtists() async {
    final p = await prefs;
    final raw = p.getString(AppConstants.keyFollowedArtists);
    if (raw == null || raw.isEmpty) return [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return [];
      return [for (final e in decoded) ?FollowedArtist.fromMap(e)];
    } catch (_) {
      return [];
    }
  }

  Future<void> saveFollowedArtists(List<FollowedArtist> artists) async {
    final p = await prefs;
    await p.setString(
      AppConstants.keyFollowedArtists,
      jsonEncode([for (final a in artists) a.toMap()]),
    );
  }

  /// Artists the listener blocked ("Don't play this artist"), newest first.
  Future<List<BlockedArtist>> loadBlockedArtists() async {
    final p = await prefs;
    final raw = p.getString(AppConstants.keyBlockedArtists);
    if (raw == null || raw.isEmpty) return [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return [];
      return [for (final e in decoded) ?BlockedArtist.fromMap(e)];
    } catch (_) {
      return [];
    }
  }

  Future<void> saveBlockedArtists(List<BlockedArtist> artists) async {
    final p = await prefs;
    await p.setString(
      AppConstants.keyBlockedArtists,
      jsonEncode([for (final a in artists) a.toMap()]),
    );
  }

  /// Songs the listener blocked ("Don't play this song"), newest first.
  Future<List<BlockedSong>> loadBlockedSongs() async {
    final p = await prefs;
    final raw = p.getString(AppConstants.keyBlockedSongs);
    if (raw == null || raw.isEmpty) return [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return [];
      return [for (final e in decoded) ?BlockedSong.fromMap(e)];
    } catch (_) {
      return [];
    }
  }

  Future<void> saveBlockedSongs(List<BlockedSong> songs) async {
    final p = await prefs;
    await p.setString(
      AppConstants.keyBlockedSongs,
      jsonEncode([for (final s in songs) s.toMap()]),
    );
  }

  /// Combined lookup snapshot of blocked songs and artists for background
  /// radio and recommendation services.
  Future<BlocklistSnapshot> loadBlocklist() async {
    final results = await Future.wait([
      loadBlockedSongs(),
      loadBlockedArtists(),
    ]);
    return BlocklistSnapshot.fromItems(
      songs: results[0] as List<BlockedSong>,
      artists: results[1] as List<BlockedArtist>,
    );
  }

  /// The last "Artists you might like" list.
  Future<ArtistSuggestionCache?> loadArtistSuggestions() async {
    final p = await prefs;
    return ArtistSuggestionCache.fromJson(
      p.getString(AppConstants.keyArtistSuggestions),
    );
  }

  Future<void> saveArtistSuggestions(ArtistSuggestionCache cache) async {
    final p = await prefs;
    await p.setString(AppConstants.keyArtistSuggestions, cache.toJson());
  }

  /// The artist cards already built for priority artists (page id, portrait,
  /// audience), so the row does not look them up again.
  Future<ArtistSuggestionCache?> loadPriorityCards() async {
    final p = await prefs;
    return ArtistSuggestionCache.fromJson(
      p.getString(AppConstants.keyPriorityCards),
    );
  }

  Future<void> savePriorityCards(ArtistSuggestionCache cache) async {
    final p = await prefs;
    await p.setString(AppConstants.keyPriorityCards, cache.toJson());
  }

  /// How many songs a radio queue aims for. Never below 40.
  Future<int> getRadioTargetSize() async {
    final p = await prefs;
    final saved = p.getInt(AppConstants.keyRadioTargetSize) ?? 40;
    return saved < 40 ? 40 : saved;
  }

  Future<void> setRadioTargetSize(int size) async {
    final p = await prefs;
    await p.setInt(AppConstants.keyRadioTargetSize, size < 40 ? 40 : size);
  }

  Future<bool> getDynamicRecommendations() async {
    final p = await prefs;
    return p.getBool(AppConstants.keyDynamicRecommendations) ?? true;
  }

  Future<void> setDynamicRecommendations(bool enabled) async {
    final p = await prefs;
    await p.setBool(AppConstants.keyDynamicRecommendations, enabled);
  }

  /// First Launch & Onboarding Preferences
  Future<bool> isFirstLaunch() async {
    final p = await prefs;
    return p.getBool(AppConstants.keyFirstLaunch) ?? true;
  }

  Future<void> setFirstLaunchCompleted() async {
    final p = await prefs;
    await p.setBool(AppConstants.keyFirstLaunch, false);
  }

  Future<List<String>> getUserPreferences() async {
    final p = await prefs;
    return p.getStringList(AppConstants.keyUserVibes) ?? [];
  }

  Future<void> saveUserPreferences(List<String> vibes) async {
    final p = await prefs;
    await p.setStringList(AppConstants.keyUserVibes, vibes);
  }

  /// What the listener chose in the introduction. A listener from before the
  /// redesigned introduction has only the single list of names; that is read
  /// as a profile without artists.
  Future<OnboardingProfile> loadOnboardingProfile() async {
    final p = await prefs;
    final raw = p.getString(AppConstants.keyOnboardingProfile);
    if (raw != null && raw.isNotEmpty) {
      try {
        final profile = OnboardingProfile.fromMap(jsonDecode(raw));
        if (profile != null) return profile;
      } catch (_) {
        // Falls back to the older list below.
      }
    }
    return OnboardingProfile.fromVibes(
      p.getStringList(AppConstants.keyUserVibes) ?? [],
    );
  }

  /// Saves [profile], and its genres and moods in the older single list too,
  /// which Moods & Moments and the recommendations still read.
  Future<void> saveOnboardingProfile(OnboardingProfile profile) async {
    final p = await prefs;
    await p.setString(
      AppConstants.keyOnboardingProfile,
      jsonEncode(profile.toMap()),
    );
    await p.setStringList(AppConstants.keyUserVibes, profile.vibes);
  }

  /// Cover images remembered per Moods & Moments tile id, from when the tile
  /// was last opened, so tiles with no songs of the listener's own still show art.
  Future<Map<String, List<String>>> loadMoodCovers() async {
    final p = await prefs;
    final raw = p.getString(AppConstants.keyMoodCovers);
    if (raw == null || raw.isEmpty) return {};
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return {};
      return {
        for (final e in decoded.entries)
          if (e.key is String && e.value is List)
            e.key as String: [
              for (final u in e.value as List)
                if (u is String) u,
            ],
      };
    } catch (_) {
      return {};
    }
  }

  /// Remembers [covers] for tile [id]. The newest 40 tiles are kept.
  Future<void> saveMoodCovers(String id, List<String> covers) async {
    if (id.isEmpty || covers.isEmpty) return;
    final all = await loadMoodCovers();
    all.remove(id);
    all[id] = covers.take(4).toList();
    while (all.length > 40) {
      all.remove(all.keys.first);
    }
    final p = await prefs;
    await p.setString(AppConstants.keyMoodCovers, jsonEncode(all));
  }

  /// Real liquid glass on the glass pieces; off unless the listener turns it on.
  Future<bool> getLiquidGlass() async {
    final p = await prefs;
    return p.getBool(AppConstants.keyLiquidGlass) ?? false;
  }

  Future<void> setLiquidGlass(bool on) async {
    final p = await prefs;
    await p.setBool(AppConstants.keyLiquidGlass, on);
  }

  /// Splash Screen Toggle
  Future<bool> getSplashScreenEnabled() async {
    final p = await prefs;
    return p.getBool(AppConstants.keySplashScreenEnabled) ?? true;
  }

  Future<void> setSplashScreenEnabled(bool enabled) async {
    final p = await prefs;
    await p.setBool(AppConstants.keySplashScreenEnabled, enabled);
  }

  // Prefetch ahead count (default 3)
  Future<int> getPrefetchAheadCount() async {
    final p = await prefs;
    return (p.getInt(AppConstants.keyPrefetchAhead) ?? 3).clamp(0, 5);
  }

  Future<void> setPrefetchAheadCount(int count) async {
    final p = await prefs;
    await p.setInt(AppConstants.keyPrefetchAhead, count.clamp(0, 5));
  }

  /// Font Family
  Future<String> getFontFamily() async {
    final p = await prefs;
    return p.getString(AppConstants.keyFontFamily) ?? 'Default';
  }

  Future<void> setFontFamily(String family) async {
    final p = await prefs;
    await p.setString(AppConstants.keyFontFamily, family);
  }

  /// How big the lyrics are read: 0 small, 1 normal, 2 large.
  Future<int> getLyricsSize() async {
    final p = await prefs;
    return (p.getInt(AppConstants.keyLyricsSize) ?? 1).clamp(0, 2);
  }

  Future<void> setLyricsSize(int size) async {
    final p = await prefs;
    await p.setInt(AppConstants.keyLyricsSize, size.clamp(0, 2));
  }

  /// Dock Size ('standard', 'compact', 'spacious')
  Future<String> getDockSize() async {
    final p = await prefs;
    return p.getString(AppConstants.keyDockSize) ?? 'standard';
  }

  Future<void> setDockSize(String size) async {
    final p = await prefs;
    await p.setString(AppConstants.keyDockSize, size);
  }

  /// Mini Player Size ('standard', 'compact')
  Future<String> getMiniPlayerSize() async {
    final p = await prefs;
    return p.getString(AppConstants.keyMiniPlayerSize) ?? 'standard';
  }

  Future<void> setMiniPlayerSize(String size) async {
    final p = await prefs;
    await p.setString(AppConstants.keyMiniPlayerSize, size);
  }

  /// How the player page looks: 'cover' (the default), 'mesh', 'simple' or 'gradient'.
  ///
  /// The Cover banner replaced Mesh as the default, so a Mesh saved before that
  /// (it was only ever the default, never a deliberate pick that could be told
  /// apart) is moved to Cover once. Any choice made afterwards is kept.
  Future<String> getPlayerLook() async {
    final p = await prefs;
    final saved = p.getString(AppConstants.keyPlayerLook);
    if (!(p.getBool(AppConstants.keyPlayerLookBanner) ?? false)) {
      await p.setBool(AppConstants.keyPlayerLookBanner, true);
      if (saved == 'mesh') {
        await p.setString(AppConstants.keyPlayerLook, 'cover');
        return 'cover';
      }
    }
    return saved ?? 'cover';
  }

  Future<void> setPlayerLook(String look) async {
    final p = await prefs;
    await p.setString(AppConstants.keyPlayerLook, look);
  }

  /// The refresh rate asked of the screen: 'auto', 'system' or a number of Hz.
  Future<String> getRefreshRate() async {
    final p = await prefs;
    return p.getString(AppConstants.keyRefreshRate) ?? 'auto';
  }

  Future<void> setRefreshRate(String value) async {
    final p = await prefs;
    await p.setString(AppConstants.keyRefreshRate, value);
  }

  /// Whether the phone ticks when keys are pressed.
  Future<bool> getHaptics() async {
    final p = await prefs;
    return p.getBool(AppConstants.keyHaptics) ?? true;
  }

  Future<void> setHaptics(bool on) async {
    final p = await prefs;
    await p.setBool(AppConstants.keyHaptics, on);
  }

  Future<bool> getSkipSilence() async {
    final p = await prefs;
    return p.getBool(AppConstants.keySkipSilence) ?? false;
  }

  Future<void> setSkipSilence(bool on) async {
    final p = await prefs;
    await p.setBool(AppConstants.keySkipSilence, on);
  }

  /// Whether an age-restricted song may play from another upload of it (the
  /// open video). Off means it is skipped.
  Future<bool> getAgeAlternate() async {
    final p = await prefs;
    return p.getBool(AppConstants.keyAgeAlternate) ?? true;
  }

  Future<void> setAgeAlternate(bool on) async {
    final p = await prefs;
    await p.setBool(AppConstants.keyAgeAlternate, on);
  }

  /// Whether the player says when a song is skipped or switched.
  Future<bool> getPlaybackAlerts() async {
    final p = await prefs;
    return p.getBool(AppConstants.keyPlaybackAlerts) ?? true;
  }

  Future<void> setPlaybackAlerts(bool on) async {
    final p = await prefs;
    await p.setBool(AppConstants.keyPlaybackAlerts, on);
  }

  /// Seconds a song fades out (and the next fades in) at a change; 0 is off.
  Future<int> getSongFadeSeconds() async {
    final p = await prefs;
    return SongFadeRules.sanitise(p.getInt(AppConstants.keySongFade));
  }

  Future<void> setSongFadeSeconds(int seconds) async {
    final p = await prefs;
    await p.setInt(AppConstants.keySongFade, SongFadeRules.sanitise(seconds));
  }

  /// How long the sleep timer runs when the listener has not chosen a length.
  Future<int> getSleepDefaultMinutes() async {
    final p = await prefs;
    return SleepTimerRules.sanitiseDefault(
      p.getInt(AppConstants.keySleepDefault),
    );
  }

  Future<void> setSleepDefaultMinutes(int minutes) async {
    final p = await prefs;
    await p.setInt(AppConstants.keySleepDefault, minutes);
  }

  /// Whether the sleep timer lowers the volume over its last seconds.
  Future<bool> getSleepFadeOut() async {
    final p = await prefs;
    return p.getBool(AppConstants.keySleepFade) ?? true;
  }

  Future<void> setSleepFadeOut(bool on) async {
    final p = await prefs;
    await p.setBool(AppConstants.keySleepFade, on);
  }

  /// Whether downloads (and saving streamed songs for replay) wait for Wi-Fi.
  /// On unless the listener turned it off.
  Future<bool> getWifiOnlyDownloads() async {
    final p = await prefs;
    return p.getBool(AppConstants.keyWifiOnlyDownloads) ?? true;
  }

  Future<void> setWifiOnlyDownloads(bool on) async {
    final p = await prefs;
    await p.setBool(AppConstants.keyWifiOnlyDownloads, on);
  }

  /// The Download quality setting: [StreamQuality.low], [StreamQuality.standard],
  /// [StreamQuality.high], or [DownloadQuality.sameAsStreaming] (the default),
  /// which follows the Stream quality setting.
  Future<String> getDownloadQuality() async {
    final p = await prefs;
    return DownloadQuality.normalise(p.getString(AppConstants.keyDownloadQuality));
  }

  Future<void> setDownloadQuality(String quality) async {
    final p = await prefs;
    await p.setString(
      AppConstants.keyDownloadQuality,
      DownloadQuality.normalise(quality),
    );
  }

  /// The quality a download is made at: the Download quality setting, or the
  /// Stream quality when that is "same as streaming".
  Future<String> getEffectiveDownloadQuality() async {
    final chosen = await getDownloadQuality();
    if (chosen != DownloadQuality.sameAsStreaming) return chosen;
    return StreamQuality.normalise(await getAudioQuality());
  }

  /// The most the downloads may take, in MB; 0 means no limit.
  Future<int> getDownloadCapMB() async {
    final p = await prefs;
    return (p.getInt(AppConstants.keyDownloadCapMB) ?? 0).clamp(0, 1 << 30);
  }

  Future<void> setDownloadCapMB(int mb) async {
    final p = await prefs;
    await p.setInt(AppConstants.keyDownloadCapMB, mb < 0 ? 0 : mb);
  }

  /// Whether fetching in the background (playlists kept offline, most played
  /// songs) waits until the phone is charging. Off by default.
  Future<bool> getChargingOnly() async {
    final p = await prefs;
    return p.getBool(AppConstants.keyChargingOnly) ?? false;
  }

  Future<void> setChargingOnly(bool on) async {
    final p = await prefs;
    await p.setBool(AppConstants.keyChargingOnly, on);
  }

  /// How many of the most played songs are kept downloaded on their own;
  /// 0 means none (the default).
  Future<int> getAutoDownloadCount() async {
    final p = await prefs;
    return (p.getInt(AppConstants.keyAutoDownloadCount) ?? 0).clamp(0, 500);
  }

  /// Whether the songs the listener liked are kept on the phone (fetched on
  /// Wi-Fi, in the background). Off by default.
  Future<bool> getKeepFavorites() async {
    final p = await prefs;
    return p.getBool(AppConstants.keyKeepFavorites) ?? false;
  }

  Future<void> setKeepFavorites(bool on) async {
    final p = await prefs;
    await p.setBool(AppConstants.keyKeepFavorites, on);
  }

  Future<void> setAutoDownloadCount(int count) async {
    final p = await prefs;
    await p.setInt(AppConstants.keyAutoDownloadCount, count < 0 ? 0 : count);
  }

  /// How many times each song was played, with the song to fetch it again.
  Future<PlayCounts> loadPlayCounts() async {
    final p = await prefs;
    return PlayCounts.fromJson(p.getString(AppConstants.keyPlayCounts));
  }

  Future<void> savePlayCounts(PlayCounts counts) async {
    final p = await prefs;
    await p.setString(AppConstants.keyPlayCounts, counts.toJson());
  }

  Future<ListeningHabits> loadListeningHabits() async {
    final p = await prefs;
    return ListeningHabits.fromJson(
      p.getString(AppConstants.keyListeningHabits),
    );
  }

  Future<void> saveListeningHabits(ListeningHabits habits) async {
    final p = await prefs;
    await p.setString(AppConstants.keyListeningHabits, habits.toJson());
  }

  /// The size on disk of each of these songs' saved files. Songs with no file
  /// are left out.
  Future<Map<String, int>> savedFileSizes(Iterable<String> songIds) async {
    final sizes = <String, int>{};
    if (kIsWeb) return sizes;
    for (final id in songIds) {
      try {
        final path = await getLocalCachedPath(id);
        if (path != null) sizes[id] = await File(path).length();
      } catch (_) {}
    }
    return sizes;
  }

  /// When each of these songs' saved files was written.
  Future<Map<String, DateTime>> savedFileTimes(Iterable<String> songIds) async {
    final times = <String, DateTime>{};
    if (kIsWeb) return times;
    for (final id in songIds) {
      try {
        final path = await getLocalCachedPath(id);
        if (path != null) times[id] = await File(path).lastModified();
      } catch (_) {}
    }
    return times;
  }

  /// What a download the listener just asked for should do: go, wait for
  /// Wi-Fi, or ask first because it would use mobile data. Goes ahead when the
  /// connection cannot be told.
  Future<DownloadGate> downloadGate() async {
    try {
      final wifiOnly = await getWifiOnlyDownloads();
      if (await NetworkType.current() != NetworkKind.cellular) {
        return DownloadGate.go;
      }
      return wifiOnly ? DownloadGate.waitForWifi : DownloadGate.askCellular;
    } catch (_) {
      return DownloadGate.go;
    }
  }

  /// False when the listener asked for Wi-Fi only and the phone is on mobile
  /// data. True otherwise, including when that cannot be told.
  Future<bool> downloadsAllowedNow() async {
    try {
      if (!await getWifiOnlyDownloads()) return true;
      return await NetworkType.current() != NetworkKind.cellular;
    } catch (_) {
      return true;
    }
  }

  /// Equalizer Settings
  Future<bool> getEqualizerEnabled() async {
    final p = await prefs;
    return p.getBool(AppConstants.keyEqualizerEnabled) ?? false;
  }

  Future<void> setEqualizerEnabled(bool enabled) async {
    final p = await prefs;
    await p.setBool(AppConstants.keyEqualizerEnabled, enabled);
  }

  Future<String> getEqualizerPreset() async {
    final p = await prefs;
    return p.getString(AppConstants.keyEqualizerPreset) ?? 'Flat';
  }

  Future<void> setEqualizerPreset(String preset) async {
    final p = await prefs;
    await p.setString(AppConstants.keyEqualizerPreset, preset);
  }

  Future<List<double>> getEqualizerBands() async {
    final p = await prefs;
    final list = p.getStringList(AppConstants.keyEqualizerBands);
    if (list == null || list.isEmpty) {
      return [0.0, 0.0, 0.0, 0.0, 0.0];
    }
    return list.map((e) => double.tryParse(e) ?? 0.0).toList();
  }

  Future<void> setEqualizerBands(List<double> bands) async {
    final p = await prefs;
    await p.setStringList(
      AppConstants.keyEqualizerBands,
      bands.map((e) => e.toString()).toList(),
    );
  }

  /// Update checks
  Future<DateTime?> loadLastUpdateCheck() async {
    final p = await prefs;
    final millis = p.getInt(AppConstants.keyLastUpdateCheck);
    return millis == null ? null : DateTime.fromMillisecondsSinceEpoch(millis);
  }

  Future<void> saveLastUpdateCheck(DateTime when) async {
    final p = await prefs;
    await p.setInt(
      AppConstants.keyLastUpdateCheck,
      when.millisecondsSinceEpoch,
    );
  }

  /// The release the listener chose not to be asked about again.
  Future<String?> loadSkippedUpdate() async {
    final p = await prefs;
    return p.getString(AppConstants.keySkippedUpdate);
  }

  Future<void> saveSkippedUpdate(String version) async {
    final p = await prefs;
    await p.setString(AppConstants.keySkippedUpdate, version);
  }

  /// The release the listener went to fetch, kept so the new build can say
  /// what changed once it runs. `{'version': ..., 'notes': ...}`, or null.
  Future<Map<String, String>?> loadPendingUpdate() async {
    final p = await prefs;
    final text = p.getString(AppConstants.keyPendingUpdate);
    if (text == null || text.isEmpty) return null;
    try {
      final map = jsonDecode(text) as Map<String, dynamic>;
      final version = (map['version'] ?? '').toString();
      if (version.isEmpty) return null;
      return {'version': version, 'notes': (map['notes'] ?? '').toString()};
    } catch (_) {
      return null;
    }
  }

  Future<void> savePendingUpdate({
    required String version,
    required String notes,
  }) async {
    final p = await prefs;
    await p.setString(
      AppConstants.keyPendingUpdate,
      jsonEncode({'version': version, 'notes': notes}),
    );
  }

  Future<void> clearPendingUpdate() async {
    final p = await prefs;
    await p.remove(AppConstants.keyPendingUpdate);
  }

  /// The last app version that ran on this phone, used so direct APK upgrades
  /// still show "What's new" even if not initiated from the in-app Update sheet.
  Future<String?> loadLastSeenVersion() async {
    final p = await prefs;
    return p.getString(AppConstants.keyLastSeenVersion);
  }

  Future<void> saveLastSeenVersion(String version) async {
    final p = await prefs;
    await p.setString(AppConstants.keyLastSeenVersion, version);
  }

  /// Cached release notes for a specific version so "What's new" in Settings
  /// can re-open even when offline.
  Future<String?> loadCachedReleaseNotes(String version) async {
    final p = await prefs;
    final raw = p.getString(AppConstants.keyCachedReleaseNotes);
    if (raw == null || raw.isEmpty) return null;
    try {
      final map = jsonDecode(raw) as Map<String, dynamic>;
      if (map['version'] == version) {
        final notes = (map['notes'] ?? '').toString().trim();
        return notes.isEmpty ? null : notes;
      }
    } catch (_) {}
    return null;
  }

  Future<void> saveCachedReleaseNotes({
    required String version,
    required String notes,
  }) async {
    final p = await prefs;
    await p.setString(
      AppConstants.keyCachedReleaseNotes,
      jsonEncode({'version': version, 'notes': notes}),
    );
  }

  Future<bool> getAutoUpdateCheck() async {
    final p = await prefs;
    return p.getBool(AppConstants.keyAutoUpdateCheck) ?? true;
  }

  Future<void> setAutoUpdateCheck(bool enabled) async {
    final p = await prefs;
    await p.setBool(AppConstants.keyAutoUpdateCheck, enabled);
  }

  Future<bool> getPauseListeningHistory() async {
    final p = await prefs;
    return p.getBool(AppConstants.keyPauseListeningHistory) ?? false;
  }

  Future<void> setPauseListeningHistory(bool paused) async {
    final p = await prefs;
    await p.setBool(AppConstants.keyPauseListeningHistory, paused);
  }

  Future<String> getMobileAudioQuality() async {
    final p = await prefs;
    return StreamQuality.normalise(
      p.getString(AppConstants.keyMobileAudioQuality) ?? StreamQuality.standard,
    );
  }

  Future<void> setMobileAudioQuality(String quality) async {
    final p = await prefs;
    await p.setString(
      AppConstants.keyMobileAudioQuality,
      StreamQuality.normalise(quality),
    );
  }

  Future<bool> getSaveSearchHistory() async {
    final p = await prefs;
    return p.getBool(AppConstants.keySaveSearchHistory) ?? true;
  }

  Future<void> setSaveSearchHistory(bool enabled) async {
    final p = await prefs;
    await p.setBool(AppConstants.keySaveSearchHistory, enabled);
  }

  Future<void> clearRecentSearches() async {
    await saveRecentSearches(const []);
    recentSearchesRevision.value++;
  }

  Future<bool> getFollowSystemTheme() async {
    final p = await prefs;
    return p.getBool(AppConstants.keyFollowSystemTheme) ?? false;
  }

  Future<void> setFollowSystemTheme(bool enabled) async {
    final p = await prefs;
    await p.setBool(AppConstants.keyFollowSystemTheme, enabled);
  }

  Future<bool> getKeepScreenOnLyrics() async {
    final p = await prefs;
    return p.getBool(AppConstants.keyKeepScreenOnLyrics) ?? true;
  }

  Future<void> setKeepScreenOnLyrics(bool enabled) async {
    final p = await prefs;
    await p.setBool(AppConstants.keyKeepScreenOnLyrics, enabled);
  }

  Future<bool> getResumeOnHeadphones() async {
    final p = await prefs;
    return p.getBool(AppConstants.keyResumeOnHeadphones) ?? false;
  }

  Future<void> setResumeOnHeadphones(bool enabled) async {
    final p = await prefs;
    await p.setBool(AppConstants.keyResumeOnHeadphones, enabled);
  }

  /// Cached artist portraits (by primary artist key), bounded to [maxArtistIds].
  Future<Map<String, CachedArtistPortrait>> loadArtistPortraits() async {
    final p = await prefs;
    final raw = p.getString(AppConstants.keyArtistPortraits);
    if (raw == null || raw.isEmpty) return {};
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return {};
      final out = <String, CachedArtistPortrait>{};
      for (final e in decoded.entries) {
        if (e.key is! String) continue;
        final portrait = CachedArtistPortrait.fromMap(e.value);
        if (portrait != null) out[e.key as String] = portrait;
      }
      return out;
    } catch (_) {
      return {};
    }
  }

  Future<void> saveArtistPortraits(
    Map<String, CachedArtistPortrait> portraits,
  ) async {
    final p = await prefs;
    final entries = portraits.entries.toList();
    final kept = entries.length > maxArtistIds
        ? entries.sublist(entries.length - maxArtistIds)
        : entries;
    await p.setString(
      AppConstants.keyArtistPortraits,
      jsonEncode({for (final e in kept) e.key: e.value.toMap()}),
    );
  }

  /// Archived Year Wrapped summaries by calendar year.
  Future<Map<int, YearWrappedSummary>> loadWrappedArchive() async {
    final p = await prefs;
    return WrappedArchive.decode(p.getString(AppConstants.keyWrappedArchive));
  }

  Future<void> saveWrappedArchive(Map<int, YearWrappedSummary> archive) async {
    final p = await prefs;
    if (archive.isEmpty) {
      await p.remove(AppConstants.keyWrappedArchive);
    } else {
      await p.setString(
        AppConstants.keyWrappedArchive,
        WrappedArchive.encode(archive),
      );
    }
  }

  Future<int?> loadDismissedWrappedBannerYear() async {
    final p = await prefs;
    return p.getInt(AppConstants.keyWrappedBannerDismissedYear);
  }

  Future<void> dismissWrappedBannerForYear(int year) async {
    final p = await prefs;
    await p.setInt(AppConstants.keyWrappedBannerDismissedYear, year);
  }

  Future<int?> loadNotifiedWrappedYear() async {
    final p = await prefs;
    return p.getInt(AppConstants.keyWrappedNotifiedYear);
  }

  Future<void> markWrappedNotifiedForYear(int year) async {
    final p = await prefs;
    await p.setInt(AppConstants.keyWrappedNotifiedYear, year);
  }

  Future<void> clearWrappedNotifiedYear() async {
    final p = await prefs;
    await p.remove(AppConstants.keyWrappedNotifiedYear);
  }

  // ---- Audiophile, Signal-Path & Power-User Preferences --------------------

  Future<bool> getPreferPureAudio() async {
    final p = await prefs;
    return p.getBool(AppConstants.keyPreferPureAudio) ?? false;
  }

  Future<void> setPreferPureAudio(bool on) async {
    final p = await prefs;
    await p.setBool(AppConstants.keyPreferPureAudio, on);
  }

  Future<String> getPreferredAudioCodec() async {
    final p = await prefs;
    return AudioCodecPreference.normalise(
      p.getString(AppConstants.keyPreferredAudioCodec),
    );
  }

  Future<void> setPreferredAudioCodec(String codec) async {
    final p = await prefs;
    await p.setString(
      AppConstants.keyPreferredAudioCodec,
      AudioCodecPreference.normalise(codec),
    );
  }

  Future<bool> getVolumeNormalization() async {
    final p = await prefs;
    return p.getBool(AppConstants.keyVolumeNormalization) ?? false;
  }

  Future<void> setVolumeNormalization(bool on) async {
    final p = await prefs;
    await p.setBool(AppConstants.keyVolumeNormalization, on);
  }

  Future<bool> getShowAudioBadge() async {
    final p = await prefs;
    return p.getBool(AppConstants.keyShowAudioBadge) ?? false;
  }

  Future<void> setShowAudioBadge(bool on) async {
    final p = await prefs;
    await p.setBool(AppConstants.keyShowAudioBadge, on);
  }

  Future<bool> getNaturalPitch() async {
    final p = await prefs;
    return p.getBool(AppConstants.keyNaturalPitch) ?? false;
  }

  Future<void> setNaturalPitch(bool on) async {
    final p = await prefs;
    await p.setBool(AppConstants.keyNaturalPitch, on);
  }

  Future<String> getAudioFocusMode() async {
    final p = await prefs;
    return AudioFocusMode.normalise(p.getString(AppConstants.keyAudioFocusMode));
  }

  Future<void> setAudioFocusMode(String mode) async {
    final p = await prefs;
    await p.setString(
      AppConstants.keyAudioFocusMode,
      AudioFocusMode.normalise(mode),
    );
  }

  Future<bool> getConfirmReplaceQueue() async {
    final p = await prefs;
    return p.getBool(AppConstants.keyConfirmReplaceQueue) ?? false;
  }

  Future<void> setConfirmReplaceQueue(bool on) async {
    final p = await prefs;
    await p.setBool(AppConstants.keyConfirmReplaceQueue, on);
  }

  Future<double> getEqualizerPreampDb() async {
    final p = await prefs;
    return (p.getDouble(AppConstants.keyEqualizerPreampDb) ?? 0.0).clamp(
      -6.0,
      6.0,
    );
  }

  Future<void> setEqualizerPreampDb(double db) async {
    final p = await prefs;
    await p.setDouble(AppConstants.keyEqualizerPreampDb, db.clamp(-6.0, 6.0));
  }

  Future<bool> getEqualizerPreventClipping() async {
    final p = await prefs;
    return p.getBool(AppConstants.keyEqualizerPreventClipping) ?? true;
  }

  Future<void> setEqualizerPreventClipping(bool on) async {
    final p = await prefs;
    await p.setBool(AppConstants.keyEqualizerPreventClipping, on);
  }

  Future<Map<String, List<double>>> loadCustomEqualizerPresets() async {
    final p = await prefs;
    final raw = p.getString(AppConstants.keyCustomEqualizerPresets);
    if (raw == null || raw.isEmpty) return {};
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return {};
      final out = <String, List<double>>{};
      for (final e in decoded.entries) {
        if (e.key is! String || e.value is! List) continue;
        final name = (e.key as String).trim();
        final list = e.value as List;
        if (name.isEmpty || list.length != 5) continue;
        out[name] = [
          for (final v in list)
            (v is num ? v.toDouble() : double.tryParse('$v') ?? 0.0).clamp(
              -10.0,
              10.0,
            ),
        ];
      }
      return out;
    } catch (_) {
      return {};
    }
  }

  Future<void> saveCustomEqualizerPresets(
    Map<String, List<double>> presets,
  ) async {
    final p = await prefs;
    if (presets.isEmpty) {
      await p.remove(AppConstants.keyCustomEqualizerPresets);
    } else {
      await p.setString(
        AppConstants.keyCustomEqualizerPresets,
        jsonEncode(presets),
      );
    }
  }

  /// Technical stream metadata remembered per downloaded song id.
  Future<Map<String, AudioStreamSpec>> loadDownloadedStreamSpecs() async {
    final p = await prefs;
    final raw = p.getString(AppConstants.keyDownloadedStreamSpecs);
    if (raw == null || raw.isEmpty) return {};
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return {};
      final out = <String, AudioStreamSpec>{};
      for (final e in decoded.entries) {
        if (e.key is! String) continue;
        final spec = AudioStreamSpec.fromMap(e.value);
        if (spec != null) out[e.key as String] = spec;
      }
      return out;
    } catch (_) {
      return {};
    }
  }

  Future<void> saveDownloadedStreamSpec(
    String songId,
    AudioStreamSpec spec,
  ) async {
    if (songId.isEmpty) return;
    final all = await loadDownloadedStreamSpecs();
    all[songId] = spec;
    final p = await prefs;
    await p.setString(
      AppConstants.keyDownloadedStreamSpecs,
      jsonEncode({for (final e in all.entries) e.key: e.value.toMap()}),
    );
  }

  Future<void> removeDownloadedStreamSpec(String songId) =>
      removeDownloadedStreamSpecs([songId]);

  Future<void> removeDownloadedStreamSpecs(Iterable<String> songIds) async {
    final all = await loadDownloadedStreamSpecs();
    var changed = false;
    for (final id in songIds) {
      if (all.remove(id) != null) changed = true;
    }
    if (!changed) return;
    final p = await prefs;
    if (all.isEmpty) {
      await p.remove(AppConstants.keyDownloadedStreamSpecs);
    } else {
      await p.setString(
        AppConstants.keyDownloadedStreamSpecs,
        jsonEncode({for (final e in all.entries) e.key: e.value.toMap()}),
      );
    }
  }

  /// Resolves the [AudioStreamSpec] of a song stored on disk, or null when no
  /// local file exists.
  Future<AudioStreamSpec?> resolveLocalStreamSpec(
    String songId, {
    Duration? duration,
  }) async {
    if (kIsWeb || songId.isEmpty) return null;
    final path = await getLocalCachedPath(songId);
    if (path == null) return null;
    int? size;
    try {
      size = await File(path).length();
    } catch (_) {}
    final specs = await loadDownloadedStreamSpecs();
    return AudioStreamSpec.fromLocalFile(
      path,
      fileSizeBytes: size,
      saved: specs[songId],
      duration: duration,
    );
  }

  /// Returns downloaded songs whose local file is not yet a pure high-bitrate
  /// audio stream (e.g. older muxed `itag 18` `.m4a` or `< 120 kbps` saves).
  Future<List<SongModel>> findUpgradeableDownloads(
    Iterable<SongModel> downloadedSongs,
  ) async {
    if (kIsWeb) return const [];
    final specs = await loadDownloadedStreamSpecs();
    final upgradeable = <SongModel>[];
    for (final song in downloadedSongs) {
      final path = await getLocalCachedPath(song.id);
      if (path == null) continue;
      int? size;
      try {
        size = await File(path).length();
      } catch (_) {}
      final spec = AudioStreamSpec.fromLocalFile(
        path,
        fileSizeBytes: size,
        saved: specs[song.id],
        duration: song.duration,
      );
      if (!spec.isPureHighBitrate) {
        upgradeable.add(song);
      }
    }
    return upgradeable;
  }
}
