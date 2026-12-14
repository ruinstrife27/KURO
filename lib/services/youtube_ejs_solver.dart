import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:youtube_explode_dart/js_challenge.dart';

import 'debug_log_service.dart';

/// Queue priority for [YoutubeEjsSolver]. Playback requests jump ahead of
/// background preloads, auto-cache, and downloads.
enum SolverPriority { playback, background }

/// Snapshot of the on-device JS solver's runtime capabilities and timings.
class SolverDiagnosticResult {
  const SolverDiagnosticResult({
    required this.available,
    required this.engine,
    this.coldMs,
    this.warmMs,
    this.lastError,
    this.cooldownRemaining,
    this.largeScriptSupported = true,
  });

  final bool available;
  final String engine;
  final int? coldMs;
  final int? warmMs;
  final String? lastError;
  final Duration? cooldownRemaining;
  final bool largeScriptSupported;
}

class _SolverJob {
  _SolverJob(this.run);
  final Future<void> Function() run;
}

/// Solves YouTube player `n` and `sig` JS challenges on-device using Android's
/// headless `JavaScriptSandbox` (or hardened offscreen WebView fallback) via
/// `MethodChannel('com.music.kuro/js')`.
///
/// Caches SHA-256-verified solver modules and disk-persisted preprocessed
/// player scripts so cold starts skip meriyah parsing and warm solves complete
/// in milliseconds.
class YoutubeEjsSolver extends BaseJSChallengeSolver {
  YoutubeEjsSolver({
    Future<String> Function(String script)? evalJs,
    Future<void> Function()? resetJs,
    Future<Map<String, dynamic>?> Function()? capabilities,
    http.Client? httpClient,
    Future<Directory?> Function()? cacheDirectory,
    DateTime Function()? clock,
    Duration cooldownDuration = defaultCooldown,
  }) : _evalJs = evalJs,
       _resetJs = resetJs,
       _capabilities = capabilities,
       _http = httpClient,
       _cacheDirectory = cacheDirectory,
       _now = clock ?? DateTime.now,
       _cooldownDuration = cooldownDuration;

  static final YoutubeEjsSolver shared = YoutubeEjsSolver();

  static const _channel = MethodChannel('com.music.kuro/js');
  static const _probeTimeout = Duration(seconds: 2);
  static const _coldTimeout = Duration(seconds: 20);
  static const _warmTimeout = Duration(seconds: 5);
  static const _networkTimeout = Duration(seconds: 15);
  static const defaultCooldown = Duration(minutes: 2);
  static const _maxSigCache = 400;
  static const _maxPlayerScripts = 3;

  final Future<String> Function(String script)? _evalJs;
  final Future<void> Function()? _resetJs;
  final Future<Map<String, dynamic>?> Function()? _capabilities;
  final http.Client? _http;
  final Future<Directory?> Function()? _cacheDirectory;
  final DateTime Function() _now;
  final Duration _cooldownDuration;

  final Map<String, String> _playerScripts = {};
  final Map<String, String> _preprocessedPlayers = {};
  final Map<(String, String, JSChallengeType), String> _sigCache = {};

  final Queue<_SolverJob> _playbackQueue = Queue<_SolverJob>();
  final Queue<_SolverJob> _backgroundQueue = Queue<_SolverJob>();
  bool _jobRunning = false;

  String? _modulesScript;
  bool _unavailable = false;
  bool _modulesLoadedInRuntime = false;
  DateTime? _cooldownUntil;
  Timer? _cooldownRetryTimer;
  String? _lastError;
  String _engine = 'unknown';
  bool _largeScriptSupported = true;
  bool _capabilitiesChecked = false;
  int? _lastColdMs;
  int? _lastWarmMs;
  Future<void>? _warmUpFuture;

  /// Name of the native JS engine (`sandbox`, `webview`, `custom`, or `unknown`).
  String get engine =>
      (_evalJs != null && _capabilities == null) ? 'custom' : _engine;

  /// Last solver failure message, if any.
  String? get lastError => _lastError;

  /// Last measured cold-start / warm-solve durations in milliseconds.
  int? get lastColdMs => _lastColdMs;
  int? get lastWarmMs => _lastWarmMs;

  /// True while the circuit breaker is cooling down after a failure/timeout.
  bool get isCoolingDown {
    final until = _cooldownUntil;
    if (until == null) return false;
    if (!_now().isBefore(until)) {
      _cooldownUntil = null;
      return false;
    }
    return true;
  }

  /// Remaining cooldown duration, or null when ready.
  Duration? get cooldownRemaining {
    final until = _cooldownUntil;
    if (until == null) return null;
    final left = until.difference(_now());
    if (left <= Duration.zero) {
      _cooldownUntil = null;
      return null;
    }
    return left;
  }

