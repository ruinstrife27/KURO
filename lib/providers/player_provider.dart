import 'dart:async';

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/services.dart' show MethodChannel;
import 'package:flutter/widgets.dart';

// Ensure Flutter binding is initialized before any platform channel usage.

import 'dart:math';
import 'package:just_audio/just_audio.dart';
import '../models/audio_stream_spec.dart';
import '../models/playback_snapshot.dart';
import '../models/song_model.dart';
import '../models/lyric_line.dart';
import '../models/lyrics_result.dart';
import '../services/chunked_youtube_audio_source.dart';
import '../services/music_service.dart';
import '../services/curated_radio_source.dart';
import '../services/radio_queue_source.dart';
import '../services/artist_key.dart';
import '../services/audio_equalizer.dart';
import '../services/audio_focus_service.dart';
import '../services/load_watchdog.dart';
import '../services/network_probe.dart';
import '../services/playback_transition_rules.dart';
import '../models/playback_notice.dart';
import '../services/lyrics_service.dart';
import '../services/media_session.dart';
import '../services/storage_service.dart';
import '../services/offline_lyrics.dart';
import '../services/sleep_timer_rules.dart';
import '../services/song_fade_rules.dart';
import '../services/stream_preloader.dart';
import '../services/debug_log_service.dart';
import '../services/recommendation_engine_service.dart';
import '../services/telemetry_service.dart';
import '../services/youtube_access.dart';
import '../services/youtube_ejs_solver.dart';
import '../utils/constants.dart';

export '../models/playback_snapshot.dart' show RepeatMode;

/// Replacements for the parts of playback that need a network or a device, so
/// tests can drive the failure and skip logic. The app passes none.
@visibleForTesting
class PlayerTestHooks {
  const PlayerTestHooks({
    this.loadAudio,
    this.isOnline,
    this.hasLocalCopy,
    this.loadStallTimeout,
    this.maxAutoSkips,
    this.recommendNext,
    this.recoveryDelays,
    this.equalizer,
    this.failureFor,
    this.alternateOf,
    this.setSkipSilence,
    this.setVolume,
    this.setPitch,
    this.streamSpecFor,
    this.saveForOffline,
    this.saveAfter,
    this.youtubeBlock,
  });

  /// Stands in for YouTube access block detection in unit tests.
  final YoutubeBlockKind? Function()? youtubeBlock;

  /// Stands in for the player's pitch control in unit tests.
  final Future<void> Function(double pitch)? setPitch;

  /// Supplies an [AudioStreamSpec] for stubbed [loadAudio] tests.
  final AudioStreamSpec? Function(SongModel song)? streamSpecFor;

  /// Stands in for saving a streamed song for offline replays, so tests can see
  /// which songs were saved and when.
  final Future<void> Function(String songId)? saveForOffline;

  /// How long a song plays before it is saved; shortened in tests.
  final Duration? saveAfter;

  /// Stands in for the player's skip-silence switch, so tests can see it.
  final Future<void> Function(bool on)? setSkipSilence;

  /// Stands in for the player's volume, so tests can hear the sleep fade-out.
  final Future<void> Function(double volume)? setVolume;

  /// Why a song has no stream, as the music service knows it.
  final StreamFailure? Function(String songId)? failureFor;

  /// The upload that plays in place of a song, if any.
  final SongModel? Function(String songId)? alternateOf;

  /// Stands in for the phone's equalizer, so tests can see what it was asked.
  final EqualizerEngine? equalizer;

  /// Loads [song] into the player. Returns true when loaded, false when it
  /// could not be, null when stale. A load that succeeds counts as ready.
  final Future<bool?> Function(
    SongModel song,
    bool Function() isStale,
    void Function() progress,
  )?
  loadAudio;
  final Future<bool> Function()? isOnline;
  final Future<bool> Function(String songId)? hasLocalCopy;
  final Duration? loadStallTimeout;
  final int? maxAutoSkips;

  /// Waits before each retry when the queue cannot move on; shortened in tests.
  final List<Duration>? recoveryDelays;

  /// Picks the song to add when the queue runs out (smart radio).
  final Future<SongModel?> Function(SongModel current, List<SongModel> queue)?
  recommendNext;
}

class PlayerProvider extends ChangeNotifier {
  // Expose the current explicit queue for UI and tests
  late final AudioPlayer _player;
  late final StreamPreloader _preloader;
  List<SongModel> get queue => _queue;

  final MusicService _musicService;
  final LyricsService _lyricsService;
  final StorageService _storageService = StorageService();
  final YoutubeAccessMonitor _accessMonitor;

  AudioPlayer get player => _player;

  late final EqualizerEngine _equalizerEngine;

  /// Whether this phone can change the sound with the equalizer.
  bool get equalizerSupported => _equalizerEngine.supported;

  /// [radioSourceFactory] builds the "similar songs" source for each radio
  /// session. Tests pass a fake; the app uses YouTube Music with a fallback.
  PlayerProvider({
    RadioQueueSource Function()? radioSourceFactory,
    StreamPreloader? streamPreloader,
    PlayerTestHooks? hooks,
    LyricsService? lyricsService,
    MusicService? musicService,
    YoutubeAccessMonitor? accessMonitor,
  }) : _musicService = musicService ?? MusicService(),
       _lyricsService = lyricsService ?? LyricsService(),
       _accessMonitor = accessMonitor ?? YoutubeAccessMonitor.instance,
       _radioSourceFactory = radioSourceFactory ?? CuratedRadioSource.standard,
       _hooks = hooks ?? const PlayerTestHooks() {
    // The platform channels behind AudioPlayer need the binding first. This is
    // idempotent, so it is safe in the app and in plain unit tests.
    WidgetsFlutterBinding.ensureInitialized();
    _preloader =
        streamPreloader ??
        StreamPreloader(
          resolve: (id) {
            final known = _queue.where((s) => s.id == id).firstOrNull;
            return _musicService.resolveAudioStreamCandidates(
              id,
              title: known?.title,
              artist: known?.artist,
              duration: known?.duration,
              allowAlternate: _ageAlternate,
              priority: SolverPriority.background,
            );
          },
          isBlocked: () =>
              _accessMonitor.state == YoutubeAccess.blocked ||
              _musicService.isRateLimited,
        );
    _equalizerEngine = _hooks.equalizer ?? defaultEqualizerEngine();
    final engine = _equalizerEngine;
    // Tuned for low-latency starts: small start threshold, bounded buffer.
    _player = AudioPlayer(
      audioPipeline: engine is AndroidEqualizerEngine
          ? AudioPipeline(
              androidAudioEffects: [engine.effect, engine.loudnessEnhancer],
            )
          : null,
      audioLoadConfiguration: const AudioLoadConfiguration(
        androidLoadControl: AndroidLoadControl(
          minBufferDuration: Duration(seconds: 15),
          maxBufferDuration: Duration(seconds: 45),
          bufferForPlaybackDuration: Duration(milliseconds: 250),
          bufferForPlaybackAfterRebufferDuration: Duration(milliseconds: 600),
          prioritizeTimeOverSizeThresholds: true,
        ),
        darwinLoadControl: DarwinLoadControl(
          automaticallyWaitsToMinimizeStalling: false,
        ),
      ),
    );
    _initAudioStreams();
    _initAudioDeviceEvents();
    _restoreFuture = _loadQueue(); // Load persisted queue on start
    Future.microtask(() => _loadPreferences());
  }

  static const MethodChannel _audioDevicesChannel = MethodChannel(
    'com.music.kuro/audio_devices',
  );
  static PlayerProvider? _activeAudioDeviceOwner;

  void _initAudioDeviceEvents() {
    _activeAudioDeviceOwner = this;
    _audioDevicesChannel.setMethodCallHandler((call) async {
      final owner = _activeAudioDeviceOwner;
      if (owner == null || owner._disposed) return;
      if (call.method == 'headsetConnected') {
        await owner.handleHeadsetConnected();
      }
    });
  }

  /// Resumes a paused track when wired or Bluetooth headphones connect and the
  /// listener opted into [StorageService.getResumeOnHeadphones].
  Future<void> handleHeadsetConnected() async {
    if (_disposed || _isPlaying || _player.playing || _isLoading) return;
    if (currentSong == null) return;
    if (!await _storageService.getResumeOnHeadphones()) return;
    if (_disposed || _isPlaying || _player.playing || currentSong == null) {
      return;
    }
    await togglePlayPause();
  }

  late final Future<void> _restoreFuture;

  /// Completes once the persisted playback queue and state have finished
  /// hydrating (safe to await during boot).
  Future<void> get restoreReady => _restoreFuture;

  bool _restoreDone = false;
  bool _userTouchedQueue = false;
  Duration? _pendingResumePosition;
  bool _persistQueued = false;
  DateTime? _lastPositionCheckpoint;

  // Load persisted queue & playback state on provider creation
  Future<void> _loadQueue() async {
    try {
      final snapshot = await _storageService.loadPlaybackState();
      if (_disposed || _userTouchedQueue || _queue.isNotEmpty) return;

      if (snapshot != null) {
        if (snapshot.isEmpty) return;
        _queue = List.of(snapshot.queue);
        _originalQueue =
            snapshot.originalQueue != null && snapshot.originalQueue!.isNotEmpty
            ? List.of(snapshot.originalQueue!)
            : List.of(_queue);
        _currentIndex = snapshot.currentIndex.clamp(0, _queue.length - 1);
        _queueLabel = snapshot.queueLabel;
        _isShuffle = snapshot.isShuffle;
        _repeatMode = snapshot.repeatMode;
        _radioSeed = snapshot.radioSeed;
        _radioAddedIds
          ..clear()
          ..addAll(snapshot.radioAddedIds);
        _extendWithRadio =
            snapshot.extendWithRadio || snapshot.radioSeed != null;

        final songDur = currentSong?.duration ?? Duration.zero;
        final savedPos = Duration(milliseconds: snapshot.positionMs);
        if (savedPos > Duration.zero &&
            (songDur <= Duration.zero ||
                savedPos < songDur - const Duration(seconds: 2))) {
          _pendingResumePosition = savedPos;
          _position = savedPos;
          _lastTick = savedPos;
        }
        _duration = songDur;
        notifyListeners();
        return;
      }

      // Legacy fallback for upgrades from versions that only stored kuro_queue
      // + kuro_last_played_song.
      final saved = await _storageService.loadQueue();
      final last = await _storageService.loadLastPlayedSong();
      if (_disposed || _userTouchedQueue || _queue.isNotEmpty) return;
      if (saved.isNotEmpty) {
        _queue = restoredQueue(saved, last);
        _originalQueue = List.from(_queue);
        _currentIndex = _queue.isNotEmpty ? restoredIndex(_queue, last) : -1;
        _duration = currentSong?.duration ?? Duration.zero;
        notifyListeners();
      }
    } finally {
      _restoreDone = true;
    }
  }

  PlaybackSnapshot _buildSnapshot({int? positionMsOverride}) {
    if (_queue.isEmpty) return PlaybackSnapshot.empty;
    final pos =
        positionMsOverride ??
        (_pendingResumePosition != null
            ? _pendingResumePosition!.inMilliseconds
            : _position.inMilliseconds);
    return PlaybackSnapshot(
      queue: List.of(_queue),
      originalQueue: _isShuffle ? List.of(_originalQueue) : null,
      currentIndex: _currentIndex.clamp(0, _queue.length - 1),
      queueLabel: _queueLabel,
      isShuffle: _isShuffle,
      repeatMode: _repeatMode,
      positionMs: pos < 0 ? 0 : pos,
      radioSeed: _radioSeed,
      radioAddedIds: _radioAddedIds.toList(growable: false),
      extendWithRadio:
          _extendWithRadio || _radio != null || _radioSeed != null,
      savedAtMs: DateTime.now().millisecondsSinceEpoch,
    );
  }

  Future<void> _persistState({int? positionMsOverride}) async {
    _persistQueued = false;
    if (_disposed) return;
    final snapshot = _buildSnapshot(positionMsOverride: positionMsOverride);
    try {
      await _storageService.savePlaybackState(snapshot);
    } catch (_) {
      // Persistence must never interrupt playback.
    }
  }

  void _schedulePersistState() {
    if (_persistQueued || _disposed) return;
    _persistQueued = true;
    Future.microtask(() {
      if (!_persistQueued) return;
      _persistQueued = false;
      if (!_disposed) unawaited(_persistState());
    });
  }

  /// Flushes the current queue and playback position immediately to storage.
  /// Safe to call when the app moves to background or pauses.
  Future<void> flushPlaybackState() async {
    if (_disposed || !_restoreDone) return;
    if (_queue.isEmpty && !_userTouchedQueue) return;
    await _persistState();
    final song = currentSong;
    if (song != null) {
      final pos = _pendingResumePosition ?? _position;
      try {
        await _storageService.saveLastPlayedSong(
          song,
          positionMs: pos.inMilliseconds,
        );
      } catch (_) {}
    }
  }

  /// The saved queue as it is brought back at start. The queue is only saved
  /// when it is edited, so its first song is not the one the listener last
  /// played; that one must be the current song (Home's "Continue listening" and
  /// the mini player show it). When it is not in the saved queue it is put in
  /// front.
  @visibleForTesting
  static List<SongModel> restoredQueue(List<SongModel> saved, SongModel? last) {
    if (last == null || saved.any((s) => s.id == last.id)) return saved;
    return [last, ...saved];
  }

  /// Where the current song is in [queue]: the last played one, else the first.
  @visibleForTesting
  static int restoredIndex(List<SongModel> queue, SongModel? last) {
    if (last == null) return 0;
    final i = queue.indexWhere((s) => s.id == last.id);
    return i < 0 ? 0 : i;
  }

  int _prefetchAhead = 3; // number of upcoming tracks to pre-resolve/prefetch
  int get prefetchAhead => _prefetchAhead;

  Future<void> setPrefetchAhead(int count) async {
    final clamped = count.clamp(0, 5);
    if (_prefetchAhead == clamped) return;
    _prefetchAhead = clamped;
    notifyListeners();
    if (_prefetchAhead > 0) warmUpcoming();
    await _storageService.setPrefetchAheadCount(_prefetchAhead);
  }

  // Explicit queue state
  List<SongModel> _queue = [];
  List<SongModel> _originalQueue = [];
  int _currentIndex = -1;

  /// Bumped on every track change. A load that started under an older value is
  /// stale and abandons its work (see [_loadAndPlayCurrent]).
  int _playGeneration = 0;

  @visibleForTesting
  int get playGeneration => _playGeneration;

