// Fade between songs: the sound eases out over the last seconds of a song that
// is followed by another and the next eases in; it is off by default, leaves
// the last song alone, and shares the volume with the sleep timer's fade.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kuro_music/models/song_model.dart';
import 'package:kuro_music/providers/library_provider.dart';
import 'package:kuro_music/providers/settings_provider.dart';
import 'package:kuro_music/providers/player_provider.dart';
import 'package:kuro_music/services/song_fade_rules.dart';
import 'package:kuro_music/services/storage_service.dart';
import 'package:kuro_music/theme/app_theme.dart';
import 'package:kuro_music/ui/screens/settings_screen.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

SongModel _song(String id) => SongModel(
  id: id,
  title: 'Song $id',
  artist: 'Artist',
  thumbnailUrl: '',
  duration: const Duration(minutes: 3),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('SongFadeRules', () {
    test('offers off and five lengths', () {
      expect(SongFadeRules.choices, [0, 2, 4, 6, 8, 12]);
      expect(SongFadeRules.label(0), 'Off');
      expect(SongFadeRules.label(6), '6 s');
    });

    test('a saved length that is not offered reads as off', () {
      expect(SongFadeRules.sanitise(null), 0);
      expect(SongFadeRules.sanitise(7), 0);
      expect(SongFadeRules.sanitise(8), 8);
    });

    test('out: full, then down to silence over the last seconds', () {
      double at(int ms) =>
          SongFadeRules.outVolume(Duration(milliseconds: ms), 4);
      expect(at(60000), 1);
      expect(at(4000), 1);
      expect(at(2000), closeTo(0.25, 0.001));
      expect(at(0), 0);
      expect(at(-500), 0);
      expect(at(1000), lessThan(at(2000)));
      expect(SongFadeRules.outVolume(const Duration(seconds: 1), 0), 1);
    });

    test('in: from where it was to full, never going back', () {
      double at(int ms, {double from = 0}) =>
          SongFadeRules.inVolume(Duration(milliseconds: ms), 4, from: from);
      expect(at(0), 0);
      expect(at(4000), 1);
      expect(at(9000), 1);
      expect(at(1000), greaterThan(0));
      expect(at(2000), greaterThan(at(1000)));
      expect(at(1000, from: 0.5), greaterThan(0.5));
    });
  });

  group('the player', () {
    late List<double> volumes;
    late PlayerProvider player;

    // The player's own timers are cancelled when it is disposed, which has to
    // happen before the test ends or the test binding reports them as pending.
    void fadeTest(String name, Future<void> Function(WidgetTester) body) {
      testWidgets(name, (tester) async {
        await body(tester);
        player.dispose();
      });
    }

    Future<void> start(
      WidgetTester tester, {
      int fade = 4,
      List<SongModel>? queue,
    }) async {
      SharedPreferences.setMockInitialValues({'kuro_smart_radio': false});
      StorageService().resetForTesting();
      volumes = [];
      player = PlayerProvider(
        hooks: PlayerTestHooks(
          loadAudio: (s, i, p) async => true,
          loadStallTimeout: const Duration(hours: 1),
          setVolume: (v) async => volumes.add(v),
        ),
      );
      await tester.runAsync(() async {
        await pumpEventQueue();
        await player.setSongFadeSeconds(fade);
        final songs = queue ?? [_song('a'), _song('b')];
        await player.playSong(songs.first, newQueue: songs);
        await pumpEventQueue(times: 30);
      });
      player.setDurationForTesting(const Duration(minutes: 3));
      volumes.clear();
    }

    Duration endMinus(int ms) =>
        const Duration(minutes: 3) - Duration(milliseconds: ms);

    fadeTest('mid-song the volume is not touched', (tester) async {
      await start(tester);
      player.positionChangedForTesting(const Duration(minutes: 1));
      expect(volumes, isEmpty);
    });

    fadeTest('near the end of a song with another after it, it comes down', (
      tester,
    ) async {
      await start(tester);
      player.positionChangedForTesting(endMinus(2000));
      expect(volumes.last, closeTo(0.25, 0.01));
      player.positionChangedForTesting(endMinus(500));
      expect(volumes.last, lessThan(0.05));
      player.positionChangedForTesting(endMinus(0));
      expect(volumes.last, 0);
    });

    fadeTest('the last song of the queue ends at full volume', (tester) async {
      await start(tester, queue: [_song('a')]);
      player.positionChangedForTesting(endMinus(1000));
      expect(volumes, isEmpty);
    });

    fadeTest('repeat one fades too, since the song comes back', (tester) async {
      await start(tester, queue: [_song('a')]);
      player.toggleRepeat();
      player.toggleRepeat();
      expect(player.repeatMode, RepeatMode.one);
      player.positionChangedForTesting(endMinus(1000));
      expect(volumes.last, lessThan(1));
    });

    fadeTest('off by default: nothing changes at the end', (tester) async {
      await start(tester, fade: 0);
      player.positionChangedForTesting(endMinus(1000));
      expect(volumes, isEmpty);
    });

    fadeTest('seeking back out of the fade brings the volume back', (
      tester,
    ) async {
      await start(tester);
      player.positionChangedForTesting(endMinus(1000));
      expect(volumes.last, lessThan(1));
      player.positionChangedForTesting(const Duration(minutes: 1));
      expect(volumes.last, 1);
    });

    fadeTest('the next song fades in and the fade-out waits for it', (
      tester,
    ) async {
      await start(tester);
      player.positionChangedForTesting(endMinus(0));
      expect(volumes.last, 0);

      player.songStartedForTesting();
      // A position tick from the first second of the new song must not snap
      // the volume to full.
      player.positionChangedForTesting(const Duration(milliseconds: 200));
      volumes.clear();
      for (var i = 0; i < 50; i++) {
        await tester.pump(const Duration(milliseconds: 100));
        if (volumes.isNotEmpty && volumes.last == 1) break;
      }
      expect(volumes.first, greaterThan(0));
      expect(volumes.last, 1);
      for (var i = 1; i < volumes.length; i++) {
        expect(volumes[i], greaterThanOrEqualTo(volumes[i - 1]));
      }
    });

    fadeTest('a song skipped early (full volume) does not fade in', (
      tester,
    ) async {
      await start(tester);
      player.songStartedForTesting();
      await tester.pump(const Duration(seconds: 1));
      expect(volumes, isEmpty);
    });

    fadeTest('switching it off at once puts the volume back', (tester) async {
      await start(tester);
      player.positionChangedForTesting(endMinus(1000));
      expect(volumes.last, lessThan(1));
      await tester.runAsync(() => player.setSongFadeSeconds(0));
      expect(volumes.last, 1);
    });

    fadeTest('it shares the volume with the sleep timer', (tester) async {
      await start(tester);
      // Sleep timer at 20 s left of a 30 s fade: (20/30)^2 = 0.444.
      player.setSleepTimer(const Duration(seconds: 20), fadeOut: true);
      await tester.pump();
      final sleepOnly = volumes.last;
      expect(sleepOnly, closeTo(0.444, 0.01));
      player.positionChangedForTesting(endMinus(2000));
      expect(volumes.last, closeTo(sleepOnly * 0.25, 0.01));
      player.setSleepTimer(null);
      await tester.pump();
      expect(volumes.last, closeTo(0.25, 0.01));
    });

    test('the length is saved and read when the app opens', () async {
      SharedPreferences.setMockInitialValues({'kuro_smart_radio': false});
      StorageService().resetForTesting();
      final first = PlayerProvider(
        hooks: PlayerTestHooks(loadAudio: (s, i, p) async => true),
      );
      addTearDown(first.dispose);
      await pumpEventQueue();
      expect(first.songFadeSeconds, 0);
      await first.setSongFadeSeconds(6);
      expect(await StorageService().getSongFadeSeconds(), 6);

      final second = PlayerProvider(
        hooks: PlayerTestHooks(loadAudio: (s, i, p) async => true),
      );
      addTearDown(second.dispose);
      await pumpEventQueue();
      expect(second.songFadeSeconds, 6);
    });
  });

  testWidgets('Settings > Playback has the row and it sets the length', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({'kuro_smart_radio': false});
    StorageService().resetForTesting();
    final settings = SettingsProvider();
    final library = LibraryProvider();
    final player = PlayerProvider(
      hooks: PlayerTestHooks(loadAudio: (s, i, p) async => true),
    );
    addTearDown(() {
      player.dispose();
      library.dispose();
    });
    tester.view.physicalSize = const Size(390, 3200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<SettingsProvider>.value(value: settings),
          ChangeNotifierProvider<PlayerProvider>.value(value: player),
          ChangeNotifierProvider<LibraryProvider>.value(value: library),
        ],
        child: MaterialApp(
          theme: AppTheme.darkTheme,
          home: const SettingsScreen(),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('Playback').first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    expect(find.text('Fade between songs'), findsOneWidget);
    expect(player.songFadeSeconds, 0);
    await tester.ensureVisible(find.text('8 s'));
    await tester.tap(find.text('8 s'));
    await tester.pump(const Duration(milliseconds: 400));
    expect(player.songFadeSeconds, 8);
  });
}