  /// Stores an already-downloaded `base.js` [script] for [playerUrl] so
  /// solving challenges does not download the player script twice.
  void primePlayerScript(String playerUrl, String script) {
    if (script.isEmpty) return;
    _playerScripts[playerUrl] = script;
    while (_playerScripts.length > _maxPlayerScripts) {
      _playerScripts.remove(_playerScripts.keys.first);
    }
  }

  /// Queries native JS engine capabilities (`sandbox` vs `webview`).
  Future<Map<String, dynamic>?> queryCapabilities({bool refresh = false}) async {
    if (kIsWeb) return const {'engine': 'none', 'sandboxSupported': false};
    if (_evalJs != null && _capabilities == null) {
      _engine = 'custom';
      _capabilitiesChecked = true;
      return const {'engine': 'custom', 'sandboxSupported': false};
    }
    if (_capabilitiesChecked && !refresh) {
      return {
        'engine': _engine,
        'largeScriptSupported': _largeScriptSupported,
      };
    }
    try {
      final raw = _capabilities != null
          ? await _capabilities().timeout(_probeTimeout)
          : await _channel
                .invokeMapMethod<String, dynamic>('capabilities')
                .timeout(_probeTimeout);
      if (raw != null) {
        _engine = '${raw['engine'] ?? 'webview'}';
        _largeScriptSupported = raw['largeScriptSupported'] != false;
        _capabilitiesChecked = true;
      }
      return raw;
    } on MissingPluginException {
      _unavailable = true;
      _engine = 'none';
      return null;
    } catch (e) {
      DebugLogService().network(
        'YoutubeEjsSolver',
        'Capabilities probe failed: $e',
      );
      return null;
    }
  }

  /// True if the platform JS evaluator responds cleanly within 2 s (false on web,
  /// headless tests without a handler, or while cooling down).
  Future<bool> isAvailable() async {
    if (kIsWeb || _unavailable || isCoolingDown) return false;
    try {
      if (!_capabilitiesChecked) {
        await queryCapabilities();
        if (_unavailable) return false;
      }
      final res = await _invokeEval(
        '(() => JSON.stringify({ok: true, value: "ready"}))()',
        timeout: _probeTimeout,
      );
      final parsed = jsonDecode(res) as Map<String, dynamic>;
      if (parsed['ok'] == true) {
        _cooldownUntil = null;
        return true;
      }
      _recordFailure('Probe returned unexpected payload: $res', tripBreaker: true);
    } on MissingPluginException {
      _unavailable = true;
      _lastError = 'Platform JS channel missing';
      return false;
    } on PlatformException catch (e) {
      if (e.code == 'WEBVIEW_UNAVAILABLE') {
        _unavailable = true;
        _lastError = e.message ?? e.code;
        DebugLogService().network(
          'YoutubeEjsSolver',
          'JS runtime permanently unavailable (${e.code}): ${e.message}',
        );
        return false;
      }
      _recordFailure(
        'Probe platform error (${e.code}): ${e.message}',
        tripBreaker: true,
        resetRuntime: e.code == 'JS_TIMEOUT' || e.code == 'JS_ERROR',
      );
      return false;
    } on TimeoutException {
      _recordFailure(
        'Probe timed out after ${_probeTimeout.inSeconds}s',
        tripBreaker: true,
        resetRuntime: true,
      );
      return false;
    } catch (e) {
      _recordFailure('Probe failed: $e', tripBreaker: true);
      return false;
    }
    return false;
  }

  /// Warms up the JS isolate, loads verified solver modules, and preloads any
  /// persisted preprocessed player script in the background.
  Future<void> warmUp() {
    final existing = _warmUpFuture;
    if (existing != null) return existing;
    final run = _performWarmUp().whenComplete(() {
      _warmUpFuture = null;
    });
    _warmUpFuture = run;
    return run;
  }

  Future<void> _performWarmUp() async {
    if (kIsWeb || _unavailable || isCoolingDown) return;
    if (!await isAvailable()) return;
    await _enqueue(SolverPriority.background, () async {
      if (_unavailable || isCoolingDown) return;
      final watch = Stopwatch()..start();
      final modOk = await _loadModulesIntoJs();
      final modMs = watch.elapsedMilliseconds;
      if (!modOk) return;
      final lastUrl = await _readLastPlayerUrl();
      if (lastUrl != null && lastUrl.isNotEmpty) {
        final pre = await _loadPreprocessedFromDisk(lastUrl);
        if (pre != null) {
          await _primePreprocessedIntoJs(lastUrl, pre);
        }
      }
      watch.stop();
      _lastColdMs ??= watch.elapsedMilliseconds;
      DebugLogService().network(
        'YoutubeEjsSolver',
        'Warm-up complete via $engine in ${watch.elapsedMilliseconds}ms (modules=${modMs}ms)',
      );
    });
  }

