// The settings: a root page of groups with a search field, a page for each
// group made of inset cards, and the controls inside them (a switch, a pill of
// choices, a ticked list). Checked in both looks.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:kuro_music/models/app_update.dart';
import 'package:kuro_music/providers/player_provider.dart';
import 'package:kuro_music/providers/settings_provider.dart';
import 'package:kuro_music/services/storage_service.dart';
import 'package:kuro_music/services/update_checker.dart';
import 'package:kuro_music/services/update_watch.dart';
import 'package:kuro_music/theme/app_theme.dart';
import 'package:kuro_music/ui/glass/glass_kit.dart';
import 'package:kuro_music/ui/screens/settings_screen.dart';
import 'package:kuro_music/ui/settings/about_sheet.dart';
import 'package:kuro_music/ui/settings/settings_widgets.dart';
import 'package:kuro_music/ui/widgets/kuro_glass_surface.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/readability.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late SettingsProvider settings;
  late PlayerProvider player;

  setUp(() {
    SharedPreferences.setMockInitialValues({'kuro_smart_radio': false});
    StorageService().resetForTesting();
    settings = SettingsProvider();
    player = PlayerProvider(
      hooks: PlayerTestHooks(
        loadAudio: (s, i, p) async => true,
        loadStallTimeout: const Duration(hours: 1),
      ),
    );
  });

  tearDown(() => player.dispose());

  Future<void> pumpSettings(WidgetTester tester, {bool light = false}) async {
    tester.view.physicalSize = const Size(390, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final previous = FlutterError.onError;
    FlutterError.onError = (d) {
      if (d.exceptionAsString().contains('overflowed')) return;
      previous?.call(d);
    };
    addTearDown(() => FlutterError.onError = previous);
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<SettingsProvider>.value(value: settings),
          ChangeNotifierProvider<PlayerProvider>.value(value: player),
        ],
        child: MaterialApp(
          theme: light ? AppTheme.lightTheme : AppTheme.darkTheme,
          home: const SettingsScreen(),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
  }

  Future<void> openGroup(WidgetTester tester, String title) async {
    await tester.tap(find.text(title).first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
  }

  for (final light in [false, true]) {
    final look = light ? 'Linen' : 'Midnight';

    testWidgets(
      '$look: the root lists every group with a search field, and reads well',
      (tester) async {
        await pumpSettings(tester, light: light);

        expect(find.byType(KuroGlassSurface), findsNothing);
        for (final group in SettingsGroup.values) {
          expect(find.text(group.title), findsOneWidget, reason: group.title);
        }
        expect(find.text('Search settings'), findsOneWidget);
        expect(find.text(kuroVersionLabel), findsOneWidget);
        expect(unreadableTexts(tester), isEmpty);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets('$look: every group page opens and reads well', (tester) async {
      for (final group in SettingsGroup.values) {
        await tester.pumpWidget(const SizedBox());
        await pumpSettings(tester, light: light);
        await openGroup(tester, group.title);
        // About is a sheet with the cat, not a page of rows.
        expect(
          find.byType(
            group == SettingsGroup.about ? AboutSheetBody : SettingsGroupPage,
          ),
          findsOneWidget,
          reason: group.title,
        );
        expect(
          unreadableTexts(tester, skip: const [PillTrack]),
          isEmpty,
          reason: group.title,
        );
        expect(tester.takeException(), isNull, reason: group.title);
      }
    });
  }

  testWidgets('the search finds a setting in any group, and opens its group', (
    tester,
  ) async {
    await pumpSettings(tester);
    await tester.enterText(find.byType(TextField), 'haptic');
    await tester.pump();

    expect(find.text('Haptics'), findsOneWidget);
    expect(
      find.text('Playback'),
      findsOneWidget,
      reason: 'the group is named under the result',
    );
    expect(
      find.text('Appearance'),
      findsNothing,
      reason: 'the list of groups is replaced by the results',
    );

    await tester.tap(find.text('Haptics'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.byType(SettingsGroupPage), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(SettingsGroupPage),
        matching: find.text('Haptics'),
      ),
      findsOneWidget,
    );

    await tester.tap(find.byTooltip('Back').last);
    await tester.pump(const Duration(milliseconds: 500));
    await tester.enterText(find.byType(TextField), 'zzzz');
    await tester.pump();
    expect(find.textContaining('Nothing matches'), findsOneWidget);
  });

  group('check for updates', () {
    late UpdateWatch realWatch;

    setUp(() => realWatch = UpdateWatch.shared);
    tearDown(() => UpdateWatch.shared = realWatch);

    /// Puts a watch in place whose GitHub answers with [response].
    void answerWith(http.Response Function() response) {
      UpdateWatch.shared = UpdateWatch(
        checker: UpdateChecker.withClient(
          MockClient((_) async => response()),
        ),
      );
    }

    testWidgets('the row sits on the settings page itself', (tester) async {
      await pumpSettings(tester);
      expect(find.text('Check for updates'), findsOneWidget);
      expect(
        find.text('Look for a newer build on GitHub'),
        findsOneWidget,
        reason: 'it says what the row does',
      );
    });

    testWidgets('the search finds it, though it belongs to no group', (
      tester,
    ) async {
      await pumpSettings(tester);
      await tester.enterText(find.byType(TextField), 'update');
      await tester.pump();
      expect(find.text('Check for updates'), findsOneWidget);
    });

    testWidgets('a repository with no releases says KURO is up to date', (
      tester,
    ) async {
      answerWith(() => http.Response('{"message":"Not Found"}', 404));
      await pumpSettings(tester);

      await tester.tap(find.text('Check for updates'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('KURO is up to date'), findsOneWidget);
      expect(find.text('Could not check for updates'), findsNothing);
      await tester.pump(const Duration(seconds: 4));
      await tester.pumpAndSettle();
    });

    testWidgets('a check that cannot get through says to try again', (
      tester,
    ) async {
      answerWith(() => http.Response('nope', 500));
      await pumpSettings(tester);

      await tester.tap(find.text('Check for updates'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('Could not check for updates'), findsOneWidget);
      await tester.pump(const Duration(seconds: 4));
      await tester.pumpAndSettle();
    });

    testWidgets('shows an accent version badge when an update was deferred for later', (
      tester,
    ) async {
      UpdateWatch.shared = UpdateWatch(
        checker: UpdateChecker.withClient(
          MockClient((_) async => http.Response('unused', 404)),
        ),
      )..noteAvailable(
        const AppUpdate(
          version: '1.2.0',
          title: 'KURO 1.2.0 — Faster Streams',
          notes: '- Zero 25s stalls',
          pageUrl: 'https://github.com/ruinstrife27/KURO/releases/tag/v1.2.0',
        ),
      );
      await pumpSettings(tester);

      expect(find.text('Version 1.2.0 is ready to install'), findsOneWidget);
      expect(find.text('v1.2.0'), findsOneWidget);
      expect(unreadableTexts(tester), isEmpty);

      await tester.tap(find.text('Check for updates'));
      await tester.pumpAndSettle();
      expect(find.text('Update available'), findsOneWidget);
      expect(find.text('Faster Streams'), findsOneWidget);
      expect(find.text('Zero 25s stalls'), findsOneWidget);
    });
  });

  testWidgets('a switch row flips its setting and the switch slides', (
    tester,
  ) async {
    await pumpSettings(tester);
    await openGroup(tester, 'Playback');

    expect(settings.hapticsEnabled, isTrue);
    Alignment knob() =>
        tester
                .widget<AnimatedContainer>(find.byType(AnimatedContainer).first)
                .alignment
            as Alignment;
    expect(knob(), Alignment.centerRight);
    await tester.tap(find.text('Haptics'));
    await tester.pump(const Duration(milliseconds: 400));
    expect(settings.hapticsEnabled, isFalse);
    expect(knob(), Alignment.centerLeft);
  });

  testWidgets('the player look is a pill of four words that sets the look', (
    tester,
  ) async {
    await pumpSettings(tester);
    await openGroup(tester, 'Playback');

    expect(settings.playerLook, 'cover');
    expect(find.byType(SegmentedButton<String>), findsNothing);
    await tester.tap(find.text('Gradient'));
    await tester.pump(const Duration(milliseconds: 400));
    expect(settings.playerLook, 'gradient');
    expect(
      find.text('Two colours from the cover, top to bottom.'),
      findsOneWidget,
      reason: 'the footer follows the choice',
    );

    await tester.tap(find.text('Cover'));
    await tester.pump(const Duration(milliseconds: 400));
    expect(settings.playerLook, 'cover');
    expect(
      find.text('The cover across the top, fading into the colours below.'),
      findsOneWidget,
    );
  });

  testWidgets('stream quality is three plain words that set the quality', (
    tester,
  ) async {
    await pumpSettings(tester);
    await openGroup(tester, 'Playback');

    expect(settings.audioQuality, 'standard');
    await tester.ensureVisible(find.text('Low'));
    await tester.tap(find.text('Low'));
    await tester.pump(const Duration(milliseconds: 400));
    expect(settings.audioQuality, 'low');
    expect(
      find.textContaining('About 64 kbps. Uses the least data.'),
      findsOneWidget,
      reason: 'the footer follows the choice',
    );
  });

  testWidgets('the radio page has three switches and no queue size', (
    tester,
  ) async {
    await pumpSettings(tester);
    await openGroup(tester, 'Radio');

    expect(find.byType(KuroSwitch), findsNWidgets(3));
    expect(find.text('Radio queue size'), findsNothing);
    expect(find.text('Smart radio'), findsOneWidget);
  });

  testWidgets('clearing cached music asks first, and Cancel keeps it', (
    tester,
  ) async {
    await pumpSettings(tester);
    await openGroup(tester, 'Storage');

    expect(find.text('Downloads'), findsOneWidget);
    expect(find.text('Cached music'), findsOneWidget);
    await tester.tap(find.widgetWithText(FlatTextButton, 'Clear'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Clear cached music?'), findsOneWidget);
    expect(find.textContaining('Songs you downloaded stay'), findsOneWidget);

    await tester.tap(find.text('Cancel'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Clear cached music?'), findsNothing);
  });

  testWidgets('typography is a ticked list on its own page', (tester) async {
    await pumpSettings(tester);
    await openGroup(tester, 'Appearance');
    await tester.tap(find.text('Typography'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    expect(
      find.byIcon(Icons.check_rounded),
      findsOneWidget,
      reason: 'the chosen font is ticked',
    );
    final other = SettingsProvider.availableFonts.firstWhere(
      (f) => f != settings.fontFamily,
    );
    await tester.tap(find.text(other));
    await tester.pump();
    expect(settings.fontFamily, other);
  });

  testWidgets(
    'Clear is a plain word in the danger colour, not a button shape',
    (tester) async {
      await pumpSettings(tester);
      await openGroup(tester, 'Storage');
      expect(find.widgetWithText(FlatTextButton, 'Clear'), findsOneWidget);
      expect(find.byType(TextButton), findsNothing);
    },
  );

  testWidgets(
    'the theme previews have no glow, and the chosen one is marked with a tick',
    (tester) async {
      await pumpSettings(tester);
      await openGroup(tester, 'Appearance');
      expect(find.byIcon(Icons.check_circle_rounded), findsWidgets);
      final glowing = tester
          .widgetList<Container>(find.byType(Container))
          .where((c) {
            final d = c.decoration;
            return d is BoxDecoration && (d.boxShadow?.isNotEmpty ?? false);
          });
      expect(glowing, isEmpty);
    },
  );
}