  int get currentIndex => _currentIndex;

  SongModel? get currentSong {
    if (_currentIndex >= 0 && _currentIndex < _queue.length) {
      return _queue[_currentIndex];
    }
    return null;
  }

  // Playing a list (a playlist, the library, a mood page) makes that list the
  // queue, starting at the chosen song, so every view of the queue and every
  // queue operation works on what is really playing.

  /// Name of the list the queue came from, or null.
  String? _queueLabel;
  String? get queueLabel => _queueLabel;

  /// True while a list is playing that should be followed by a radio of
  /// similar songs once it nears its end.
  bool _extendWithRadio = false;

  /// How many songs are left after the current one.
  int get upNextCount => _currentIndex < 0
      ? _queue.length
      : max(0, _queue.length - 1 - _currentIndex);

  /// Index of the track after the current one, or null when playback would
  /// stop. Pure: never changes state.
  int? _peekNextIndex() {
    final list = _queue;
    if (list.isEmpty) return null;
    var index = _currentIndex;
    for (var step = 0; step < list.length; step++) {
      index++;
      if (index >= list.length) {
        if (_repeatMode != RepeatMode.all) return null;
        index = 0;
      }
      // Songs that already failed to load or are blocked are not offered.
      if (!_failedIds.contains(list[index].id) && !_isBlocked(list[index])) {
        return index;
      }
    }
    return null;
  }

  /// Index of the track before the current one, or null when there is none.
  int? _peekPreviousIndex() {
    final list = _queue;
    if (list.isEmpty) return null;
    var index = _currentIndex;
    for (var step = 0; step < list.length; step++) {
      index--;
      if (index < 0) {
        if (_repeatMode != RepeatMode.all) return null;
        index = list.length - 1;
      }
      if (!_isBlocked(list[index])) return index;
    }
    return null;
  }

  /// The track that Next would play. Reading this never changes playback
  /// state. Shuffle order comes from [toggleShuffle], which reorders the queue.
  SongModel? get nextSong {
    final index = _peekNextIndex();
    return index == null ? null : _queue[index];
  }

  // Private test hook for deterministic randomness
  Random? _testRandom;
  Random? _rng;

  Random get _random => _testRandom ?? (_rng ??= Random());

  /// Enable or disable shuffle (used by UI and tests). Delegates to
  /// [toggleShuffle] so the queue order always matches the flag.
  void setShuffle(bool value) {
    if (_isShuffle != value) toggleShuffle();
  }

  /// Set test random instance for deterministic behavior in unit tests.
  @visibleForTesting
  void setTestRandom(Random random) {
    _testRandom = random;
  }

  bool _isPlaying = false;
  bool _isLoading = false;
  bool _isBuffering = false;
  // The position moves about five times a second. It lives in its own notifier
  // so those ticks only rebuild what draws the position (the progress bar, the
  // scrubber, the lyric gap dots), not every widget that watches the player.
  final ValueNotifier<Duration> _positionNotifier = ValueNotifier(
    Duration.zero,
  );
  Duration get _position => _positionNotifier.value;
  set _position(Duration value) => _positionNotifier.value = value;
  Duration _duration = Duration.zero;
  Duration _bufferedPosition = Duration.zero;

  bool get isPlaying => _isPlaying;
  bool get isLoading => _isLoading;
  bool get isBuffering => _isBuffering;
  Duration get position => _position;

  /// The playing position, which changes on every tick. Widgets that show it
  /// listen to this instead of watching the whole provider, which no longer
  /// notifies for a tick.
  ValueListenable<Duration> get positionListenable => _positionNotifier;
  Duration get duration => _duration;
  Duration get bufferedPosition => _bufferedPosition;

  // Slow Network Detection
  bool _isSlowNetwork = false;
  bool get isSlowNetwork => _isSlowNetwork;
  void clearSlowNetwork() {
    _isSlowNetwork = false;
    notifyListeners();
  }

  // Equalizer & DSP State
  bool _isEqualizerEnabled = false;
  String _equalizerPreset = 'Flat';
  List<double> _equalizerBands = [0.0, 0.0, 0.0, 0.0, 0.0];
  double _equalizerPreampDb = 0.0;
  bool _equalizerPreventClipping = true;
  Map<String, List<double>> _customEqualizerPresets = {};
  bool _equalizerUserModified = false; // prevent background prefs overwrite

  bool _volumeNormalization = false;
  bool _naturalPitch = false;
  String _audioFocusMode = AudioFocusMode.duck;
  AudioStreamSpec? _activeStreamSpec;

  bool get isEqualizerEnabled => _isEqualizerEnabled;
  String get equalizerPreset => _equalizerPreset;
  List<double> get equalizerBands => List.unmodifiable(_equalizerBands);
  double get equalizerPreampDb => _equalizerPreampDb;
  bool get equalizerPreventClipping => _equalizerPreventClipping;
  Map<String, List<double>> get customEqualizerPresets =>
      Map.unmodifiable(_customEqualizerPresets);
  Map<String, List<double>> get allEqualizerPresets => {
    ...equalizerPresets,
    ..._customEqualizerPresets,
  };
  double get effectiveEqualizerPreampDb => LoudnessNormalizer.effectivePreampDb(
    preampDb: _equalizerPreampDb,
    preventClipping: _equalizerPreventClipping,
    eqEnabled: _isEqualizerEnabled,
    bands: _equalizerBands,
  );

  bool get volumeNormalization => _volumeNormalization;
  bool get naturalPitch => _naturalPitch;
  String get audioFocusMode => _audioFocusMode;

  /// Technical signal-path info (codec, bitrate, sample rate, loudness) for the
  /// track currently loaded or playing.
  AudioStreamSpec? get activeStreamSpec => _activeStreamSpec;

  // Controls
  bool _isShuffle = false;
  RepeatMode _repeatMode = RepeatMode.off;
  bool get isShuffle => _isShuffle;
  RepeatMode get repeatMode => _repeatMode;

  // Lyrics
  List<LyricLine> _lyrics = [];
  int _activeLyricIndex = 0;
  bool _isLoadingLyrics = false;

  List<LyricLine> get lyrics => _lyrics;
  int get activeLyricIndex => _activeLyricIndex;
  bool get isLoadingLyrics => _isLoadingLyrics;

  // Sleep Timer
  Timer? _sleepTimer;
  Duration? _sleepTimerRemaining;
  Duration? get sleepTimerRemaining => _sleepTimerRemaining;
  bool _stopAtEndOfSong = false;

  /// True while the sleep timer is set to pause when the playing song finishes.
  bool get stopAtEndOfSong => _stopAtEndOfSong;

  // Error feedback
  String? _errorMessage;
  String? get errorMessage => _errorMessage;
  void clearError() {
    _errorMessage = null;
    notifyListeners();
  }

  // Playback notices: told to the listener once, as a toast.
  PlaybackNotice? _notice;
  int _noticeCount = 0;

  /// The latest thing the listener should be told, until [clearNotice].
  PlaybackNotice? get notice => _notice;

  /// Called by the screen once the notice has been shown.
  void clearNotice() {
    if (_notice == null) return;
    _notice = null;
  }

  void _say(String message, {String? detail, bool problem = true}) {
    if (!_playbackAlerts) return;
    _notice = PlaybackNotice(
      id: ++_noticeCount,
      message: message,
      detail: detail,
      problem: problem,
    );
  }

  StreamFailure? _failureOf(String id) =>
      (_hooks.failureFor ?? _musicService.failureFor)(id);

  SongModel? _alternateOf(String id) =>
      (_hooks.alternateOf ?? _musicService.alternateOf)(id);

  /// True when YouTube wants a signed-in adult account for [id] and no other
  /// upload could be found.
  bool _isAgeBlocked(String id) =>
      _failureOf(id)?.kind == StreamFailureKind.ageRestricted &&
      _alternateOf(id) == null;

  /// Tells the listener a song plays from another upload.
  void _announceAlternate(SongModel song) {
    if (_alternateOf(song.id) == null) return;
    final age = _failureOf(song.id)?.kind == StreamFailureKind.ageRestricted;
    _say(
      age ? 'Playing the video version' : 'Playing another upload',
      detail: age
          ? '"${song.title}" is age-restricted on YouTube.'
          : '"${song.title}" could not be streamed.',
      problem: false,
    );
  }

  // Streams subscriptions
  StreamSubscription? _playerStateSub;
  StreamSubscription? _playbackEventSub;
  StreamSubscription? _positionSub;
  StreamSubscription? _durationSub;
  StreamSubscription? _bufferedPositionSub;

  void _initAudioStreams() {
    _playbackEventSub = _player.playbackEventStream.listen(
      (_) {},
      onError: (Object e, StackTrace st) {
        DebugLogService().error(
          'ExoPlayer',
          'Playback stream error',
          error: e,
          stackTrace: st,
        );
      },
    );

    _playerStateSub = _player.playerStateStream.listen((state) {
      final droppedMidStream =
          _hooks.loadAudio == null &&
          _everReadyForCurrent &&
          _sourceSet &&
          !_isLoading &&
          state.processingState == ProcessingState.idle &&
          state.playing;
      _isPlaying = droppedMidStream ? false : state.playing;
      _isBuffering = state.processingState == ProcessingState.buffering;
      _isLoading = state.processingState == ProcessingState.loading;
      DebugLogService().player(
        'ExoPlayer',
        'State change: playing=${state.playing}, state=${state.processingState.name}',
      );

      if (droppedMidStream) {
        _everReadyForCurrent = false;
        _sourceSet = false;
        final song = currentSong;
        if (song != null) {
          _musicService.forgetStream(song.id);
          final resumeAt = _pendingResumePosition ?? _position;
          if (_midStreamReloadedFor != song.id) {
            _midStreamReloadedFor = song.id;
            unawaited(_recoverMidStreamDrop(song, _playGeneration, resumeAt));
            return;
          }
          _pendingResumePosition = resumeAt;
          unawaited(_player.pause().catchError((Object _) {}));
          notifyListeners();
          unawaited(_handleLoadFailure(song, _playGeneration));
          return;
        }
      }

      // Any state change is progress for a load that is waiting on the player.
      _loadWatchdog?.poke();
      if (_sourceSet &&
          (state.processingState == ProcessingState.ready ||
              state.processingState == ProcessingState.completed)) {
        _audioReady();
      }

      if (state.processingState == ProcessingState.completed) {
        _onTrackCompleted();
      }
      notifyListeners();
    });

    _positionSub = _player.positionStream.listen(_onPosition);

    _durationSub = _player.durationStream.listen((dur) {
      if (dur != null) {
        _duration = dur;
        notifyListeners();
      }
    });

    _bufferedPositionSub = _player.bufferedPositionStream.listen((buf) {
      if (buf > _bufferedPosition) _loadWatchdog?.poke();
      _bufferedPosition = buf;
      notifyListeners();
    });
  }

  // Playback preferences kept with the player (read here, saved on change).
  bool _skipSilence = false;
  bool _ageAlternate = true;
  bool _playbackAlerts = true;
  int _sleepDefaultMinutes = SleepTimerRules.defaultMinutes;
  int _songFadeSeconds = 0;
  bool _sleepFadeOut = true;

  /// Seconds a song fades out and the next fades in; 0 is off.
  int get songFadeSeconds => _songFadeSeconds;

  /// The length the sleep timer starts with unless another is chosen.
  int get sleepDefaultMinutes => _sleepDefaultMinutes;

  /// The sleep timer lowers the volume over its last seconds.
  bool get sleepFadeOut => _sleepFadeOut;

  /// Jump over quiet gaps in songs.
  bool get skipSilence => _skipSilence;

  /// An age-restricted song may play from another upload of it.
  bool get ageAlternate => _ageAlternate;

  /// Say when a song is skipped or switched.
  bool get playbackAlerts => _playbackAlerts;

  Future<void> _applySkipSilence() async {
    try {
      final hook = _hooks.setSkipSilence;
      if (hook != null) {
        await hook(_skipSilence);
      } else {
        await _player.setSkipSilenceEnabled(_skipSilence);
      }
    } catch (_) {}
  }

  Future<void> setSkipSilence(bool on) async {
    _skipSilence = on;
    notifyListeners();
    unawaited(_applySkipSilence());
    await _storageService.setSkipSilence(on);
  }

  Future<void> setAgeAlternate(bool on) async {
    _ageAlternate = on;
    notifyListeners();
    await _storageService.setAgeAlternate(on);
  }

  Future<void> setPlaybackAlerts(bool on) async {
    _playbackAlerts = on;
    notifyListeners();
    await _storageService.setPlaybackAlerts(on);
  }

  Future<void> setSongFadeSeconds(int seconds) async {
    _songFadeSeconds = SongFadeRules.sanitise(seconds);
    notifyListeners();
    if (_songFadeSeconds == 0) {
      // Off: nothing may be left quiet.
      _fadeInTimer?.cancel();
      _fadeInTimer = null;
      _setFadeVolume(1);
    }
    await _storageService.setSongFadeSeconds(_songFadeSeconds);
  }

  Future<void> setSleepDefaultMinutes(int minutes) async {
    _sleepDefaultMinutes = minutes == SleepTimerRules.endOfSong
        ? SleepTimerRules.endOfSong
        : SleepTimerRules.clampMinutes(minutes);
    notifyListeners();
    await _storageService.setSleepDefaultMinutes(_sleepDefaultMinutes);
  }

  Future<void> setSleepFadeOut(bool on) async {
    _sleepFadeOut = on;
    notifyListeners();
    await _storageService.setSleepFadeOut(on);
  }