  /// Runs a lightweight diagnostic check for the Debug screen: probes the
  /// engine, measures cold/warm execution, and reports any active error/cooldown.
  Future<SolverDiagnosticResult> runDiagnosticCheck() async {
    if (kIsWeb) {
      return const SolverDiagnosticResult(
        available: false,
        engine: 'web',
        lastError: 'On-device JS solver disabled on web',
      );
    }
    if (isCoolingDown) {
      return SolverDiagnosticResult(
        available: false,
        engine: engine,
        coldMs: _lastColdMs,
        warmMs: _lastWarmMs,
        lastError: _lastError ?? 'Circuit breaker cooling down',
        cooldownRemaining: cooldownRemaining,
        largeScriptSupported: _largeScriptSupported,
      );
    }
    final coldWatch = Stopwatch()..start();
    final ok = await isAvailable();
    if (!ok) {
      return SolverDiagnosticResult(
        available: false,
        engine: engine,
        coldMs: _lastColdMs,
        warmMs: _lastWarmMs,
        lastError: _lastError ?? 'JS engine probe failed',
        cooldownRemaining: cooldownRemaining,
        largeScriptSupported: _largeScriptSupported,
      );
    }
    final modOk = await _enqueue(
      SolverPriority.playback,
      () => _modulesLoadedInRuntime ? Future<bool>.value(true) : _loadModulesIntoJs(),
    );
    coldWatch.stop();
    if (modOk) {
      _lastColdMs ??= coldWatch.elapsedMilliseconds;
    }

    final warmWatch = Stopwatch()..start();
    var warmOk = false;
    try {
      final res = await _invokeEval(
        '(() => JSON.stringify({ok: true, ready: Boolean(globalThis.__kuroModulesReady)}))()',
        timeout: _warmTimeout,
      );
      final parsed = jsonDecode(res);
      warmOk = parsed is Map && parsed['ok'] == true;
    } catch (e) {
      _lastError = '$e';
    }
    warmWatch.stop();
    if (warmOk) {
      _lastWarmMs = warmWatch.elapsedMilliseconds;
    }

    return SolverDiagnosticResult(
      available: modOk && warmOk,
      engine: engine,
      coldMs: _lastColdMs ?? coldWatch.elapsedMilliseconds,
      warmMs: _lastWarmMs ?? warmWatch.elapsedMilliseconds,
      lastError: (modOk && warmOk) ? null : (_lastError ?? 'Modules failed to load'),
      cooldownRemaining: cooldownRemaining,
      largeScriptSupported: _largeScriptSupported,
    );
  }

  /// Resets availability probe, cooldown, and caches (for tests).
  @visibleForTesting
  void resetForTesting() {
    _cooldownRetryTimer?.cancel();
    _cooldownRetryTimer = null;
    _unavailable = false;
    _modulesLoadedInRuntime = false;
    _cooldownUntil = null;
    _lastError = null;
    _engine = 'unknown';
    _capabilitiesChecked = false;
    _largeScriptSupported = true;
    _lastColdMs = null;
    _lastWarmMs = null;
    _warmUpFuture = null;
    _modulesScript = null;
    _playerScripts.clear();
    _preprocessedPlayers.clear();
    _sigCache.clear();
    _playbackQueue.clear();
    _backgroundQueue.clear();
    _jobRunning = false;
  }

