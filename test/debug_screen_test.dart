// The debug screen: the YouTube access verdict, the connection check, the live
// log with its filters, and the list of requests YouTube answered or refused.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kuro_music/services/debug_checks.dart';
import 'package:kuro_music/services/debug_log_service.dart';
import 'package:kuro_music/services/youtube_access.dart';
import 'package:kuro_music/theme/app_theme.dart';
import 'package:kuro_music/ui/debug/debug_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> _open(
  WidgetTester tester, {
  required YoutubeAccessMonitor monitor,
  DebugChecks? checks,
}) async {
  tester.view.physicalSize = const Size(780, 1688);
  tester.view.devicePixelRatio = 2;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.darkTheme,
      home: DebugScreen(monitor: monitor, checks: checks),
    ),
  );
  await tester.pump(const Duration(milliseconds: 400));
}

DebugChecks _fake({
  Future<void> Function()? musicService,
  Future<List<String>> Function(String)? lookup,
}) => DebugChecks(
  reach: () async => true,
  musicService: musicService ?? () async {},
  streamLookup: lookup ?? (id) async => ['https://example.invalid/$id'],
  openStream: (url) async => 206,
  monitor: YoutubeAccessMonitor(),
);

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    DebugLogService().clear();
  });

  testWidgets('before anything is asked it says not tested yet', (
    tester,
  ) async {
    await _open(tester, monitor: YoutubeAccessMonitor());
    expect(find.text('Not tested yet'), findsOneWidget);
    expect(find.text('Run check'), findsOneWidget);
  });

  testWidgets('refused requests turn the verdict to blocked, with advice', (
    tester,
  ) async {
    final monitor = YoutubeAccessMonitor();
    monitor.recordBlock(
      'Stream lookup',
      YoutubeBlockKind.rateLimited,
      'HTTP 429',
    );
    await _open(tester, monitor: monitor);
    expect(find.text('A request was refused'), findsOneWidget);

    monitor.recordBlock(
      'Stream lookup',
      YoutubeBlockKind.rateLimited,
      'HTTP 429',
    );
    await tester.pump();
    expect(find.text('YouTube is blocking requests'), findsOneWidget);
    expect(find.textContaining('slowing this connection down'), findsOneWidget);
    expect(find.textContaining('2 refused'), findsOneWidget);

    monitor.recordSuccess('Stream lookup');
    await tester.pump();
    expect(find.text('YouTube is answering'), findsOneWidget);
  });

  testWidgets('the check runs and shows each step', (tester) async {
    await _open(tester, monitor: YoutubeAccessMonitor(), checks: _fake());
    await tester.tap(find.text('Run check'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    for (final name in DebugChecks.names) {
      expect(find.text(name), findsOneWidget, reason: name);
    }
    expect(find.text('Connected'), findsOneWidget);
    expect(find.text('2 streams found'), findsNothing);
    expect(find.text('1 stream found'), findsOneWidget);
    expect(find.text('Plays (HTTP 206)'), findsOneWidget);
  });

  testWidgets('a block found by the check is explained', (tester) async {
    await _open(
      tester,
      monitor: YoutubeAccessMonitor(),
      checks: _fake(musicService: () async => throw Exception('HTTP 429')),
    );
    await tester.tap(find.text('Run check'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('Too many requests'), findsOneWidget);
    expect(find.textContaining('slowing this connection down'), findsOneWidget);
  });

  testWidgets('the log lists new lines as they arrive and filters them', (
    tester,
  ) async {
    await _open(tester, monitor: YoutubeAccessMonitor());
    await tester.tap(find.text('Logs'));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.textContaining('Nothing logged yet'), findsOneWidget);

    DebugLogService().stream('Test', 'Resolved a stream');
    DebugLogService().error('Test', 'Something failed', error: 'boom');
    await tester.pump();
    expect(find.text('Resolved a stream'), findsOneWidget);
    expect(find.text('Something failed'), findsOneWidget);

    await tester.tap(find.textContaining('Problems'));
    await tester.pump();
    expect(find.text('Resolved a stream'), findsNothing);
    expect(find.text('Something failed'), findsOneWidget);

    // Details are folded away until the line is tapped.
    expect(find.textContaining('Error: boom'), findsNothing);
    await tester.tap(find.text('Something failed'));
    await tester.pump();
    expect(find.textContaining('Error: boom'), findsOneWidget);
  });

  testWidgets('the log can be searched', (tester) async {
    DebugLogService().info('Alpha', 'first line');
    DebugLogService().info('Beta', 'second line');
    await _open(tester, monitor: YoutubeAccessMonitor());
    await tester.tap(find.text('Logs'));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.enterText(find.byType(TextField), 'beta');
    await tester.pump();
    expect(find.text('second line'), findsOneWidget);
    expect(find.text('first line'), findsNothing);
  });

  testWidgets('the requests tab lists answers and refusals', (tester) async {
    final monitor = YoutubeAccessMonitor()
      ..recordSuccess('Stream lookup')
      ..recordBlock(
        'YouTube Music',
        YoutubeBlockKind.botCheck,
        'Sign in to confirm',
      );
    await _open(tester, monitor: monitor);
    await tester.tap(find.text('Requests'));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('1 ANSWERED · 1 REFUSED'), findsOneWidget);
    expect(find.text('YouTube Music · Bot check'), findsOneWidget);
    expect(find.text('Stream lookup'), findsOneWidget);

    await tester.tap(find.text('Clear this list'));
    await tester.pump();
    expect(find.textContaining('No requests to YouTube yet'), findsOneWidget);
  });
}
