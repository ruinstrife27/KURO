// The About sheet: who made KURO, with a small cat that looks at the finger,
// purrs when petted, and chases yarn after five quick taps.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kuro_music/providers/player_provider.dart';
import 'package:kuro_music/providers/settings_provider.dart';
import 'package:kuro_music/services/storage_service.dart';
import 'package:kuro_music/theme/app_theme.dart';
import 'package:kuro_music/ui/brand/cat_brain.dart';
import 'package:kuro_music/ui/brand/kuro_cat.dart';
import 'package:kuro_music/ui/brand/kuro_logo.dart';
import 'package:kuro_music/ui/screens/settings_screen.dart';
import 'package:kuro_music/ui/settings/about_sheet.dart';
import 'package:kuro_music/ui/settings/legal_sheet.dart';
import 'package:kuro_music/utils/haptics.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/readability.dart';
import 'support/real_fonts.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async => await loadRealFonts());

  group('CatPose', () {
    test('the eyes are open nearly always and shut for a moment', () {
      expect(CatPose.eyes(0.0), 1);
      expect(CatPose.eyes(0.5), 1);
      expect(CatPose.eyes(0.31), lessThan(0.1));
      expect(CatPose.eyes(0.74), lessThan(0.1));
      var open = 0;
      for (var i = 0; i < 1000; i++) {
        if (CatPose.eyes(i / 1000) > 0.9) open++;
      }
      expect(open, greaterThan(900));
    });

    test('the tail swings both ways inside -1..1', () {
      var low = 1.0;
      var high = -1.0;
      for (var i = 0; i < 400; i++) {
        final v = CatPose.tail(i / 400);
        expect(v, inInclusiveRange(-1, 1));
        if (v < low) low = v;
        if (v > high) high = v;
      }
      expect(low, lessThan(-0.9));
      expect(high, greaterThan(0.9));
    });

    test('the breath is small and the ear flicks once', () {
      for (var i = 0; i < 100; i++) {
        expect(CatPose.breath(i / 100).abs(), lessThanOrEqualTo(1));
      }
      expect(CatPose.ear(0.58), greaterThan(2));
      expect(CatPose.ear(0.1), 0);
    });
  });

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

  tearDown(() {
    KuroHaptics.spy = null;
    player.dispose();
  });

  Future<void> openAbout(
    WidgetTester tester, {
    bool light = false,
    bool still = false,
    Size size = const Size(390, 844),
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<SettingsProvider>.value(value: settings),
          ChangeNotifierProvider<PlayerProvider>.value(value: player),
        ],
        child: MaterialApp(
          theme: light ? AppTheme.lightTheme : AppTheme.darkTheme,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(disableAnimations: still),
            child: child!,
          ),
          home: const SettingsScreen(),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
    await tester.ensureVisible(find.text('About'));
    await tester.pump();
    await tester.tap(find.text('About'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
  }

  for (final light in [false, true]) {
    final look = light ? 'Linen' : 'Midnight';

    testWidgets(
      '$look: About opens a sheet with the cat, logo, version and credit',
      (tester) async {
        await openAbout(tester, light: light);
        // Let every step of the entrance finish.
        await tester.pump(const Duration(seconds: 2));

        expect(find.byType(AboutSheetBody), findsOneWidget);
        expect(find.byType(KuroCat), findsOneWidget);
        expect(find.byType(KuroLogo), findsOneWidget);
        expect(find.text(kuroVersionLabel), findsWidgets);
        expect(
          find.textContaining('Created by $kuroCreator', findRichText: true),
          findsOneWidget,
        );
        expect(kuroCreator, 'rvn_lrc');
        expect(unreadableTexts(tester), isEmpty);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('it fits a narrow phone with large text', (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 1.6;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await openAbout(tester, size: const Size(320, 640));
    await tester.pump(const Duration(seconds: 2));
    expect(tester.takeException(), isNull);
  });

  testWidgets('the credit eases in after the cat', (tester) async {
    await openAbout(tester);
    final credit = find.textContaining('Created by', findRichText: true);
    double opacityOf(Finder f) => tester
        .widget<Opacity>(
          find.ancestor(of: f, matching: find.byType(Opacity)).first,
        )
        .opacity;

    // The sheet slides in (about 250 ms) while the entrance starts.
    expect(opacityOf(credit), lessThan(1));
    await tester.pump(const Duration(seconds: 2));
    expect(opacityOf(credit), 1);
  });

  testWidgets('petting the cat gives a light tick, and hearts come and go', (
    tester,
  ) async {
    final kinds = <HapticKind>[];
    KuroHaptics.spy = kinds.add;
    await openAbout(tester);
    await tester.pump(const Duration(seconds: 2));

    await tester.tap(find.byType(KuroCat));
    await tester.pump(const Duration(milliseconds: 300));
    expect(kinds, contains(HapticKind.light));
    expect(tester.takeException(), isNull);

    await tester.pump(const Duration(seconds: 2));
    expect(tester.takeException(), isNull);
  });

  testWidgets('five quick pets start the chase, which ends by itself', (
    tester,
  ) async {
    await openAbout(tester);
    await tester.pump(const Duration(seconds: 2));

    for (var i = 0; i < 5; i++) {
      await tester.tap(find.byType(KuroCat));
      await tester.pump(const Duration(milliseconds: 120));
    }
    // Mid-chase: it paints without trouble.
    await tester.pump(const Duration(milliseconds: 1500));
    expect(tester.takeException(), isNull);
    // The chase is over after about four seconds and a new pet works again.
    await tester.pump(const Duration(seconds: 4));
    final kinds = <HapticKind>[];
    KuroHaptics.spy = kinds.add;
    await tester.tap(find.byType(KuroCat));
    await tester.pump();
    expect(kinds, [HapticKind.light]);
  });

  testWidgets('it looks at the finger', (tester) async {
    await openAbout(tester);
    await tester.pump(const Duration(seconds: 2));

    final gesture = await tester.startGesture(const Offset(20, 300));
    await tester.pump(const Duration(milliseconds: 300));
    await gesture.moveTo(const Offset(370, 300));
    await tester.pump(const Duration(milliseconds: 300));
    expect(tester.takeException(), isNull);
    await gesture.up();
    await tester.pump(const Duration(milliseconds: 300));
    expect(tester.takeException(), isNull);
  });

  testWidgets('the toy row: three toys for the finger, then yarn, box, treat', (
    tester,
  ) async {
    await openAbout(tester);
    await tester.pump(const Duration(seconds: 2));
    for (final label in [
      'Laser dot',
      'Feather',
      'Toy mouse',
      'Roll the yarn',
      'Box',
      'Give a treat',
    ]) {
      expect(find.byTooltip(label), findsOneWidget, reason: label);
    }
    final brain = tester.state<KuroCatState>(find.byType(KuroCat)).debugBrain;
    expect(brain.toy, CatToy.laser, reason: 'the laser dot to start with');

    await tester.tap(find.byTooltip('Feather'));
    await tester.pump(const Duration(milliseconds: 100));
    expect(brain.toy, CatToy.feather);

    await tester.tap(find.byTooltip('Give a treat'));
    await tester.pump(const Duration(milliseconds: 100));
    expect(brain.action, CatAction.eat);
    await tester.pump(const Duration(seconds: 3));

    await tester.tap(find.byTooltip('Box'));
    await tester.pump(const Duration(milliseconds: 100));
    expect(brain.boxX, isNotNull);
    for (var i = 0; i < 30; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(
      brain.action,
      anyOf(CatAction.intoBox, CatAction.inBox),
      reason: 'it went over and hopped in',
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('pressing a toy button is not a finger to chase', (tester) async {
    await openAbout(tester);
    await tester.pump(const Duration(seconds: 2));
    final brain = tester.state<KuroCatState>(find.byType(KuroCat)).debugBrain;
    final g = await tester.startGesture(
      tester.getCenter(find.byTooltip('Toy mouse')),
    );
    await tester.pump(const Duration(milliseconds: 100));
    expect(brain.fingerX, isNull);
    await g.up();
    await tester.pump(const Duration(milliseconds: 100));

    // A finger on the sheet away from the cat is.
    final cat = tester.getRect(find.byType(KuroCat));
    final f = await tester.startGesture(Offset(cat.left + 10, cat.bottom + 60));
    await tester.pump(const Duration(milliseconds: 100));
    expect(brain.fingerX, isNotNull);
    expect(brain.fingerX!, lessThan(0));
    await f.up();
    await tester.pump(const Duration(milliseconds: 100));
  });

  testWidgets('a treat dragged onto the floor is walked to and eaten', (
    tester,
  ) async {
    await openAbout(tester);
    await tester.pump(const Duration(seconds: 2));
    final brain = tester.state<KuroCatState>(find.byType(KuroCat)).debugBrain;
    final cat = tester.getRect(find.byType(KuroCat));
    final g = await tester.startGesture(
      tester.getCenter(find.byTooltip('Give a treat')),
    );
    await tester.pump(const Duration(milliseconds: 50));
    final target = Offset(cat.left + 40, cat.bottom - 20);
    final from = tester.getCenter(find.byTooltip('Give a treat'));
    for (var i = 1; i <= 10; i++) {
      await g.moveTo(Offset.lerp(from, target, i / 10)!);
      await tester.pump(const Duration(milliseconds: 30));
    }
    await g.up();
    await tester.pump(const Duration(milliseconds: 50));
    expect(brain.treatX, isNotNull);
    expect(brain.treatX!, lessThan(-40));
    var ate = false;
    for (var i = 0; i < 40 && !ate; i++) {
      await tester.pump(const Duration(milliseconds: 100));
      ate = brain.action == CatAction.eat;
    }
    expect(ate, isTrue);
  });

  testWidgets('with reduce-motion on, nothing loops', (tester) async {
    await openAbout(tester, still: true);
    // A looping cat would never settle.
    await tester.pumpAndSettle();
    expect(
      find.textContaining('Created by', findRichText: true),
      findsOneWidget,
    );
    expect(
      tester
          .widget<Opacity>(
            find
                .ancestor(
                  of: find.textContaining('Created by', findRichText: true),
                  matching: find.byType(Opacity),
                )
                .first,
          )
          .opacity,
      1,
    );
  });

  testWidgets('searching for the creator finds About', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<SettingsProvider>.value(value: settings),
          ChangeNotifierProvider<PlayerProvider>.value(value: player),
        ],
        child: MaterialApp(
          theme: AppTheme.darkTheme,
          home: const SettingsScreen(),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
    await tester.enterText(find.byType(TextField), 'created');
    await tester.pump();
    expect(find.text('About KURO'), findsOneWidget);
    await tester.tap(find.text('About KURO'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.byType(AboutSheetBody), findsOneWidget);
  });

  testWidgets(
    'Legal & licences opens the GPL-3.0 and educational disclaimer sheet without cat chase',
    (tester) async {
      await openAbout(tester);
      await tester.pump(const Duration(seconds: 2));

      final brain = tester.state<KuroCatState>(find.byType(KuroCat)).debugBrain;
      final legalBtn = find.text('Legal & licences');
      expect(legalBtn, findsOneWidget);

      // Pressing Legal & licences is a control press, not a finger for the cat.
      final g = await tester.startGesture(tester.getCenter(legalBtn));
      await tester.pump(const Duration(milliseconds: 100));
      expect(brain.fingerX, isNull);
      await g.up();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));

      expect(find.byType(LegalSheetBody), findsOneWidget);
      expect(find.text(kuroCopyrightNotice), findsOneWidget);
      expect(
        find.textContaining('GNU General Public License'),
        findsWidgets,
      );
      expect(
        find.textContaining('educational and personal research'),
        findsOneWidget,
      );
      expect(unreadableTexts(tester), isEmpty);
      expect(tester.takeException(), isNull);
    },
  );
}