  Future<void> _loadPreferences() async {
    try {
      _skipSilence = await _storageService.getSkipSilence();
      _ageAlternate = await _storageService.getAgeAlternate();
      _playbackAlerts = await _storageService.getPlaybackAlerts();
      _sleepDefaultMinutes = await _storageService.getSleepDefaultMinutes();
      _sleepFadeOut = await _storageService.getSleepFadeOut();
      _songFadeSeconds = await _storageService.getSongFadeSeconds();
      _volumeNormalization = await _storageService.getVolumeNormalization();
      _naturalPitch = await _storageService.getNaturalPitch();
      _audioFocusMode = await _storageService.getAudioFocusMode();
      unawaited(AudioFocusService.apply(_audioFocusMode));
      if (_skipSilence) unawaited(_applySkipSilence());
    } catch (_) {}
    bool loadEqualizer = false;
    bool? enabled;
    String? preset;
    List<double>? bands;
    double? preampDb;
    bool? preventClipping;
    Map<String, List<double>>? customPresets;
    try {
      customPresets = await _storageService.loadCustomEqualizerPresets();
      if (!_equalizerUserModified) {
        enabled = await _storageService.getEqualizerEnabled();
        preset = await _storageService.getEqualizerPreset();
        bands = await _storageService.getEqualizerBands();
        preampDb = await _storageService.getEqualizerPreampDb();
        preventClipping = await _storageService.getEqualizerPreventClipping();
        loadEqualizer = true;
      }
    } catch (_) {}
    try {
      _lyricsSize = await _storageService.getLyricsSize();
    } catch (_) {}
    // Load runtime prefetch config (how many upcoming tracks to pre-resolve)
    try {
      _prefetchAhead = await _storageService.getPrefetchAheadCount();
    } catch (_) {
      _prefetchAhead = 3;
    }
    if (customPresets != null && _customEqualizerPresets.isEmpty) {
      _customEqualizerPresets = customPresets;
    }
    if (loadEqualizer && !_equalizerUserModified) {
      _isEqualizerEnabled = enabled ?? _isEqualizerEnabled;
      _equalizerPreset = preset ?? _equalizerPreset;
      _equalizerBands = bands ?? _equalizerBands;
      _equalizerPreampDb = preampDb ?? _equalizerPreampDb;
      _equalizerPreventClipping = preventClipping ?? _equalizerPreventClipping;
      unawaited(_applyEqualizer());
      unawaited(_pushVolume());
    } else {
      unawaited(_pushVolume());
    }
    notifyListeners();
  }

  /// Sends the saved switch and gains to the sound. Called whenever either
  /// changes, when the saved values arrive, and once audio is loaded (the phone
  /// only reports its bands then).
  Future<void> _applyEqualizer() {
    final netPreamp = effectiveEqualizerPreampDb;
    return _equalizerEngine.apply(
      enabled: _isEqualizerEnabled,
      gains: List<double>.of(_equalizerBands),
      boostDb: netPreamp > 0 ? netPreamp : 0.0,
    );
  }

  Future<void> setEqualizerEnabled(bool enabled) async {
    _isEqualizerEnabled = enabled;
    _equalizerUserModified = true;
    notifyListeners();
    unawaited(_applyEqualizer());
    unawaited(_pushVolume());
    await _storageService.setEqualizerEnabled(enabled);
  }

  /// The gains, in decibels, for each of the five bands of a named preset.
  static const Map<String, List<double>> equalizerPresets = {
    'Flat': [0.0, 0.0, 0.0, 0.0, 0.0],
    'Bass Boost': [6.0, 3.0, 0.0, -1.0, -2.0],
    'Vocal Accent': [-1.0, 0.5, 3.0, 2.0, -1.0],
    'Electronic': [4.0, 1.5, 0.0, 2.0, 3.0],
    'Rock': [3.0, 2.0, 0.5, 1.0, 2.5],
    'Acoustic': [2.5, 1.5, 1.0, 2.0, 2.5],
  };

  Future<void> setEqualizerPreset(String preset) async {
    _equalizerPreset = preset;
    _equalizerUserModified = true;
    final gains = equalizerPresets[preset] ?? _customEqualizerPresets[preset];
    if (gains != null) _equalizerBands = List<double>.from(gains);
    notifyListeners();
    unawaited(_applyEqualizer());
    unawaited(_pushVolume());
    if (gains != null) await _storageService.setEqualizerBands(_equalizerBands);
    await _storageService.setEqualizerPreset(preset);
  }

  Future<void> setEqualizerBandGain(int bandIndex, double gain) async {
    if (bandIndex < 0 || bandIndex >= _equalizerBands.length) return;
    _equalizerBands[bandIndex] = gain;
    _equalizerPreset = 'Custom';
    _equalizerUserModified = true;
    notifyListeners();
    unawaited(_applyEqualizer());
    unawaited(_pushVolume());
    await _storageService.setEqualizerBands(_equalizerBands);
    await _storageService.setEqualizerPreset('Custom');
  }

  Future<void> setEqualizerPreampDb(double db) async {
    final clamped = db.clamp(-6.0, 6.0).toDouble();
    if ((_equalizerPreampDb - clamped).abs() < 0.01) return;
    _equalizerPreampDb = clamped;
    _equalizerUserModified = true;
    notifyListeners();
    unawaited(_applyEqualizer());
    unawaited(_pushVolume());
    await _storageService.setEqualizerPreampDb(_equalizerPreampDb);
  }

  Future<void> setEqualizerPreventClipping(bool on) async {
    if (_equalizerPreventClipping == on) return;
    _equalizerPreventClipping = on;
    _equalizerUserModified = true;
    notifyListeners();
    unawaited(_applyEqualizer());
    unawaited(_pushVolume());
    await _storageService.setEqualizerPreventClipping(on);
  }

  /// Saves the current 5-band curve under [name] as a custom headphone/EQ
  /// preset and activates it. Returns false if [name] is empty or collides with
  /// a built-in preset name.
  Future<bool> saveCustomEqualizerPreset(String name) async {
    final clean = name.trim();
    if (clean.isEmpty || clean.toLowerCase() == 'custom') return false;
    if (equalizerPresets.keys.any(
      (k) => k.toLowerCase() == clean.toLowerCase(),
    )) {
      return false;
    }
    _customEqualizerPresets = {
      ..._customEqualizerPresets,
      clean: List<double>.of(_equalizerBands),
    };
    _equalizerPreset = clean;
    _equalizerUserModified = true;
    notifyListeners();
    await _storageService.saveCustomEqualizerPresets(_customEqualizerPresets);
    await _storageService.setEqualizerPreset(clean);
    return true;
  }

  /// Deletes a saved custom EQ preset by [name].
  Future<void> deleteCustomEqualizerPreset(String name) async {
    if (!_customEqualizerPresets.containsKey(name)) return;
    final next = Map<String, List<double>>.of(_customEqualizerPresets)
      ..remove(name);
    _customEqualizerPresets = next;
    if (_equalizerPreset == name) {
      _equalizerPreset = 'Custom';
      await _storageService.setEqualizerPreset('Custom');
    }
    notifyListeners();
    await _storageService.saveCustomEqualizerPresets(_customEqualizerPresets);
  }

  Future<void> setVolumeNormalization(bool on) async {
    if (_volumeNormalization == on) return;
    _volumeNormalization = on;
    notifyListeners();
    unawaited(_pushVolume());
    await _storageService.setVolumeNormalization(on);
  }

  Future<void> setNaturalPitch(bool on) async {
    if (_naturalPitch == on) return;
    _naturalPitch = on;
    notifyListeners();
    await _applyPitch();
    await _storageService.setNaturalPitch(on);
  }

  Future<void> setAudioFocusMode(String mode) async {
    final clean = AudioFocusMode.normalise(mode);
    if (_audioFocusMode == clean) return;
    _audioFocusMode = clean;
    notifyListeners();
    await AudioFocusService.apply(clean);
    await _storageService.setAudioFocusMode(clean);
  }

  // ---- Smart radio ---------------------------------------------------------
  // Playing a song from search starts it at once and fills the queue with
  // similar songs in the background. More are fetched as the end gets close.

  /// Fetch the next page when this many songs or fewer remain after the
  /// current one.
  static const int _loadMoreThreshold = 5;

  /// Start a fresh radio when this few remain and the source has no more pages,
  /// or whenever the queue is shorter than the source's target.
  static const int _refillThreshold = 3;

  /// Fresh radios allowed per session, so a barren seed cannot loop.
  static const int _maxRefills = 4;

  final RadioQueueSource Function() _radioSourceFactory;
  final PlayerTestHooks _hooks;
  RadioQueueSource? _radio;

  /// Bumped whenever the radio is replaced or cancelled; results from an older
  /// session are dropped.
  int _radioSession = 0;

  /// Ids of songs the radio put in the queue, so they can be taken out again.
  final Set<String> _radioAddedIds = {};

  /// The first fill while it is running. Next waits for it at the end of the
  /// list instead of falling back to a single recommendation.
  Future<void>? _radioFill;
  bool _radioLoadingMore = false;
  bool _radioExhausted = false;
  bool _isLoadingRadio = false;
  int _refillCount = 0;

  /// True while similar songs are being fetched.
  bool get isLoadingRadio => _isLoadingRadio;

  /// The song the running radio was built from, or null when none is running.
  SongModel? _radioSeed;
  SongModel? get radioSeed => _radioSeed;

  // ---- Learning from skips -------------------------------------------------
  // Skipping a song the radio chose, early on, says the radio guessed wrong.
  // The skip is remembered between sessions (it lowers that artist in later
  // radios) and, after a second one, the rest of that artist's radio songs
  // are taken out of the queue now.

  /// A song skipped before this much has played counts as a rejection; one
  /// that plays this long counts as listened to.
  static const skipThreshold = Duration(seconds: 30);

  /// Called once per song, when it has played for [skipThreshold]. The app
  /// uses it to add the song to the listening history, so songs the radio
  /// chose are remembered like the ones the user tapped.
  void Function(SongModel song)? onSongPlayed;

  /// Whether a song is saved on the phone. Set by the app from the library. A
  /// list made only of such songs is played as it is: no similar songs are
  /// fetched after it, and the next songs' streams are not looked up, so
  /// listening to downloads uses no mobile data.
  bool Function(String songId)? isSongDownloaded;

  /// Whether a song is blocked ("Don't play") by song id or artist credit.
  /// Set by the app from [LibraryProvider].
  bool Function(SongModel song)? isSongBlocked;

  bool _isBlocked(SongModel song) => isSongBlocked?.call(song) ?? false;

  bool _onPhone(SongModel song) =>
      song.isDownloaded || (isSongDownloaded?.call(song.id) ?? false);

  /// The load that already reported, so a song is reported once per play.
  int _reportedGeneration = -1;

  /// Called after about every [_listenFlush] of listening, with that time. The
  /// app adds it to the week's minutes on the profile page.
  void Function(Duration listened)? onListened;

  /// The same, with the song it was spent on. The app counts time per artist
  /// from this one.
  void Function(Duration listened, SongModel song)? onListenedTo;

  static const _listenFlush = Duration(seconds: 20);

  Duration _lastTick = Duration.zero;
  Duration _unreported = Duration.zero;

  /// Adds the time between two position ticks while a song plays. A seek, a new
  /// song or a pause makes a gap that is not listening, and is left out.
  void _countListening(Duration pos) {
    final gap = pos - _lastTick;
    _lastTick = pos;
    if (!_isPlaying ||
        gap <= Duration.zero ||
        gap > const Duration(seconds: 2)) {
      return;
    }
    _unreported += gap;
    if (_unreported < _listenFlush) return;
    _flushListening();
  }

  /// Flushes any accumulated unreported playback time to stats & habits hooks.
  void _flushListening([SongModel? trackOverride]) {
    if (_unreported <= Duration.zero) return;
    final listened = _unreported;
    _unreported = Duration.zero;
    try {
      onListened?.call(listened);
      final song = trackOverride ?? currentSong;
      if (song != null) onListenedTo?.call(listened, song);
    } catch (_) {
      // Counting is a bonus; it must never interrupt playback.
    }
  }

  void _onPosition(Duration pos) {
    _countListening(pos);
    _position = pos;
    _fadeOutTick(pos);
    _updateActiveLyric(pos);
    if (_isPlaying && _queue.isNotEmpty && !_isLoading) {
      final now = DateTime.now();
      if (_lastPositionCheckpoint == null ||
          now.difference(_lastPositionCheckpoint!) >=
              const Duration(seconds: 15)) {
        _lastPositionCheckpoint = now;
        unawaited(_persistState());
      }
    }
    if (pos >= skipThreshold && _reportedGeneration != _playGeneration) {
      final song = currentSong;
      // Not while a new song is still loading: the position may be the old one's.
      if (song != null && !_isLoading && !(_loadWatchdog?.isActive ?? false)) {
        _reportedGeneration = _playGeneration;
        try {
          onSongPlayed?.call(song);
        } catch (_) {
          // History is a bonus; it must never interrupt playback.
        }
      }
    }
    // No notifyListeners here: the position has its own notifier, and a change
    // of the sung line notifies in _updateActiveLyric.
  }

  @visibleForTesting
  void positionChangedForTesting(Duration pos) => _onPosition(pos);

  @visibleForTesting
  void completeTrackForTesting() => _onTrackCompleted();

  @visibleForTesting
  void setDurationForTesting(Duration duration) => _duration = duration;

  /// Starts the next song's fade-in as a song begins (for tests).
  @visibleForTesting
  void songStartedForTesting() => _startFadeIn();

  /// Early skips of one artist, within one radio, before its upcoming songs go.
  static const _skipsBeforePurge = 2;

  final Map<String, int> _sessionSkips = {};

  @visibleForTesting
  void setPositionForTesting(Duration position) => _position = position;

  void _noteSkipIfEarly() {
    final song = currentSong;
    if (song == null) return;
    // A song that has not started yet cannot have been rejected.
    if (_isLoading || (_loadWatchdog?.isActive ?? false)) return;
    if (!_radioAddedIds.contains(song.id)) return;
    if (_position <= Duration.zero || _position >= skipThreshold) return;

    final key = primaryArtistKey(song.artist);
    final count = _sessionSkips[key] = (_sessionSkips[key] ?? 0) + 1;
    unawaited(_rememberSkip(key));
    if (count >= _skipsBeforePurge) _dropUpcomingFrom(key);
  }

  Future<void> _rememberSkip(String artistKey) async {
    try {
      final memory = await _storageService.loadSkipMemory();
      await _storageService.saveSkipMemory(
        memory.record(artistKey, DateTime.now()),
      );
    } catch (_) {
      // Learning is a bonus; a storage hiccup must never affect playback.
    }
  }

  /// Removes the radio songs by [artistKey] that have not played yet.
  void _dropUpcomingFrom(String artistKey) {
    final doomed = <String>{
      for (var i = _currentIndex + 1; i < _queue.length; i++)
        if (_radioAddedIds.contains(_queue[i].id) &&
            primaryArtistKey(_queue[i].artist) == artistKey)
          _queue[i].id,
    };
    if (doomed.isEmpty) return;
    _queue = [
      for (var i = 0; i < _queue.length; i++)
        if (i <= _currentIndex || !doomed.contains(_queue[i].id)) _queue[i],
    ];
    _originalQueue.removeWhere((s) => doomed.contains(s.id));
    _radioAddedIds.removeAll(doomed);
    DebugLogService().player(
      'PlayerProvider',
      'Dropped ${doomed.length} upcoming songs from a skipped artist',
    );
    notifyListeners();
    _schedulePersistState();
    _maybeLoadMore();
  }

