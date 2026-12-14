import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:just_audio/just_audio.dart';

import '../models/lyric_line.dart';
import '../models/song_model.dart';
import 'lyrics_service.dart';
import 'music_service.dart';
import 'offline_lyrics.dart';
import 'storage_service.dart';

/// Signature for resolving playable URIs for a track inside Wrapped previews.
typedef WrappedStreamResolver = Future<List<String>> Function(SongModel song);

/// Signature for resolving a song's highlight/chorus seek offset.
typedef WrappedChorusResolver = Future<Duration> Function(SongModel song);

/// Estimates the chorus / hook start position of a track so Wrapped previews
/// begin inside an energetic highlight rather than silent intros.
class ChorusSeekResolver {
  const ChorusSeekResolver._();

  static final RegExp _normPattern = RegExp(
    r'[^\p{L}\p{N}\s]+',
    unicode: true,
  );

  static String _normalizeLyric(String raw) => raw
      .toLowerCase()
      .replaceAll(RegExp(r'\([^)]*\)'), ' ')
      .replaceAll(RegExp(r'\[[^\]]*\]'), ' ')
      .replaceAll(_normPattern, ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();

  /// Scans synchronized [lines] for repeating chorus stanzas (>= 2 occurrences
  /// spaced >= 16s apart) falling inside the main chorus band of the song.
  static Duration? detectFromSyncedLines(
    List<LyricLine> lines, {
    Duration? trackDuration,
  }) {
    if (lines.length < 4) return null;
    final totalMs = (trackDuration != null && trackDuration > Duration.zero)
        ? trackDuration.inMilliseconds
        : lines.last.milliseconds + 20000;
    if (totalMs < 24000) return null;

    final minChorusMs = math.max(12000, (totalMs * 0.14).round());
    final maxChorusMs = math.min(totalMs - 16000, (totalMs * 0.72).round());
    if (maxChorusMs <= minChorusMs) return null;

    final cleaned = <({int ms, String norm})>[];
    for (final line in lines) {
      final norm = _normalizeLyric(line.text);
      if (norm.length >= 6) {
        cleaned.add((ms: line.milliseconds, norm: norm));
      }
    }
    if (cleaned.length < 4) return null;

    // Group 2-line hooks first, then fall back to single-line repeats.
    final hookOccurrences = <String, List<int>>{};
    for (var i = 0; i < cleaned.length - 1; i++) {
      final a = cleaned[i];
      final b = cleaned[i + 1];
      if ((b.ms - a.ms).abs() > 14000) continue;
      final key = '${a.norm} / ${b.norm}';
      hookOccurrences.putIfAbsent(key, () => []).add(a.ms);
    }

    Duration? bestFromBuckets(Map<String, List<int>> buckets) {
      int? bestMs;
      var bestScore = 0;
      for (final entry in buckets.entries) {
        final times = entry.value..sort();
        final distinct = <int>[];
        for (final t in times) {
          if (distinct.isEmpty || t - distinct.last >= 16000) {
            distinct.add(t);
          }
        }
        if (distinct.length < 2) continue;
        final candidate = distinct.firstWhere(
          (t) => t >= minChorusMs && t <= maxChorusMs,
          orElse: () => -1,
        );
        if (candidate < 0) continue;
        final score = distinct.length * 100 + entry.key.length.clamp(0, 60);
        if (score > bestScore ||
            (score == bestScore && bestMs != null && candidate < bestMs)) {
          bestScore = score;
          bestMs = candidate;
        }
      }
      if (bestMs == null) return null;
      return Duration(milliseconds: math.max(0, bestMs - 400));
    }

    final bigramHit = bestFromBuckets(hookOccurrences);
    if (bigramHit != null) return bigramHit;

    final lineOccurrences = <String, List<int>>{};
    for (final line in cleaned) {
      if (line.norm.length >= 10) {
        lineOccurrences.putIfAbsent(line.norm, () => []).add(line.ms);
      }
    }
    return bestFromBuckets(lineOccurrences);
  }

  /// Musical form fallback when no synced lyrics exist (~30% of track length,
  /// safely bounded away from very short clips and outros).
  static Duration fallbackPosition(Duration duration) {
    final secs = duration.inSeconds;
    if (secs <= 0) return const Duration(seconds: 42);
    if (secs <= 24) return Duration.zero;
    if (secs <= 56) {
      return Duration(seconds: (secs * 0.25).round().clamp(5, secs - 12));
    }
    final target = (secs * 0.30).round().clamp(22, math.max(22, secs - 28)).toInt();
    return Duration(seconds: target);
  }
}

/// Pluggable audio transport for [WrappedSoundtrackController] so unit tests
/// can verify playback, mute, fade-in, chorus seek, and stale-load cancellation.
abstract class WrappedAudioSink {
  bool get isPlaying;
  Future<void> playUri(
    String uri,
    double volume, {
    Duration startPosition = Duration.zero,
  });
  Future<void> setVolume(double volume);
  Future<void> pause();
  Future<void> resume();
  Future<void> stop();
  Future<void> dispose();
}

class _JustAudioWrappedSink implements WrappedAudioSink {
  _JustAudioWrappedSink(this.onPlayingChanged);

