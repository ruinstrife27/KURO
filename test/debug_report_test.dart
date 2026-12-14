// The report a listener sends when something fails: what it holds, that cookies
// and signed addresses never leave the app, and the Share button on the Debug
// screen.

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kuro_music/services/debug_checks.dart';
import 'package:kuro_music/services/debug_log_service.dart';
import 'package:kuro_music/services/debug_report.dart';
import 'package:kuro_music/services/youtube_access.dart';
import 'package:kuro_music/theme/app_theme.dart';
import 'package:kuro_music/ui/debug/debug_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

LogEntry _entry(String message, {LogLevel level = LogLevel.info}) => LogEntry(
  timestamp: DateTime(2026, 1, 1, 9, 30, 15, 120),
  level: level,
  tag: 'Test',
  message: message,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('redact', () {
    test('hides cookie and token values but keeps the names', () {
      final out = DebugReport.redact(
        'Cookie: SAPISID=abc123; HSID=def456; YSC=plain\ntoken=xyz789 key=AIzaSy',
      );
      expect(out, isNot(contains('abc123')));
      expect(out, isNot(contains('def456')));
      expect(out, isNot(contains('xyz789')));
      expect(out, isNot(contains('AIzaSy')));
      expect(out, contains('Cookie:'));
      expect(out, contains('token=[hidden]'));
      expect(out, isNot(contains('plain')));
      expect(out, contains('[hidden]'));
    });

    test('hides the signature in a stream address', () {
      final out = DebugReport.redact(
        'GET https://rr1.googlevideo.com/videoplayback?id=abc&sig=SECRETSIG&lsig=OTHER&itag=140',
      );
      expect(out, isNot(contains('SECRETSIG')));
      expect(out, isNot(contains('OTHER')));
      expect(out, contains('itag=140'));
      expect(out, contains('id=abc'));
    });

    test('leaves ordinary lines alone', () {
      const line = 'Stream lookup: ok in 420 ms, itag 140, 3:49 long';
      expect(DebugReport.redact(line), line);
    });
  });

  group('build', () {
    test(
      'holds the app, the phone, the access verdict, the check and the log',
      () {
        final monitor = YoutubeAccessMonitor();
        monitor.recordSuccess('Stream lookup', 'found a stream');
        monitor.recordBlock(
          'YouTube Music',
          YoutubeBlockKind.rateLimited,
          'HTTP 429',
        );
        final text = DebugReport.build(
          version: 'KURO · v1.0.0',
          platform: 'android 14',
          at: DateTime(2026, 1, 1, 9, 30),
          monitor: monitor,
          checks: const [
            CheckResult(
              name: 'Reach YouTube',
              state: CheckState.passed,
              elapsed: Duration(milliseconds: 120),
              detail: 'reachable',
            ),
            CheckResult(name: 'Stream opens'),
          ],
          logs: [_entry('first'), _entry('second Cookie: SID=topsecret')],
        );
        expect(text, startsWith('KURO debug report'));
        expect(text, contains('App: KURO · v1.0.0'));
        expect(text, contains('Phone: android 14'));
        expect(text, contains('YouTube access:'));
        expect(text, contains('1 answered, 1 refused'));
        expect(text, contains('Reach YouTube: passed 120 ms - reachable'));
        expect(text, isNot(contains('Stream opens')), reason: 'not run');
        expect(
          text,
          contains('YouTube Music: refused (rateLimited) - HTTP 429'),
        );
        expect(text, contains('Log (2 lines):'));
        expect(text, contains('first'));
        expect(text, isNot(contains('topsecret')));
      },
    );

    test('says so when nothing has happened', () {
      final text = DebugReport.build(
        version: 'v',
        platform: 'p',
        at: DateTime(2026),
        monitor: YoutubeAccessMonitor(),
        checks: const [],
        logs: const [],
      );
      expect(text, contains('not run'));
      expect(text, contains('none'));
      expect(text, contains('empty'));
    });

    test('only the newest log lines are kept', () {
      final logs = [for (var i = 0; i < 400; i++) _entry('line $i')];
      final text = DebugReport.build(
        version: 'v',
        platform: 'p',
        at: DateTime(2026),
        monitor: YoutubeAccessMonitor(),
        checks: const [],
        logs: logs,
      );
      expect(text, contains('Log (${DebugReport.maxLogs} lines):'));
      expect(text, contains('line 399'));
      expect(text, isNot(contains('line 0]')));
    });
  });

  test('the file name sorts by time', () {
    expect(
      DebugReport.fileName(DateTime(2026, 1, 2, 3, 4, 5)),
      'kuro-debug-20260102-030405.txt',
    );
  });

  group('the Share button', () {
    setUp(() {
      SharedPreferences.setMockInitialValues({});
      DebugLogService().clear();
    });

    Future<void> open(
      WidgetTester tester,
      Future<void> Function(String, String) share,
    ) async {
      tester.view.physicalSize = const Size(780, 1688);
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.darkTheme,
          home: DebugScreen(monitor: YoutubeAccessMonitor(), share: share),
        ),
      );
      await tester.pump(const Duration(milliseconds: 400));
    }

    testWidgets('hands the report and its file name to the share sheet', (
      tester,
    ) async {
      DebugLogService().info('Player', 'started Cookie: SID=topsecret');
      String? name;
      String? text;
      await open(tester, (n, t) async {
        name = n;
        text = t;
      });
      await tester.tap(find.byTooltip('Share report'));
      await tester.pump();
      expect(name, startsWith('kuro-debug-'));
      expect(text, contains('KURO debug report'));
      expect(text, contains('started'));
      expect(text, isNot(contains('topsecret')));
    });

    testWidgets('with no share sheet the report is copied instead', (
      tester,
    ) async {
      String? copied;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'Clipboard.setData') {
            copied = (call.arguments as Map)['text'] as String?;
          }
          return null;
        },
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        ),
      );
      await open(tester, (n, t) async => throw StateError('no share'));
      await tester.tap(find.byTooltip('Share report'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      expect(copied, contains('KURO debug report'));
      expect(find.text('Report copied'), findsOneWidget);
      await tester.pump(const Duration(seconds: 5));
    });
  });
}