  /// Builds a new radio from the song that is playing now: the upcoming radio
  /// songs are replaced, what already played and anything the user added stay.
  Future<void> refreshRadio() async {
    final seed = currentSong;
    if (seed == null || _radioSeed == null) return;

    _cancelRadio();
    final upcoming = <String>{
      for (var i = _currentIndex + 1; i < _queue.length; i++)
        if (_radioAddedIds.contains(_queue[i].id)) _queue[i].id,
    };
    if (upcoming.isNotEmpty) {
      _queue = [
        for (var i = 0; i < _queue.length; i++)
          if (i <= _currentIndex || !upcoming.contains(_queue[i].id)) _queue[i],
      ];
      _originalQueue.removeWhere((s) => upcoming.contains(s.id));
    }
    _radioAddedIds.clear();
    notifyListeners();
    _schedulePersistState();

    final session = _radioSession;
    _radioFill = _fillRadio(seed, session);
    unawaited(_radioFill);
  }

  /// Plays [seed] immediately and queues similar songs behind it.
  Future<void> playFromSearch(SongModel seed) async {
    if (_isBlocked(seed)) {
      _say('Song is blocked', detail: 'Unblock it first to play.');
      notifyListeners();
      return;
    }
    _userTouchedQueue = true;
    _pendingResumePosition = null;
    _cancelRadio();
    _failedIds.clear();
    final session = _radioSession;
    _radioAddedIds.clear();
    _queue = [seed];
    _originalQueue = [seed];
    _currentIndex = 0;
    _queueLabel = null;
    notifyListeners();
    unawaited(_persistState(positionMsOverride: 0));

    // Runs alongside the stream lookup; nothing here delays the first audio.
    _radioFill = _fillRadio(seed, session);
    unawaited(_radioFill);
    await _loadAndPlayCurrent();
  }

  Future<void> _fillRadio(
    SongModel seed,
    int session, {
    SongModel? labelSeed,
  }) async {
    var added = 0;
    try {
      if (!await _storageService.getSmartRadio()) return;
      if (session != _radioSession) return;
      final source = _radioSourceFactory();
      _radio = source;
      _radioSeed = labelSeed ?? seed;
      _isLoadingRadio = true;
      notifyListeners();
      final page = await source.initial(seed);
      if (session != _radioSession) return;
      added = _appendRadioSongs(page.songs);
    } catch (e) {
      DebugLogService().network(
        'PlayerProvider',
        'Radio fill failed (${e.runtimeType})',
      );
    } finally {
      if (session == _radioSession) {
        _radioFill = null;
        _isLoadingRadio = false;
        notifyListeners();
        // A short first batch may already be inside the top-up range.
        if (added > 0) _maybeLoadMore();
      }
    }
  }

  /// Adds songs that are not already queued. Returns how many were added.
  int _appendRadioSongs(Iterable<SongModel> songs) {
    final known = _queue.map((s) => s.id).toSet();
    final fresh = [
      for (final song in songs)
        if (!_isBlocked(song) && known.add(song.id)) song,
    ];
    if (fresh.isEmpty) return 0;
    if (_isShuffle) {
      // Shuffle on: new songs are spread through what is still to come instead
      // of piling up at the end. Shuffle off: they follow in order.
      for (final song in fresh) {
        _insertShuffled(song);
      }
    } else {
      _queue.addAll(fresh);
    }
    _originalQueue.addAll(fresh);
    _radioAddedIds.addAll(fresh.map((s) => s.id));
    notifyListeners();
    _schedulePersistState();
    warmUpcoming();
    return fresh.length;
  }

  /// Called after the current track changes: tops the queue up when it is
  /// running low. Cheap when there is nothing to do.
  void _maybeLoadMore() {
    // A list that was played as the queue is followed by a radio of similar
    // songs once it is close to its end.
    if (_extendWithRadio &&
        _radio == null &&
        _radioFill == null &&
        _queue.isNotEmpty) {
      final remaining = _queue.length - 1 - _currentIndex;
      if (remaining <= _loadMoreThreshold) {
        _extendWithRadio = false;
        final seed = _originalQueue.isNotEmpty
            ? _originalQueue.last
            : _queue.last;
        _radioFill = _fillRadio(
          seed,
          _radioSession,
          labelSeed: _radioSeed,
        );
        unawaited(_radioFill);
      }
      return;
    }

    final source = _radio;
    if (source == null || _radioLoadingMore || _radioFill != null) return;
    final remaining = _queue.length - 1 - _currentIndex;
    final target = source is TargetedRadioSource
        ? (source as TargetedRadioSource).targetSize
        : 0;
    final belowTarget = _queue.length < target;
    if (remaining > _loadMoreThreshold && !belowTarget) return;

    if (source.hasNext) {
      unawaited(_loadMoreRadio(source, _radioSession));
    } else if ((remaining <= _refillThreshold || belowTarget) &&
        !_radioExhausted &&
        _queue.isNotEmpty) {
      unawaited(_refillRadio(_radioSession));
    }
  }

  /// Seed for a fresh radio: one of the first few queued songs, rotating, so a
  /// long session stays close to what was searched instead of drifting.
  SongModel _refillSeed() {
    final pool = _queue.take(5).toList();
    return pool[(_refillCount + 1) % pool.length];
  }

  Future<void> _loadMoreRadio(RadioQueueSource source, int session) async {
    _radioLoadingMore = true;
    _isLoadingRadio = true;
    notifyListeners();
    var added = 0;
    try {
      final page = await source.nextPage();
      if (session != _radioSession) return;
      added = _appendRadioSongs(page.songs);
    } catch (e) {
      DebugLogService().network(
        'PlayerProvider',
        'Radio paging failed (${e.runtimeType})',
      );
    } finally {
      if (session == _radioSession) {
        _radioLoadingMore = false;
        _isLoadingRadio = false;
        notifyListeners();
        // Still short of the target: take the next page right away.
        if (added > 0) _maybeLoadMore();
      }
    }
  }

  /// Starts a new radio once the old one ran dry.
  Future<void> _refillRadio(int session) async {
    if (_refillCount >= _maxRefills) {
      _radioExhausted = true;
      return;
    }
    _radioLoadingMore = true;
    _isLoadingRadio = true;
    notifyListeners();
    var added = 0;
    try {
      final source = _radioSourceFactory();
      final seed = _refillSeed();
      _refillCount++;
      final page = await source.initial(seed);
      if (session != _radioSession) return;
      added = _appendRadioSongs(page.songs);
      if (added > 0) {
        _radio = source;
      } else {
        _radioExhausted = true;
      }
    } catch (e) {
      DebugLogService().network(
        'PlayerProvider',
        'Radio refill failed (${e.runtimeType})',
      );
      if (session == _radioSession) _radioExhausted = true;
    } finally {
      if (session == _radioSession) {
        _radioLoadingMore = false;
        _isLoadingRadio = false;
        notifyListeners();
        if (added > 0) _maybeLoadMore();
      }
    }
  }

  /// Stops fetching. Songs already queued stay.
  void _cancelRadio() {
    _radioSession++;
    _radio = null;
    _radioSeed = null;
    _extendWithRadio = false;
    _sessionSkips.clear();
    _radioFill = null;
    _radioLoadingMore = false;
    _radioExhausted = false;
    _isLoadingRadio = false;
    _refillCount = 0;
  }

  /// Stops the radio and removes the songs it added, except the one playing.
  /// Used when Smart Radio is switched off.
  void stopRadio() {
    _cancelRadio();
    if (_radioAddedIds.isNotEmpty) {
      final keepId = (_currentIndex >= 0 && _currentIndex < _queue.length)
          ? _queue[_currentIndex].id
          : null;
      bool added(SongModel s) =>
          _radioAddedIds.contains(s.id) && s.id != keepId;
      _queue.removeWhere(added);
      _originalQueue.removeWhere(added);
      if (keepId != null) {
        _currentIndex = _queue.indexWhere((s) => s.id == keepId);
      }
      _radioAddedIds.clear();
    }
    notifyListeners();
    unawaited(_persistState());
  }

  /// Plays the queue entry at [index] without touching the rest of the queue.
  Future<void> playAt(int index) async {
    if (index < 0 || index >= _queue.length) return;
    _flushListening();
    _userTouchedQueue = true;
    _pendingResumePosition = null;
    _currentIndex = index;
    final generation = ++_playGeneration;
    notifyListeners();
    unawaited(_persistState(positionMsOverride: 0));
    _maybeLoadMore();
    await _loadAndPlayCurrent(generation: generation);
  }

  /// Plays [songs] in random order with shuffle switched on: what the
  /// "Shuffle" buttons on playlists and mood pages do.
  Future<void> playShuffled(List<SongModel> songs, {String? label}) async {
    final allowed = [
      for (final s in songs)
        if (!_isBlocked(s)) s,
    ];
    if (allowed.isEmpty) {
      if (songs.isNotEmpty) {
        _say('Nothing to play', detail: 'Every song here is blocked.');
        notifyListeners();
      }
      return;
    }
    _isShuffle = true;
    final first = allowed[_random.nextInt(allowed.length)];
    await playSong(first, newQueue: allowed, label: label);
  }

  /// Plays [song]. With [newQueue] the whole list becomes the queue, starting
  /// at [song] (shuffled behind it when shuffle is on) and followed by a radio
  /// of similar songs when it runs low. [label] names the list in the queue.
  Future<void> playSong(
    SongModel song, {
    List<SongModel>? newQueue,
    String? label,
  }) async {
    if (newQueue == null && _isBlocked(song)) {
      _say('Song is blocked', detail: 'Unblock it first to play.');
      notifyListeners();
      return;
    }
    List<SongModel>? filteredQueue;
    var targetSong = song;
    if (newQueue != null && newQueue.isNotEmpty) {
      filteredQueue = [
        for (final s in newQueue)
          if (!_isBlocked(s)) s,
      ];
      if (filteredQueue.isEmpty) {
        _say('Nothing to play', detail: 'Every song here is blocked.');
        notifyListeners();
        return;
      }
      if (_isBlocked(targetSong)) {
        targetSong = filteredQueue.first;
      }
    }

    _userTouchedQueue = true;
    _pendingResumePosition = null;
    _cancelRadio();
    _failedIds.clear();
    _radioAddedIds.clear();
    if (filteredQueue != null && filteredQueue.isNotEmpty) {
      final seen = <String>{};
      final list = [
        for (final s in filteredQueue)
          if (s.id.isEmpty || seen.add(s.id)) s,
      ];
      var index = list.indexWhere((s) => s.id == targetSong.id);
      if (index == -1) {
        list.insert(0, targetSong);
        index = 0;
      }
      _originalQueue = List.of(list);
      if (_isShuffle) {
        // The chosen song plays first, the rest in random order.
        final rest = [
          for (var i = 0; i < list.length; i++)
            if (i != index) list[i],
        ];
        _queue = [list[index], ..._spread(rest, after: list[index])];
        _currentIndex = 0;
      } else {
        _queue = list;
        _currentIndex = index;
      }
      _queueLabel = label;
      // A list of downloads stays that list.
      _extendWithRadio = !list.every(_onPhone);
    } else {
      // Selecting a single song replaces the queue with just that song.
      _queue = [targetSong];
      _originalQueue = [targetSong];
      _currentIndex = 0;
      _queueLabel = null;
    }

    notifyListeners();
    unawaited(_persistState(positionMsOverride: 0));
    _maybeLoadMore();
    await _loadAndPlayCurrent();
  }

  /// Removes every blocked song from the active queue. If the currently playing
  /// song is now blocked, immediately skips to the next unblocked song (or stops
  /// cleanly when none remain).
  Future<void> purgeBlockedFromQueue() async {
    if (_queue.isEmpty) return;
    final current = currentSong;
    final currentBlocked = current != null && _isBlocked(current);

    if (!currentBlocked) {
      var removedAny = false;
      final kept = <SongModel>[];
      var nextCurrent = _currentIndex;
      for (var i = 0; i < _queue.length; i++) {
        final s = _queue[i];
        if (i == _currentIndex) {
          nextCurrent = kept.length;
          kept.add(s);
        } else if (!_isBlocked(s)) {
          kept.add(s);
        } else {
          removedAny = true;
          _radioAddedIds.remove(s.id);
        }
      }
      if (!removedAny) return;
      _queue = kept;
      _currentIndex = nextCurrent;
      _originalQueue.removeWhere((s) => s.id != current?.id && _isBlocked(s));
      if (_radioSeed != null && _isBlocked(_radioSeed!) && current != null) {
        _radioSeed = current;
      }
      notifyListeners();
      unawaited(_storageService.saveQueue(_queue));
      _schedulePersistState();
      _maybeLoadMore();
      return;
    }

    // Current song itself is now blocked: silence immediately, wait for any
    // in-flight initial radio fill if nothing else is queued yet, then jump to
    // the first unblocked track after the current position.
    _flushListening();
    _silence();
    final startGen = _playGeneration;
    final pendingFill = _radioFill;
    if (pendingFill != null && _queue.every(_isBlocked)) {
      try {
        await pendingFill;
      } catch (_) {}
      if (_disposed || startGen != _playGeneration) return;
    }

    SongModel? nextTarget;
    for (var i = _currentIndex + 1; i < _queue.length; i++) {
      if (!_isBlocked(_queue[i]) && !_failedIds.contains(_queue[i].id)) {
        nextTarget = _queue[i];
        break;
      }
    }
    if (nextTarget == null) {
      for (var i = 0; i < _currentIndex && i < _queue.length; i++) {
        if (!_isBlocked(_queue[i]) && !_failedIds.contains(_queue[i].id)) {
          nextTarget = _queue[i];
          break;
        }
      }
    }

    final kept = <SongModel>[];
    for (final s in _queue) {
      if (!_isBlocked(s)) {
        kept.add(s);
      } else {
        _radioAddedIds.remove(s.id);
      }
    }
    _originalQueue.removeWhere(_isBlocked);

    if (kept.isEmpty || nextTarget == null) {
      await stop();
      await clearQueue();
      return;
    }

    _queue = kept;
    final targetIdx = _queue.indexWhere((s) => s.id == nextTarget!.id);
    _currentIndex = targetIdx < 0 ? 0 : targetIdx;
    if (_radioSeed != null && _isBlocked(_radioSeed!)) {
      _radioSeed = _queue[_currentIndex];
    }
    _pendingResumePosition = null;
    final generation = ++_playGeneration;
    notifyListeners();
    unawaited(_storageService.saveQueue(_queue));
    unawaited(_persistState(positionMsOverride: 0));
    _maybeLoadMore();
    await _loadAndPlayCurrent(generation: generation);
  }

