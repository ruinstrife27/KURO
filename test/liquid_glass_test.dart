// Settings > Appearance > Liquid glass: off by default and saved, the kit's
// glass pieces draw real liquid glass when it is on and the flat look when it
// is off or the shaders did not start, and the lists stay flat.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kuro_music/providers/player_provider.dart';
import 'package:kuro_music/providers/settings_provider.dart';
import 'package:kuro_music/services/storage_service.dart';
import 'package:kuro_music/theme/app_theme.dart';
import 'package:kuro_music/ui/glass/glass_kit.dart';
import 'package:kuro_music/ui/glass/liquid_mode.dart';
import 'package:kuro_music/ui/glass/liquid_surface.dart';
import 'package:kuro_music/ui/nav/kuro_dock.dart';
import 'package:kuro_music/ui/screens/settings_screen.dart';
import 'package:kuro_music/ui/settings/settings_widgets.dart';
import 'package:kuro_music/ui/widgets/kuro_glass_surface.dart';
import 'package:kuro_music/ui/widgets/liquid_glass_toast.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart'
    show GlassContainer;
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/readability.dart';
import 'support/real_fonts.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async => await loadRealFonts());

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    StorageService().resetForTesting();
    LiquidGlassSupport.shadersReady = true;
  });

  tearDown(() => LiquidGlassSupport.shadersReady = true);

  group('the setting', () {
    testWidgets('is off by default, saves and reloads', (tester) async {
      await tester.runAsync(() async {
        final first = SettingsProvider();
        await first.whenReady;
        expect(first.liquidGlass, isFalse);

        await first.setLiquidGlass(true);
        expect(first.liquidGlass, isTrue);

        StorageService().resetForTesting();
        final second = SettingsProvider();
        await second.whenReady;
        expect(second.liquidGlass, isTrue);

        await second.setLiquidGlass(false);
        StorageService().resetForTesting();
        final third = SettingsProvider();
        await third.whenReady;
        expect(third.liquidGlass, isFalse);
      });
    });
  });

  Future<void> pumpPieces(
    WidgetTester tester, {
    required bool liquid,
    bool light = false,
    Widget? extra,
  }) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: light ? AppTheme.lightTheme : AppTheme.darkTheme,
        home: LiquidGlassMode(
          enabled: liquid,
          child: Scaffold(
            body: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  GlassButton(label: 'Plain', onTap: () {}),
                  const SizedBox(height: 8),
                  GlassButton(label: 'Main', primary: true, onTap: () {}),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      GlassChip(label: 'Quiet', selected: false, onTap: () {}),
                      const SizedBox(width: 8),
                      GlassChip(label: 'Chosen', selected: true, onTap: () {}),
                    ],
                  ),
                  GlassIconButton(
                    icon: Icons.favorite_border_rounded,
                    label: 'Like',
                    onTap: () {},
                  ),
                  const SettingsCard(
                    children: [
                      SettingsRow(title: 'A row', detail: 'With a detail'),
                      Padding(
                        padding: EdgeInsets.all(12),
                        child: KuroSwitch(value: true),
                      ),
                      Padding(
                        padding: EdgeInsets.all(12),
                        child: KuroSwitch(value: false),
                      ),
                    ],
                  ),
                  ?extra,
                ],
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
  }

  group('the glass pieces', () {
    testWidgets('are flat by default: no liquid glass anywhere', (
      tester,
    ) async {
      await pumpPieces(tester, liquid: false);
      expect(find.byType(GlassContainer), findsNothing);
      expect(find.byType(LiquidSurface), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('with no scope above they are flat too', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.darkTheme,
          home: Scaffold(
            body: Center(
              child: KuroGlassSurface(
                width: 100,
                height: 48,
                child: const SizedBox(),
              ),
            ),
          ),
        ),
      );
      expect(find.byType(LiquidSurface), findsNothing);
    });

    for (final light in [false, true]) {
      final look = light ? 'Linen' : 'Midnight';

      testWidgets('$look: with liquid glass on they become glass', (
        tester,
      ) async {
        await pumpPieces(tester, liquid: true, light: light);
        // The plain and main buttons, the quiet chip (the chosen one stays
        // solid), the icon disc, the card and the two switches.
        expect(find.byType(LiquidSurface), findsNWidgets(7));
        expect(find.text('Plain'), findsOneWidget);
        expect(find.text('Main'), findsOneWidget);
        expect(find.text('A row'), findsOneWidget);
        expect(unreadableTexts(tester), isEmpty);
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('a button down a list opts out and stays flat', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.darkTheme,
          home: LiquidGlassMode(
            enabled: true,
            child: Scaffold(
              body: Center(
                child: GlassIconButton(
                  icon: Icons.play_arrow_rounded,
                  liquid: false,
                  onTap: () {},
                ),
              ),
            ),
          ),
        ),
      );
      expect(find.byType(LiquidSurface), findsNothing);
    });

    testWidgets('when the shaders did not start the flat look is kept', (
      tester,
    ) async {
      LiquidGlassSupport.shadersReady = false;
      await pumpPieces(tester, liquid: true);
      expect(find.byType(LiquidSurface), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('keep their touch targets and still answer a tap', (
      tester,
    ) async {
      var taps = 0;
      await pumpPieces(
        tester,
        liquid: true,
        extra: GlassButton(label: 'Tap me', onTap: () => taps++),
      );
      final size = tester.getSize(find.text('Tap me').hitTestable());
      expect(size.height, greaterThan(10));
      await tester.tap(find.text('Tap me'));
      await tester.pump();
      expect(taps, 1);
      expect(
        tester.getSize(find.widgetWithText(GlassButton, 'Tap me')).height,
        greaterThanOrEqualTo(48),
      );
      final icon = find.bySemanticsLabel('Like');
      expect(icon, findsWidgets);
    });
  });

  group('sheets and toasts', () {
    for (final liquid in [false, true]) {
      testWidgets('a sheet opens ${liquid ? 'as liquid glass' : 'flat'}', (
        tester,
      ) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.darkTheme,
            builder: (context, child) =>
                LiquidGlassMode(enabled: liquid, child: child!),
            home: Builder(
              builder: (context) => Scaffold(
                body: Center(
                  child: GlassButton(
                    label: 'Open',
                    onTap: () => showGlassSheet<void>(
                      context,
                      title: 'A sheet',
                      builder: (_) => const Text('Inside the sheet'),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('Open'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 600));
        expect(find.text('A sheet'), findsOneWidget);
        expect(find.text('Inside the sheet'), findsOneWidget);
        expect(
          find.descendant(
            of: find.byType(GlassSheet),
            matching: find.byType(LiquidSurface),
          ),
          liquid ? findsOneWidget : findsNothing,
        );
        expect(tester.takeException(), isNull);
      });

      testWidgets('a toast shows ${liquid ? 'as liquid glass' : 'flat'}', (
        tester,
      ) async {
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.darkTheme,
            builder: (context, child) =>
                LiquidGlassMode(enabled: liquid, child: child!),
            home: Builder(
              builder: (context) => Scaffold(
                body: Center(
                  child: GlassButton(
                    label: 'Toast',
                    onTap: () => LiquidGlassToast.show(
                      context,
                      message: 'Saved',
                      icon: Icons.check_rounded,
                      actionLabel: 'Undo',
                      onAction: () {},
                      duration: const Duration(seconds: 1),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('Toast'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        expect(find.text('Saved'), findsOneWidget);
        expect(find.text('Undo'), findsOneWidget);
        expect(
          find.descendant(
            of: find.byType(Overlay),
            matching: find.byType(LiquidSurface),
          ),
          liquid ? findsWidgets : findsNothing,
        );
        await tester.pump(const Duration(seconds: 2));
        expect(tester.takeException(), isNull);
      });
    }
  });

  group('the dock', () {
    late PlayerProvider player;
    late ValueNotifier<int> tab;

    setUp(() {
      player = PlayerProvider(
        hooks: PlayerTestHooks(
          loadAudio: (s, i, p) async => true,
          loadStallTimeout: const Duration(hours: 1),
        ),
      );
      tab = ValueNotifier(0);
    });

    tearDown(() => player.dispose());

    Future<void> pumpDock(WidgetTester tester, {required bool liquid}) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ChangeNotifierProvider<PlayerProvider>.value(
          value: player,
          child: MaterialApp(
            theme: AppTheme.darkTheme,
            home: LiquidGlassMode(
              enabled: liquid,
              child: Scaffold(
                body: Align(
                  alignment: Alignment.bottomCenter,
                  child: ValueListenableBuilder<int>(
                    valueListenable: tab,
                    builder: (context, index, _) => KuroDock(
                      currentIndex: index,
                      onTabSelected: (i) => tab.value = i,
                      fold: const AlwaysStoppedAnimation(0),
                      onUnfold: () {},
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 300));
    }

    Finder inDock(Type type) =>
        find.descendant(of: find.byType(KuroDock), matching: find.byType(type));

    testWidgets('flat: a shared blur behind frosted capsules', (tester) async {
      await pumpDock(tester, liquid: false);
      expect(inDock(LiquidSurface), findsNothing);
      expect(inDock(BackdropFilter), findsOneWidget);
    });

    testWidgets('liquid: see-through glass, no shared blur, a glass puck', (
      tester,
    ) async {
      await pumpDock(tester, liquid: true);
      // The tab capsule and the drop that marks the chosen tab.
      expect(inDock(LiquidSurface), findsNWidgets(2));
      final capsule = tester
          .widgetList<LiquidSurface>(inDock(LiquidSurface))
          .first;
      expect(
        capsule.tint!.a,
        lessThan(0.15),
        reason: 'the capsule is nearly clear, not frosted',
      );
      expect(
        capsule.blur,
        allOf(greaterThan(0), lessThanOrEqualTo(5)),
        reason: 'only a little blur behind the capsule',
      );
      final puck = tester
          .widgetList<LiquidSurface>(inDock(LiquidSurface))
          .last;
      expect(puck.blur, 0, reason: 'the glass drop itself is not blurred');
      expect(find.text('Home'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets(
      'liquid: the drop stretches towards the new tab, then settles',
      (tester) async {
        await pumpDock(tester, liquid: true);
        Rect drop() => tester.getRect(inDock(LiquidSurface).last);
        final home = drop();

        tab.value = 3;
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 150));
        final midway = drop();
        expect(midway.width, greaterThan(home.width + 8), reason: 'stretched');
        expect(
          midway.right,
          greaterThan(home.right),
          reason: 'front ran ahead',
        );
        expect(midway.left, lessThan(drop().right));

        await tester.pump(const Duration(milliseconds: 800));
        final settled = drop();
        expect(settled.width, closeTo(home.width, 0.5));
        expect(settled.left, greaterThan(midway.left));
        expect(settled.center.dx, greaterThan(home.center.dx + 100));

        // And back again, the other way.
        tab.value = 1;
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 150));
        expect(drop().width, greaterThan(home.width + 8));
        await tester.pump(const Duration(milliseconds: 800));
        expect(drop().width, closeTo(home.width, 0.5));
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets('liquid: with animations off the drop jumps', (tester) async {
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );
      await pumpDock(tester, liquid: true);
      final home = tester.getRect(inDock(LiquidSurface).last);
      tab.value = 2;
      await tester.pump();
      final now = tester.getRect(inDock(LiquidSurface).last);
      expect(now.width, closeTo(home.width, 0.5));
      expect(now.center.dx, greaterThan(home.center.dx + 50));
    });
  });

  group('in Settings', () {
    late SettingsProvider settings;
    late PlayerProvider player;

    setUp(() {
      settings = SettingsProvider();
      player = PlayerProvider(
        hooks: PlayerTestHooks(
          loadAudio: (s, i, p) async => true,
          loadStallTimeout: const Duration(hours: 1),
        ),
      );
    });

    tearDown(() => player.dispose());

    testWidgets('Appearance has a Liquid glass switch that turns it on', (
      tester,
    ) async {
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
            builder: (context, child) => LiquidGlassModeScope(child: child!),
            home: const SettingsScreen(),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(find.text('Appearance'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      expect(find.text('Liquid glass'), findsOneWidget);
      expect(find.byType(LiquidSurface), findsNothing, reason: 'off at first');
      expect(settings.liquidGlass, isFalse);

      await tester.ensureVisible(find.text('Liquid glass'));
      await tester.tap(find.text('Liquid glass'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(settings.liquidGlass, isTrue);
      expect(
        find.byType(LiquidSurface),
        findsWidgets,
        reason: 'the page re-draws its glass at once',
      );
      expect(
        find.textContaining('Uses more battery'),
        findsOneWidget,
        reason: 'the footer says what it costs',
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('it can be found by searching', (tester) async {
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
      await tester.enterText(find.byType(TextField), 'refraction');
      await tester.pump();
      expect(find.text('Liquid glass'), findsOneWidget);
    });
  });
}
