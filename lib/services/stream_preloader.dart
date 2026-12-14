import 'dart:collection';

/// Looks up stream URLs for upcoming songs ahead of time so that pressing Next
/// finds them ready.
///
/// It decides what to look up and when; the lookup itself is [resolve]. A song
/// is looked up once while its result is fresh, a failed lookup is not retried
/// straight away, and only [maxConcurrent] lookups run together.
class StreamPreloader {
  StreamPreloader({
    required this.resolve,
    this.onResolved,
    this.isBlocked,
    this.maxConcurrent = 2,
    this.retryAfter = const Duration(seconds: 30),
    this.freshFor = const Duration(hours: 3),
    DateTime Function()? clock,
  }) : _now = clock ?? DateTime.now;

  /// Resolves the stream candidates for a song id. An empty list means the
  /// lookup found nothing.
  final Future<List<String>> Function(String id) resolve;

  /// Called once per successful lookup.
  final void Function(String id, List<String> candidates)? onResolved;

  /// Optional guard checked before starting background preloads; when true,
  /// waiting preloads are dropped so we do not amplify rate limits.
  final bool Function()? isBlocked;

  final int maxConcurrent;

  /// How long to leave a failed song alone.
  final Duration retryAfter;

  /// How long a result counts as ready. Stream URLs expire, so this stays
  /// below the cache lifetime in `MusicService`.
  final Duration freshFor;

  final DateTime Function() _now;

  final Map<String, DateTime> _readyAt = {};
  final Map<String, DateTime> _failedAt = {};
  final Set<String> _running = {};
  final Queue<String> _waiting = Queue<String>();
  bool _disposed = false;

  /// Whether [id] has a fresh result.
  bool isReady(String id) {
    final at = _readyAt[id];
    return at != null && _now().difference(at) < freshFor;
  }

  /// Ids with a lookup running or waiting. For tests and diagnostics.
  Set<String> get busy => {..._running, ..._waiting};

  /// Asks for [ids] to be ready, in order. Anything still waiting from an
  /// earlier call is dropped: the listener has moved on. Lookups already
  /// running are left to finish.
  void warm(Iterable<String> ids) {
    _waiting.clear();
    if (_disposed || (isBlocked?.call() ?? false)) return;
    final queued = <String>{};
    for (final id in ids) {
      if (id.isEmpty || !queued.add(id)) continue;
      if (_running.contains(id) || isReady(id) || _recentlyFailed(id)) continue;
      _waiting.add(id);
    }
    _pump();
  }

  /// Forgets everything, e.g. when stream URLs may have become invalid.
  void clear() {
    _waiting.clear();
    _readyAt.clear();
    _failedAt.clear();
  }

  /// Stops scheduling further preloads after the owner is disposed.
  void dispose() {
    _disposed = true;
    clear();
  }

  bool _recentlyFailed(String id) {
    final at = _failedAt[id];
    return at != null && _now().difference(at) < retryAfter;
  }

  void _pump() {
    if (_disposed || (isBlocked?.call() ?? false)) {
      _waiting.clear();
      return;
    }
    while (_running.length < maxConcurrent && _waiting.isNotEmpty) {
      _start(_waiting.removeFirst());
    }
  }

  Future<void> _start(String id) async {
    _running.add(id);
    try {
      final candidates = await resolve(id);
      if (candidates.isEmpty) {
        _failedAt[id] = _now();
      } else {
        _failedAt.remove(id);
        _readyAt[id] = _now();
        onResolved?.call(id, candidates);
      }
    } catch (_) {
      _failedAt[id] = _now();
    } finally {
      _running.remove(id);
      _pump();
    }
  }
}
