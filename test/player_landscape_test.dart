// The player page held wide: the cover and the title on the left, the
// controls on the right, without overflow, on a phone on its side and on a
// tablet.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kuro_music/models/song_model.dart';
import 'package:kuro_music/providers/library_provider.dart';
import 'package:kuro_music/providers/player_provider.dart';
import 'package:kuro_music/providers/settings_provider.dart';
import 'package:kuro_music/services/storage_service.dart';
import 'package:kuro_music/theme/app_theme.dart';
import 'package:kuro_music/ui/player/now_playing_parts.dart';
import 'package:kuro_music/ui/player/player_deck_geometry.dart';
import 'package:kuro_music/ui/screens/player_screen.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

final _song = SongModel(
  id: 'v1',
  title: 'Pagsamo',
  artist: 'Arthur Nery',
  thumbnailUrl: '',
  duration: const Duration(seconds: 302),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late LibraryProvider library;
  late PlayerProvider player;

  setUp(() {
    SharedPreferences.setMockInitialValues({'kuro_smart_radio': false});
    StorageService().resetForTesting();
    library = LibraryProvider();
  });

  tearDown(() => library.dispose());

  test('only a page clearly wider than tall goes side by side', () {
    expect(PlayerDeckGeometry.sideBySide(const Size(411, 891)), isFalse);
    expect(PlayerDeckGeometry.sideBySide(const Size(891, 411)), isTrue);
    expect(PlayerDeckGeometry.sideBySide(const Size(1280, 800)), isTrue);
    // A tablet held upright, or a near-square window, stays stacked.
    expect(PlayerDeckGeometry.sideBySide(const Size(800, 1280)), isFalse);
    expect(PlayerDeckGeometry.sideBySide(const Size(700, 640)), isFalse);
  });

  /// Opens the page at [size] with the player look [look], playing a song.
  Future<void> openWide(
    WidgetTester tester,
    Size size, {
    String look = 'mesh',
  }) async {
    player = PlayerProvider(
      hooks: PlayerTestHooks(
        loadAudio: (song, isStale, progress) async => true,
        loadStallTimeout: const Duration(hours: 1),
      ),
    );
    final settings = SettingsProvider();
    addTearDown(settings.dispose);
    await tester.runAsync(() async {
      await pumpEventQueue(times: 40);
      await settings.setPlayerLook(look);
      await player.playSong(_song, newQueue: [_song], label: 'Late Night');
      await pumpEventQueue(times: 60);
    });
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<LibraryProvider>.value(value: library),
          ChangeNotifierProvider<PlayerProvider>.value(value: player),
          ChangeNotifierProvider<SettingsProvider>.value(value: settings),
        ],
        child: MaterialApp(
          theme: AppTheme.darkTheme,
          home: const PlayerScreen(),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
  }

  Future<void> close(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 5));
    player.setSleepTimer(null);
    player.dispose();
    await tester.pump(const Duration(seconds: 1));
  }

  for (final size in const [Size(891, 411), Size(740, 360), Size(1280, 800)]) {
    testWidgets('${size.width.toInt()} x ${size.height.toInt()}: the cover '
        'on the left, the controls on the right', (tester) async {
      await openWide(tester, size);

      final cover = tester.getRect(
        find.byKey(const ValueKey('album_art_view')),
      );
      final scrubber = tester.getRect(find.byType(NowPlayingScrubber));
      expect(cover.right, lessThanOrEqualTo(scrubber.left));
      expect(cover.center.dx, lessThan(size.width / 2));
      expect(scrubber.center.dx, greaterThan(size.width / 2));
      // The cover is not squeezed to a stamp.
      expect(cover.height, greaterThan(size.height * 0.4));
      expect(find.text('Pagsamo'), findsOneWidget);
      expect(find.bySemanticsLabel('Pause'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await close(tester);
    });
  }

  testWidgets('the Cover look keeps a square cover when held wide', (
    tester,
  ) async {
    await openWide(tester, const Size(891, 411), look: 'cover');
    final cover = tester.getRect(find.byKey(const ValueKey('album_art_view')));
    expect(cover.width, closeTo(cover.height, 0.5));
    expect(cover.right, lessThan(891 / 2 + 1));
    expect(tester.takeException(), isNull);
    await close(tester);
  });

  testWidgets('the queue opens on the left without running over', (
    tester,
  ) async {
    await openWide(tester, const Size(740, 360));
    await tester.tap(find.bySemanticsLabel('Up next'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.text('Queue'), findsOneWidget);
    expect(tester.getRect(find.text('Queue')).center.dx, lessThan(740 / 2));
    expect(tester.takeException(), isNull);
    await close(tester);
  });

  testWidgets('the lyrics open on the left and the controls stay', (
    tester,
  ) async {
    await openWide(tester, const Size(891, 411));
    await tester.tap(find.bySemanticsLabel('Lyrics'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    // Well past the wait that hides them on a page held upright.
    await tester.pump(const Duration(seconds: 8));
    expect(find.byType(NowPlayingScrubber), findsOneWidget);
    final scrubber = tester.getRect(find.byType(NowPlayingScrubber));
    expect(scrubber.height, greaterThan(0));
    expect(tester.takeException(), isNull);
    await close(tester);
  });
}
