// Searching the music already in the library (it works offline), and the
// genre pills on the search page.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:kuro_music/models/onboarding_profile.dart';
import 'package:kuro_music/models/playlist_model.dart';
import 'package:kuro_music/models/song_model.dart';
import 'package:kuro_music/providers/connectivity_provider.dart';
import 'package:kuro_music/providers/library_provider.dart';
import 'package:kuro_music/providers/player_provider.dart';
import 'package:kuro_music/services/genre_catalog.dart';
import 'package:kuro_music/services/library_search.dart';
import 'package:kuro_music/services/storage_service.dart';
import 'package:kuro_music/services/yt_music_next_client.dart';
import 'package:kuro_music/ui/screens/search_screen.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

SongModel song(
  String id,
  String title, {
  String artist = 'Someone',
  String album = '',
}) => SongModel(
  id: id,
  title: title,
  artist: artist,
  album: album,
  thumbnailUrl: '',
  duration: const Duration(minutes: 3),
);

PlaylistModel playlist(String id, String title, List<SongModel> songs) =>
    PlaylistModel(
      id: id,
      title: title,
      songs: songs,
      createdAt: DateTime(2026, 1, 1),
    );

List<String> ids(LibrarySearchResult r) => [for (final s in r.songs) s.id];

void main() {
  group('folding the words', () {
    test('lower case, no accents, no marks', () {
      expect(LibrarySearch.fold('  Beyoncé — Café!  '), 'beyonce cafe');
      expect(LibrarySearch.fold("Don't"), 'don t');
      expect(LibrarySearch.fold('Niña  Bonita'), 'nina bonita');
    });
  });

  group('finding songs', () {
    final pagsamo = song('a', 'Pagsamo', artist: 'Arthur Nery');
    final binhi = song('b', 'Binhi', artist: 'Arthur Nery', album: 'Pagsamo');
    final sana = song('c', 'Sana Pagsamo Na', artist: 'Other');
    final cafe = song('d', 'Café de Flore', artist: 'Doctor & The Medics');

    test('nothing typed finds nothing', () {
      expect(LibrarySearch.find('  ', favorites: [pagsamo]).isEmpty, isTrue);
    });

    test('title start first, then title, then artist, then album', () {
      final r = LibrarySearch.find(
        'pagsamo',
        favorites: [binhi, sana, pagsamo],
      );
      expect(ids(r), ['a', 'c', 'b']);

      final byArtist = LibrarySearch.find(
        'nery',
        history: [binhi, pagsamo, sana],
      );
      expect(ids(byArtist), ['b', 'a']);
    });

    test('every word has to match, in any field, accents ignored', () {
      final r = LibrarySearch.find('cafe doctor', favorites: [cafe, pagsamo]);
      expect(ids(r), ['d']);
      expect(
        LibrarySearch.find('cafe beatles', favorites: [cafe]).isEmpty,
        isTrue,
      );
    });

    test('a song in several places shows once', () {
      final r = LibrarySearch.find(
        'pagsamo',
        favorites: [pagsamo],
        downloads: [pagsamo],
        history: [pagsamo],
        playlists: [
          playlist('p', 'Mix', [pagsamo]),
        ],
      );
      expect(ids(r), ['a']);
    });

    test('songs only in a playlist are found too', () {
      final r = LibrarySearch.find(
        'binhi',
        playlists: [
          playlist('p', 'Mix', [binhi]),
        ],
      );
      expect(ids(r), ['b']);
    });

    test('offline keeps only the songs saved on the phone', () {
      final r = LibrarySearch.find(
        'pagsamo',
        favorites: [pagsamo, sana, binhi],
        downloadedIds: {'c'},
        offline: true,
      );
      expect(ids(r), ['c']);
    });

    test('playlists match on their name', () {
      final r = LibrarySearch.find(
        'road',
        playlists: [
          playlist('p', 'Road trip', const []),
          playlist('q', 'Gym', const []),
        ],
      );
      expect([for (final p in r.playlists) p.id], ['p']);
      expect(r.songs, isEmpty);
    });
  });

  group('genres on the search page', () {
    test('the picked genres come first, then the rest, each once', () {
      final order = GenreShelf.order(['Jazz & Soul', 'Nope', 'Pop & Hits']);
      expect(order.first.name, 'Jazz & Soul');
      expect(order[1].name, 'Pop & Hits');
      expect(order.length, GenreCatalog.items.length);
      expect(order.map((g) => g.name).toSet().length, order.length);
    });
  });

  group('the search page', () {
    late LibraryProvider library;
    late PlayerProvider player;
    late ConnectivityProvider connectivity;
    late List<String> asked;
    var online = true;

    setUp(() {
      SharedPreferences.setMockInitialValues({});
      StorageService().resetForTesting();
      online = true;
      asked = [];
      library = LibraryProvider();
      player = PlayerProvider(
        hooks: PlayerTestHooks(
          loadAudio: (song, isStale, progress) async => true,
          loadStallTimeout: const Duration(hours: 1),
        ),
      );
      connectivity = ConnectivityProvider(
        probe: () async => online,
        confirmDelays: const [],
        observeLifecycle: false,
      );
      addTearDown(() {
        connectivity.dispose();
        player.dispose();
        library.dispose();
      });
    });

    YtMusicNextClient client() => YtMusicNextClient(
      httpClient: MockClient((request) async {
        asked.add(request.url.path);
        return http.Response('no', 400);
      }),
      timeout: const Duration(seconds: 1),
      retryDelay: Duration.zero,
    );

    Future<void> pumpSearch(WidgetTester tester) async {
      tester.view.physicalSize = const Size(800, 3000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<LibraryProvider>.value(value: library),
            ChangeNotifierProvider<PlayerProvider>.value(value: player),
            ChangeNotifierProvider<ConnectivityProvider>.value(
              value: connectivity,
            ),
          ],
          child: MaterialApp(
            home: SearchScreen(
              client: client(),
              suggestDelay: const Duration(milliseconds: 10),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
    }

    Future<void> fill(WidgetTester tester) async {
      await tester.runAsync(() async {
        await library.loadLibraryData();
        await library.toggleFavorite(
          song('a', 'Pagsamo', artist: 'Arthur Nery'),
        );
        await library.toggleFavorite(song('b', 'Binhi', artist: 'Arthur Nery'));
        final id = await library.createPlaylist('Pagsamo nights');
        await library.addSongToPlaylist(id, song('c', 'Tuloy'));
      });
    }

    testWidgets('genre pills, the picked ones first; a tap searches it', (
      tester,
    ) async {
      await tester.runAsync(
        () => StorageService().saveOnboardingProfile(
          const OnboardingProfile(genres: ['Jazz & Soul']),
        ),
      );
      await pumpSearch(tester);
      await tester.pump(const Duration(milliseconds: 50));

      expect(find.text('Genres'), findsOneWidget);
      final jazz = tester.getTopLeft(
        find.byKey(const ValueKey('genrePill:Jazz & Soul')),
      );
      final pop = tester.getTopLeft(
        find.byKey(const ValueKey('genrePill:Pop & Hits')),
      );
      expect(
        jazz.dy < pop.dy || (jazz.dy == pop.dy && jazz.dx < pop.dx),
        isTrue,
        reason: 'the picked genre comes first',
      );

      await tester.tap(find.byKey(const ValueKey('genrePill:Jazz & Soul')));
      await tester.pump(const Duration(milliseconds: 100));
      final field = tester.widget<TextField>(find.byType(TextField));
      expect(field.controller!.text, 'jazz soul songs');
      await tester.pump(const Duration(seconds: 2));
    });

    testWidgets('My library finds playlists and songs as you type', (
      tester,
    ) async {
      await fill(tester);
      await pumpSearch(tester);
      await tester.tap(find.text('My library'));
      await tester.pump();
      expect(find.text('Search your library'), findsOneWidget);

      await tester.enterText(find.byType(TextField), 'pagsamo');
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.text('Playlists'), findsOneWidget);
      expect(find.text('Pagsamo nights'), findsOneWidget);
      expect(find.text('Songs'), findsOneWidget);
      expect(find.byKey(const ValueKey('mine:a')), findsOneWidget);
      expect(find.byKey(const ValueKey('mine:b')), findsNothing);
      expect(
        asked,
        isNot(contains(endsWith('/search'))),
        reason: 'the library search never asks the network',
      );

      await tester.enterText(find.byType(TextField), 'nery');
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.byKey(const ValueKey('mine:a')), findsOneWidget);
      expect(find.byKey(const ValueKey('mine:b')), findsOneWidget);

      await tester.enterText(find.byType(TextField), 'zzz');
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.textContaining('Nothing in your library'), findsOneWidget);
      await tester.pump(const Duration(seconds: 1));
    });

    testWidgets('offline only the library is searched, and only saved songs', (
      tester,
    ) async {
      await fill(tester);
      online = false;
      await tester.runAsync(connectivity.check);
      expect(connectivity.isOffline, isTrue);
      await pumpSearch(tester);

      expect(find.text('Offline: songs on this phone'), findsOneWidget);
      expect(find.text('Search your library'), findsOneWidget);

      await tester.enterText(find.byType(TextField), 'pagsamo');
      await tester.pump(const Duration(milliseconds: 50));
      // Nothing is downloaded, so no song can play; the playlist still shows.
      expect(find.byKey(const ValueKey('mine:a')), findsNothing);
      expect(find.text('Pagsamo nights'), findsOneWidget);

      await tester.tap(find.text('Everywhere'));
      await tester.pump();
      expect(
        find.text('Pagsamo nights'),
        findsOneWidget,
        reason: 'Everywhere cannot be chosen offline',
      );
      await tester.pump(const Duration(seconds: 1));
    });
  });
}