  @override
  Future<Map<String, String?>> solveBulk(
    String playerUrl,
    Map<JSChallengeType, List<String>> requests, {
    SolverPriority priority = SolverPriority.playback,
  }) async {
    if (kIsWeb || _unavailable || isCoolingDown) return const {};

    final out = <String, String?>{};
    final uncached = <JSChallengeType, List<String>>{};

    for (final entry in requests.entries) {
      final missing = <String>[];
      for (final ch in entry.value) {
        final cached = _sigCache[(playerUrl, ch, entry.key)];
        if (cached != null) {
          out[ch] = cached;
        } else if (!missing.contains(ch)) {
          missing.add(ch);
        }
      }
      if (missing.isNotEmpty) {
        uncached[entry.key] = missing;
      }
    }
    if (uncached.isEmpty) return out;

    return _enqueue(priority, () async {
      if (_unavailable || isCoolingDown) return out;

      // Re-check cache after waiting on lock in case an earlier call solved it.
      final stillNeeded = <JSChallengeType, List<String>>{};
      for (final entry in uncached.entries) {
        final missing = <String>[];
        for (final ch in entry.value) {
          final cached = _sigCache[(playerUrl, ch, entry.key)];
          if (cached != null) {
            out[ch] = cached;
          } else {
            missing.add(ch);
          }
        }
        if (missing.isNotEmpty) {
          stillNeeded[entry.key] = missing;
        }
      }
      if (stillNeeded.isEmpty) return out;

      final totalWatch = Stopwatch()..start();
      var modulesMs = 0;
      var preprocessMs = 0;
      var solveMs = 0;
      var wasCold = !_modulesLoadedInRuntime;

      final encodedRequests = [
        for (final entry in stillNeeded.entries)
          {'type': entry.key.name, 'challenges': entry.value},
      ];

      // 1. Try fast preprocessed path already in JS RAM first.
      final fastScript = _buildRunScript(
        playerUrl: playerUrl,
        requests: encodedRequests,
        playerScript: null,
      );
      final fastWatch = Stopwatch()..start();
      var parsed = await _evalJson(
        fastScript,
        timeout: _modulesLoadedInRuntime ? _warmTimeout : _coldTimeout,
      );
      fastWatch.stop();
      solveMs = fastWatch.elapsedMilliseconds;
      if (parsed == null) return out;

      if (parsed['needModules'] == true) {
        wasCold = true;
        final modWatch = Stopwatch()..start();
        final ok = await _loadModulesIntoJs();
        modWatch.stop();
        modulesMs += modWatch.elapsedMilliseconds;
        if (!ok) return out;

        final retryWatch = Stopwatch()..start();
        parsed = await _evalJson(fastScript, timeout: _warmTimeout);
        retryWatch.stop();
        solveMs = retryWatch.elapsedMilliseconds;
        if (parsed == null) return out;
      }

      if (parsed['needPlayer'] == true) {
        wasCold = true;
        // 2. Check disk/memory preprocessed player before falling back to raw 2.8 MB base.js.
        final diskPre = await _loadPreprocessedFromDisk(playerUrl);
        var usedPreprocDisk = false;
        if (diskPre != null) {
          final preWatch = Stopwatch()..start();
          final preScript = _buildPreprocessedRunScript(
            playerUrl: playerUrl,
            requests: encodedRequests,
            preprocessedPlayer: diskPre,
          );
          parsed = await _evalJson(preScript, timeout: _coldTimeout);
          if (parsed != null && parsed['needModules'] == true) {
            final modWatch = Stopwatch()..start();
            final ok = await _loadModulesIntoJs();
            modWatch.stop();
            modulesMs += modWatch.elapsedMilliseconds;
            if (!ok) return out;
            parsed = await _evalJson(preScript, timeout: _coldTimeout);
          }
          preWatch.stop();
          solveMs = preWatch.elapsedMilliseconds;
          if (parsed != null &&
              parsed['ok'] == true &&
              parsed['value'] is Map &&
              (parsed['value'] as Map)['type'] == 'result') {
            usedPreprocDisk = true;
          } else {
            // Corrupt or incompatible preprocessed player on disk: evict and re-preprocess.
            await _deletePreprocessedFromDisk(playerUrl);
            parsed = {'needPlayer': true};
          }
        }

        if (!usedPreprocDisk) {
          final script = await loadPlayerScript(playerUrl);
          if (script == null) return out;
          final initPlayerScript = _buildRunScript(
            playerUrl: playerUrl,
            requests: encodedRequests,
            playerScript: script,
          );
          final prepWatch = Stopwatch()..start();
          parsed = await _evalJson(initPlayerScript, timeout: _coldTimeout);
          if (parsed != null && parsed['needModules'] == true) {
            final modWatch = Stopwatch()..start();
            final ok = await _loadModulesIntoJs();
            modWatch.stop();
            modulesMs += modWatch.elapsedMilliseconds;
            if (!ok) return out;
            parsed = await _evalJson(initPlayerScript, timeout: _coldTimeout);
          }
          prepWatch.stop();
          preprocessMs = prepWatch.elapsedMilliseconds;
          if (parsed == null) return out;

          final preOut = parsed['preprocessed'];
          if (preOut is String && preOut.isNotEmpty) {
            unawaited(_savePreprocessedToDisk(playerUrl, preOut));
          }
        }
      }

      if (parsed['ok'] != true) {
        final msg = 'EJS challenge execution error: ${parsed['error'] ?? jsonEncode(parsed)}';
        _lastError = msg;
        DebugLogService().network('YoutubeEjsSolver', msg);
        return out;
      }

      final result = parsed['value'];
      if (result is! Map || result['type'] != 'result') {
        final msg =
            'EJS solver returned non-result: ${result is Map ? (result['error'] ?? result['type']) : result}';
        _lastError = msg;
        DebugLogService().network('YoutubeEjsSolver', msg);
        return out;
      }
      final responses = result['responses'];
      if (responses is! List) return out;

      var solvedCount = 0;
      for (final item in responses) {
        if (item is! Map) continue;
        if (item['type'] != 'result') {
          DebugLogService().network(
            'YoutubeEjsSolver',
            'EJS item solve failed: ${item['error'] ?? item['type']}',
          );
          continue;
        }
        final data = item['data'];
        if (data is! Map) continue;
        for (final entry in data.entries) {
          final challenge = '${entry.key}';
          final decoded = entry.value is String ? entry.value as String : null;
          out[challenge] = decoded;
          if (decoded != null) {
            solvedCount++;
            for (final reqEntry in stillNeeded.entries) {
              if (reqEntry.value.contains(challenge)) {
                _remember(playerUrl, challenge, reqEntry.key, decoded);
              }
            }
          }
        }
      }

      totalWatch.stop();
      final totalMs = totalWatch.elapsedMilliseconds;
      if (wasCold || preprocessMs > 0) {
        _lastColdMs = totalMs;
      } else {
        _lastWarmMs = totalMs;
      }
      if (solvedCount > 0) {
        _lastError = null;
        DebugLogService().network(
          'YoutubeEjsSolver',
          'Solved $solvedCount challenges via $engine in ${totalMs}ms '
          '(modules=${modulesMs}ms, preprocess=${preprocessMs}ms, solve=${solveMs}ms)',
        );
      }
      return out;
    });
  }

