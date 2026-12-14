// The sleep timer: longer lengths, a custom time, a default length and a
// fade-out chosen in Settings, and the volume coming down before it stops.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kuro_music/providers/player_provider.dart';
import 'package:kuro_music/services/sleep_timer_rules.dart';
import 'package:kuro_music/services/storage_service.dart';
import 'package:kuro_music/theme/app_theme.dart';
import 'package:kuro_music/ui/player/track_actions.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('SleepTimerRules', () {
    test('offers up to two hours', () {
      expect(SleepTimerRules.choices, [15, 30, 45, 60, 90, 120]);
    });

    test('lengths read in words', () {
      expect(SleepTimerRules.label(45), '45 min');
      expect(SleepTimerRules.label(60), '1 h');
      expect(SleepTimerRules.label(90), '1 h 30 min');
      expect(SleepTimerRules.shortLabel(45), '45m');
      expect(SleepTimerRules.shortLabel(120), '2h');
      expect(SleepTimerRules.shortLabel(90), '1h 30m');
    });

    test('a custom length stays between 5 minutes and 8 hours', () {
      expect(SleepTimerRules.clampMinutes(1), 5);
      expect(SleepTimerRules.clampMinutes(600), 480);
      expect(SleepTimerRules.clampMinutes(75), 75);
    });

    test('a damaged saved default falls back to 30', () {
      expect(SleepTimerRules.sanitiseDefault(null), 30);
      expect(SleepTimerRules.sanitiseDefault(0), 30);
      expect(SleepTimerRules.sanitiseDefault(9999), 30);
      expect(SleepTimerRules.sanitiseDefault(90), 90);
    });

    test('the volume is full, then comes down over the last 30 seconds', () {
      double at(int s, {bool fade = true}) =>
          SleepTimerRules.volumeAt(Duration(seconds: s), fade: fade);
      expect(at(600), 1);
      expect(at(30), 1);
      expect(at(15), closeTo(0.25, 0.001));
      expect(at(0), 0);
      expect(at(5), lessThan(at(15)));
      expect(at(5, fade: false), 1, reason: 'no fade when it is off');
    });
  });

  group('the player', () {
    late List<double> volumes;
    late PlayerProvider player;

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      StorageService().resetForTesting();
      volumes = [];
      player = PlayerProvider(
        hooks: PlayerTestHooks(
          loadAudio: (s, i, p) async => true,
          loadStallTimeout: const Duration(hours: 1),
          setVolume: (v) async => volumes.add(v),
        ),
      );
      addTearDown(player.dispose);
    });

    testWidgets('with the fade on, the volume comes down and returns', (
      tester,
    ) async {
      player.setSleepTimer(const Duration(seconds: 35), fadeOut: true);
      expect(volumes, isEmpty, reason: 'full volume until the last 30 s');
      for (var i = 0; i < 20; i++) {
        await tester.pump(const Duration(seconds: 1));
      }
      expect(volumes, isNotEmpty);
      expect(volumes.first, lessThan(1));
      // It only ever goes down while the timer runs.
      final falling = volumes.sublist(0, volumes.length);
      for (var i = 1; i < falling.length; i++) {
        expect(falling[i], lessThanOrEqualTo(falling[i - 1]));
      }
      for (var i = 0; i < 20; i++) {
        await tester.pump(const Duration(seconds: 1));
      }
      expect(player.sleepTimerRemaining, isNull);
      expect(volumes.last, 1, reason: 'full again for the next song');
    });

    testWidgets('with the fade off, the volume is never touched', (
      tester,
    ) async {
      player.setSleepTimer(const Duration(seconds: 10));
      for (var i = 0; i < 15; i++) {
        await tester.pump(const Duration(seconds: 1));
      }
      expect(player.sleepTimerRemaining, isNull);
      expect(volumes, isEmpty);
    });

    testWidgets('cancelling during the fade brings the volume back', (
      tester,
    ) async {
      player.setSleepTimer(const Duration(seconds: 20), fadeOut: true);
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(seconds: 1));
      }
      expect(volumes.last, lessThan(1));
      player.setSleepTimer(null);
      await tester.pump();
      expect(volumes.last, 1);
      expect(player.sleepTimerRemaining, isNull);
    });

    test('the default length and the fade are saved', () async {
      await pumpEventQueue();
      expect(player.sleepDefaultMinutes, 30);
      expect(player.sleepFadeOut, isTrue);
      await player.setSleepDefaultMinutes(90);
      await player.setSleepFadeOut(false);
      expect(await StorageService().getSleepDefaultMinutes(), 90);
      expect(await StorageService().getSleepFadeOut(), isFalse);
    });

    test('a saved default and fade are read when the app opens', () async {
      SharedPreferences.setMockInitialValues({
        'kuro_sleep_default_minutes': 120,
        'kuro_sleep_fade_out': false,
      });
      StorageService().resetForTesting();
      final fresh = PlayerProvider(
        hooks: PlayerTestHooks(loadAudio: (s, i, p) async => true),
      );
      addTearDown(fresh.dispose);
      await pumpEventQueue();
      expect(fresh.sleepDefaultMinutes, 120);
      expect(fresh.sleepFadeOut, isFalse);
    });
  });

  group('the sheet', () {
    late PlayerProvider player;

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      StorageService().resetForTesting();
      player = PlayerProvider(
        hooks: PlayerTestHooks(
          loadAudio: (s, i, p) async => true,
          loadStallTimeout: const Duration(hours: 1),
          setVolume: (v) async {},
        ),
      );
      addTearDown(player.dispose);
    });

    Future<void> open(WidgetTester tester) async {
      tester.view.physicalSize = const Size(390, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.darkTheme,
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => showSleepTimerSheet(context, player),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
    }

    testWidgets('shows six lengths and a custom time', (tester) async {
      await open(tester);
      for (final label in ['15m', '30m', '45m', '1h', '1h 30m', '2h']) {
        expect(find.text(label), findsOneWidget, reason: label);
      }
      expect(find.text('Custom time'), findsOneWidget);
    });

    testWidgets('90 minutes starts a 90 minute timer', (tester) async {
      await open(tester);
      await tester.tap(find.text('1h 30m'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      expect(player.sleepTimerRemaining, const Duration(minutes: 90));
      player.setSleepTimer(null);
      await tester.pump(const Duration(seconds: 4));
    });

    testWidgets('a custom time is picked in 5 minute steps and started', (
      tester,
    ) async {
      await open(tester);
      await tester.tap(find.text('Custom time'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      // It opens on the default length.
      expect(find.text('30 min'), findsOneWidget);
      await tester.tap(find.byTooltip('Longer'));
      await tester.pump();
      await tester.tap(find.byTooltip('Longer'));
      await tester.pump();
      expect(find.text('40 min'), findsOneWidget);
      await tester.tap(find.byTooltip('Shorter'));
      await tester.pump();
      expect(find.text('35 min'), findsOneWidget);
      await tester.tap(find.text('Start timer'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      expect(player.sleepTimerRemaining, const Duration(minutes: 35));
      player.setSleepTimer(null);
      await tester.pump(const Duration(seconds: 4));
    });
  });
}
