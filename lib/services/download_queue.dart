import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:youtube_explode_dart/youtube_explode_dart.dart';

import '../models/song_model.dart';
import '../providers/library_provider.dart';
import 'download_concurrency.dart';
import 'download_failure.dart';
import 'download_stats.dart';
import 'network_kind.dart' show DownloadGate;
import 'offline_saver.dart';
import 'rate_aware_youtube_http_client.dart';
import 'storage_service.dart';

export 'download_failure.dart' show DownloadFailure, DownloadFailureText;

/// Where one song stands in the queue.
enum DownloadStatus { queued, downloading, done, failed }

/// One song in the queue.
class DownloadTask {
  DownloadTask(this.song);

  final SongModel song;
  DownloadStatus status = DownloadStatus.queued;

  /// 0..1 of the song fetched so far (while it downloads).
  double progress = 0;

  /// How many times a fetch was started for it.
  int attempts = 0;

  /// Why it failed, once it has (and while it waits to be tried again).
  DownloadFailure? failure;

  /// A try failed and the queue is waiting before the next one.
  bool waitingToRetry = false;

  /// The listener gave up on it. It leaves the queue at once, even when the
  /// fetch under it is hung and never answers.
  bool cancelRequested = false;

  DownloadHandle? _handle;

  bool get active =>
      status == DownloadStatus.queued || status == DownloadStatus.downloading;
}

/// What a fetch is given: a way to say how far it is, and to learn that the
/// listener cancelled.
class DownloadHandle {
  DownloadHandle(this._onProgress);

  final void Function(double fraction) _onProgress;
  final Completer<void> _stopSignal = Completer<void>();

  bool _cancelled = false;
  bool _stalled = false;
  DateTime _lastActivity = DateTime.now();

  /// The listener cancelled this song.
  bool get cancelled => _cancelled;

  /// Nothing arrived for too long, so the queue gave up on this try.
  bool get stalled => _stalled;

  /// A fetch should stop as soon as it can: cancelled, or given up on.
  bool get stopped => _cancelled || _stalled;

  set cancelled(bool value) {
    if (value) cancel();
  }

  /// Stops the fetch: its [stopped] turns true and the queue stops waiting.
  void cancel() {
    _cancelled = true;
    if (!_stopSignal.isCompleted) _stopSignal.complete();
  }

  void _giveUp() {
    _stalled = true;
    if (!_stopSignal.isCompleted) _stopSignal.complete();
  }

  void report(double fraction) {
    _lastActivity = DateTime.now();
    _onProgress(fraction);
  }

  DownloadFailure? _failure;

  /// Why the fetch failed, when it said.
  DownloadFailure? get failure => _failure;

  /// The fetch tells why it could not save the song.
  void fail(DownloadFailure reason) => _failure = reason;
}

/// Saves one song. True when it is on the phone afterwards.
typedef DownloadFetch =
    Future<bool> Function(SongModel song, DownloadHandle handle);

/// How a run of downloads ended, told once when the queue goes quiet.
class DownloadSummary {
  const DownloadSummary({
    required this.saved,
    required this.failed,
    required this.cancelled,
    this.label,
  });

  final int saved;
  final List<SongModel> failed;

  /// Some songs were cancelled before they were saved.
  final bool cancelled;

  /// The playlist these came from, when they all did.
  final String? label;

  bool get allSaved => failed.isEmpty && !cancelled;
}

/// Every download the app does, in one place: single songs, playlists, "Download
/// all". Songs wait in line and a couple are fetched at once (one on mobile
/// data, so a playlist cannot eat the plan or starve the song that is playing).
/// A song that fails is tried again after a wait that grows each time (not at
/// all when another try cannot help, see [DownloadFailureRules.retryDelay]),
/// then kept as failed, with its reason, so it can be retried. Songs that
/// failed for want of a connection are tried again by [retryWhenOnline]. The
/// waiting songs are saved, so a closed app picks up where it was.
///
/// Listen to the queue for changes of state; listen to [progressTick] for the
/// bytes of the songs being fetched, which change far more often.
class DownloadQueue extends ChangeNotifier {
  DownloadQueue({
    this.fetch,
    Future<int> Function()? limit,
    Future<void> Function(List<SongModel> pending)? persist,
    Future<List<SongModel>> Function()? loadSaved,
    Future<void> Function(List<SongModel> failed)? persistFailed,
    Future<List<SongModel>> Function()? loadFailed,
    Future<void> Function(Map<String, DownloadFailure> reasons)? persistReasons,
    Future<Map<String, DownloadFailure>> Function()? loadReasons,
    DownloadStats? stats,
    this.maxAttempts = 3,
    this.retryDelay = const Duration(seconds: 3),
    this.stallLimit = const Duration(seconds: 75),
  }) : _adaptive = limit == null ? AdaptiveDownloadLimit() : null,
       _stats = stats ?? DownloadStats.shared,
       _givenLimit = limit,
       _persist = persist ?? StorageService().saveDownloadQueue,
       _loadSaved = loadSaved ?? StorageService().loadDownloadQueue,
       _persistFailed = persistFailed ?? StorageService().saveFailedDownloads,
       _loadFailed = loadFailed ?? StorageService().loadFailedDownloads,
       _persistReasons =
           persistReasons ?? StorageService().saveFailedDownloadReasons,
       _loadReasons = loadReasons ?? StorageService().loadFailedDownloadReasons;