  final ValueChanged<bool> onPlayingChanged;
  AudioPlayer? _player;
  StreamSubscription<PlayerState>? _stateSub;
  bool _hasSource = false;

  AudioPlayer _ensure() {
    final existing = _player;
    if (existing != null) return existing;
    final created = AudioPlayer();
    _player = created;
    unawaited(created.setLoopMode(LoopMode.one));
    _stateSub = created.playerStateStream.listen((state) {
      onPlayingChanged(
        state.playing && state.processingState != ProcessingState.completed,
      );
    });
    return created;
  }

  @override
  bool get isPlaying => _player?.playing ?? false;

  @override
  Future<void> playUri(
    String uri,
    double volume, {
    Duration startPosition = Duration.zero,
  }) async {
    final p = _ensure();
    if (_hasSource) {
      await p.stop();
    }
    final isFile = uri.startsWith('file://');
    final requestedInitial = startPosition > Duration.zero
        ? startPosition
        : null;
    Duration? loadedDur;
    var appliedInitialSeek = false;
    if (requestedInitial != null) {
      try {
        loadedDur = isFile
            ? await p.setFilePath(
                uri.substring(7),
                initialPosition: requestedInitial,
              )
            : await p.setUrl(uri, initialPosition: requestedInitial);
        appliedInitialSeek = true;
      } catch (_) {
        // Fall back to default load + explicit seek if initialPosition fails.
      }
    }
    if (!appliedInitialSeek) {
      loadedDur = isFile
          ? await p.setFilePath(uri.substring(7))
          : await p.setUrl(uri);
    }
    _hasSource = true;
    if (startPosition > Duration.zero) {
      var safePos = startPosition;
      final exceedsKnownDuration =
          loadedDur != null &&
          loadedDur > Duration.zero &&
          safePos >= loadedDur - const Duration(seconds: 12);
      if (exceedsKnownDuration) {
        safePos = ChorusSeekResolver.fallbackPosition(loadedDur);
        appliedInitialSeek = false;
      }
      if (!appliedInitialSeek && safePos > Duration.zero) {
        try {
          await p.seek(safePos);
        } catch (_) {}
      }
    }
    await p.setVolume(volume);
    unawaited(p.play());
  }

  @override
  Future<void> setVolume(double volume) async {
    await _player?.setVolume(volume);
  }

  @override
  Future<void> pause() async {
    await _player?.pause();
  }

  @override
  Future<void> resume() async {
    await _player?.play();
  }

  @override
  Future<void> stop() async {
    if (!_hasSource) return;
    _hasSource = false;
    await _player?.stop();
  }

  @override
  Future<void> dispose() async {
    _hasSource = false;
    await _stateSub?.cancel();
    _stateSub = null;
    final p = _player;
    _player = null;
    if (p != null) {
      await p.dispose();
    }
  }
}

/// Ephemeral soundtrack controller for [WrappedStoryScreen]. Plays chapter
/// highlights inside an isolated player so the user's main queue, history, and
/// listening stats stay untouched.
class WrappedSoundtrackController {
  WrappedSoundtrackController({
    this.enabled = true,
    WrappedStreamResolver? streamResolver,
    WrappedChorusResolver? chorusResolver,
    WrappedAudioSink? audioSink,
    this.fadeDuration = const Duration(milliseconds: 280),
    this.resumeFadeDuration = const Duration(milliseconds: 200),
    this.fadeOutDuration = const Duration(milliseconds: 120),
  }) : _streamResolver = streamResolver ?? _defaultResolve,
       _chorusResolver = chorusResolver,
       _customChorusProvided = chorusResolver != null,
       _allowRemoteChorus = streamResolver == null && audioSink == null,
       _customSink = audioSink;

  final bool enabled;
  final WrappedStreamResolver _streamResolver;
  final WrappedChorusResolver? _chorusResolver;
  final bool _customChorusProvided;
  final bool _allowRemoteChorus;
  final WrappedAudioSink? _customSink;
  final Duration fadeDuration;
  final Duration resumeFadeDuration;
  final Duration fadeOutDuration;

