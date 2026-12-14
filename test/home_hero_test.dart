// The home hero against real providers: absent on a fresh install, present when
// there is something to resume, collapses while a song loads or plays.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:kuro_music/models/song_model.dart';
import 'package:kuro_music/providers/library_provider.dart';
import 'package:kuro_music/providers/player_provider.dart';
import 'package:kuro_music/services/storage_service.dart';
import 'package:kuro_music/ui/home/home_hero.dart';

SongModel _song(String id) => SongModel(
  id: id,
  title: 'Song $id',
  artist: 'Artist $id',
  thumbnailUrl: '',
  duration: const Duration(minutes: 3),
);

const _label = 'CONTINUE LISTENING';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Completer<bool> loading;
  late PlayerProvider player;
  late LibraryProvider library;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    StorageService().resetForTesting();
    loading = Completer<bool>();
    player = PlayerProvider(
      hooks: PlayerTestHooks(
        loadAudio: (song, isStale, progress) => loading.future,
        loadStallTimeout: const Duration(hours: 1),
      ),
    );
    library = LibraryProvider();
    addTearDown(() {
      if (!loading.isCompleted) loading.complete(true);
      player.dispose();
      library.dispose();
    });
  });

  Future<void> pumpHero(
    WidgetTester tester, {
    SongModel? lastPlayed,
    DateTime Function()? now,
  }) async {
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<LibraryProvider>.value(value: library),
          ChangeNotifierProvider<PlayerProvider>.value(value: player),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: HomeHero(lastPlayed: lastPlayed, now: now ?? DateTime.now),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
  }

  testWidgets('a fresh install shows no hero', (tester) async {
    await pumpHero(tester);
    expect(find.text(_label), findsNothing);
  });

  testWidgets('shows the last played song when there is one', (tester) async {
    await pumpHero(tester, lastPlayed: _song('a'));
    expect(find.text(_label), findsOneWidget);
    expect(find.text('Song a'), findsOneWidget);
    // Flat: the play mark is a bare icon, with no round button behind it.
    expect(find.byIcon(Icons.play_arrow_rounded), findsOneWidget);
    final round = tester
        .widgetList<DecoratedBox>(find.byType(DecoratedBox))
        .where((b) => (b.decoration as BoxDecoration).shape == BoxShape.circle);
    expect(round, isEmpty);
  });

  testWidgets('falls back to the most recent history entry', (tester) async {
    await pumpHero(tester);
    await library.addToHistory(_song('h'));
    await tester.pump();
    expect(find.text('Song h'), findsOneWidget);
  });

  /// Plays song b to the end of its start and then pauses it, which is when the
  /// card used to come back.
  Future<void> playThenPause(WidgetTester tester) async {
    unawaited(player.playSong(_song('b')));
    await tester.pump();
    await tester.runAsync(() async {
      loading.complete(true);
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });
    await tester.pump(const Duration(milliseconds: 500));
    expect(player.isPlaying, isTrue);
    await tester.runAsync(player.togglePlayPause);
    await tester.pump(const Duration(milliseconds: 300));
  }

  Future<void> settle(WidgetTester tester) async {
    await tester.pump(const Duration(milliseconds: 1100));
    await tester.pump(const Duration(milliseconds: 900));
  }

  testWidgets('collapses while a song loads and plays, and a pause does not '
      'bring it back', (tester) async {
    await pumpHero(tester, lastPlayed: _song('a'));
    expect(find.text(_label), findsOneWidget);

    unawaited(player.playSong(_song('b')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 700));
    expect(find.text(_label), findsNothing, reason: 'hidden while loading');

    // The load finishes and playback starts: still hidden.
    await tester.runAsync(() async {
      loading.complete(true);
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });
    await tester.pump(const Duration(milliseconds: 500));
    expect(player.isPlaying, isTrue);
    expect(find.text(_label), findsNothing, reason: 'hidden while playing');

    // Pause: the card is an invitation for when the app is opened, so it
    // stays away now.
    await tester.runAsync(player.togglePlayPause);
    await tester.pump(const Duration(milliseconds: 300));
    await settle(tester);
    expect(find.text(_label), findsNothing, reason: 'the offer was spent');
  });

  testWidgets('it is offered again after the app was away a long time', (
    tester,
  ) async {
    var clock = DateTime(2026, 1, 1, 9);
    await pumpHero(tester, lastPlayed: _song('a'), now: () => clock);
    await playThenPause(tester);
    await settle(tester);
    expect(find.text(_label), findsNothing);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    clock = clock.add(const Duration(minutes: 31));
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    await settle(tester);
    expect(find.text(_label), findsOneWidget);
    expect(find.text('Song b'), findsOneWidget);
  });

  testWidgets('a short trip to another app does not bring it back', (
    tester,
  ) async {
    var clock = DateTime(2026, 1, 1, 9);
    await pumpHero(tester, lastPlayed: _song('a'), now: () => clock);
    await playThenPause(tester);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    clock = clock.add(const Duration(minutes: 5));
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    await settle(tester);
    expect(find.text(_label), findsNothing);
  });

  testWidgets(
    'music that kept playing while the app was away is not a return',
    (tester) async {
      var clock = DateTime(2026, 1, 1, 9);
      await pumpHero(tester, lastPlayed: _song('a'), now: () => clock);
      unawaited(player.playSong(_song('b')));
      await tester.pump();
      await tester.runAsync(() async {
        loading.complete(true);
        await Future<void>.delayed(const Duration(milliseconds: 100));
      });
      await tester.pump(const Duration(milliseconds: 500));
      expect(player.isPlaying, isTrue);

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      clock = clock.add(const Duration(hours: 2));
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();

      // Pausing afterwards does not show the card either.
      await tester.runAsync(player.togglePlayPause);
      await tester.pump(const Duration(milliseconds: 300));
      await settle(tester);
      expect(find.text(_label), findsNothing);
    },
  );
}