  @override
  Future<String> solve(
    String playerUrl,
    JSChallengeType type,
    String challenge, {
    SolverPriority priority = SolverPriority.playback,
  }) async {
    final res = await solveBulk(
      playerUrl,
      {type: [challenge]},
      priority: priority,
    );
    final solved = res[challenge];
    if (solved == null) {
      throw StateError('Unable to solve $type challenge');
    }
    return solved;
  }

  @override
  void dispose() {
    _cooldownRetryTimer?.cancel();
    _cooldownRetryTimer = null;
  }

  Future<T> _enqueue<T>(
    SolverPriority priority,
    Future<T> Function() action,
  ) {
    final completer = Completer<T>();
    final job = _SolverJob(() async {
      try {
        completer.complete(await action());
      } catch (e, st) {
        completer.completeError(e, st);
      }
    });
    if (priority == SolverPriority.playback) {
      _playbackQueue.addLast(job);
    } else {
      _backgroundQueue.addLast(job);
    }
    _pumpQueue();
    return completer.future;
  }

  void _pumpQueue() {
    if (_jobRunning) return;
    final next = _playbackQueue.isNotEmpty
        ? _playbackQueue.removeFirst()
        : (_backgroundQueue.isNotEmpty ? _backgroundQueue.removeFirst() : null);
    if (next == null) return;
    _jobRunning = true;
    unawaited(
      next.run().whenComplete(() {
        _jobRunning = false;
        _pumpQueue();
      }),
    );
  }

  void _remember(
    String playerUrl,
    String challenge,
    JSChallengeType type,
    String solved,
  ) {
    _sigCache[(playerUrl, challenge, type)] = solved;
    while (_sigCache.length > _maxSigCache) {
      _sigCache.remove(_sigCache.keys.first);
    }
  }

  void _recordFailure(
    String message, {
    bool tripBreaker = false,
    bool resetRuntime = false,
  }) {
    _lastError = message;
    DebugLogService().network('YoutubeEjsSolver', message);
    if (resetRuntime) {
      _modulesLoadedInRuntime = false;
      unawaited(_resetNative());
    }
    if (tripBreaker) {
      _cooldownUntil = _now().add(_cooldownDuration);
      _modulesLoadedInRuntime = false;
      _scheduleCooldownRetry();
    }
  }

  void _scheduleCooldownRetry() {
    // Only schedule an automatic background retry on the live native runtime.
    if (_evalJs != null || kIsWeb || _unavailable) return;
    _cooldownRetryTimer?.cancel();
    _cooldownRetryTimer = Timer(_cooldownDuration + const Duration(seconds: 1), () {
      _cooldownRetryTimer = null;
      if (!_unavailable && !isCoolingDown) {
        unawaited(warmUp());
      }
    });
  }