  // ---- Loading a track -----------------------------------------------------
  // The screen switches to a new track at once, so the old audio is silenced at
  // once too. A load that fails or stops making progress moves on to the next
  // song (a few times at most) instead of leaving the user on a dead track.

  /// Track changes the user did not ask for, in a row, before giving up.
  int get _maxAutoSkips => _hooks.maxAutoSkips ?? 3;

  /// Songs that could not be loaded in this session. Next skips them; choosing
  /// one yourself tries it again.
  final Set<String> _failedIds = {};
  int _consecutiveFailures = 0;
  int _failureHandledFor = -1;

  LoadWatchdog? _loadWatchdog;

  /// True once the new track's source is set, so a "ready" state from the
  /// previous track is not mistaken for this one.
  bool _sourceSet = false;
  bool _everReadyForCurrent = false;
  String? _midStreamReloadedFor;
  bool _allowFreshProbeOnLoad = false;
  bool _currentStreamIsFullLength = true;
  String? _currentStreamClient;
  bool _cappedUpgradeAttempted = false;

  @visibleForTesting
  Set<String> get failedIds => Set.unmodifiable(_failedIds);

  Future<void> _loadAndPlayCurrent({
    int? generation,
    bool automatic = false,
    Duration? resumeFrom,
  }) async {
    final song = currentSong;
    if (song == null) return;

    // A newer track change makes this load stale. A stale load must not touch
    // the player, the loading flag or the error message, which the newer load
    // now owns.
    final gen = generation ?? ++_playGeneration;
    bool isStale() => gen != _playGeneration;

    _silence();
    _recoveryTimer?.cancel();
    _recoveryTimer = null;
    if (!automatic) {
      _consecutiveFailures = 0;
      _recoveryAttempts = 0;
      _midStreamReloadedFor = null;
      _cappedUpgradeAttempted = false;
      _failedIds.remove(song.id);
    }
    _currentStreamIsFullLength = true;
    _currentStreamClient = null;
    _activeStreamSpec = null;
    _startWatchdog(song, gen);

    final startPos = (resumeFrom != null && resumeFrom > Duration.zero)
        ? resumeFrom
        : Duration.zero;
    _storageService.saveLastPlayedSong(
      song,
      positionMs: startPos.inMilliseconds,
    );
    DebugLogService().player(
      'PlayerProvider',
      'Initiating playback for "${song.title}" (${song.id})',
    );
    final playbackRequestTs = DateTime.now();
    _isLoading = true;
    _position = startPos;
    _lastTick = startPos;
    _duration = song.duration;
    _lyrics = [];
    _lyricsResult = LyricsResult.none;
    _lyricsPref = LyricsPref.none;
    _activeLyricIndex = 0;
    notifyListeners();

    _fetchLyrics(song);

    try {
      _allowFreshProbeOnLoad = !automatic;
      final loader = _hooks.loadAudio ?? _loadAudio;
      final loaded = await loader(song, isStale, () => _loadWatchdog?.poke());
      _allowFreshProbeOnLoad = false;
      if (loaded == null || isStale()) return;
      if (!loaded) {
        await _handleLoadFailure(song, gen);
        return;
      }
      if (_hooks.loadAudio != null && _hooks.streamSpecFor != null) {
        _activeStreamSpec = _hooks.streamSpecFor!(song);
      }
      unawaited(_pushVolume());

      if (startPos > Duration.zero) {
        final knownDur = _player.duration ?? song.duration;
        final safeTarget =
            (knownDur > Duration.zero &&
                startPos >= knownDur - const Duration(seconds: 2))
            ? Duration.zero
            : startPos;
        _position = safeTarget;
        _lastTick = safeTarget;
        if (safeTarget > Duration.zero && _hooks.loadAudio == null) {
          try {
            await _player.seek(safeTarget);
          } catch (_) {}
          if (isStale()) return;
        }
      }

      // play() only completes when playback pauses or ends, so it is not
      // awaited: latency and the loading state must reflect when audio starts.
      unawaited(
        _player.play().catchError((Object e, StackTrace st) {
          DebugLogService().error(
            'PlayerProvider',
            'play() failed',
            error: e,
            stackTrace: st,
          );
        }),
      );
      try {
        final ms = DateTime.now().difference(playbackRequestTs).inMilliseconds;
        DebugLogService().info(
          'Perf',
          'playStartLatency=${ms}ms for ${song.id}',
        );
        try {
          TelemetryService().recordPlayStartLatency(ms);
        } catch (_) {}
      } catch (_) {}

      // From here the watchdog waits for the player to report ready.
      _sourceSet = true;
      // A stubbed load (tests) has no player behind it to report ready.
      if (_hooks.loadAudio != null ||
          _player.processingState == ProcessingState.ready) {
        _audioReady();
      }

      _isLoading = false;
      _errorMessage = null;
      _startFadeIn();
      _announceAlternate(song);
      notifyListeners();
      DebugLogService().player(
        'PlayerProvider',
        'ExoPlayer playback started successfully',
      );
      warmUpcoming();
    } catch (e, st) {
      if (isStale()) return;
      DebugLogService().error(
        'PlayerProvider',
        'Fatal playback exception',
        error: e,
        stackTrace: st,
      );
      await _handleLoadFailure(song, gen);
    }
  }

  Timer? _cacheTimer;

  /// How long a streamed song plays before it is also saved for offline replays.
  /// Saving it downloads it a second time, and doing that while the song (and the
  /// next ones) are still being fetched makes everything slower, so it waits.
  static const _cacheAfter = Duration(seconds: 25);

  /// Saves [id] for offline replays once it has played for [_cacheAfter]. Only
  /// the song that is playing is ever saved this way: the ones coming up are
  /// not, so Next never competes with a download.
  @visibleForTesting
  void cacheSoon(String id) => _cacheSoon(id);

  void _cacheSoon(String id) {
    _cacheTimer?.cancel();
    _cacheTimer = Timer(_hooks.saveAfter ?? _cacheAfter, () {
      // Still the song on screen: skipping away before the wait ends saves nothing.
      if (_disposed || currentSong?.id != id) return;
      final save = _hooks.saveForOffline ?? _storageService.autoCacheTrack;
      unawaited(save(id));
    });
  }

  /// Stops whatever is playing so the sound matches the track on screen.
  void _silence() {
    if (!PlaybackTransitionRules.shouldSilence(
      playing: _player.playing,
      state: _player.processingState,
    )) {
      return;
    }
    unawaited(
      _player.pause().catchError((Object e) {
        DebugLogService().error('PlayerProvider', 'pause() failed', error: e);
      }),
    );
  }

  void _startWatchdog(SongModel song, int gen) {
    _loadWatchdog?.finish();
    _sourceSet = false;
    _everReadyForCurrent = false;
    _loadWatchdog = LoadWatchdog(
      timeout: _hooks.loadStallTimeout ?? const Duration(seconds: 8),
      onStall: () {
        if (gen != _playGeneration) return;
        DebugLogService().player(
          'PlayerProvider',
          'Load stalled for "${song.title}"',
        );
        unawaited(_handleLoadFailure(song, gen));
      },
    )..start();
  }

  bool _equalizerSynced = false;

  /// The player has audio ready for the current track: the load is over.
  void _audioReady() {
    if (_hooks.loadAudio == null &&
        (_player.processingState == ProcessingState.ready ||
            _player.processingState == ProcessingState.completed)) {
      _everReadyForCurrent = true;
    }
    // The phone reports its equalizer bands once audio is loaded: send the saved
    // switch and gains the first time, so the sound matches the page from the
    // first song after the app opens.
    if (!_equalizerSynced) {
      _equalizerSynced = true;
      unawaited(_applyEqualizer());
    }
    _loadWatchdog?.finish();
    _consecutiveFailures = 0;
    _recoveryAttempts = 0;
  }

  /// A track could not be played. Moves on to the next song unless that has
  /// happened too often in a row, the connection is down, or nothing is left.
  Future<void> _handleLoadFailure(SongModel song, int gen) async {
    // A load can report failure twice (an error and a stall); count it once.
    if (gen != _playGeneration || _failureHandledFor == gen) return;
    _failureHandledFor = gen;
    _loadWatchdog?.finish();
    _failedIds.add(song.id);
    _consecutiveFailures++;
    DebugLogService().player(
      'PlayerProvider',
      'Could not play "${song.title}" (failure $_consecutiveFailures)',
    );

    final online = await (_hooks.isOnline ?? _defaultOnlineCheck)();
    if (gen != _playGeneration) return;

    // Asking again cannot change an age check: move on, or stop, at once.
    final ageBlocked = online && _isAgeBlocked(song.id);
    final blockKind = online ? _activeBlockKind(song.id) : null;
    final youtubeBlocked =
        blockKind == YoutubeBlockKind.rateLimited ||
        blockKind == YoutubeBlockKind.botCheck ||
        (blockKind != null && _accessMonitor.state == YoutubeAccess.blocked);

    int? next;
    if (!online) {
      // Without a connection only songs already on the device can play.
      next = await _nextSavedIndex();
    } else if (youtubeBlocked) {
      // YouTube is rate-limiting or blocking online lookups: jump only to a
      // track already saved on the phone instead of hammering more lookups.
      next = await _nextSavedIndex();
    } else if (_consecutiveFailures < _maxAutoSkips) {
      next = _peekNextIndex();
    }
    if (gen != _playGeneration) return;

    if (next == null) {
      // Nothing to skip to right now. Wait and try again before giving up, so a
      // dropped connection or a run of bad songs does not end the queue (and,
      // in the background, the foreground service with it).
      final stopNow = ageBlocked || youtubeBlocked;
      final custom = stopNow ? const <Duration>[] : _hooks.recoveryDelays;
      final wait = stopNow
          ? null
          : custom == null
          ? PlaybackTransitionRules.recoveryDelay(_recoveryAttempts)
          : (_recoveryAttempts < custom.length
                ? custom[_recoveryAttempts]
                : null);
      if (wait != null) {
        _scheduleRecovery(song, wait, online: online);
        return;
      }
      unawaited(_player.stop().catchError((Object _) {}));
      _isLoading = false;
      _errorMessage = !online
          ? 'No internet connection. Connect to keep playing.'
          : youtubeBlocked
          ? '${blockKind!.title}. ${blockKind.advice}'
          : 'Could not play "${song.title}". Tap to view debug diagnostics.';
      if (ageBlocked) {
        _say(
          'Age-restricted on YouTube',
          detail:
              '"${song.title}" needs a signed-in adult account, so it cannot play here.',
        );
      } else if (youtubeBlocked) {
        _say(blockKind!.title, detail: blockKind.advice);
      } else if (!online) {
        _say('No internet connection', detail: 'Connect to keep playing.');
      } else {
        _say(
          'Could not play "${song.title}"',
          detail:
              'Check your connection, or open the debug console for details.',
        );
      }
      notifyListeners();
      return;
    }

    final generation = ++_playGeneration;
    _pendingResumePosition = null;
    _currentIndex = next;
    // Cleared again as soon as the next song starts.
    _errorMessage = youtubeBlocked
        ? 'Skipped "${song.title}": ${blockKind!.title.toLowerCase()}.'
        : 'Skipped "${song.title}": it could not be loaded.';
    if (ageBlocked) {
      _say(
        'Age-restricted on YouTube',
        detail: 'Skipped "${song.title}": it needs a signed-in adult account.',
      );
    } else if (youtubeBlocked) {
      _say(
        '${blockKind!.title} — playing a saved song',
        detail: blockKind.advice,
      );
    } else if (!online) {
      _say('No internet connection', detail: 'Skipped to a saved song.');
    } else {
      _say(
        'Could not play "${song.title}"',
        detail: 'Skipped to the next song.',
      );
    }
    notifyListeners();
    unawaited(_persistState(positionMsOverride: 0));
    _maybeLoadMore();
    await _loadAndPlayCurrent(generation: generation, automatic: true);
  }

  Timer? _recoveryTimer;

  /// Retries made since playback last worked. Reset when audio is ready or the
  /// user picks a track.
  int _recoveryAttempts = 0;

  @visibleForTesting
  int get recoveryAttempts => _recoveryAttempts;

  /// Keeps the queue alive after a failure with nowhere to skip to: shows why,
  /// then loads [failed] (or what follows it) again after [wait]. Anything the
  /// user does in between (a new track, a stop) cancels the retry.
  void _scheduleRecovery(
    SongModel failed,
    Duration wait, {
    required bool online,
    String? errorMessage,
    String? noticeTitle,
    String? noticeDetail,
    Duration? resumeFrom,
  }) {
    _recoveryAttempts++;
    final generation = _playGeneration;
    _isLoading = false;
    _errorMessage = errorMessage ??
        (online
            ? 'Having trouble loading "${failed.title}". Trying again shortly…'
            : 'No internet connection. Playback resumes when you are back online.');
    DebugLogService().player(
      'PlayerProvider',
      'Retry $_recoveryAttempts for "${failed.title}" in ${wait.inSeconds}s (online=$online)',
    );
    _say(
      noticeTitle ??
          (online
              ? 'Having trouble loading "${failed.title}"'
              : 'No internet connection'),
      detail: noticeDetail ??
          (online
              ? 'Trying again shortly.'
              : 'Playback resumes when you are back online.'),
    );
    notifyListeners();

    _recoveryTimer?.cancel();
    _recoveryTimer = Timer(wait, () {
      _recoveryTimer = null;
      if (generation != _playGeneration || currentSong?.id != failed.id) return;
      // Earlier failures may have been the connection, not the songs.
      _failedIds.clear();
      _consecutiveFailures = 0;
      unawaited(
        _loadAndPlayCurrent(
          generation: ++_playGeneration,
          automatic: true,
          resumeFrom: resumeFrom,
        ),
      );
    });
  }

  static Future<SongModel?> _defaultRecommendNext(
    SongModel current,
    List<SongModel> queue,
  ) => RecommendationEngineService().getNextRecommendedTrack(
    currentSong: current,
    currentQueue: queue,
  );