  /// The queue the app shares.
  static final DownloadQueue shared = DownloadQueue();

  /// How many songs at once, by default: one on mobile data; on Wi-Fi two, and
  /// more while songs keep arriving fast (see [DownloadConcurrencyRules]).
  final AdaptiveDownloadLimit? _adaptive;
  final Future<int> Function()? _givenLimit;
  Future<int> _limit() => _givenLimit?.call() ?? _adaptive!.limit();

  /// Where the numbers for the Debug screen go.
  final DownloadStats _stats;

  /// Saves one song; set by [useLibrary], or by a test.
  DownloadFetch? fetch;

  final int maxAttempts;

  /// The shortest wait before a song is tried again; later waits grow.
  final Duration retryDelay;

  /// A song that reports no bytes for this long is given up on (and tried
  /// again), so one dead connection cannot hold the queue for ever.
  final Duration stallLimit;
  final Future<void> Function(List<SongModel> pending) _persist;
  final Future<List<SongModel>> Function() _loadSaved;
  final Future<void> Function(List<SongModel> failed) _persistFailed;
  final Future<List<SongModel>> Function() _loadFailed;
  final Future<void> Function(Map<String, DownloadFailure> reasons)
  _persistReasons;
  final Future<Map<String, DownloadFailure>> Function() _loadReasons;

  /// The failed songs (and their reasons) as last written, so the file is only
  /// written when the list changes.
  String _failedKey = '';
  String _reasonsKey = '';

  /// Completes once the songs left from the last run are back in the queue.
  /// A button on a notification waits for it before it retries.
  Future<void> get whenRestored => _restored.future;
  final Completer<void> _restored = Completer<void>();

  final List<DownloadTask> _tasks = [];
  final Map<String, DownloadTask> _byId = {};
  final Set<String> _upgradeIds = {};
  final StreamController<DownloadSummary> _finished =
      StreamController<DownloadSummary>.broadcast();

  /// Ticks as bytes of the running songs arrive (a few times a second).
  final ValueNotifier<int> progressTick = ValueNotifier<int>(0);

  bool _paused = false;
  bool _disposed = false;
  bool _announced = true;
  int _running = 0;
  int _cancelledCount = 0;
  String? _label;
  DateTime _lastTick = DateTime.fromMillisecondsSinceEpoch(0);

  /// Told when the queue goes quiet after a run of downloads.
  Stream<DownloadSummary> get finished => _finished.stream;

  /// Both kinds of change, for a bar that shows the bytes.
  Listenable get anyChange => Listenable.merge([this, progressTick]);

  List<DownloadTask> get tasks => List.unmodifiable(_tasks);

  /// The playlist the songs in the queue came from, when they all did.
  String? get label => _label;

  bool get paused => _paused;

  int get total => _tasks.length;
  int get doneCount => _count(DownloadStatus.done);
  int get failedCount => _count(DownloadStatus.failed);
  int get queuedCount => _count(DownloadStatus.queued);
  int get downloadingCount => _count(DownloadStatus.downloading);
  int get activeCount => queuedCount + downloadingCount;

  /// Songs waiting or being fetched.
  bool get busy => activeCount > 0;

  /// The songs being fetched now.
  List<DownloadTask> get current => [
    for (final t in _tasks)
      if (t.status == DownloadStatus.downloading) t,
  ];