  final Map<String, Duration> _chorusCache = {};
  final Map<String, Future<List<String>>> _preparedStreams = {};

  final ValueNotifier<SongModel?> currentTrack = ValueNotifier(null);
  final ValueNotifier<bool> muted = ValueNotifier(false);
  final ValueNotifier<bool> playing = ValueNotifier(false);
  final ValueNotifier<bool> loading = ValueNotifier(false);

  WrappedAudioSink? _sink;
  Timer? _fadeTimer;
  int _generation = 0;
  int _fadeId = 0;
  double _currentVolume = 0.0;
  bool _disposed = false;
  bool _hasLoadedSource = false;
  bool _lifecyclePaused = false;
  bool _wasActiveBeforeLifecycle = false;

  static const double _activeVolume = 0.62;

  bool get isLifecyclePaused => _lifecyclePaused;

  void _cancelFade() {
    _fadeId++;
    _fadeTimer?.cancel();
    _fadeTimer = null;
  }

  Future<void> _setSinkVolume(WrappedAudioSink sink, double volume) async {
    _currentVolume = volume;
    try {
      await sink.setVolume(volume);
    } catch (_) {}
  }

  void _startFadeIn(
    WrappedAudioSink sink,
    int gen, {
    required Duration duration,
    double fromVolume = 0.0,
  }) {
    _cancelFade();
    if (_disposed || muted.value || _lifecyclePaused || gen != _generation) {
      return;
    }
    if (duration <= Duration.zero) {
      unawaited(_setSinkVolume(sink, _activeVolume));
      return;
    }
    const totalSteps = 14;
    final stepMs = (duration.inMilliseconds / totalSteps).round().clamp(16, 80);
    final fadeToken = ++_fadeId;
    var step = 0;
    _currentVolume = fromVolume;
    _fadeTimer = Timer.periodic(Duration(milliseconds: stepMs), (timer) {
      if (_disposed ||
          fadeToken != _fadeId ||
          gen != _generation ||
          _lifecyclePaused ||
          muted.value) {
        timer.cancel();
        if (identical(_fadeTimer, timer)) _fadeTimer = null;
        return;
      }
      step++;
      final progress = (step / totalSteps).clamp(0.0, 1.0);
      // Ease-out curve brings previews to an audible level right away while
      // avoiding a hard click on frame 0.
      final inv = 1.0 - progress;
      final eased = 1.0 - inv * inv;
      final vol = fromVolume + (_activeVolume - fromVolume) * eased;
      unawaited(_setSinkVolume(sink, vol));
      if (step >= totalSteps) {
        timer.cancel();
        if (identical(_fadeTimer, timer)) _fadeTimer = null;
      }
    });
  }

  Future<void> _fadeOutActive(WrappedAudioSink sink, int gen) async {
    _cancelFade();
    if (!_hasLoadedSource ||
        !sink.isPlaying ||
        muted.value ||
        _currentVolume <= 0.02 ||
        fadeOutDuration <= Duration.zero) {
      return;
    }
    const steps = 4;
    final startVol = _currentVolume;
    final stepDelay = Duration(
      milliseconds: (fadeOutDuration.inMilliseconds / steps).round().clamp(
        16,
        50,
      ),
    );
    for (var i = 1; i <= steps; i++) {
      if (_disposed || gen != _generation || _lifecyclePaused) return;
      final t = 1.0 - (i / steps);
      await _setSinkVolume(sink, startVol * t);
      if (i < steps) {
        await Future<void>.delayed(stepDelay);
      }
    }
  }

  static Future<List<String>> _defaultResolve(SongModel song) async {
    final local = await StorageService().getLocalCachedPath(song.id);
    if (local != null) return ['file://$local'];
    return MusicService().resolveAudioStreamCandidates(
      song.id,
      title: song.title,
      artist: song.artist,
      duration: song.duration,
    );
  }

  WrappedAudioSink? _ensureSink() {
    if (!enabled || _disposed) return null;
    return _sink ??=
        _customSink ??
        _JustAudioWrappedSink((isPlaying) {
          if (!_disposed) playing.value = isPlaying;
        });
  }

  Future<List<String>> _resolveStreamsFor(
    SongModel song, {
    bool forceRefresh = false,
  }) {
    if (forceRefresh) {
      _preparedStreams.remove(song.id);
    }
    final existing = _preparedStreams[song.id];
    if (existing != null) return existing;
    final future = _streamResolver(song).then(
      (urls) {
        if (urls.isEmpty) {
          _preparedStreams.remove(song.id);
        }
        return urls;
      },
      onError: (Object err, StackTrace st) {
        _preparedStreams.remove(song.id);
        Error.throwWithStackTrace(err, st);
      },
    );
    _preparedStreams[song.id] = future;
    return future;
  }

