import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:kuro_music/models/app_update.dart';
import 'package:kuro_music/services/storage_service.dart';
import 'package:kuro_music/services/update_checker.dart';
import 'package:kuro_music/services/update_watch.dart';
import 'package:kuro_music/theme/app_theme.dart';
import 'package:kuro_music/ui/home/update_available_banner.dart';
import 'package:kuro_music/ui/settings/update_sheet.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/readability.dart';

const _sampleUpdate = AppUpdate(
  version: '1.2.0',
  title: 'KURO 1.2.0',
  notes: '- Instant Home update detection',
  pageUrl: 'https://github.com/ruinstrife27/KURO/releases/tag/v1.2.0',
  apkUrl:
      'https://github.com/ruinstrife27/KURO/releases/download/v1.2.0/KURO-v1.2.0.apk',
  apkSizeBytes: 77070336,
);

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    StorageService().resetForTesting();
  });

  UpdateWatch makeWatch() => UpdateWatch(
    checker: UpdateChecker.withClient(
      MockClient((_) async => http.Response('{"message":"Not Found"}', 404)),
    ),
  );

  for (final light in [false, true]) {
    final look = light ? 'Linen' : 'Midnight';

    testWidgets(
      '$look: UpdateAvailableBanner hides when idle, renders when available, opens UpdateSheet, and clears on Skip',
      (tester) async {
        final watch = makeWatch();

        await tester.pumpWidget(
          MaterialApp(
            theme: light ? AppTheme.lightTheme : AppTheme.darkTheme,
            home: Scaffold(
              body: Column(
                children: [
                  UpdateAvailableBanner(
                    watch: watch,
                    currentVersion: '1.1.1',
                  ),
                ],
              ),
            ),
          ),
        );

        expect(find.textContaining('Update available'), findsNothing);

        watch.noteAvailable(_sampleUpdate);
        await tester.pumpAndSettle();

        expect(find.text('Update available · v1.2.0'), findsOneWidget);
        expect(
          find.text("Tap to see what's new and install"),
          findsOneWidget,
        );
        expect(unreadableTexts(tester), isEmpty);

        await tester.tap(find.text('Update available · v1.2.0'));
        await tester.pumpAndSettle();

        expect(find.byType(UpdateSheetBody), findsOneWidget);
        expect(find.text('Version 1.2.0'), findsOneWidget);

        await tester.tap(find.text('Skip this version'));
        await tester.pumpAndSettle();

        expect(find.byType(UpdateSheetBody), findsNothing);
        expect(find.textContaining('Update available'), findsNothing);
      },
    );
  }
}