  /// How far the whole run is, 0..1.
  double get overallProgress {
    if (_tasks.isEmpty) return 0;
    var sum = 0.0;
    for (final t in _tasks) {
      sum += switch (t.status) {
        DownloadStatus.done => 1,
        DownloadStatus.downloading => t.progress,
        _ => 0,
      };
    }
    return sum / _tasks.length;
  }

  DownloadStatus? statusOf(String songId) => _byId[songId]?.status;

  int _count(DownloadStatus s) {
    var n = 0;
    for (final t in _tasks) {
      if (t.status == s) n++;
    }
    return n;
  }

  /// Saves songs the same way the app does: through [saveSongOffline], one
  /// connection shared by the run. Call once, when the library exists. Also
  /// picks up songs left waiting when the app was last closed.
  void useLibrary(LibraryProvider library) {
    YoutubeHttpClient? http;
    YoutubeExplode? yt;
    fetch = (song, handle) async {
      // Only wait for the first load. Asking for a load of every song re-read
      // and re-checked the whole library for each song of a batch, which made
      // the app stutter (and flipped it to "loading" each time).
      if (library.isLoading) await library.loadLibraryData();
      // The connection is kept by hand as well, so a song cut off part-way
      // can ask it for just the rest.
      http ??= RateAwareYoutubeHttpClient();
      yt ??= YoutubeExplode(httpClient: http);
      // The next song's streams are looked up while this one downloads, so
      // it can start at once.
      final next = _nextWaiting();
      if (next != null && !library.downloadedSongIds.contains(next.song.id)) {
        StorageService().prefetchManifest(next.song.id, yt!);
      }
      return saveSongOffline(
        song,
        library,
        onProgress: handle.report,
        isCancelled: () => handle.stopped,
        client: yt,
        httpClient: http,
        onFailure: handle.fail,
        replaceExisting: _upgradeIds.remove(song.id),
      );
    };
    finished.listen((_) {
      yt?.close();
      yt = null;
      http = null;
    });
    unawaited(_restore());
  }

  /// The first song still waiting its turn, or null.
  DownloadTask? _nextWaiting() {
    for (final t in _tasks) {
      if (t.status == DownloadStatus.queued) return t;
    }
    return null;
  }

  /// Brings back the songs left from the last run. [useLibrary] does this at
  /// start; tests call it directly.
  @visibleForTesting
  Future<void> restore() => _restore();

  Future<void> _restore() async {
    try {
      final songs = await _loadSaved();
      if (songs.isNotEmpty) {
        final gate = await StorageService().downloadGate();
        // Mobile data: wait for the listener rather than spend it unasked.
        if (gate != DownloadGate.go) _paused = true;
        // A new run: songs that failed last time are not carried over.
        enqueue(songs);
        return;
      }
      // Nothing was waiting. Songs that failed last time come back as failed,
      // so the Downloads page shows them and Retry works after a restart.
      final failed = await _loadFailed();
      final reasons = failed.isEmpty
          ? const <String, DownloadFailure>{}
          : await _loadReasons().catchError(
              (_) => const <String, DownloadFailure>{},
            );
      for (final song in failed) {
        if (_byId.containsKey(song.id)) continue;
        final task = DownloadTask(song)
          ..status = DownloadStatus.failed
          ..failure = reasons[song.id];
        _tasks.add(task);
        _byId[song.id] = task;
      }
      if (failed.isNotEmpty) {
        _failedKey = failed.map((s) => s.id).join(',');
        _reasonsKey = _reasonsKeyOf(_failedTasks);
        _announced = true;
        notifyListeners();
      }
    } catch (_) {
    } finally {
      if (!_restored.isCompleted) _restored.complete();
    }
  }

  /// Enqueues already-downloaded songs to be re-downloaded in place at the
  /// current high-bitrate pure audio setting, keeping their existing offline
  /// copy intact unless the upgrade completes.
  int enqueueUpgrades(
    Iterable<SongModel> songs, {
    String label = 'Upgrading downloads',
  }) {
    final list = songs.toList();
    for (final s in list) {
      if (s.id.isNotEmpty) _upgradeIds.add(s.id);
    }
    return enqueue(list, label: label);
  }

