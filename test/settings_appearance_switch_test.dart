// Switching the look, accent, font and Liquid glass on Settings > Appearance
// must never show the red error screen (a long font name once overflowed the
// Typography row).
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kuro_music/providers/player_provider.dart';
import 'package:kuro_music/providers/settings_provider.dart';
import 'package:kuro_music/services/storage_service.dart';
import 'package:kuro_music/theme/app_theme.dart';
import 'package:kuro_music/ui/glass/liquid_mode.dart';
import 'package:kuro_music/ui/screens/settings_screen.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/real_fonts.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async => await loadRealFonts());

  testWidgets(
    'switching the look, accent, font and glass on the Appearance page raises no error',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      StorageService().resetForTesting();
      final settings = SettingsProvider();
      final player = PlayerProvider(
        hooks: PlayerTestHooks(
          loadAudio: (s, i, p) async => true,
          loadStallTimeout: const Duration(hours: 1),
        ),
      );
      addTearDown(player.dispose);
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 200)),
      );
      tester.view.physicalSize = const Size(1080, 3000);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<SettingsProvider>.value(value: settings),
            ChangeNotifierProvider<PlayerProvider>.value(value: player),
          ],
          child:
              Selector<
                SettingsProvider,
                (ThemeModeOption, AccentColorOption, String)
              >(
                selector: (_, s) =>
                    (s.currentThemeMode, s.currentAccentColor, s.fontFamily),
                builder: (context, look, _) {
                  final (mode, accent, font) = look;
                  return MaterialApp(
                    theme: AppTheme.createTheme(
                      background: mode.background,
                      surface: mode.surface,
                      cardSurface: mode.card,
                      primary: accent.primary,
                      primaryLight: accent.light,
                      isLight: mode.isLight,
                      fontFamily: font,
                    ),
                    themeAnimationDuration: Duration.zero,
                    builder: (context, child) => LiquidGlassModeScope(
                      child: child ?? const SizedBox.shrink(),
                    ),
                    home: const SettingsScreen(),
                  );
                },
              ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(find.text('Appearance'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      expect(tester.takeException(), isNull, reason: 'opening Appearance');

      for (var i = 0; i < SettingsProvider.themeModes.length; i++) {
        await tester.runAsync(() => settings.setThemeMode(i));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
        final e = tester.takeException();
        expect(e, isNull, reason: 'theme $i: $e');
      }
      for (var i = 0; i < SettingsProvider.accentColors.length; i++) {
        await tester.runAsync(() => settings.setAccentColor(i));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
        final e = tester.takeException();
        expect(e, isNull, reason: 'accent $i: $e');
      }
      for (final f in SettingsProvider.availableFonts) {
        await tester.runAsync(() => settings.setFontFamily(f));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
        final e = tester.takeException();
        expect(e, isNull, reason: 'font $f: $e');
      }
      await tester.runAsync(() => settings.setLiquidGlass(true));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      for (var i = 0; i < SettingsProvider.themeModes.length; i++) {
        await tester.runAsync(() => settings.setThemeMode(i));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
        final e = tester.takeException();
        expect(e, isNull, reason: 'liquid theme $i: $e');
      }
    },
  );
}