  /// The next song, within a short look-ahead, that is saved on the device.
  Future<int?> _nextSavedIndex() async {
    final list = _queue;
    final hasCopy =
        _hooks.hasLocalCopy ??
        (String id) async =>
            await _storageService.getLocalCachedPath(id) != null;
    for (var step = 1; step <= 10 && step < list.length; step++) {
      var index = _currentIndex + step;
      if (index >= list.length) {
        if (_repeatMode != RepeatMode.all) return null;
        index %= list.length;
      }
      if (_failedIds.contains(list[index].id)) continue;
      if (await hasCopy(list[index].id)) return index;
    }
    return null;
  }

  YoutubeBlockKind? _activeBlockKind(String songId) {
    final hook = _hooks.youtubeBlock;
    if (hook != null) return hook();
    final direct = _musicService.lastBlockFor(songId);
    if (direct != null) return direct;
    if (_accessMonitor.state == YoutubeAccess.blocked ||
        _musicService.isRateLimited) {
      return _accessMonitor.currentKind ?? YoutubeBlockKind.rateLimited;
    }
    return null;
  }

  /// Whether the music service can be reached. Only asked after a failure, so
  /// it never delays a normal start.
  static Future<bool> _defaultOnlineCheck() =>
      NetworkProbe.canReachMusicService();

  /// Finds a playable stream for [song] and loads it into the player.
  /// Returns true when loaded, false when nothing could be played, and null
  /// when a newer track change made this load stale. [progress] is called
  /// whenever a step finishes, so the stall watchdog can tell slow from stuck.
  Future<bool?> _loadAudio(
    SongModel song,
    bool Function() isStale,
    void Function() progress,
  ) async {
    final allowProbe = _allowFreshProbeOnLoad;
    _allowFreshProbeOnLoad = false;
    // 1. Check local offline cache first (Zero-bandwidth / 100% offline guarantee)
    final localPath = await _storageService.getLocalCachedPath(song.id);
    if (isStale()) return null;
    progress();
    if (localPath != null) {
      DebugLogService().player(
        'PlayerProvider',
        'Serving from local offline cache: $localPath',
      );
      try {
        await _player.setAudioSource(
          AudioSource.file(localPath, tag: song.toMediaItem()),
        );
        _currentStreamIsFullLength = true;
        _currentStreamClient = 'LOCAL';
        _activeStreamSpec = await _storageService.resolveLocalStreamSpec(
          song.id,
          duration: song.duration,
        );
        return isStale() ? null : true;
      } catch (e, st) {
        if (isStale()) return null;
        // A damaged saved file should not block playback: stream instead.
        DebugLogService().error(
          'PlayerProvider',
          'Offline cache playback failed',
          error: e,
          stackTrace: st,
        );
      }
    }

    // 2. Stream with automatic multi-tier fallback
    final renderUrl = await _storageService.getRenderUrl();
    if (isStale()) return null;
    progress();
    final effectiveRenderUrl = (renderUrl != null && renderUrl.isNotEmpty)
        ? renderUrl
        : AppConstants.defaultRenderUrl;

    final gen = _playGeneration;

    // FastStart: attempt a quick low-latency candidate first (non-blocking primary path)
    try {
      final fastCandidate = await _musicService.getFastStartStreamCandidate(
        song.id,
        renderBaseUrl: effectiveRenderUrl,
        title: song.title,
        artist: song.artist,
      );
      if (isStale()) return null;
      progress();

      if (fastCandidate != null) {
        if (fastCandidate.isLocal) {
          final filePath = fastCandidate.url.replaceFirst('file://', '');
          DebugLogService().player(
            'PlayerProvider',
            'FastStart: Playing local cached file: $filePath',
          );
          try {
            await _player.setAudioSource(
              AudioSource.file(filePath, tag: song.toMediaItem()),
            );
            if (isStale()) return null;
            _currentStreamIsFullLength = true;
            _currentStreamClient = 'LOCAL';
            _activeStreamSpec =
                fastCandidate.spec ??
                await _storageService.resolveLocalStreamSpec(
                  song.id,
                  duration: song.duration,
                );
            return true;
          } catch (e, st) {
            if (isStale()) return null;
            DebugLogService().error(
              'PlayerProvider',
              'FastStart local playback failed',
              error: e,
              stackTrace: st,
            );
          }
        } else {
          try {
            DebugLogService().player(
              'PlayerProvider',
              'FastStart: Setting AudioSource.uri (${fastCandidate.client})',
            );
            await _player.setAudioSource(
              ChunkedYoutubeAudioSource.audioSourceFor(
                fastCandidate.url,
                tag: song.toMediaItem(),
              ),
            );
            if (isStale()) return null;
            _currentStreamIsFullLength = fastCandidate.isFullLength;
            _currentStreamClient = fastCandidate.client;
            _activeStreamSpec =
                fastCandidate.spec ??
                StreamCandidate.infer(
                  fastCandidate.url,
                  client: fastCandidate.client,
                ).spec;
            DebugLogService().player(
              'PlayerProvider',
              'FastStart candidate loaded successfully',
            );
            if (!fastCandidate.isFullLength) {
              _scheduleCappedUpgrade(song, gen);
            } else {
              _cacheSoon(song.id);
            }
            return true;
          } catch (e, st) {
            if (isStale()) return null;
            _musicService.forgetStream(song.id);
            DebugLogService().error(
              'PlayerProvider',
              'FastStart URI load failed',
              error: e,
              stackTrace: st,
            );
          }
        }
      }
    } catch (e) {
      if (isStale()) return null;
      DebugLogService().network(
        'PlayerProvider',
        'FastStart attempt failed: $e',
      );
    }
    progress();

    // FastStart didn't yield a playable stream: fall back to full candidate resolution
    // An age-restricted song makes the lookup search for another upload, which
    // takes a few seconds: keep telling the watchdog this is not a stall.
    final alive = Timer.periodic(const Duration(seconds: 2), (_) => progress());
    final List<StreamCandidate> candidates;
    final lookupWatch = Stopwatch()..start();
    try {
      candidates = await _musicService.resolveStreamCandidates(
        song.id,
        renderBaseUrl: effectiveRenderUrl,
        title: song.title,
        artist: song.artist,
        duration: song.duration,
        allowAlternate: _ageAlternate,
        allowProbeWhenRateLimited: allowProbe,
        priority: SolverPriority.playback,
      );
    } finally {
      alive.cancel();
    }
    DebugLogService().player(
      'PlayerProvider',
      'Stream lookup for ${song.id}: ${candidates.length} candidates in ${lookupWatch.elapsedMilliseconds} ms'
      '${candidates.isEmpty ? '' : ' (top=${candidates.first.client}, full=${candidates.first.isFullLength})'}',
    );
    if (isStale()) return null;
    progress();

    // Try direct stream candidates or local file
    for (final candidate in candidates) {
      if (candidate.isLocal) {
        final filePath = candidate.url.replaceFirst('file://', '');
        DebugLogService().player(
          'PlayerProvider',
          'Playing from resolved local file: $filePath',
        );
        try {
          await _player.setAudioSource(
            AudioSource.file(filePath, tag: song.toMediaItem()),
          );
          if (isStale()) return null;
          _currentStreamIsFullLength = true;
          _currentStreamClient = 'LOCAL';
          _activeStreamSpec =
              candidate.spec ??
              await _storageService.resolveLocalStreamSpec(
                song.id,
                duration: song.duration,
              );
          return true;
        } catch (e, st) {
          if (isStale()) return null;
          DebugLogService().error(
            'PlayerProvider',
            'Local file playback failed for $filePath',
            error: e,
            stackTrace: st,
          );
        }
      } else {
        try {
          DebugLogService().player(
            'PlayerProvider',
            'Setting AudioSource.uri (${candidate.client})',
          );
          // Connecting without desktop spoofing headers avoids HTTP 403 Forbidden on Android
          await _player.setAudioSource(
            ChunkedYoutubeAudioSource.audioSourceFor(
              candidate.url,
              tag: song.toMediaItem(),
            ),
          );
          if (isStale()) return null;
          _currentStreamIsFullLength = candidate.isFullLength;
          _currentStreamClient = candidate.client;
          _activeStreamSpec =
              candidate.spec ??
              StreamCandidate.infer(
                candidate.url,
                client: candidate.client,
              ).spec;
          DebugLogService().player(
            'PlayerProvider',
            'AudioSource.uri loaded successfully (${candidate.client})',
          );
          if (candidate.isFullLength) {
            // Saved for offline replays, but only once it has been playing a while.
            _cacheSoon(song.id);
          } else {
            _scheduleCappedUpgrade(song, gen);
          }
          return true;
        } catch (e, st) {
          if (isStale()) return null;
          _musicService.forgetStream(song.id);
          DebugLogService().error(
            'PlayerProvider',
            'Candidate playback failed (${candidate.client})',
            error: e,
            stackTrace: st,
          );
          progress();
        }
      }
    }
    return false;
  }

  void _scheduleCappedUpgrade(SongModel song, int gen) {
    if (_hooks.loadAudio != null || _cappedUpgradeAttempted) return;
    _cappedUpgradeAttempted = true;
    unawaited(_performCappedUpgrade(song, gen));
  }

  Future<void> _performCappedUpgrade(SongModel song, int gen) async {
    try {
      final full = await _musicService.resolveFullLengthCandidate(
        song.id,
        priority: SolverPriority.playback,
      );
      if (_disposed || gen != _playGeneration || currentSong?.id != song.id) {
        return;
      }
      if (full == null) {
        DebugLogService().player(
          'PlayerProvider',
          'No full-length upgrade available for ${song.id}; playing capped ${_currentStreamClient ?? ''}',
        );
        return;
      }
      if (_currentStreamIsFullLength) return;

      final wasPlaying = _player.playing;
      final resumeAt = _player.position;
      DebugLogService().player(
        'PlayerProvider',
        'Upgrading ${song.id} from ${_currentStreamClient ?? 'capped'} to ${full.client} at ${resumeAt.inSeconds}s',
      );
      _isLoading = true;
      _sourceSet = false;
      _everReadyForCurrent = false;
      await _player.setAudioSource(
        ChunkedYoutubeAudioSource.audioSourceFor(
          full.url,
          tag: song.toMediaItem(),
        ),
      );
      if (_disposed || gen != _playGeneration || currentSong?.id != song.id) {
        return;
      }
      if (resumeAt > Duration.zero) {
        try {
          await _player.seek(resumeAt);
        } catch (_) {}
      }
      if (_disposed || gen != _playGeneration || currentSong?.id != song.id) {
        return;
      }
      _currentStreamIsFullLength = true;
      _currentStreamClient = full.client;
      _activeStreamSpec = full.spec ?? _activeStreamSpec;
      unawaited(_pushVolume());
      _sourceSet = true;
      if (wasPlaying) {
        unawaited(_player.play().catchError((Object _) {}));
      }
      _isLoading = false;
      _errorMessage = null;
      _audioReady();
      _cacheSoon(song.id);
      notifyListeners();
    } catch (e) {
      if (!_disposed && gen == _playGeneration) {
        _isLoading = false;
        DebugLogService().player(
          'PlayerProvider',
          'Capped stream upgrade failed for ${song.id}: $e',
        );
      }
    }
  }

  Future<void> _recoverMidStreamDrop(
    SongModel song,
    int gen,
    Duration resumeAt,
  ) async {
    if (!_currentStreamIsFullLength) {
      DebugLogService().player(
        'PlayerProvider',
        'Mid-stream drop on capped stream (${_currentStreamClient ?? 'unknown'}) for ${song.id} at ${resumeAt.inSeconds}s; checking for full-length stream',
      );
      final full = await _musicService.resolveFullLengthCandidate(
        song.id,
        priority: SolverPriority.playback,
      );
      if (_disposed || gen != _playGeneration || currentSong?.id != song.id) {
        return;
      }
      if (full == null) {
        // Never resume past the ~1 MB cap on another capped URL (it gets 403 immediately).
        _pendingResumePosition = resumeAt;
        unawaited(_player.pause().catchError((Object _) {}));
        _scheduleRecovery(
          song,
          const Duration(seconds: 15),
          online: true,
          errorMessage: 'YouTube limited this stream, retrying…',
          noticeTitle: 'YouTube limited this stream',
          noticeDetail: 'Retrying…',
          resumeFrom: resumeAt,
        );
        return;
      }
    }
    DebugLogService().player(
      'PlayerProvider',
      'Mid-stream idle drop on ${song.id} at ${resumeAt.inSeconds}s; reloading fresh stream',
    );
    await _loadAndPlayCurrent(resumeFrom: resumeAt, automatic: true);
  }

  // ---- Lyrics ----

  LyricsResult _lyricsResult = LyricsResult.none;
  LyricsPref _lyricsPref = LyricsPref.none;

  /// Everything about the lyrics found for the current song.
  LyricsResult get lyricsResult => _lyricsResult;

  /// "Pagsamo · Arthur Nery": whose lyrics these are, or what they came from.
  String? get lyricsSourceLabel =>
      _lyricsResult.source?.label ?? _lyricsResult.sourceNote;

  /// False for lyrics without real timings (shown as an estimate).
  bool get lyricsAreSynced => _lyricsResult.synced;

  /// Other listings the listener can switch to when these are the wrong lyrics.
  List<LrcCandidate> get lyricsAlternatives => _lyricsResult.alternatives;

  /// Artists the listener knows (favourites, history, follows), asked for when
  /// lyrics are looked up; set by the app. They settle titles several artists share.
  List<String> Function()? lyricsHints;

  /// The shift the listener set to make the words land with the singing.
  Duration get lyricsOffset => Duration(milliseconds: _lyricsPref.offsetMs);

  Future<void> _fetchLyrics(SongModel song) async {
    _isLoadingLyrics = true;
    notifyListeners();

    try {
      final pref = await _storageService.loadLyricsPref(song.id);
      if (currentSong?.id != song.id) return;
      // A downloaded song's lyrics are on the phone: they show at once, with or
      // without a network.
      final saved = await OfflineLyrics.shared.read(song.id);
      if (currentSong?.id != song.id) return;
      if (saved != null) {
        _lyricsPref = pref;
        _lyricsResult = saved;
        _lyrics = saved.lines;
        _isLoadingLyrics = false;
        notifyListeners();
        return;
      }
      final fetched = await _lyricsService.fetch(
        trackName: song.title,
        artistName: song.artist,
        songId: song.id,
        duration: song.duration,
        preferredId: pref.listingId,
        hintArtists: _lyricsHintArtists(song),
      );
      // A newer track owns the lyrics state now.
      if (currentSong?.id != song.id) return;
      _lyricsPref = pref;
      _lyricsResult = fetched;
      _lyrics = fetched.lines;
    } catch (_) {
      if (currentSong?.id != song.id) return;
      _lyricsResult = LyricsResult.none;
      _lyrics = [];
    }

    _isLoadingLyrics = false;
    notifyListeners();
  }