  Future<void> _resetNative() async {
    try {
      if (_resetJs != null) {
        await _resetJs().timeout(_probeTimeout);
      } else if (_evalJs == null && !kIsWeb) {
        await _channel.invokeMethod<void>('reset').timeout(_probeTimeout);
      }
    } catch (_) {}
  }

  Future<String> _invokeEval(
    String script, {
    required Duration timeout,
  }) async {
    final runner = _evalJs;
    if (runner != null) return runner(script).timeout(timeout);
    final res = await _channel
        .invokeMethod<String>('eval', {
          'script': script,
          'timeoutMs': timeout.inMilliseconds,
        })
        .timeout(timeout);
    if (res == null) {
      throw PlatformException(code: 'JS_NULL', message: 'Empty JS response');
    }
    return res;
  }

  Future<Map<String, dynamic>?> _evalJson(
    String script, {
    required Duration timeout,
  }) async {
    try {
      final raw = await _invokeEval(script, timeout: timeout);
      final decoded = jsonDecode(raw);
      return decoded is Map<String, dynamic> ? decoded : null;
    } on MissingPluginException {
      _unavailable = true;
      _lastError = 'Platform JS channel missing';
      return null;
    } on PlatformException catch (e) {
      if (e.code == 'WEBVIEW_UNAVAILABLE') {
        _unavailable = true;
        _lastError = e.message ?? e.code;
        DebugLogService().network(
          'YoutubeEjsSolver',
          'JS runtime unavailable (${e.code}): ${e.message}',
        );
      } else {
        _recordFailure(
          'JS channel error (${e.code}): ${e.message}',
          tripBreaker: true,
          resetRuntime:
              e.code == 'JS_TIMEOUT' ||
              e.code == 'JS_ERROR' ||
              e.code == 'JS_NULL',
        );
      }
      return null;
    } on TimeoutException {
      _recordFailure(
        'JS eval timed out after ${timeout.inSeconds}s',
        tripBreaker: true,
        resetRuntime: true,
      );
      return null;
    } catch (e) {
      _recordFailure('JS eval failed: $e', tripBreaker: true);
      return null;
    }
  }

  String _buildRunScript({
    required String playerUrl,
    required List<Map<String, dynamic>> requests,
    required String? playerScript,
  }) {
    final keyJson = jsonEncode(playerUrl);
    final reqJson = jsonEncode(requests);
    if (playerScript == null) {
      return '''
(() => {
  try {
    if (!globalThis.__kuroModulesReady || typeof globalThis.jsc !== 'function') {
      return JSON.stringify({ needModules: true });
    }
    const pre = globalThis.__kuroPlayers && globalThis.__kuroPlayers[$keyJson];
    if (!pre) {
      return JSON.stringify({ needPlayer: true });
    }
    const value = globalThis.jsc({
      type: 'preprocessed',
      preprocessed_player: pre,
      requests: $reqJson
    });
    return JSON.stringify({ ok: true, value: value });
  } catch (e) {
    return JSON.stringify({ ok: false, error: String(e && e.stack ? e.stack : e) });
  }
})()
''';
    }
    final playerJson = _jsSafeJson(playerScript);
    return '''
(() => {
  try {
    if (!globalThis.__kuroModulesReady || typeof globalThis.jsc !== 'function') {
      return JSON.stringify({ needModules: true });
    }
    const value = globalThis.jsc({
      type: 'player',
      player: $playerJson,
      requests: $reqJson,
      output_preprocessed: true
    });
    let preOut = null;
    if (value && value.preprocessed_player) {
      preOut = value.preprocessed_player;
      globalThis.__kuroPlayers = globalThis.__kuroPlayers || {};
      globalThis.__kuroPlayers[$keyJson] = preOut;
      delete value.preprocessed_player;
    }
    return JSON.stringify({ ok: true, value: value, preprocessed: preOut });
  } catch (e) {
    return JSON.stringify({ ok: false, error: String(e && e.stack ? e.stack : e) });
  }
})()
''';
  }

  String _buildPreprocessedRunScript({
    required String playerUrl,
    required List<Map<String, dynamic>> requests,
    required String preprocessedPlayer,
  }) {
    final keyJson = jsonEncode(playerUrl);
    final reqJson = jsonEncode(requests);
    final preJson = _jsSafeJson(preprocessedPlayer);
    return '''
(() => {
  try {
    if (!globalThis.__kuroModulesReady || typeof globalThis.jsc !== 'function') {
      return JSON.stringify({ needModules: true });
    }
    const pre = $preJson;
    globalThis.__kuroPlayers = globalThis.__kuroPlayers || {};
    globalThis.__kuroPlayers[$keyJson] = pre;
    const value = globalThis.jsc({
      type: 'preprocessed',
      preprocessed_player: pre,
      requests: $reqJson
    });
    return JSON.stringify({ ok: true, value: value });
  } catch (e) {
    return JSON.stringify({ ok: false, error: String(e && e.stack ? e.stack : e) });
  }
})()
''';
  }

