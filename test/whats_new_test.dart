// What a freshly installed build says it brought: which release's words are
// kept, when they are given up, and the sheet that shows them.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:kuro_music/models/app_update.dart';
import 'package:kuro_music/services/storage_service.dart';
import 'package:kuro_music/services/update_checker.dart';
import 'package:kuro_music/services/whats_new.dart';
import 'package:kuro_music/theme/app_theme.dart';
import 'package:kuro_music/ui/settings/whats_new_sheet.dart';

import 'support/readability.dart';

AppUpdate _update({String version = '1.1.0', String notes = 'Faster start'}) =>
    AppUpdate(
      version: version,
      title: 'KURO $version',
      notes: notes,
      pageUrl: 'https://github.com/ruinstrife27/KURO/releases/tag/v$version',
    );

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    StorageService().resetForTesting();
  });

  group('the words a build brought', () {
    test('nothing was fetched, so there is nothing to say', () async {
      expect(await WhatsNew().take(current: '1.0.0'), isNull);
    });

    test(
      'the build that was fetched is now running: say what it brought',
      () async {
        final whatsNew = WhatsNew();
        await whatsNew.remember(
          _update(notes: '# Highlights\n\n- Faster start'),
        );
        expect(
          await whatsNew.take(current: '1.1.0'),
          'Highlights\n- Faster start',
        );
      },
    );

    test('it is said once, then forgotten', () async {
      final whatsNew = WhatsNew();
      await whatsNew.remember(_update());
      expect(await whatsNew.take(current: '1.1.0'), isNotNull);
      expect(await whatsNew.take(current: '1.1.0'), isNull);
    });

    test('still on the old build: the words wait for the install', () async {
      final whatsNew = WhatsNew();
      await whatsNew.remember(_update());
      expect(await whatsNew.take(current: '1.0.0'), isNull);
      // Nothing was given up, so the install still gets its sheet.
      expect(await whatsNew.take(current: '1.1.0'), isNotNull);
    });

    test('a release passed over is dropped, not shown later', () async {
      final whatsNew = WhatsNew();
      await whatsNew.remember(_update(version: '1.1.0'));
      // 1.2.0 was installed instead: 1.1.0's words are no longer the news.
      expect(await whatsNew.take(current: '1.2.0'), isNull);
      expect(await StorageService().loadPendingUpdate(), isNull);
    });

    test('a release with no words of its own says nothing', () async {
      final whatsNew = WhatsNew();
      await whatsNew.remember(_update(notes: '   \n\n'));
      expect(await whatsNew.take(current: '1.1.0'), isNull);
    });

    test('direct APK sideload fetches tag release notes once without prompting fresh installs', () async {
      var remoteCalls = 0;
      final whatsNew = WhatsNew(
        fetchRelease: (ver) async {
          remoteCalls++;
          return (
            LatestOutcome.found,
            _update(version: ver, notes: '- Sideloaded changelog for $ver'),
          );
        },
      );

      // Brand-new install (no lastSeenVersion yet): records 1.0.0 quietly, zero remote calls.
      expect(await whatsNew.takeFull(current: '1.0.0'), isNull);
      expect(remoteCalls, 0);
      expect(await StorageService().loadLastSeenVersion(), '1.0.0');

      // Direct APK upgrade to 1.1.0 (without tapping in-app Update): fetches v1.1.0 once.
      expect(
        await whatsNew.takeFull(current: '1.1.0'),
        '- Sideloaded changelog for 1.1.0',
      );
      expect(remoteCalls, 1);
      expect(await StorageService().loadLastSeenVersion(), '1.1.0');

      // Next launch on 1.1.0 does not show or fetch again.
      expect(await whatsNew.takeFull(current: '1.1.0'), isNull);
      expect(remoteCalls, 1);
    });

    test('offline launch after sideload waits until online to fetch notes', () async {
      await StorageService().saveLastSeenVersion('1.0.0');
      var online = false;
      final whatsNew = WhatsNew(
        fetchRelease: (ver) async => online
            ? (LatestOutcome.found, _update(version: ver, notes: '- Back online notes'))
            : (LatestOutcome.unreachable, null),
      );

      expect(await whatsNew.takeFull(current: '1.1.0'), isNull);
      expect(await StorageService().loadLastSeenVersion(), '1.0.0');

      online = true;
      expect(await whatsNew.takeFull(current: '1.1.0'), '- Back online notes');
      expect(await StorageService().loadLastSeenVersion(), '1.1.0');
    });
  });

  for (final light in [false, true]) {
    final look = light ? 'Linen' : 'Midnight';

    testWidgets('$look: the sheet shows the version and the words', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: light ? AppTheme.lightTheme : AppTheme.darkTheme,
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showWhatsNewSheet(
                  context,
                  version: '1.1.0',
                  notes: 'Faster start\nFewer stalls',
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      expect(find.text("What's new"), findsOneWidget);
      expect(find.text('Version 1.1.0'), findsOneWidget);
      expect(find.text('Faster start'), findsOneWidget);
      expect(find.text('Fewer stalls'), findsOneWidget);
      expect(unreadableTexts(tester), isEmpty);

      await tester.tap(find.text('Done'));
      await tester.pumpAndSettle();
      expect(find.text("What's new"), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }
}