  /// Who else is in the queue, then who the listener knows: the artists most
  /// likely to be the one behind an upload that names nobody.
  List<String> _lyricsHintArtists(SongModel song) {
    final hints = <String>[
      for (final s in _queue)
        if (s.id != song.id && s.artist.isNotEmpty && s.artist != song.artist)
          s.artist,
      ...?lyricsHints?.call(),
    ];
    return hints.take(200).toList();
  }

  /// Switches to another listing the listener picked, and remembers the choice
  /// for this song.
  Future<void> chooseLyrics(LrcCandidate listing) async {
    final song = currentSong;
    if (song == null) return;
    final result = _lyricsService.resultFor(
      listing,
      duration: song.duration,
      alternatives: _lyricsResult.alternatives,
    );
    if (result.isEmpty) return;
    _lyricsPref = LyricsPref(
      listingId: listing.id,
      offsetMs: _lyricsPref.offsetMs,
    );
    _lyricsResult = result;
    _lyrics = result.lines;
    _activeLyricIndex = 0;
    notifyListeners();
    await _storageService.saveLyricsPref(song.id, _lyricsPref);
    // The copy on the phone follows the listener's choice.
    if (OfflineLyrics.shared.has(song.id)) {
      await OfflineLyrics.shared.save(song.id, result);
    }
  }

  /// Listings for what the listener typed, with no filtering, for choosing by hand.
  Future<List<LrcCandidate>> searchLyricsListings(String text) =>
      _lyricsService.searchListings(text);

  /// Shifts the lyrics against the song by [offset] (positive is earlier) and
  /// remembers it for this song. Limited to a few seconds either way.
  Future<void> setLyricsOffset(Duration offset) async {
    final song = currentSong;
    if (song == null) return;
    final ms = offset.inMilliseconds.clamp(
      -lyricsOffsetLimit.inMilliseconds,
      lyricsOffsetLimit.inMilliseconds,
    );
    _lyricsPref = LyricsPref(listingId: _lyricsPref.listingId, offsetMs: ms);
    _updateActiveLyric(_position);
    notifyListeners();
    await _storageService.saveLyricsPref(song.id, _lyricsPref);
  }

  static const lyricsOffsetLimit = Duration(seconds: 5);

  void _updateActiveLyric(Duration currentPosition) {
    if (_lyrics.isEmpty) return;
    // 250ms vocal onset lead calibration ensures lyrics highlight naturally as singing begins
    final ms = currentPosition.inMilliseconds + 250 + _lyricsPref.offsetMs;
    var index = 0;

    for (var i = 0; i < _lyrics.length; i++) {
      if (_lyrics[i].milliseconds <= ms) {
        index = i;
      } else {
        break;
      }
    }

    if (index != _activeLyricIndex) {
      _activeLyricIndex = index;
      notifyListeners();
    }
  }

  /// Starts looking up streams for the next few tracks so Next finds them
  /// ready. Runs once the current track is playing, and again when the queue
  /// gains songs, rather than on every position update.
  @visibleForTesting
  void warmUpcoming() {
    if (_accessMonitor.state == YoutubeAccess.blocked ||
        _musicService.isRateLimited) {
      return;
    }
    final list = _queue;
    final base = _currentIndex;
    if (list.isEmpty || base < 0 || _prefetchAhead <= 0) return;

    final ids = <String>[];
    for (var i = 1; i <= _prefetchAhead; i++) {
      final index = base + i;
      final SongModel? upcoming;
      if (index < list.length) {
        upcoming = list[index];
      } else if (_repeatMode == RepeatMode.all) {
        upcoming = list[index % list.length];
      } else {
        upcoming = null;
      }
      // A song on the phone needs no stream looked up.
      if (upcoming != null && !_onPhone(upcoming)) ids.add(upcoming.id);
    }
    _preloader.warm(ids.where((id) => id != currentSong?.id));
  }

  /// The track generation already advanced from, so a repeated "completed"
  /// report does not advance twice.
  int _completionHandledFor = -1;

  void _onTrackCompleted() {
    if (!PlaybackTransitionRules.shouldHandleCompletion(
      handledFor: _completionHandledFor,
      generation: _playGeneration,
    )) {
      return;
    }
    _completionHandledFor = _playGeneration;
    DebugLogService().player('PlayerProvider', 'Track completed; moving on');
    _flushListening();
    if (_stopAtEndOfSong) {
      _stopAtEndOfSong = false;
      _playGeneration++;
      _completionHandledFor = -1;
      _isPlaying = false;
      _position = Duration.zero;
      _lastTick = Duration.zero;
      unawaited(_player.pause().catchError((Object _) {}));
      unawaited(_player.seek(Duration.zero).catchError((Object _) {}));
      if (_sleepVolume != 1) unawaited(_applyVolume(1));
      if (_fadeVolume != 1) _setFadeVolume(1);
      unawaited(flushPlaybackState());
      notifyListeners();
      return;
    }
    if (_repeatMode == RepeatMode.one) {
      // Starting a new loop bumps play generation so crossing skipThreshold
      // increments play count once per full repeat.
      _playGeneration++;
      _completionHandledFor = -1;
      _position = Duration.zero;
      _lastTick = Duration.zero;
      _player.seek(Duration.zero);
      _player.play();
      _startFadeIn();
    } else {
      playNext(automatic: true);
    }
  }

  Future<void> togglePlayPause() async {
    if (_hooks.loadAudio == null &&
        _player.playing &&
        _player.processingState == ProcessingState.idle &&
        currentSong != null) {
      final resume = _pendingResumePosition ?? _position;
      _pendingResumePosition = null;
      _musicService.forgetStream(currentSong!.id);
      await _recoverMidStreamDrop(currentSong!, _playGeneration, resume);
      notifyListeners();
      return;
    }
    if (_player.playing) {
      _flushListening();
      await _player.pause();
      unawaited(flushPlaybackState());
    } else {
      if (_player.processingState == ProcessingState.idle &&
          currentSong != null) {
        final resume = _pendingResumePosition;
        _pendingResumePosition = null;
        await _loadAndPlayCurrent(resumeFrom: resume);
      } else {
        await _player.play();
      }
    }
    notifyListeners();
  }

  Future<void> seek(Duration pos) async {
    if (_player.processingState == ProcessingState.idle &&
        currentSong != null) {
      if (_hooks.loadAudio == null && _player.playing) {
        _pendingResumePosition = null;
        _musicService.forgetStream(currentSong!.id);
        await _recoverMidStreamDrop(currentSong!, _playGeneration, pos);
        return;
      }
      _pendingResumePosition = pos;
      _position = pos;
      _lastTick = pos;
      notifyListeners();
      _syncSession(force: true);
      unawaited(flushPlaybackState());
      return;
    }
    _pendingResumePosition = null;
    try {
      await _player.seek(pos);
    } catch (e, st) {
      DebugLogService().error(
        'PlayerProvider',
        'seek() failed at ${pos.inSeconds}s',
        error: e,
        stackTrace: st,
      );
      if (_hooks.loadAudio == null && currentSong != null && _player.playing) {
        _musicService.forgetStream(currentSong!.id);
        await _recoverMidStreamDrop(currentSong!, _playGeneration, pos);
        return;
      }
    }
    _position = pos;
    _lastTick = pos;
    _syncSession(force: true);
    unawaited(flushPlaybackState());
  }

  // ---- The phone's media controls (notification, lock screen, island) ----

  MediaSessionPort? _session;
  bool Function(String songId)? _isFavorite;
  Future<void> Function(SongModel song)? _toggleFavorite;
  String? _sessionSignature;

  /// Connects the phone's media controls: they show what plays and their
  /// buttons (play/pause, previous, next, favourite) act on this player.
  /// [isFavorite] and [toggleFavorite] come from the library.
  void attachMediaSession(
    MediaSessionPort port, {
    required bool Function(String songId) isFavorite,
    required Future<void> Function(SongModel song) toggleFavorite,
  }) {
    _session = port;
    _isFavorite = isFavorite;
    _toggleFavorite = toggleFavorite;
    port.bind(
      MediaSessionActions(
        play: () async {
          if (!_player.playing) await togglePlayPause();
        },
        pause: () async {
          _flushListening();
          await _player.pause();
          notifyListeners();
          unawaited(flushPlaybackState());
        },
        next: () => playNext(),
        previous: playPrevious,
        seek: seek,
        toggleFavorite: () async {
          final song = currentSong;
          if (song != null) await _toggleFavorite?.call(song);
          _syncSession();
        },
        stop: stop,
      ),
    );
    _syncSession(force: true);
  }

  /// Ends playback: the song stops and goes back to its start, a load still on
  /// its way is dropped, and the phone's controls go away. The queue stays, so
  /// pressing play in the app starts the same song again from the beginning.
  Future<void> stop() async {
    _flushListening();
    _playGeneration++;
    _loadWatchdog?.finish();
    _sourceSet = false;
    _everReadyForCurrent = false;
    _midStreamReloadedFor = null;
    _pendingResumePosition = null;
    _position = Duration.zero;
    _lastTick = Duration.zero;
    _isLoading = false;
    _isBuffering = false;
    try {
      await _player.stop();
    } catch (_) {
      // Already stopped.
    }
    _controlsDismissedFor = currentSong?.id;
    notifyListeners();
    _syncSession(force: true);
    unawaited(_persistState(positionMsOverride: 0));
  }

  /// The song whose controls were taken away by [stop]; they stay away until it
  /// plays again or another song is chosen.
  String? _controlsDismissedFor;

  /// Call when something the controls show may have changed outside the player
  /// (the favourites).
  void refreshMediaSession() => _syncSession();

  SessionPhase get _sessionPhase {
    if (_isLoading) return SessionPhase.loading;
    return switch (_player.processingState) {
      ProcessingState.idle => SessionPhase.idle,
      ProcessingState.loading => SessionPhase.loading,
      ProcessingState.buffering => SessionPhase.buffering,
      ProcessingState.ready => SessionPhase.ready,
      ProcessingState.completed => SessionPhase.completed,
    };
  }

  /// Pushes the state to the controls when something they show has changed (or
  /// [force]). Position ticks alone do not count: the system moves the bar by
  /// itself between pushes.
  void _syncSession({bool force = false}) {
    final session = _session;
    if (session == null || _disposed) return;
    var song = currentSong;
    if (_controlsDismissedFor != null) {
      if (song?.id == _controlsDismissedFor && !_player.playing) {
        song = null;
      } else {
        _controlsDismissedFor = null;
      }
    }
    final favorite = song != null && (_isFavorite?.call(song.id) ?? false);
    final phase = _sessionPhase;
    final signature =
        '${song?.id}|${_player.playing}|${phase.name}|$favorite|${_duration.inSeconds}';
    if (!force && signature == _sessionSignature) return;
    _sessionSignature = signature;
    session.update(
      MediaSessionState(
        song: song,
        playing: _player.playing,
        phase: phase,
        position: _position,
        bufferedPosition: _bufferedPosition,
        duration: _duration,
        isFavorite: favorite,
      ),
    );
  }

  /// Skips to the next track in the active list (playback context or queue).
  ///
  /// The index moves synchronously, so the UI updates at once and quick
  /// repeated presses each advance one track. Only the end-of-list Smart Radio
  /// path awaits first; the generation check drops it if another change
  /// happened in the meantime.
  Future<void> playNext({bool automatic = false}) async {
    if (_queue.isEmpty) return;
    // Next pressed by the user, early in a radio song, is a rejection of it.
    if (!automatic) _noteSkipIfEarly();

    final startGeneration = _playGeneration;

    // Right after a search the similar songs may still be on their way. Wait
    // for them rather than replacing the queue with a single recommendation.
    final pendingFill = _radioFill;
    if (pendingFill != null && _currentIndex >= _queue.length - 1) {
      try {
        await pendingFill;
      } catch (_) {
        // A failed fill only means no extra songs; carry on with the queue.
      }
      if (startGeneration != _playGeneration) return;
    }
    final atEnd = _currentIndex >= _queue.length - 1;

    if (atEnd && await _storageService.getSmartRadio()) {
      if (startGeneration != _playGeneration) return;
      final current = currentSong;
      if (current != null) {
        SongModel? recommended;
        try {
          recommended = await (_hooks.recommendNext ?? _defaultRecommendNext)(
            current,
            List<SongModel>.of(_queue),
          );
        } catch (e) {
          // No connection while asking for a song must not end the queue: fall
          // through to whatever is left in it.
          DebugLogService().network(
            'PlayerProvider',
            'Next recommendation failed (${e.runtimeType})',
          );
        }
        if (startGeneration != _playGeneration) return;
        if (recommended != null && !_isBlocked(recommended)) {
          final generation = ++_playGeneration;
          _pendingResumePosition = null;
          _queue.add(recommended);
          _originalQueue.add(recommended);
          _currentIndex = _queue.length - 1;
          notifyListeners();
          unawaited(_persistState(positionMsOverride: 0));
          await _loadAndPlayCurrent(generation: generation);
          return;
        }
      }
    }

    final nextIndex = _peekNextIndex();
    if (nextIndex == null) return;
    _flushListening();
    final generation = ++_playGeneration;
    _pendingResumePosition = null;
    _currentIndex = nextIndex;
    notifyListeners();
    unawaited(_persistState(positionMsOverride: 0));
    _maybeLoadMore();
    await _loadAndPlayCurrent(generation: generation);
  }

  Future<void> playPrevious() async {
    if (_queue.isEmpty) return;

    if (_position.inSeconds > 3) {
      // Seek to start if already played more than 3 seconds
      await seek(Duration.zero);
      return;
    }

    final previousIndex = _peekPreviousIndex();
    if (previousIndex == null) return;
    _flushListening();
    final generation = ++_playGeneration;
    _pendingResumePosition = null;
    _currentIndex = previousIndex;
    notifyListeners();
    unawaited(_persistState(positionMsOverride: 0));
    _maybeLoadMore();
    await _loadAndPlayCurrent(generation: generation);
  }

  static String _artistKey(SongModel s) => s.artist.toLowerCase().trim();

  /// Random order for [pool] in which the same artist is not back to back where
  /// that can be avoided. [after] is the song that plays right before it.
  List<SongModel> _spread(List<SongModel> pool, {SongModel? after}) {
    final rest = List<SongModel>.of(pool)..shuffle(_random);
    final result = <SongModel>[];
    var last = after == null ? '' : _artistKey(after);
    while (rest.isNotEmpty) {
      var pick = rest.indexWhere((s) => _artistKey(s) != last);
      if (pick == -1) pick = 0; // only one artist left
      final song = rest.removeAt(pick);
      result.add(song);
      last = _artistKey(song);
    }
    return result;
  }