  /// Puts [songs] in line, skipping any already waiting or being fetched, and
  /// any in [skip] (the ones already on the phone). Returns how many were
  /// added.
  int enqueue(
    Iterable<SongModel> songs, {
    String? label,
    Set<String> skip = const {},
  }) {
    if (!busy) {
      // A new run: forget how the last one ended.
      _tasks.clear();
      _byId.clear();
      _cancelledCount = 0;
      _label = label;
    } else if (_label != label) {
      _label = null;
    }
    var added = 0;
    for (final song in songs) {
      if (song.id.isEmpty || skip.contains(song.id)) continue;
      final existing = _byId[song.id];
      if (existing != null && existing.active) continue;
      if (existing != null) _tasks.remove(existing);
      final task = DownloadTask(song);
      _tasks.add(task);
      _byId[song.id] = task;
      added++;
    }
    if (added == 0) return 0;
    _announced = false;
    _changed();
    unawaited(_kick());
    return added;
  }

  /// Starts as many waiting songs as the connection allows.
  Future<void> _kick() async {
    if (_paused || fetch == null) return;
    final limit = await _limit();
    if (!_disposed) _stats.limit = limit;
    while (!_paused && !_disposed && _running < limit) {
      DownloadTask? next;
      for (final t in _tasks) {
        if (t.status == DownloadStatus.queued) {
          next = t;
          break;
        }
      }
      if (next == null) break;
      _start(next);
    }
  }

  void _start(DownloadTask task) {
    _running++;
    task.status = DownloadStatus.downloading;
    task.progress = 0;
    _stats.started(task.song.id);
    _changed();
    unawaited(_run(task));
  }

  Future<void> _run(DownloadTask task) async {
    var ok = false;
    DownloadFailure? failure;
    for (var attempt = 1; attempt <= maxAttempts; attempt++) {
      if (task.cancelRequested) break;
      task.attempts = attempt;
      DownloadFailure? thrown;
      final handle = DownloadHandle((fraction) {
        task.progress = fraction.clamp(0.0, 1.0);
        final now = DateTime.now();
        if (fraction >= 1 ||
            now.difference(_lastTick) >= const Duration(milliseconds: 200)) {
          _lastTick = now;
          if (!_disposed) progressTick.value++;
        }
      });
      task._handle = handle;
      // Looks for a fetch that went quiet.
      final watch = Timer.periodic(
        stallLimit < const Duration(seconds: 1)
            ? stallLimit
            : const Duration(seconds: 1),
        (_) {
          if (DateTime.now().difference(handle._lastActivity) > stallLimit) {
            handle._giveUp();
          }
        },
      );
      try {
        // Waits for the fetch, or for the signal to stop: a fetch stuck on a
        // dead connection must not keep the song (and its slot) for ever.
        ok = await Future.any<bool>([
          fetch!(task.song, handle),
          handle._stopSignal.future.then((_) => false),
        ]);
      } catch (e) {
        ok = false;
        thrown = DownloadFailureRules.classify(e);
      } finally {
        watch.cancel();
      }
      if (task.cancelRequested) {
        handle.cancel();
        ok = false;
      }
      task._handle = null;
      if (ok || task.cancelRequested) break;
      // A fetch that went quiet was cut off by the queue, so whatever it says
      // later is not waited for.
      failure =
          handle.failure ??
          thrown ??
          (handle.stalled ? DownloadFailure.timedOut : DownloadFailure.unknown);
      if (attempt >= maxAttempts) break;
      final wait = DownloadFailureRules.retryDelay(
        failure,
        attempt,
        base: retryDelay,
      );
      if (wait == null) break;
      task.failure = failure;
      task.waitingToRetry = true;
      _changed();
      await Future<void>.delayed(wait);
      task.waitingToRetry = false;
    }
    _running--;
    if (task.cancelRequested && !ok) {
      _tasks.remove(task);
      if (_byId[task.song.id] == task) _byId.remove(task.song.id);
      _stats.cancelled(task.song.id);
    } else {
      task.status = ok ? DownloadStatus.done : DownloadStatus.failed;
      task.progress = ok ? 1 : 0;
      task.failure = ok ? null : failure;
      final record = _stats.finished(
        task.song.id,
        ok: ok,
        failure: task.failure,
        attempts: task.attempts,
      );
      _adaptive?.record(
        DownloadSample(
          ok: ok,
          blocked: task.failure == DownloadFailure.blocked,
          speed: record?.speed,
        ),
      );
    }
    _changed();
    _maybeFinish();
    unawaited(_kick());
  }

  /// Stops starting new songs. The ones being fetched finish.
  void pause() {
    if (_paused) return;
    _paused = true;
    _changed();
  }

  void resume() {
    if (!_paused) return;
    _paused = false;
    _changed();
    unawaited(_kick());
  }