  Future<bool> _primePreprocessedIntoJs(
    String playerUrl,
    String preprocessedPlayer,
  ) async {
    final keyJson = jsonEncode(playerUrl);
    final preJson = _jsSafeJson(preprocessedPlayer);
    final script = '''
(() => {
  try {
    globalThis.__kuroPlayers = globalThis.__kuroPlayers || {};
    globalThis.__kuroPlayers[$keyJson] = $preJson;
    return JSON.stringify({ ok: true });
  } catch (e) {
    return JSON.stringify({ ok: false, error: String(e && e.stack ? e.stack : e) });
  }
})()
''';
    final res = await _evalJson(script, timeout: _warmTimeout);
    return res != null && res['ok'] == true;
  }

  static String _jsSafeJson(String value) => jsonEncode(value)
      .replaceAll('\u2028', r'\u2028')
      .replaceAll('\u2029', r'\u2029');

  Future<bool> _loadModulesIntoJs() async {
    final mod = await _getVerifiedModules();
    if (mod == null) return false;
    final safeMod = mod
        .replaceAll('\u2028', r'\u2028')
        .replaceAll('\u2029', r'\u2029');
    // yt.solver.lib.min.js and yt.solver.core.min.js declare `var lib` and
    // `var jsc`, which are function-scoped inside this IIFE unless explicitly
    // exported onto `globalThis`.
    final setup = '''
(() => {
  try {
    $safeMod
    if (typeof lib !== 'undefined' && lib) {
      Object.assign(globalThis, lib);
    }
    if (typeof jsc === 'function') {
      globalThis.jsc = jsc;
    }
    globalThis.__kuroPlayers = globalThis.__kuroPlayers || {};
    globalThis.__kuroModulesReady = (typeof jsc === 'function' && typeof globalThis.jsc === 'function');
    return JSON.stringify({ ok: globalThis.__kuroModulesReady });
  } catch (e) {
    return JSON.stringify({ ok: false, error: String(e && e.stack ? e.stack : e) });
  }
})()
''';
    final res = await _evalJson(setup, timeout: _coldTimeout);
    final ok = res != null && res['ok'] == true;
    _modulesLoadedInRuntime = ok;
    return ok;
  }

  Future<String?> _getVerifiedModules() async {
    if (_modulesScript != null) return _modulesScript;

    final libInfo = modules['lib']!;
    final coreInfo = modules['core']!;
    final expectedHash = '${libInfo['hash']!}_${coreInfo['hash']!}';
    final cacheId = sha1.convert(utf8.encode(expectedHash)).toString();

    final dir = await _safeCacheDir();
    final cacheFile = dir == null
        ? null
        : File('${dir.path}/kuro_ejs_mod_${cacheId.substring(0, 12)}.js');
    final hashFile = dir == null
        ? null
        : File('${dir.path}/kuro_ejs_mod_${cacheId.substring(0, 12)}.sha256');

    if (cacheFile != null &&
        hashFile != null &&
        await cacheFile.exists() &&
        await hashFile.exists()) {
      try {
        final body = await cacheFile.readAsString();
        final expectedDiskHash = (await hashFile.readAsString()).trim();
        final actual = sha256.convert(utf8.encode(body)).toString();
        if (actual == expectedDiskHash && body.isNotEmpty) {
          return _modulesScript = body;
        }
      } catch (_) {}
    }

    final ownsClient = _http == null;
    final client = _http ?? http.Client();
    try {
      final libRes = await client
          .get(Uri.parse(libInfo['url']!))
          .timeout(_networkTimeout);
      if (libRes.statusCode != 200) return null;
      if (sha256.convert(libRes.bodyBytes).toString() != libInfo['hash']) {
        return null;
      }

      final coreRes = await client
          .get(Uri.parse(coreInfo['url']!))
          .timeout(_networkTimeout);
      if (coreRes.statusCode != 200) return null;
      if (sha256.convert(coreRes.bodyBytes).toString() != coreInfo['hash']) {
        return null;
      }

      final combined =
          '${libRes.body}\nObject.assign(globalThis, lib);\n${coreRes.body}\n'
          'if (typeof jsc === "function") globalThis.jsc = jsc;\n';
      _modulesScript = combined;
      if (cacheFile != null && hashFile != null) {
        try {
          await cacheFile.writeAsString(combined);
          await hashFile.writeAsString(
            sha256.convert(utf8.encode(combined)).toString(),
          );
        } catch (_) {}
      }
      return combined;
    } catch (e) {
      DebugLogService().network('YoutubeEjsSolver', 'Modules load failed: $e');
      return null;
    } finally {
      if (ownsClient) client.close();
    }
  }

