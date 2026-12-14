// The update sheet (what it says, and what each of its three ways out does)
// and the "Check for updates" action that About carries.
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:kuro_music/models/app_update.dart';
import 'package:kuro_music/services/storage_service.dart';
import 'package:kuro_music/services/update_checker.dart';
import 'package:kuro_music/services/update_watch.dart';
import 'package:kuro_music/theme/app_theme.dart';
import 'package:kuro_music/ui/settings/update_sheet.dart';

import 'support/readability.dart';

const _update = AppUpdate(
  version: '1.1.0',
  title: 'KURO 1.1.0',
  notes: '# Highlights\n\n- Faster start\n\n- Fewer stalls',
  pageUrl: 'https://github.com/ruinstrife27/KURO/releases/tag/v1.1.0',
  apkUrl:
      'https://github.com/ruinstrife27/KURO/releases/download/v1.1.0/kuro.apk',
);

http.Response _release({String tag = 'v1.1.0'}) => http.Response.bytes(
  utf8.encode(
    jsonEncode({
      'tag_name': tag,
      'name': 'KURO $tag',
      'body': 'Faster start',
      'html_url': 'https://github.com/ruinstrife27/KURO/releases/tag/$tag',
    }),
  ),
  200,
  headers: {'content-type': 'application/json'},
);

UpdateWatch _watch(Future<http.Response> Function(http.Request) handler) =>
    UpdateWatch(checker: UpdateChecker.withClient(MockClient(handler)));

Widget _host(Widget child, {bool light = false}) => MaterialApp(
  theme: light ? AppTheme.lightTheme : AppTheme.darkTheme,
  home: Scaffold(body: Center(child: child)),
);

/// Opens the update sheet from a button, so its own route is there to close.
Future<void> _openSheet(
  WidgetTester tester, {
  required UpdateWatch watch,
  AppUpdate update = _update,
  bool light = false,
}) async {
  await tester.pumpWidget(
    _host(
      Builder(
        builder: (context) => TextButton(
          onPressed: () => showUpdateSheet(
            context,
            update: update,
            current: '1.0.0',
            watch: watch,
          ),
          child: const Text('open'),
        ),
      ),
      light: light,
    ),
  );
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
}

