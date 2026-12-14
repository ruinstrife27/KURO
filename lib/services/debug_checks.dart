import 'dart:async';

import 'package:http/http.dart' as http;

import 'chunked_youtube_audio_source.dart';
import 'music_service.dart';
import 'network_probe.dart';
import 'yt_music_next_client.dart';
import 'youtube_access.dart';
import 'youtube_ejs_solver.dart';

enum CheckState { waiting, running, passed, failed, blocked }

/// The outcome of one step of the connection check.
class CheckResult {
  const CheckResult({
    required this.name,
    this.state = CheckState.waiting,
    this.elapsed,
    this.detail,
    this.block,
  });

  final String name;
  final CheckState state;
  final Duration? elapsed;

  /// A short line: what was found, or why it failed.
  final String? detail;

  /// Set when [state] is [CheckState.blocked].
  final YoutubeBlockKind? block;

  CheckResult copyWith({
    CheckState? state,
    Duration? elapsed,
    String? detail,
    YoutubeBlockKind? block,
  }) => CheckResult(
    name: name,
    state: state ?? this.state,
    elapsed: elapsed ?? this.elapsed,
    detail: detail ?? this.detail,
    block: block ?? this.block,
  );
}

/// Walks the route a song takes to play, one step at a time, and says where it
/// breaks: the phone reaches YouTube, the YouTube Music service answers, a
/// stream address is found, the stream opens. A refusal (HTTP 403 / 429, a bot
/// check) is told apart from a plain failure and recorded on the access monitor.
class DebugChecks {
  DebugChecks({
    required this.reach,
    required this.musicService,
    required this.streamLookup,
    required this.openStream,
    this.solverCheck,
    YoutubeAccessMonitor? monitor,
    Stopwatch Function()? stopwatch,
  }) : _monitor = monitor ?? YoutubeAccessMonitor.instance,
       _stopwatch = stopwatch ?? Stopwatch.new;

  /// The real checks, against YouTube.
  factory DebugChecks.live() => DebugChecks(
    reach: () => NetworkProbe.canReachMusicService(attempts: 1),
    musicService: () async {
      await YtMusicNextClient.shared.searchSuggestions('music');
    },
    streamLookup: (id) => MusicService().lookupFresh(id),
    openStream: (url) async {
      final client = http.Client();
      try {
        final uri = Uri.parse(url);
        final req = http.Request('GET', uri);
        if (ChunkedYoutubeAudioSource.isChunkedCandidate(uri)) {
          req.headers['Range'] = 'bytes=0-1023';
        }
        final response = await client
            .send(req)
            .timeout(const Duration(seconds: 12));
        return response.statusCode;
      } finally {
        client.close();
      }
    },
    solverCheck: () => YoutubeEjsSolver.shared.runDiagnosticCheck(),
  );

  /// True when a connection to YouTube opens.
  final Future<bool> Function() reach;

  /// Asks the YouTube Music service something small. Throws when refused.
  final Future<void> Function() musicService;

  /// The stream addresses of one video, best first. Empty when none.
  final Future<List<String>> Function(String videoId) streamLookup;

  /// The HTTP status of the first bytes of a stream.
  final Future<int> Function(String url) openStream;

  /// Checks the on-device JS challenge solver (engine, cold/warm timings, errors).
  final Future<SolverDiagnosticResult> Function()? solverCheck;

  final YoutubeAccessMonitor _monitor;
  final Stopwatch Function() _stopwatch;

  static const names = [
    'Reach YouTube',
    'YouTube Music answers',
    'Find a stream',
    'Stream opens',
    'Solver check',
  ];

  /// Runs every step, reporting progress through [onUpdate]. A step that fails
  /// does not stop the ones that do not depend on it. Never throws.
  Future<List<CheckResult>> run(
    String videoId, {
    void Function(List<CheckResult> results)? onUpdate,
  }) async {
    final results = [for (final n in names) CheckResult(name: n)];
    void set(int i, CheckResult r) {
      results[i] = r;
      onUpdate?.call(List.unmodifiable(results));
    }

    Future<void> step(
      int i,
      Future<String> Function() body, {
      String source = 'Debug check',
    }) async {
      set(i, results[i].copyWith(state: CheckState.running));
      final watch = _stopwatch()..start();
      try {
        final detail = await body();
        watch.stop();
        set(
          i,
          results[i].copyWith(
            state: CheckState.passed,
            elapsed: watch.elapsed,
            detail: detail,
          ),
        );
      } catch (e) {
        watch.stop();
        // A refusal of the stream is already on record; others are looked at here.
        // The check's own findings ("no stream", "HTTP 403") are not re-read.
        final kind = e is _Refused
            ? e.kind
            : e is _Failure
            ? null
            : _monitor.checkError(source, e);
        set(
          i,
          results[i].copyWith(
            state: kind == null ? CheckState.failed : CheckState.blocked,
            elapsed: watch.elapsed,
            detail: kind?.title ?? _plain(e),
            block: kind,
          ),
        );
      }
    }

    await step(0, () async {
      if (!await reach()) throw const _Failure('No connection to YouTube');
      return 'Connected';
    });
    await step(1, () async {
      await musicService();
      return 'Answered';
    }, source: 'YouTube Music');

    var urls = const <String>[];
    await step(2, () async {
      urls = await streamLookup(videoId);
      if (urls.isEmpty) throw const _Failure('No stream address came back');
      return '${urls.length} stream${urls.length == 1 ? '' : 's'} found';
    }, source: 'Stream lookup');

    if (urls.isEmpty) {
      set(
        3,
        results[3].copyWith(
          state: CheckState.failed,
          detail: 'Needs a stream address first',
        ),
      );
    } else {
      await step(3, () async {
        final status = await openStream(urls.first);
        // Only "too many requests" counts as a block here: a sound-only stream
        // also answers a plain request with 403 without anyone being blocked.
        final kind = status == 429 ? BlockDetector.fromStatus(status) : null;
        if (kind != null) {
          _monitor.recordBlock('Stream', kind, 'HTTP $status');
          throw _Refused(kind, 'HTTP $status');
        }
        if (status != 200 && status != 206) {
          throw _Failure('HTTP $status');
        }
        _monitor.recordSuccess('Stream');
        return 'Plays (HTTP $status)';
      }, source: 'Stream');
    }
    await step(4, () async {
      final check = solverCheck;
      if (check == null) {
        return 'Engine: test';
      }
      final diag = await check();
      final parts = <String>[
        'Engine: ${diag.engine}',
        if (diag.coldMs != null) 'cold ${diag.coldMs} ms',
        if (diag.warmMs != null) 'warm ${diag.warmMs} ms',
      ];
      if (!diag.available) {
        final err = diag.lastError ?? 'unavailable';
        final cd = diag.cooldownRemaining == null
            ? ''
            : ' (cooldown ${diag.cooldownRemaining!.inSeconds}s)';
        throw _Failure('${parts.join(', ')} — $err$cd');
      }
      return parts.join(', ');
    }, source: 'JS solver');
    return results;
  }

  static String _plain(Object e) {
    if (e is _Failure) return e.message;
    if (e is TimeoutException) return 'Timed out';
    final text = e.toString().split('\n').first;
    return text.length > 120 ? '${text.substring(0, 120)}…' : text;
  }
}

class _Failure implements Exception {
  const _Failure(this.message);
  final String message;
  @override
  String toString() => message;
}

/// A refusal already recorded; the step only has to show it.
class _Refused implements Exception {
  const _Refused(this.kind, this.text);
  final YoutubeBlockKind kind;
  final String text;
  @override
  String toString() => text;
}