  /// Resolves chorus timestamp from cache, custom resolver, or offline synced
  /// lyrics. When [includeRemote] is false, skips remote lyrics fetches so
  /// initial slide playback is never stalled waiting on a lyrics API request.
  Future<Duration> _resolveChorusStart(
    SongModel song, {
    bool includeRemote = true,
  }) async {
    final cached = _chorusCache[song.id];
    if (cached != null) return cached;
    if (_customChorusProvided) {
      try {
        final pos = await _chorusResolver!(song);
        _chorusCache[song.id] = pos;
        return pos;
      } catch (_) {
        return ChorusSeekResolver.fallbackPosition(song.duration);
      }
    }
    try {
      final saved = await OfflineLyrics.shared
          .read(song.id)
          .timeout(const Duration(milliseconds: 50), onTimeout: () => null);
      if (saved != null && saved.synced && saved.lines.isNotEmpty) {
        final hit = ChorusSeekResolver.detectFromSyncedLines(
          saved.lines,
          trackDuration: song.duration,
        );
        if (hit != null) {
          _chorusCache[song.id] = hit;
          return hit;
        }
      }
      if (includeRemote && _allowRemoteChorus && song.title.isNotEmpty) {
        final fetched = await LyricsService()
            .fetch(
              trackName: song.title,
              artistName: song.artist,
              songId: song.id,
              duration: song.duration,
            )
            .timeout(const Duration(milliseconds: 1300));
        if (fetched.synced && fetched.lines.isNotEmpty) {
          final hit = ChorusSeekResolver.detectFromSyncedLines(
            fetched.lines,
            trackDuration: song.duration,
          );
          if (hit != null) {
            _chorusCache[song.id] = hit;
            return hit;
          }
        }
      }
    } catch (_) {
      // Quietly fall back to structural chorus estimate.
    }
    final fallback = ChorusSeekResolver.fallbackPosition(song.duration);
    if (includeRemote) {
      _chorusCache[song.id] = fallback;
    }
    return fallback;
  }

  /// Pre-resolves stream candidates and local chorus metadata for [song] so
  /// subsequent [playTrack] calls can start immediately.
  void prepareTrack(SongModel song) {
    if (!enabled || _disposed || song.id.isEmpty) return;
    unawaited(_resolveStreamsFor(song).catchError((_) => const <String>[]));
    preloadChorus(song, includeRemote: false);
  }

  /// Lightly warms chorus offset cache for an upcoming slide's [song].
  void preloadChorus(SongModel song, {bool includeRemote = true}) {
    if (!enabled ||
        _disposed ||
        song.id.isEmpty ||
        _chorusCache.containsKey(song.id)) {
      return;
    }
    unawaited(_resolveChorusStart(song, includeRemote: includeRemote));
  }

  /// Starts streaming or playing [song] cleanly if enabled and not already live,
  /// gently fading out any previous preview and fading in from its chorus hook.
  Future<void> playTrack(SongModel song, {bool forceRestart = false}) async {
    if (_disposed || song.id.isEmpty) return;
    if (!forceRestart &&
        currentTrack.value?.id == song.id &&
        (playing.value || loading.value)) {
      return;
    }
    final gen = ++_generation;
    _cancelFade();
    currentTrack.value = song;
    final sink = _ensureSink();
    if (_lifecyclePaused) {
      _hasLoadedSource = false;
      _wasActiveBeforeLifecycle = true;
      return;
    }
    if (!enabled || sink == null) {
      _hasLoadedSource = false;
      return;
    }

    loading.value = true;
    try {
      // Kick off stream + local chorus lookup concurrently with any previous
      // track fade-out so slide transitions spend zero idle time waiting.
      final streamFuture = _resolveStreamsFor(song, forceRefresh: forceRestart);
      final Future<Duration> chorusFuture = _chorusCache.containsKey(song.id)
          ? Future.value(_chorusCache[song.id]!)
          : _resolveChorusStart(song, includeRemote: false);
      if (_hasLoadedSource &&
          sink.isPlaying &&
          !muted.value &&
          _currentVolume > 0.02 &&
          fadeOutDuration > Duration.zero) {
        await _fadeOutActive(sink, gen);
        if (_disposed || gen != _generation || _lifecyclePaused) return;
      }
      _hasLoadedSource = false;
      await sink.stop();
      final candidates = await streamFuture;
      if (_disposed || gen != _generation || _lifecyclePaused) return;
      final chorusPos = await chorusFuture.timeout(
        _customChorusProvided
            ? const Duration(milliseconds: 250)
            : const Duration(milliseconds: 60),
        onTimeout: () => ChorusSeekResolver.fallbackPosition(song.duration),
      );
      if (_disposed || gen != _generation || _lifecyclePaused) return;
      for (final url in candidates) {
        if (_disposed || gen != _generation || _lifecyclePaused) return;
        try {
          final startVol =
              muted.value || fadeDuration > Duration.zero ? 0.0 : _activeVolume;
          _currentVolume = startVol;
          await sink.playUri(url, startVol, startPosition: chorusPos);
          if (_disposed || gen != _generation || _lifecyclePaused) return;
          _hasLoadedSource = true;
          playing.value = true;
          loading.value = false;
          if (!muted.value && fadeDuration > Duration.zero) {
            _startFadeIn(sink, gen, duration: fadeDuration);
          }
          return;
        } catch (_) {
          // Try next stream candidate cleanly.
        }
      }
    } catch (_) {
      // Headless / offline failures fail silently; story continues uninterrupted.
    } finally {
      if (!_disposed && gen == _generation) {
        loading.value = false;
      }
    }
  }