void main() {
  late List<Uri> opened;
  late bool opens;
  late Future<bool> Function(Uri) realOpener;

  setUpAll(() => realOpener = ReleaseOpener.open);
  tearDownAll(() => ReleaseOpener.open = realOpener);

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    StorageService().resetForTesting();
    opened = [];
    opens = true;
    ReleaseOpener.open = (url) async {
      opened.add(url);
      return opens;
    };
  });

  for (final light in [false, true]) {
    final look = light ? 'Linen' : 'Midnight';

    testWidgets('$look: the sheet says what is new and what it would replace', (
      tester,
    ) async {
      await _openSheet(
        tester,
        watch: _watch((_) async => _release()),
        light: light,
      );

      expect(find.text('Update available'), findsOneWidget);
      expect(find.text('Version 1.1.0'), findsOneWidget);
      expect(find.text('You have 1.0.0'), findsOneWidget);
      // Structured changelog renders heading and clean bullet items.
      expect(find.text('Highlights'), findsOneWidget);
      expect(find.text('Faster start'), findsOneWidget);
      expect(find.text('Fewer stalls'), findsOneWidget);
      expect(find.text('•'), findsNWidgets(2));
      expect(find.text('Update'), findsOneWidget);
      expect(find.text('Skip this version'), findsOneWidget);
      expect(find.text('Later'), findsOneWidget);
      expect(unreadableTexts(tester), isEmpty);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('renders subtitle, date, APK size, inline markdown, and Show full notes', (
    tester,
  ) async {
    final richUpdate = AppUpdate(
      version: '1.2.0',
      title: 'KURO 1.2.0 — Streaming Overhaul',
      notes: [
        '## Fixes',
        for (var i = 1; i <= 9; i++) '- **Fix $i** via `sandbox`',
      ].join('\n'),
      pageUrl: 'https://github.com/ruinstrife27/KURO/releases/tag/v1.2.0',
      apkUrl: 'https://github.com/ruinstrife27/KURO/releases/download/v1.2.0/kuro.apk',
      apkSizeBytes: 25794969,
      publishedAt: DateTime(2026, 12, 14),
    );
    await _openSheet(
      tester,
      watch: _watch((_) async => _release(tag: 'v1.2.0')),
      update: richUpdate,
    );

    expect(find.text('Streaming Overhaul'), findsOneWidget);
    expect(find.text('Dec 14, 2026 · 24.6 MB APK'), findsOneWidget);
    expect(find.text('Fixes'), findsOneWidget);
    expect(find.text('Fix 1 via sandbox'), findsOneWidget);
    // 1 heading + 7 bullets = 8 items collapsed; Fix 8 & Fix 9 hidden behind Show full notes.
    expect(find.text('Fix 8 via sandbox'), findsNothing);
    expect(find.text('Show full notes'), findsOneWidget);

    await tester.tap(find.text('Show full notes'));
    await tester.pumpAndSettle();
    expect(find.text('Fix 9 via sandbox'), findsOneWidget);
    expect(find.text('Show less'), findsOneWidget);
  });

  testWidgets('Update hands the APK to the browser and closes the sheet', (
    tester,
  ) async {
    await _openSheet(tester, watch: _watch((_) async => _release()));
    await tester.tap(find.text('Update'));
    await tester.pumpAndSettle();

    expect(opened.single.toString(), endsWith('kuro.apk'));
    expect(find.text('Version 1.1.0'), findsNothing);
  });

  testWidgets('Update keeps the release notes for the installed build to show', (
    tester,
  ) async {
    await _openSheet(tester, watch: _watch((_) async => _release()));
    await tester.tap(find.text('Update'));
    await tester.pumpAndSettle();

    final kept = await StorageService().loadPendingUpdate();
    expect(kept?['version'], '1.1.0');
    expect(kept?['notes'], contains('Faster start'));
  });

  testWidgets('a browser that will not open leaves the sheet and says so', (
    tester,
  ) async {
    opens = false;
    await _openSheet(tester, watch: _watch((_) async => _release()));
    await tester.tap(find.text('Update'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.text('Could not open the download page'), findsOneWidget);
    expect(find.text('Version 1.1.0'), findsOneWidget);

    // Let the notice go before the test ends.
    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();
  });

  testWidgets('Skip this version clears available badge; Later keeps it', (tester) async {
    final watch1 = _watch((_) async => _release());
    watch1.noteAvailable(_update);
    await _openSheet(tester, watch: watch1);
    await tester.tap(find.text('Skip this version'));
    await tester.pumpAndSettle();
    expect(await StorageService().loadSkippedUpdate(), '1.1.0');
    expect(watch1.available.value, isNull);

    SharedPreferences.setMockInitialValues({});
    StorageService().resetForTesting();
    final watch2 = _watch((_) async => _release());
    await _openSheet(tester, watch: watch2);
    await tester.tap(find.text('Later'));
    await tester.pumpAndSettle();
    expect(await StorageService().loadSkippedUpdate(), isNull);
    expect(watch2.available.value?.version, '1.1.0');
  });

  group('the check the listener asks for', () {
    Future<void> check(WidgetTester tester, UpdateWatch watch) async {
      await tester.pumpWidget(
        _host(
          Builder(
            builder: (context) => TextButton(
              onPressed: () =>
                  runUpdateCheck(context, current: '1.0.0', watch: watch),
              child: const Text('check'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('check'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
    }

    testWidgets('a newer release opens the sheet', (tester) async {
      await check(tester, _watch((_) async => _release()));
      await tester.pumpAndSettle();

      expect(find.text('Update available'), findsOneWidget);
      expect(find.text('Version 1.1.0'), findsOneWidget);
    });

    testWidgets('the newest build already installed says so', (tester) async {
      await check(tester, _watch((_) async => _release(tag: 'v1.0.0')));

      expect(find.text('KURO is up to date'), findsOneWidget);
      expect(find.text('Update available'), findsNothing);
      await tester.pump(const Duration(seconds: 4));
      await tester.pumpAndSettle();
    });

    testWidgets('nothing published yet is up to date, not a failure', (
      tester,
    ) async {
      await check(
        tester,
        _watch((_) async => http.Response('{"message":"Not Found"}', 404)),
      );

      expect(find.text('KURO is up to date'), findsOneWidget);
      expect(find.text('Could not check for updates'), findsNothing);
      await tester.pump(const Duration(seconds: 4));
      await tester.pumpAndSettle();
    });

    testWidgets('a check that does not get through says so', (tester) async {
      await check(tester, _watch((_) async => http.Response('no', 500)));

      expect(find.text('Could not check for updates'), findsOneWidget);
      await tester.pump(const Duration(seconds: 4));
      await tester.pumpAndSettle();
    });
  });
}
