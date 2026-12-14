// The connection check: it follows a song's route step by step and says where
// it breaks, and a refusal from YouTube is told apart from a plain failure.
import 'package:flutter_test/flutter_test.dart';
import 'package:kuro_music/services/debug_checks.dart';
import 'package:kuro_music/services/youtube_access.dart';
import 'package:kuro_music/services/youtube_ejs_solver.dart';
import 'package:youtube_explode_dart/youtube_explode_dart.dart';

DebugChecks _checks({
  YoutubeAccessMonitor? monitor,
  Future<bool> Function()? reach,
  Future<void> Function()? musicService,
  Future<List<String>> Function(String)? lookup,
  Future<int> Function(String)? open,
  Future<SolverDiagnosticResult> Function()? solverCheck,
}) => DebugChecks(
  reach: reach ?? () async => true,
  musicService: musicService ?? () async {},
  streamLookup: lookup ?? (id) async => ['https://example.invalid/$id'],
  openStream: open ?? (url) async => 206,
  solverCheck: solverCheck,
  monitor: monitor ?? YoutubeAccessMonitor(),
);

void main() {
  test('everything works: five steps pass', () async {
    final monitor = YoutubeAccessMonitor();
    final results = await _checks(monitor: monitor).run('abc');
    expect(results.map((r) => r.state), everyElement(CheckState.passed));
    expect(results.map((r) => r.name), DebugChecks.names);
    expect(monitor.state, YoutubeAccess.working);
  });

  test('progress is reported as steps start and finish', () async {
    final seen = <List<CheckState>>[];
    await _checks().run(
      'abc',
      onUpdate: (r) => seen.add([for (final x in r) x.state]),
    );
    expect(seen.first.first, CheckState.running);
    expect(seen.last, everyElement(CheckState.passed));
    expect(seen.length, 10, reason: 'running then done, for each of 5 steps');
  });

  test('no connection fails the first step but the others still run', () async {
    final results = await _checks(reach: () async => false).run('abc');
    expect(results[0].state, CheckState.failed);
    expect(results[0].detail, 'No connection to YouTube');
    expect(results[1].state, CheckState.passed);
  });

  test(
    'a rate limit from the music service is a block, not a failure',
    () async {
      final monitor = YoutubeAccessMonitor();
      final results = await _checks(
        monitor: monitor,
        musicService: () async => throw Exception('next returned HTTP 429'),
      ).run('abc');
      expect(results[1].state, CheckState.blocked);
      expect(results[1].block, YoutubeBlockKind.rateLimited);
      expect(monitor.blockCount, 1);
    },
  );

  test('the bot check on the stream lookup is a block', () async {
    final monitor = YoutubeAccessMonitor();
    final results = await _checks(
      monitor: monitor,
      lookup: (id) async =>
          throw VideoUnplayableException("Sign in to confirm you're not a bot"),
    ).run('abc');
    expect(results[2].state, CheckState.blocked);
    expect(results[2].block, YoutubeBlockKind.botCheck);
    expect(results[3].state, CheckState.failed);
    expect(results[3].detail, 'Needs a stream address first');
  });

  test('an unavailable song is a failure, not a block', () async {
    final monitor = YoutubeAccessMonitor();
    final results = await _checks(
      monitor: monitor,
      lookup: (id) async => throw VideoUnplayableException('Video is private'),
    ).run('abc');
    expect(results[2].state, CheckState.failed);
    expect(monitor.blockCount, 0);
  });

  test('no stream address is a failure', () async {
    final results = await _checks(lookup: (id) async => const []).run('abc');
    expect(results[2].state, CheckState.failed);
    expect(results[2].detail, 'No stream address came back');
  });

  test('a stream that answers 429 is a block and is recorded', () async {
    final monitor = YoutubeAccessMonitor();
    final results = await _checks(
      monitor: monitor,
      open: (u) async => 429,
    ).run('abc');
    expect(results[3].state, CheckState.blocked);
    expect(results[3].block, YoutubeBlockKind.rateLimited);
    expect(monitor.blockCount, 1, reason: 'recorded once, not twice');
  });

  test('a stream that answers 403 fails without calling it a block', () async {
    final monitor = YoutubeAccessMonitor();
    final results = await _checks(
      monitor: monitor,
      open: (u) async => 403,
    ).run('abc');
    expect(results[3].state, CheckState.failed);
    expect(results[3].detail, 'HTTP 403');
    expect(monitor.blockCount, 0);
  });

  test('the elapsed time of each step is kept', () async {
    final results = await _checks().run('abc');
    expect(results.every((r) => r.elapsed != null), isTrue);
  });

  test('solver check reports engine, cold/warm timings, and failures', () async {
    final okResults = await _checks(
      solverCheck: () async => const SolverDiagnosticResult(
        available: true,
        engine: 'sandbox',
        coldMs: 420,
        warmMs: 12,
      ),
    ).run('abc');
    expect(okResults[4].state, CheckState.passed);
    expect(okResults[4].detail, 'Engine: sandbox, cold 420 ms, warm 12 ms');

    final failResults = await _checks(
      solverCheck: () async => const SolverDiagnosticResult(
        available: false,
        engine: 'webview',
        lastError: 'Timed out after 2s',
        cooldownRemaining: Duration(seconds: 95),
      ),
    ).run('abc');
    expect(failResults[4].state, CheckState.failed);
    expect(
      failResults[4].detail,
      'Engine: webview — Timed out after 2s (cooldown 95s)',
    );
  });
}
