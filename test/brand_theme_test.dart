// The KURO look: mint as the default accent (and how it is kept for existing
// listeners), the colour tokens for Midnight and Linen, and the logo.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:kuro_music/providers/settings_provider.dart';
import 'package:kuro_music/services/storage_service.dart';
import 'package:kuro_music/theme/app_theme.dart';
import 'package:kuro_music/theme/kuro_colors.dart';
import 'package:kuro_music/ui/brand/kuro_logo.dart';

double _contrast(Color a, Color b) {
  final la = a.computeLuminance();
  final lb = b.computeLuminance();
  final hi = la > lb ? la : lb;
  final lo = la > lb ? lb : la;
  return (hi + 0.05) / (lo + 0.05);
}

Future<SettingsProvider> _settings(Map<String, Object> saved) async {
  SharedPreferences.setMockInitialValues(saved);
  StorageService().resetForTesting();
  final settings = SettingsProvider();
  await settings.whenReady;
  return settings;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('accent', () {
    test('a fresh install is white and gray: KURO Mono', () async {
      final s = await _settings({});
      expect(s.currentAccentColor.name, 'KURO Mono');
      expect(s.currentAccentColor.primary, AppTheme.kuroMono);
      s.dispose();
    });

    test(
      'mint is still there to pick, and an install that chose it keeps it',
      () async {
        final s = await _settings({'kuro_accent_name': 'KURO Mint'});
        expect(s.currentAccentColor.name, 'KURO Mint');
        expect(s.currentAccentColor.primary, AppTheme.kuroMint);
        s.dispose();
      },
    );

    test(
      'an install that had picked an accent by position keeps that accent',
      () async {
        // Position 3 was Lo-Fi Purple before Mint became the first.
        final s = await _settings({'kuro_accent_color': 3});
        expect(s.currentAccentColor.name, 'Lo-Fi Purple');
        s.dispose();
      },
    );

    test(
      'a position saved from the old list is moved to a name, once',
      () async {
        var s = await _settings({'kuro_accent_color': 14});
        expect(s.currentAccentColor.name, 'Pure Black');
        s.dispose();
        final prefs = await SharedPreferences.getInstance();
        expect(prefs.getString('kuro_accent_name'), 'Pure Black');
      },
    );

    test('a picked accent is remembered by name', () async {
      var s = await _settings({});
      await s.setAccentColor(2);
      final name = s.currentAccentColor.name;
      s.dispose();

      StorageService().resetForTesting();
      s = SettingsProvider();
      await s.whenReady;
      expect(s.currentAccentColor.name, name);
      s.dispose();
    });

    test('an unknown saved name falls back to the default', () async {
      final s = await _settings({'kuro_accent_name': 'Removed Colour'});
      expect(s.currentAccentColor.name, 'KURO Mono');
      s.dispose();
    });

    test(
      'switching to Midnight drops a dark brand tone to the default',
      () async {
        final s = await _settings({
          'kuro_theme_mode': 1,
          'kuro_accent_name': 'Pure Black',
        });
        expect(s.isLightMode, isTrue);
        await s.setThemeMode(0);
        expect(s.currentAccentColor.name, 'KURO Mono');
        s.dispose();
      },
    );
  });

  group('colour tokens', () {
    ThemeData theme(bool light) => AppTheme.createTheme(
      background: light
          ? AppTheme.linenBackground
          : AppTheme.midnightBackground,
      surface: light ? AppTheme.linenSurface : AppTheme.midnightSurface,
      cardSurface: light
          ? AppTheme.linenCardSurface
          : AppTheme.midnightCardSurface,
      primary: AppTheme.kuroMint,
      primaryLight: AppTheme.kuroMintLight,
      isLight: light,
    );

    test(
      'the default white/gray accent: white on Midnight, graphite on Linen, readable both ways',
      () {
        ThemeData mono(bool light) => AppTheme.createTheme(
          background: light
              ? AppTheme.linenBackground
              : AppTheme.midnightBackground,
          surface: light ? AppTheme.linenSurface : AppTheme.midnightSurface,
          cardSurface: light
              ? AppTheme.linenCardSurface
              : AppTheme.midnightCardSurface,
          primary: AppTheme.kuroMono,
          primaryLight: AppTheme.kuroMonoLight,
          isLight: light,
        );
        final dark = mono(false).extension<KuroColors>()!;
        final light = mono(true).extension<KuroColors>()!;
        expect(dark.accent, AppTheme.kuroMono);
        expect(light.accent, AppTheme.kuroMonoDeep);
        expect(
          _contrast(dark.accent, dark.background),
          greaterThanOrEqualTo(7.0),
        );
        expect(
          _contrast(light.accent, light.background),
          greaterThanOrEqualTo(7.0),
        );
        // The text on a button of the accent must read too.
        expect(
          _contrast(dark.onAccent, dark.accent),
          greaterThanOrEqualTo(7.0),
        );
        expect(
          _contrast(light.onAccent, light.accent),
          greaterThanOrEqualTo(7.0),
        );
      },
    );

    test('Linen is a neutral gray: no channel stands out from the others', () {
      for (final c in [
        AppTheme.linenBackground,
        AppTheme.linenSurface,
        AppTheme.linenCardSurface,
        AppTheme.linenPillSurface,
      ]) {
        final spread =
            [c.red, c.green, c.blue].reduce((a, b) => a > b ? a : b) -
            [c.red, c.green, c.blue].reduce((a, b) => a < b ? a : b);
        expect(spread, lessThanOrEqualTo(4), reason: '$c');
      }
    });

    test('both looks carry the tokens', () {
      for (final light in [false, true]) {
        final k = theme(light).extension<KuroColors>()!;
        expect(k.isLight, light);
      }
    });

    test(
      'Linen mint is deepened so it reads on ivory, Midnight mint stays bright',
      () {
        final dark = theme(false).extension<KuroColors>()!;
        final light = theme(true).extension<KuroColors>()!;
        expect(dark.accent, AppTheme.kuroMint);
        expect(light.accent, AppTheme.kuroMintDeep);
        expect(
          _contrast(light.accent, light.background),
          greaterThanOrEqualTo(3.0),
        );
        expect(
          _contrast(dark.accent, dark.background),
          greaterThanOrEqualTo(7.0),
        );
      },
    );

    test('text reads on its own background in both looks', () {
      for (final light in [false, true]) {
        final k = theme(light).extension<KuroColors>()!;
        expect(_contrast(k.ink, k.background), greaterThanOrEqualTo(7.0));
        expect(_contrast(k.ink, k.card), greaterThanOrEqualTo(7.0));
        expect(
          _contrast(k.inkSecondary, k.background),
          greaterThanOrEqualTo(3.0),
        );
      }
    });

    test('text on a filled accent is readable in both looks', () {
      for (final light in [false, true]) {
        final k = theme(light).extension<KuroColors>()!;
        expect(_contrast(k.onAccent, k.accent), greaterThanOrEqualTo(3.0));
      }
    });

    testWidgets('context.kuro reads the theme and has a fallback', (
      tester,
    ) async {
      late KuroColors inTheme;
      late KuroColors bare;
      await tester.pumpWidget(
        Builder(
          builder: (c) {
            bare = c.kuro;
            return Theme(
              data: theme(true),
              child: Builder(
                builder: (c2) {
                  inTheme = c2.kuro;
                  return const SizedBox();
                },
              ),
            );
          },
        ),
      );
      expect(inTheme.isLight, isTrue);
      expect(bare.isLight, isFalse);
    });
  });

  group('logo', () {
    Future<void> show(
      WidgetTester tester, {
      required ThemeData theme,
      double height = 40,
      double dotScale = 1,
    }) {
      return tester.pumpWidget(
        MaterialApp(
          theme: theme,
          home: Scaffold(
            body: Center(
              child: KuroLogo(height: height, dotScale: dotScale),
            ),
          ),
        ),
      );
    }

    testWidgets('is announced as KURO and has the artwork proportions', (
      tester,
    ) async {
      await show(tester, theme: AppTheme.darkTheme, height: 40);
      expect(find.bySemanticsLabel('KURO'), findsOneWidget);
      final size = tester.getSize(find.byType(KuroLogo));
      expect(size.height, 40);
      expect(size.width, closeTo(40 * KuroLogo.aspect, 0.01));
    });

    testWidgets('letters follow the theme ink and the dot follows the accent', (
      tester,
    ) async {
      await show(tester, theme: AppTheme.darkTheme);
      var image = tester.widget<Image>(find.byType(Image));
      expect(image.color, Colors.white);

      await show(tester, theme: AppTheme.lightTheme);
      await tester.pumpAndSettle();
      image = tester.widget<Image>(find.byType(Image));
      expect(image.color, AppTheme.lightTextPrimary);
      final dot = tester.widget<DecoratedBox>(
        find.descendant(
          of: find.byType(KuroLogo),
          matching: find.byType(DecoratedBox),
        ),
      );
      expect((dot.decoration as BoxDecoration).color, AppTheme.kuroMintDeep);
    });

    testWidgets('the dot sits inside the O and can be scaled', (tester) async {
      await show(tester, theme: AppTheme.darkTheme, height: 100);
      final logo = tester.getRect(find.byType(KuroLogo));
      final dotBox = tester.getRect(
        find.descendant(
          of: find.byType(KuroLogo),
          matching: find.byType(DecoratedBox),
        ),
      );
      expect(dotBox.center.dx, closeTo(logo.left + logo.width * 0.8914, 0.5));
      expect(dotBox.center.dy, closeTo(logo.top + logo.height * 0.4973, 0.5));
      expect(logo.contains(dotBox.center), isTrue);

      await show(tester, theme: AppTheme.darkTheme, height: 100, dotScale: 0);
      final scale = tester.widget<Transform>(
        find.descendant(
          of: find.byType(KuroLogo),
          matching: find.byType(Transform),
        ),
      );
      expect(scale.transform.storage[0], 0);
    });
  });
}