  String _playerId(String playerUrl) =>
      sha1.convert(utf8.encode(playerUrl)).toString().substring(0, 12);

  Future<String?> _loadPreprocessedFromDisk(String playerUrl) async {
    final mem = _preprocessedPlayers[playerUrl];
    if (mem != null && mem.isNotEmpty) return mem;
    final dir = await _safeCacheDir();
    if (dir == null) return null;
    final id = _playerId(playerUrl);
    final file = File('${dir.path}/kuro_preproc_$id.js');
    final hashFile = File('${dir.path}/kuro_preproc_$id.sha256');
    try {
      if (!await file.exists() || !await hashFile.exists()) return null;
      final body = await file.readAsString();
      final expected = (await hashFile.readAsString()).trim();
      final actual = sha256.convert(utf8.encode(body)).toString();
      if (body.isNotEmpty && actual == expected) {
        _preprocessedPlayers[playerUrl] = body;
        return body;
      }
    } catch (_) {}
    return null;
  }

  Future<void> _savePreprocessedToDisk(
    String playerUrl,
    String preprocessed,
  ) async {
    _preprocessedPlayers[playerUrl] = preprocessed;
    while (_preprocessedPlayers.length > _maxPlayerScripts) {
      _preprocessedPlayers.remove(_preprocessedPlayers.keys.first);
    }
    final dir = await _safeCacheDir();
    if (dir == null) return;
    final id = _playerId(playerUrl);
    try {
      await File('${dir.path}/kuro_preproc_$id.js').writeAsString(preprocessed);
      await File('${dir.path}/kuro_preproc_$id.sha256').writeAsString(
        sha256.convert(utf8.encode(preprocessed)).toString(),
      );
      await File('${dir.path}/kuro_last_player.txt').writeAsString(playerUrl);
    } catch (_) {}
  }

  Future<void> _deletePreprocessedFromDisk(String playerUrl) async {
    _preprocessedPlayers.remove(playerUrl);
    final dir = await _safeCacheDir();
    if (dir == null) return;
    final id = _playerId(playerUrl);
    try {
      final f = File('${dir.path}/kuro_preproc_$id.js');
      if (await f.exists()) await f.delete();
      final h = File('${dir.path}/kuro_preproc_$id.sha256');
      if (await h.exists()) await h.delete();
    } catch (_) {}
  }

  Future<String?> _readLastPlayerUrl() async {
    final dir = await _safeCacheDir();
    if (dir == null) return null;
    try {
      final f = File('${dir.path}/kuro_last_player.txt');
      if (await f.exists()) {
        return (await f.readAsString()).trim();
      }
    } catch (_) {}
    return null;
  }

  /// Loads `base.js` for [playerUrl] from memory, disk cache, or network.
  Future<String?> loadPlayerScript(
    String playerUrl, {
    http.Client? client,
  }) async {
    final mem = _playerScripts[playerUrl];
    if (mem != null && mem.isNotEmpty) return mem;

    final id = _playerId(playerUrl);
    final dir = await _safeCacheDir();
    final cacheFile = dir == null ? null : File('${dir.path}/kuro_player_$id.js');
    if (cacheFile != null && await cacheFile.exists()) {
      try {
        final body = await cacheFile.readAsString();
        if (body.isNotEmpty) {
          primePlayerScript(playerUrl, body);
          return body;
        }
      } catch (_) {}
    }

    final provided = client ?? _http;
    final ownsClient = provided == null;
    final effectiveClient = provided ?? http.Client();
    try {
      final res = await effectiveClient
          .get(Uri.parse(playerUrl))
          .timeout(_networkTimeout);
      if (res.statusCode != 200 || res.body.isEmpty) return null;
      primePlayerScript(playerUrl, res.body);
      if (cacheFile != null) {
        try {
          await cacheFile.writeAsString(res.body);
        } catch (_) {}
      }
      return res.body;
    } catch (e) {
      DebugLogService().network(
        'YoutubeEjsSolver',
        'Player JS fetch failed: $e',
      );
      return null;
    } finally {
      if (ownsClient) effectiveClient.close();
    }
  }

  Future<Directory?> _safeCacheDir() async {
    if (_cacheDirectory != null) {
      try {
        return await _cacheDirectory();
      } catch (_) {
        return null;
      }
    }
    try {
      return await getTemporaryDirectory();
    } catch (_) {
      return null;
    }
  }
}
