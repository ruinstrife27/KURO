import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:kuro_music/models/radio_page.dart';
import 'package:kuro_music/models/song_model.dart';
import 'package:kuro_music/providers/library_provider.dart';
import 'package:kuro_music/providers/player_provider.dart';
import 'package:kuro_music/services/mood_track_service.dart';
import 'package:kuro_music/services/storage_service.dart';
import 'package:kuro_music/ui/home/mood_grid.dart';
import 'package:kuro_music/ui/home/mood_tile.dart';
import 'package:kuro_music/ui/screens/mood_genre_detail_screen.dart';

SongModel _song(String id, String artist) => SongModel(
      id: id,
      title: 'Song $id',
      artist: artist,
      thumbnailUrl: 'https://img/$id',
      duration: const Duration(minutes: 3),
    );

/// The library reads its saved lists in the background; adding songs before
/// that finishes can be overwritten by it.
Future<void> _libraryReady(WidgetTester tester) =>
    tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100))).then((_) {});

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 10; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late PlayerProvider player;
  late LibraryProvider library;

  void start([Map<String, Object> prefs = const {}]) {
    SharedPreferences.setMockInitialValues(prefs);
    StorageService().resetForTesting();
    player = PlayerProvider();
    library = LibraryProvider();
    addTearDown(() {
      player.dispose();
      library.dispose();
    });
  }

  Future<void> pumpGrid(WidgetTester tester, {int limit = 6}) async {
    tester.view.physicalSize = const Size(900, 3200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<LibraryProvider>.value(value: library),
          ChangeNotifierProvider<PlayerProvider>.value(value: player),
        ],
        child: MaterialApp(
          home: Scaffold(body: SingleChildScrollView(child: MoodGrid(limit: limit))),
        ),
      ),
    );
    await _settle(tester);
  }

  group('storage', () {
    test('mood covers round trip and are capped at four per tile', () async {
      start();
      final storage = StorageService();
      await storage.saveMoodCovers('genre:Pop', [for (var i = 0; i < 7; i++) 'https://img/$i']);
      final loaded = await storage.loadMoodCovers();
      expect(loaded['genre:Pop'], hasLength(4));
      expect(loaded['genre:Pop']!.first, 'https://img/0');
    });

    test('empty ids and empty covers are ignored', () async {
      start();
      final storage = StorageService();
      await storage.saveMoodCovers('', ['https://img/a']);
      await storage.saveMoodCovers('x', const []);
      expect(await storage.loadMoodCovers(), isEmpty);
    });

    test('only the newest 40 tiles are kept', () async {
      start();
      final storage = StorageService();
      for (var i = 0; i < 45; i++) {
        await storage.saveMoodCovers('t$i', ['https://img/$i']);
      }
      final loaded = await storage.loadMoodCovers();
      expect(loaded, hasLength(40));
      expect(loaded.containsKey('t0'), isFalse);
      expect(loaded.containsKey('t44'), isTrue);
    });

    test('a damaged value reads as nothing saved', () async {
      start({'kuro_mood_covers': '{not json'});
      expect(await StorageService().loadMoodCovers(), isEmpty);
    });
  });

  group('MoodGrid', () {
    testWidgets('a new listener sees the time of day and the shared moods', (tester) async {
      start();
      await pumpGrid(tester);
      expect(find.byType(MoodTile), findsNWidgets(6));
      expect(find.text('RIGHT NOW'), findsOneWidget);
      expect(find.text('YOUR ARTIST'), findsNothing);
    });

    testWidgets('listening adds the listener\'s artists and favourites', (tester) async {
      start();
      await _libraryReady(tester);
      for (final id in ['a', 'b', 'c']) {
        await library.addToHistory(_song(id, 'Rex Orange County'));
      }
      for (final id in ['x', 'y', 'z']) {
        await library.toggleFavorite(_song(id, 'Air'));
      }
      await pumpGrid(tester);

      expect(find.text("Rex Orange County's Orbit"), findsOneWidget);
      expect(find.text('On Repeat'), findsOneWidget);
    });

    testWidgets('what was picked in onboarding is shown as a pick', (tester) async {
      start({'kuro_user_vibes': ['Pinoy R&B']});
      await pumpGrid(tester);
      expect(find.text('Pinoy R&B'), findsOneWidget);
      expect(find.text('YOUR PICK'), findsOneWidget);
    });

    testWidgets('the limit decides how many tiles show', (tester) async {
      start();
      await pumpGrid(tester, limit: 3);
      expect(find.byType(MoodTile), findsNWidgets(3));
    });

    testWidgets('tapping a tile of the listener\'s own songs opens exactly those songs', (tester) async {
      start();
      await _libraryReady(tester);
      for (final id in ['f1', 'f2', 'f3']) {
        await library.toggleFavorite(_song(id, 'Artist $id'));
      }
      await pumpGrid(tester);

      await tester.tap(find.text('On Repeat'));
      await _settle(tester);

      expect(find.byType(MoodGenreDetailScreen), findsOneWidget);
      expect(find.text('Song f1'), findsOneWidget);
      expect(find.text('Song f3'), findsOneWidget);
    });
  });

  group('MoodGenreDetailScreen', () {
    testWidgets('finds songs for the mood, mixes in the seed\'s radio and remembers covers', (tester) async {
      start();
      // Cover images go through the cache manager, which asks for a folder.
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/path_provider'),
        (call) async => Directory.systemTemp.path,
      );
      addTearDown(() => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(const MethodChannel('plugins.flutter.io/path_provider'), null));
      final searched = <String>[];
      final service = MoodTrackService(
        search: (q) async {
          searched.add(q);
          return [_song('s1', 'A'), _song('s2', 'B')];
        },
        radio: (id) async => RadioPage(songs: [_song('r1', 'C')]),
      );
      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<LibraryProvider>.value(value: library),
            ChangeNotifierProvider<PlayerProvider>.value(value: player),
          ],
          child: MaterialApp(
            home: MoodGenreDetailScreen(
              title: "Air's Orbit",
              query: 'Air similar artists songs',
              seed: _song('seed', 'Air'),
              moodId: 'artist:air',
              trackService: service,
            ),
          ),
        ),
      );
      await _settle(tester);

      expect(searched, ['Air similar artists songs']);
      expect(find.text('Song r1'), findsOneWidget);
      expect(find.text('Song s1'), findsOneWidget);

      // Saved in the background; give it a few turns.
      Map<String, List<String>> saved = {};
      for (var i = 0; i < 20 && saved.isEmpty; i++) {
        await tester.runAsync(() async {
          saved = await StorageService().loadMoodCovers();
          await Future<void>.delayed(const Duration(milliseconds: 20));
        });
      }
      expect(saved['artist:air'], ['https://img/r1', 'https://img/s1', 'https://img/s2']);
    });
  });
}