  /// Puts [song] at a random place among the songs still to come, preferring a
  /// place where it does not touch another song by the same artist.
  void _insertShuffled(SongModel song) {
    final first = (_currentIndex + 1).clamp(0, _queue.length);
    final slots = _queue.length - first + 1; // positions first .. length
    var position = first + _random.nextInt(slots);
    for (var attempt = 0; attempt < 6; attempt++) {
      final before = position > 0 ? _queue[position - 1] : null;
      final after = position < _queue.length ? _queue[position] : null;
      final key = _artistKey(song);
      final clash =
          (before != null && _artistKey(before) == key) ||
          (after != null && _artistKey(after) == key);
      if (!clash) break;
      position = first + _random.nextInt(slots);
    }
    _queue.insert(position, song);
  }

  /// Keeps everything up to and including [keep] where it is and puts the rest
  /// in random order. Songs already played stay in place so Previous still works.
  List<SongModel> _shuffleAfter(List<SongModel> list, int keep) {
    if (list.length <= 1) return List.of(list);
    final head = keep < 0
        ? <SongModel>[]
        : list.sublist(0, (keep + 1).clamp(0, list.length));
    final tail = list.sublist(head.length);
    return [...head, ..._spread(tail, after: head.isEmpty ? null : head.last)];
  }

  /// Turns shuffle on or off. On: the songs still to come are put in random
  /// order, the current song keeps playing. Off: the original order returns and
  /// playback carries on from the current song.
  void toggleShuffle() {
    _isShuffle = !_isShuffle;
    final current = currentSong;

    if (_isShuffle) {
      _originalQueue = List.from(_queue);
      _queue = _shuffleAfter(_queue, _currentIndex);
    } else {
      if (_originalQueue.isNotEmpty) _queue = List.from(_originalQueue);
      if (current != null) {
        _currentIndex = _queue.indexWhere((s) => s.id == current.id);
      }
    }
    notifyListeners();
    unawaited(_persistState());
  }

  void toggleRepeat() {
    if (_repeatMode == RepeatMode.off) {
      _repeatMode = RepeatMode.all;
    } else if (_repeatMode == RepeatMode.all) {
      _repeatMode = RepeatMode.one;
    } else {
      _repeatMode = RepeatMode.off;
    }
    notifyListeners();
    unawaited(_persistState());
  }

  // ==== Queue manipulation (public API) ====
  /// Add a song to the explicit queue and persist it.
  Future<void> addToQueue(SongModel song) async {
    _userTouchedQueue = true;
    _queue.add(song);
    if (_isShuffle) {
      _originalQueue.add(song);
    } else {
      _originalQueue = List.from(_queue);
    }
    await _storageService.saveQueue(_queue);
    await _persistState();
    notifyListeners();
  }

  /// Queues [song] to play right after the current one, ahead of everything
  /// else waiting. A copy already in the queue moves up instead of repeating,
  /// and the song playing now is left alone. With an empty queue it is simply
  /// queued.
  Future<void> queueNext(SongModel song) async {
    if (_queue.isEmpty) return addToQueue(song);
    if (_queue[_currentIndex].id == song.id) return;
    _userTouchedQueue = true;

    final existing = _queue.indexWhere((s) => s.id == song.id);
    if (existing != -1) {
      _queue.removeAt(existing);
      if (existing < _currentIndex) _currentIndex--;
    }
    _queue.insert(_currentIndex + 1, song);
    // A song the listener picked is theirs: a radio refresh must not drop it.
    _radioAddedIds.remove(song.id);

    if (_isShuffle) {
      // The order that returns when shuffle is turned off: right after the
      // current song's place in it.
      _originalQueue.removeWhere((s) => s.id == song.id);
      final at = _originalQueue.indexWhere(
        (s) => s.id == _queue[_currentIndex].id,
      );
      _originalQueue.insert(at == -1 ? _originalQueue.length : at + 1, song);
    } else {
      _originalQueue = List.from(_queue);
    }
    await _storageService.saveQueue(_queue);
    await _persistState();
    notifyListeners();
    warmUpcoming();
  }

  /// Remove a song at the given index from the explicit queue.
  Future<void> removeFromQueueAt(int index) async {
    if (index < 0 || index >= _queue.length) return;
    _userTouchedQueue = true;
    final removed = _queue.removeAt(index);
    if (_isShuffle) {
      _originalQueue.removeWhere((s) => s.id == removed.id);
    } else {
      _originalQueue = List.from(_queue);
    }
    if (_queue.isEmpty) {
      _currentIndex = -1;
      _pendingResumePosition = null;
    } else if (_currentIndex >= index) {
      _currentIndex = max(0, _currentIndex - 1);
    }
    await _storageService.saveQueue(_queue);
    await _persistState();
    notifyListeners();
  }

  /// Move a song within the explicit queue from one position to another.
  Future<void> moveInQueue(int from, int to) async {
    if (from < 0 || from >= _queue.length || to < 0 || to >= _queue.length) {
      return;
    }
    _userTouchedQueue = true;
    final item = _queue.removeAt(from);
    _queue.insert(to, item);
    // The playing song keeps playing, so its position follows the move.
    if (_currentIndex >= 0) {
      if (from == _currentIndex) {
        _currentIndex = to;
      } else if (from < _currentIndex && to >= _currentIndex) {
        _currentIndex--;
      } else if (from > _currentIndex && to <= _currentIndex) {
        _currentIndex++;
      }
    }
    // While shuffled, a manual move changes only the order to come; the order
    // that returns when shuffle is turned off stays as it was.
    if (!_isShuffle) _originalQueue = List.from(_queue);
    await _storageService.saveQueue(_queue);
    await _persistState();
    notifyListeners();
  }

  /// Clear the entire explicit queue.
  Future<void> clearQueue() async {
    _userTouchedQueue = true;
    _pendingResumePosition = null;
    _cancelRadio();
    _failedIds.clear();
    _radioAddedIds.clear();
    _queueLabel = null;
    _activeStreamSpec = null;
    _queue.clear();
    _originalQueue.clear();
    _currentIndex = -1;
    await _storageService.saveQueue(_queue);
    await _persistState(positionMsOverride: 0);
    notifyListeners();
  }

  // Compatibility wrappers for UI that expects older method names.
  void removeFromQueue(int index) => removeFromQueueAt(index);
  void reorderQueue(int oldIndex, int newIndex) =>
      moveInQueue(oldIndex, newIndex);

  /// How big the lyrics are read: 0 small, 1 normal, 2 large. Kept across launches.
  int get lyricsSize => _lyricsSize;
  int _lyricsSize = 1;

  Future<void> setLyricsSize(int size) async {
    final clamped = size.clamp(0, 2);
    if (clamped == _lyricsSize) return;
    _lyricsSize = clamped;
    notifyListeners();
    try {
      await _storageService.setLyricsSize(clamped);
    } catch (_) {}
  }

  /// How fast the song plays (1.0 is normal).
  double get playbackSpeed => _playbackSpeed;
  double _playbackSpeed = 1.0;

  static const speedChoices = [0.75, 1.0, 1.25, 1.5, 2.0];

  Future<void> setPlaybackSpeed(double speed) async {
    final clamped = speed.clamp(0.5, 2.0).toDouble();
    if (clamped == _playbackSpeed) return;
    _playbackSpeed = clamped;
    notifyListeners();
    try {
      await _player.setSpeed(clamped);
    } catch (e) {
      DebugLogService().player(
        'PlayerProvider',
        'Playback speed not applied (${e.runtimeType})',
      );
    }
    await _applyPitch();
  }

  Future<void> _applyPitch() async {
    final targetPitch = _naturalPitch ? _playbackSpeed : 1.0;
    try {
      final hook = _hooks.setPitch;
      if (hook != null) {
        await hook(targetPitch);
      } else {
        await _player.setPitch(targetPitch);
      }
    } catch (_) {}
  }

  /// Steps to the next speed in [speedChoices], round to the first.
  Future<void> cyclePlaybackSpeed() {
    final i = speedChoices.indexWhere((s) => s > _playbackSpeed + 0.001);
    return setPlaybackSpeed(i < 0 ? speedChoices.first : speedChoices[i]);
  }

  /// The volume the sleep timer has set, 1 when it is not fading.
  double _sleepVolume = 1;

  Future<void> _applyVolume(double volume) async {
    _sleepVolume = volume;
    await _pushVolume();
  }

  /// The factor the song fade puts on the volume, 1 when it is not fading.
  double _fadeVolume = 1;

  /// What the player was last told, so an unchanged volume is not sent again.
  double _sentVolume = 1;
  Timer? _fadeInTimer;

  /// Sends the volume the player should have: the sleep timer's fade, the
  /// song fade, loudness normalization, and negative EQ pre-amp headroom
  /// composed together.
  Future<void> _pushVolume() async {
    final normGain = _volumeNormalization
        ? LoudnessNormalizer.gainFor(_activeStreamSpec?.loudnessDb)
        : 1.0;
    final headroomGain = LoudnessNormalizer.dbToLinearAttenuation(
      effectiveEqualizerPreampDb,
    );
    final volume =
        (_sleepVolume * _fadeVolume * normGain * headroomGain).clamp(0.0, 1.0);
    if ((volume - _sentVolume).abs() < 0.0005 && volume != 0 && volume != 1) {
      return;
    }
    if (volume == _sentVolume) return;
    _sentVolume = volume;
    try {
      final hook = _hooks.setVolume;
      if (hook != null) {
        await hook(volume);
      } else {
        await _player.setVolume(volume);
      }
    } catch (_) {}
  }

  void _setFadeVolume(double value) {
    // Small steps are not worth a call to the player; the ends always are.
    if ((value - _fadeVolume).abs() < 0.02 && value != 1 && value != 0) return;
    _fadeVolume = value;
    unawaited(_pushVolume());
  }

  /// Brings the volume down over the last seconds of a song that is followed by
  /// another. A song loading, or one fading in, is left alone.
  void _fadeOutTick(Duration pos) {
    if (_songFadeSeconds <= 0 || _isLoading || _fadeInTimer != null) return;
    final followed =
        !_stopAtEndOfSong &&
        (_repeatMode == RepeatMode.one || _peekNextIndex() != null);
    if (!followed || _duration <= Duration.zero) {
      if (_fadeVolume != 1) _setFadeVolume(1);
      return;
    }
    _setFadeVolume(SongFadeRules.outVolume(_duration - pos, _songFadeSeconds));
  }

  /// Raises the volume from where the last fade left it to full, over the fade
  /// length. Nothing happens when the volume is already full (a song skipped
  /// early) or the fade is off.
  void _startFadeIn() {
    _fadeInTimer?.cancel();
    _fadeInTimer = null;
    if (_songFadeSeconds <= 0 || _fadeVolume >= 1) return;
    final from = _fadeVolume;
    final seconds = _songFadeSeconds;
    const step = Duration(milliseconds: 100);
    var elapsed = Duration.zero;
    _fadeInTimer = Timer.periodic(step, (timer) {
      elapsed += step;
      final value = SongFadeRules.inVolume(elapsed, seconds, from: from);
      if (value >= 1) {
        timer.cancel();
        _fadeInTimer = null;
      }
      _setFadeVolume(value);
    });
  }

  /// Pauses playback cleanly as soon as the current song finishes, regardless
  /// of seeks, pauses, or repeat-one mode.
  void setStopAtEndOfSong(bool enabled) {
    if (enabled) {
      _sleepTimer?.cancel();
      _sleepTimer = null;
      _sleepTimerRemaining = null;
      if (_sleepVolume != 1) unawaited(_applyVolume(1));
    }
    if (_stopAtEndOfSong == enabled) return;
    _stopAtEndOfSong = enabled;
    notifyListeners();
  }

  /// Stops playback after [duration] (or cancels the timer when null). With
  /// [fadeOut] the volume comes down over the last
  /// [SleepTimerRules.fadeSeconds] and is back to full once playback has
  /// stopped, so the next song does not start silent.
  void setSleepTimer(Duration? duration, {bool fadeOut = false}) {
    _sleepTimer?.cancel();
    _stopAtEndOfSong = false;
    if (_sleepVolume != 1) unawaited(_applyVolume(1));
    if (duration == null) {
      _sleepTimerRemaining = null;
      notifyListeners();
      return;
    }

    _sleepTimerRemaining = duration;
    notifyListeners();
    if (fadeOut) {
      final volume = SleepTimerRules.volumeAt(duration, fade: true);
      if (volume != _sleepVolume) unawaited(_applyVolume(volume));
    }

    _sleepTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (_sleepTimerRemaining == null ||
          _sleepTimerRemaining!.inSeconds <= 0) {
        timer.cancel();
        _player.pause();
        // Messages to the player keep their order: it is paused before the
        // volume comes back.
        if (_sleepVolume != 1) unawaited(_applyVolume(1));
        _sleepTimerRemaining = null;
        notifyListeners();
      } else {
        _sleepTimerRemaining = Duration(
          seconds: _sleepTimerRemaining!.inSeconds - 1,
        );
        if (fadeOut) {
          final volume = SleepTimerRules.volumeAt(
            _sleepTimerRemaining!,
            fade: true,
          );
          if (volume != _sleepVolume) unawaited(_applyVolume(volume));
        }
        notifyListeners();
      }
    });
  }

  bool _disposed = false;

  /// Async work (lyrics, radio, loads) can finish after the provider is gone;
  /// it must not notify then.
  @override
  void notifyListeners() {
    if (_disposed) return;
    super.notifyListeners();
    _syncSession();
  }

  @override
  void dispose() {
    _disposed = true;
    if (identical(_activeAudioDeviceOwner, this)) {
      _activeAudioDeviceOwner = null;
      _audioDevicesChannel.setMethodCallHandler(null);
    }
    _persistQueued = false;
    _preloader.dispose();
    _cancelRadio();
    _cacheTimer?.cancel();
    _loadWatchdog?.finish();
    _recoveryTimer?.cancel();
    _playerStateSub?.cancel();
    _playbackEventSub?.cancel();
    _positionSub?.cancel();
    _durationSub?.cancel();
    _bufferedPositionSub?.cancel();
    _sleepTimer?.cancel();
    _fadeInTimer?.cancel();
    _player.dispose();
    _positionNotifier.dispose();
    super.dispose();
  }
}