  /// Gives up on every song not saved yet.
  void cancelAll() {
    for (final t in List<DownloadTask>.of(_tasks)) {
      if (t.status == DownloadStatus.queued) {
        _tasks.remove(t);
        _byId.remove(t.song.id);
        _cancelledCount++;
      } else if (t.status == DownloadStatus.downloading) {
        _stop(t);
        _cancelledCount++;
      }
    }
    _paused = false;
    _changed();
    _maybeFinish();
  }

  /// Takes a running song out of the queue now. The fetch under it is told to
  /// stop, and the queue stops waiting for it.
  void _stop(DownloadTask t) {
    t.cancelRequested = true;
    t._handle?.cancel();
    _tasks.remove(t);
    if (_byId[t.song.id] == t) _byId.remove(t.song.id);
  }

  /// Gives up on one song.
  void cancel(String songId) {
    final t = _byId[songId];
    if (t == null || !t.active) return;
    _cancelledCount++;
    if (t.status == DownloadStatus.queued) {
      _tasks.remove(t);
      _byId.remove(songId);
      _changed();
      _maybeFinish();
    } else {
      _stop(t);
      _changed();
      _maybeFinish();
    }
  }

  /// Puts the songs that failed back in line.
  int retryFailed() => _retry((_) => true);

  /// Puts one failed song back in line.
  void retry(String songId) => _retry((t) => t.song.id == songId);

  /// Puts back in line the songs that failed for want of a connection (see
  /// [DownloadFailureRules.retriesWhenOnline]). The app calls it when the
  /// phone is back online. Returns how many went back.
  int retryWhenOnline() => _retry((t) {
    final f = t.failure;
    return f != null && DownloadFailureRules.retriesWhenOnline(f);
  });

  int _retry(bool Function(DownloadTask t) which) {
    var n = 0;
    for (final t in _tasks) {
      if (t.status != DownloadStatus.failed) continue;
      if (!which(t)) continue;
      t.status = DownloadStatus.queued;
      t.attempts = 0;
      t.progress = 0;
      t.failure = null;
      n++;
    }
    if (n == 0) return 0;
    _announced = false;
    _paused = false;
    _changed();
    unawaited(_kick());
    return n;
  }

  /// Forgets one song that failed.
  void dismissFailed(String songId) {
    final t = _byId[songId];
    if (t == null || t.status != DownloadStatus.failed) return;
    _tasks.remove(t);
    _byId.remove(songId);
    _changed();
  }

  /// Forgets the songs that finished or failed, keeping the ones still waiting.
  void clearFinished() {
    _tasks.removeWhere((t) {
      final gone = !t.active;
      if (gone) _byId.remove(t.song.id);
      return gone;
    });
    _changed();
  }

  void _maybeFinish() {
    if (_announced || busy || _disposed) return;
    _announced = true;
    _stats.runEnded();
    if (_tasks.isEmpty && _cancelledCount == 0) return;
    _finished.add(
      DownloadSummary(
        saved: doneCount,
        failed: [
          for (final t in _tasks)
            if (t.status == DownloadStatus.failed) t.song,
        ],
        cancelled: _cancelledCount > 0,
        label: _label,
      ),
    );
  }

  void _changed() {
    if (_disposed) return;
    notifyListeners();
    unawaited(
      _persist([
        for (final t in _tasks)
          if (t.active) t.song,
      ]).catchError((_) {}),
    );
    final failedTasks = _failedTasks;
    final failed = [for (final t in failedTasks) t.song];
    final key = failed.map((s) => s.id).join(',');
    if (key != _failedKey) {
      _failedKey = key;
      unawaited(_persistFailed(failed).catchError((_) {}));
    }
    final reasonsKey = _reasonsKeyOf(failedTasks);
    if (reasonsKey != _reasonsKey) {
      _reasonsKey = reasonsKey;
      unawaited(
        _persistReasons({
          for (final t in failedTasks)
            if (t.failure != null) t.song.id: t.failure!,
        }).catchError((_) {}),
      );
    }
  }

  List<DownloadTask> get _failedTasks => [
    for (final t in _tasks)
      if (t.status == DownloadStatus.failed) t,
  ];

  static String _reasonsKeyOf(List<DownloadTask> failed) => [
    for (final t in failed)
      if (t.failure != null) '${t.song.id}:${t.failure!.name}',
  ].join(',');

  @override
  void dispose() {
    _disposed = true;
    _finished.close();
    progressTick.dispose();
    super.dispose();
  }
}