  Future<void> toggleMute() async {
    if (_disposed) return;
    _cancelFade();
    final next = !muted.value;
    muted.value = next;
    final sink = _sink;
    if (sink == null) return;
    await _setSinkVolume(sink, next ? 0.0 : _activeVolume);
  }

  Future<void> togglePlayPause() async {
    if (_disposed) return;
    _cancelFade();
    _lifecyclePaused = false;
    _wasActiveBeforeLifecycle = false;
    final sink = _sink;
    if (sink == null) {
      playing.value = !playing.value;
      return;
    }
    try {
      if (sink.isPlaying) {
        await sink.pause();
        playing.value = false;
      } else {
        if (!muted.value && resumeFadeDuration > Duration.zero) {
          await _setSinkVolume(sink, 0.0);
        }
        await sink.resume();
        playing.value = true;
        if (!muted.value && resumeFadeDuration > Duration.zero) {
          _startFadeIn(sink, _generation, duration: resumeFadeDuration);
        }
      }
    } catch (_) {}
  }

  /// Pauses Wrapped preview playback and aborts pending loads when the app
  /// goes to the background, leaving the system media notification untouched.
  Future<void> pauseForLifecycle() async {
    if (_disposed || _lifecyclePaused) return;
    _cancelFade();
    _lifecyclePaused = true;
    _wasActiveBeforeLifecycle = playing.value || loading.value;
    _generation++;
    loading.value = false;
    final sink = _sink;
    if (sink != null && (sink.isPlaying || playing.value)) {
      try {
        await sink.pause();
      } catch (_) {}
    }
    playing.value = false;
  }

  /// Resumes Wrapped preview playback when returning to the foreground if it
  /// was active before minimizing.
  Future<void> resumeFromLifecycle() async {
    if (_disposed || !_lifecyclePaused) return;
    _lifecyclePaused = false;
    final shouldResume = _wasActiveBeforeLifecycle;
    _wasActiveBeforeLifecycle = false;
    if (!shouldResume || !enabled) return;
    final sink = _sink;
    final track = currentTrack.value;
    if (_hasLoadedSource && sink != null) {
      try {
        if (!muted.value && resumeFadeDuration > Duration.zero) {
          await _setSinkVolume(sink, 0.0);
        } else {
          await _setSinkVolume(sink, muted.value ? 0.0 : _activeVolume);
        }
        await sink.resume();
        if (!_disposed) {
          playing.value = true;
          if (!muted.value && resumeFadeDuration > Duration.zero) {
            _startFadeIn(sink, _generation, duration: resumeFadeDuration);
          }
        }
        return;
      } catch (_) {}
    }
    if (track != null) {
      await playTrack(track, forceRestart: true);
    }
  }

  Future<void> stop() async {
    _cancelFade();
    _generation++;
    _hasLoadedSource = false;
    _wasActiveBeforeLifecycle = false;
    _currentVolume = 0.0;
    if (_disposed) return;
    playing.value = false;
    loading.value = false;
    final sink = _sink;
    if (sink == null) return;
    try {
      await sink.stop();
    } catch (_) {}
  }

  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    _cancelFade();
    _generation++;
    _preparedStreams.clear();
    _chorusCache.clear();
    final sink = _sink;
    _sink = null;
    if (sink != null) {
      try {
        await sink.dispose();
      } catch (_) {}
    }
    currentTrack.dispose();
    muted.dispose();
    playing.dispose();
    loading.dispose();
  }
}
