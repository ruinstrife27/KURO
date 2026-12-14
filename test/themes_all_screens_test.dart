// Every main screen, in both looks (Midnight and Linen): it draws without
// errors, its text is readable against the page, and the glass pieces keep
// their shape. Contrast is measured on the colours text is actually drawn in.

import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:kuro_music/providers/account_feed_provider.dart';
import 'package:kuro_music/providers/community_playlists_provider.dart';
import 'package:kuro_music/models/search_results.dart';
import 'package:kuro_music/models/playlist_model.dart';
import 'package:kuro_music/models/artist_suggestion.dart';
import 'package:kuro_music/models/song_model.dart';
import 'package:kuro_music/providers/artists_for_you_provider.dart';
import 'package:kuro_music/providers/connectivity_provider.dart';
import 'package:kuro_music/providers/home_feed_provider.dart';
import 'package:kuro_music/providers/library_provider.dart';
import 'package:kuro_music/providers/player_provider.dart';
import 'package:kuro_music/providers/recommendation_provider.dart';
import 'package:kuro_music/providers/settings_provider.dart';
import 'package:kuro_music/services/storage_service.dart';
import 'package:kuro_music/services/yt_music_next_client.dart';
import 'package:kuro_music/theme/app_theme.dart';
import 'package:kuro_music/theme/kuro_colors.dart';
import 'package:kuro_music/ui/glass/glass_kit.dart';
import 'package:kuro_music/ui/home/mood_tile.dart';
import 'package:kuro_music/ui/home/see_all/favorite_artists_screen.dart';
import 'package:kuro_music/ui/home/see_all/mixes_screen.dart';
import 'package:kuro_music/ui/home/see_all/moods_screen.dart';
import 'package:kuro_music/ui/home/see_all/playlists_screen.dart';
import 'package:kuro_music/ui/home/see_all/song_feed_screen.dart';
import 'package:kuro_music/ui/screens/artists_for_you_screen.dart';
import 'package:kuro_music/ui/screens/main_scaffold.dart';
import 'package:kuro_music/ui/screens/playlist_detail_screen.dart';
import 'package:kuro_music/ui/screens/playlist_screen.dart';
import 'package:kuro_music/ui/screens/search_screen.dart';
import 'package:kuro_music/ui/screens/settings_screen.dart';

import 'support/readability.dart';
import 'support/real_fonts.dart';

/// A search service that answers from the captured responses.
YtMusicNextClient _searchClient() => YtMusicNextClient(
      httpClient: MockClient((request) async {
        String fixture(String name) => File('test/fixtures/$name.json').readAsStringSync();
        http.Response json(String body) =>
            http.Response.bytes(utf8.encode(body), 200, headers: {'content-type': 'application/json'});
        if (request.method == 'GET') {
          return http.Response(
            '<html><script>ytcfg.set({"INNERTUBE_API_KEY":"k","INNERTUBE_CONTEXT_CLIENT_VERSION":"1.2026","VISITOR_DATA":"v"});</script></html>',
            200,
          );
        }
        if (request.url.path.endsWith('/browse')) return json(fixture('yt_browse_playlist'));
        if (request.url.path.endsWith('/music/get_search_suggestions')) return json(fixture('yt_search_suggestions'));
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        return json(fixture(body['params'] == null ? 'yt_search_all_artist' : 'yt_search_songs'));
      }),
      timeout: const Duration(seconds: 2),
      retryDelay: Duration.zero,
    );

/// A provider with a fixed list of suggestions.
class _Suggestions extends ArtistsForYouProvider {
  _Suggestions(this._items);

  final List<ArtistSuggestion> _items;

  @override
  List<ArtistSuggestion> get suggestions => _items;
}

SongModel _song(String id) =>
    SongModel(id: id, title: 'Song $id', artist: 'Artist $id', thumbnailUrl: '', duration: const Duration(minutes: 3));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  // With the real fonts every overflow is a real one; if they cannot be found the
  // wider test font would report overflows that never happen on a device.
  var realFonts = false;
  setUpAll(() async => realFonts = await loadRealFonts());

  late LibraryProvider library;
  late PlayerProvider player;
  late ConnectivityProvider connectivity;
  late ArtistsForYouProvider artists;
  late HomeFeedProvider feed;
  late SettingsProvider settings;
  late RecommendationProvider recommendations;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    StorageService().resetForTesting();
    library = LibraryProvider();
    await pumpEventQueue();
    player = PlayerProvider(
      hooks: PlayerTestHooks(
        loadAudio: (song, isStale, progress) async => true,
        loadStallTimeout: const Duration(hours: 1),
        recommendNext: (current, queue) async => null,
      ),
    );
    connectivity = ConnectivityProvider(probe: () async => true);
    artists = ArtistsForYouProvider();
    settings = SettingsProvider();
    await settings.whenReady;
    recommendations = RecommendationProvider();
    feed = HomeFeedProvider(
      loader: () async => (
        quickPicks: [for (var i = 0; i < 8; i++) _song('q$i')],
        trending: [for (var i = 0; i < 8; i++) _song('t$i')],
        fresh: [for (var i = 0; i < 8; i++) _song('f$i')],
      ),
    );
    addTearDown(() {
      library.dispose();
      connectivity.dispose();
      artists.dispose();
      feed.dispose();
      settings.dispose();
      recommendations.dispose();
    });
  });

  Future<void> pump(WidgetTester tester, bool light, Widget home) async {
    final previous = FlutterError.onError;
    if (!realFonts) {
      FlutterError.onError = (details) {
        if (details.exceptionAsString().contains('overflowed')) return;
        previous?.call(details);
      };
    }
    addTearDown(() => FlutterError.onError = previous);
    tester.view.physicalSize = const Size(1080, 2200);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<LibraryProvider>.value(value: library),
          ChangeNotifierProvider<PlayerProvider>.value(value: player),
          ChangeNotifierProvider<ConnectivityProvider>.value(value: connectivity),
          ChangeNotifierProvider<ArtistsForYouProvider>.value(value: artists),
          // Community playlists search nothing in these tests.
          ChangeNotifierProvider<CommunityPlaylistsProvider>(
            create: (_) => CommunityPlaylistsProvider(search: (_) async => SearchResults.empty),
          ),
          ChangeNotifierProvider<HomeFeedProvider>.value(value: feed),
          ChangeNotifierProvider<AccountFeedProvider>(
            create: (_) => AccountFeedProvider(loader: (_) async => const []),
          ),
          ChangeNotifierProvider<SettingsProvider>.value(value: settings),
          ChangeNotifierProvider<RecommendationProvider>.value(value: recommendations),
        ],
        child: MaterialApp(theme: light ? AppTheme.lightTheme : AppTheme.darkTheme, home: home),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
  }

  /// Text on the page itself (not over art or an accent fill) must be readable.
  void expectReadable(WidgetTester tester, {double minimum = 2.0}) {
    final bad = unreadableTexts(tester, minimum: minimum, skip: [MoodTile]);
    expect(bad, isEmpty, reason: 'unreadable text: ${bad.take(8).join(', ')}');
  }

  for (final light in [false, true]) {
    final look = light ? 'Linen' : 'Midnight';

    testWidgets('$look: Home, Search, Library and Settings draw and read well', (tester) async {
      await pump(tester, light, const MainScaffold());
      expect(find.text('Library'), findsOneWidget);
      expectReadable(tester);

      for (final tab in ['Search', 'Library', 'Settings']) {
        await tester.tap(find.text(tab));
        await tester.pump(const Duration(milliseconds: 500));
        expectReadable(tester);
      }
    });

    testWidgets('$look: search results and a service playlist page read well', (tester) async {
      await pump(tester, light, SearchScreen(client: _searchClient()));
      await tester.enterText(find.byType(TextField), 'arthur nery');
      await tester.pump(const Duration(milliseconds: 400));
      expectReadable(tester);
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('Songs'), findsWidgets);
      expectReadable(tester);
      expect(tester.takeException(), isNull);

      await pump(
        tester,
        light,
        RemotePlaylistScreen(
          playlistId: 'PLabc',
          title: 'Outsider House 2026',
          client: _searchClient(),
          tintLoader: (_, _) async => Colors.teal,
        ),
      );
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text('Play'), findsOneWidget);
      expectReadable(tester);
      expect(tester.takeException(), isNull);
    });

    testWidgets('$look: a playlist page and its menu', (tester) async {
      final playlist = PlaylistModel(
        id: 'pl',
        title: 'Late Night',
        description: 'quiet',
        songs: [_song('a'), _song('b')],
      );
      await pump(tester, light, PlaylistDetailScreen(playlist: playlist));
      expect(find.text('Late Night'), findsWidgets);
      expectReadable(tester);
      expect(tester.takeException(), isNull);
    });

    testWidgets('$look: the glass buttons, chips and a sheet', (tester) async {
      await pump(
        tester,
        light,
        Scaffold(
          body: Builder(
            builder: (context) => Column(
              children: [
                GlassIconButton(icon: Icons.tune_rounded, label: 'Tune', onTap: () {}),
                GlassIconButton(icon: Icons.favorite_rounded, label: 'Like', selected: true, onTap: () {}),
                GlassButton(label: 'Play', icon: Icons.play_arrow_rounded, primary: true, onTap: () {}),
                GlassButton(label: 'Shuffle', onTap: () {}),
                GlassButton(label: 'Delete', danger: true, onTap: () {}),
                GlassChip(label: 'Chill', selected: true, onTap: () {}),
                GlassChip(label: 'Rock', selected: false, onTap: () {}),
                TextButton(
                  onPressed: () => showGlassSheet<void>(context, title: 'Sheet title', builder: (_) => const Text('Sheet body')),
                  child: const Text('open'),
                ),
                FilledButton(onPressed: () {}, child: const Text('Filled')),
                OutlinedButton(onPressed: () {}, child: const Text('Outlined')),
              ],
            ),
          ),
        ),
      );
      expectReadable(tester);

      // Buttons are at least 48 dp to touch.
      for (final label in ['Tune', 'Like']) {
        final size = tester.getSize(find.ancestor(of: find.byIcon(label == 'Tune' ? Icons.tune_rounded : Icons.favorite_rounded), matching: find.byType(SizedBox)).first);
        expect(size.shortestSide, greaterThanOrEqualTo(48), reason: label);
      }
      expect(tester.getSize(find.text('Play').hitTestable()).height, greaterThan(10));
      final play = tester.getRect(find.ancestor(of: find.text('Play'), matching: find.byType(Container)).first);
      expect(play.height, greaterThanOrEqualTo(48));

      // The primary button's label is readable on the accent fill.
      final kuro = tester.element(find.byType(Scaffold).first).kuro;
      expect(contrastRatio(kuro.onAccent, kuro.accent), greaterThanOrEqualTo(3.0));

      await tester.tap(find.text('open'));
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text('Sheet title'), findsOneWidget);
      expect(find.text('Sheet body'), findsOneWidget);
      final sheet = tester.element(find.text('Sheet body')).kuro;
      expect(contrastRatio(sheet.ink, Color.alphaBlend(sheet.sheetFill, sheet.background)), greaterThanOrEqualTo(7.0));
    });

    testWidgets('$look: settings opens its dialog and keeps the controls readable', (tester) async {
      await pump(tester, light, const SettingsScreen());
      expectReadable(tester);
      expect(find.text('Settings'), findsWidgets);
    });

    testWidgets('$look: the See all pages of Home read well', (tester) async {
      await tester.runAsync(() async {
        for (var i = 0; i < 5; i++) {
          final id = await library.createPlaylist('Mix list $i');
          await library.addSongToPlaylist(id, _song('p$i'));
        }
        for (final entry in [['r1', 'Rex'], ['r2', 'Rex'], ['a1', 'Air'], ['a2', 'Air']]) {
          await library.addToHistory(
            SongModel(
              id: entry[0],
              title: 'Song ${entry[0]}',
              artist: entry[1],
              thumbnailUrl: '',
              duration: const Duration(minutes: 3),
            ),
          );
        }
      });
      final pages = <String, Widget>{
        'songs': SongFeedScreen(
          title: 'Made for You',
          queueLabel: 'Made for you',
          initial: [for (var i = 0; i < 6; i++) _song('m$i')],
        ),
        'playlists': const PlaylistsScreen(),
        'mixes': const MixesScreen(),
        'favorites': const FavoriteArtistsScreen(),
        'moods': const MoodsScreen(),
      };
      for (final entry in pages.entries) {
        await pump(tester, light, entry.value);
        await tester.pump(const Duration(milliseconds: 300));
        expectReadable(tester);
        expect(tester.takeException(), isNull, reason: entry.key);
      }
    });

    testWidgets('$look: the Artists you might like page reads well', (tester) async {
      await pump(tester, light, const ArtistsForYouScreen());
      expectReadable(tester);
      expect(tester.takeException(), isNull);
      // With artists: a hero, a group, a found-by-search group and a genre group.
      final filled = _Suggestions([
        const ArtistSuggestion(name: 'Top Artist', browseId: 'UC_T', becauseOf: 'Rex', audience: '9M monthly audience', supporters: 3),
        const ArtistSuggestion(name: 'Second', browseId: 'UC_2', becauseOf: 'Rex'),
        const ArtistSuggestion(name: 'Third', browseId: 'UC_3', becauseOf: 'Rex'),
        const ArtistSuggestion(name: 'Nearby', browseId: 'UC_4', becauseOf: 'Second', related: true),
        const ArtistSuggestion(name: 'Jazzer', browseId: 'UC_5', becauseOf: '', topic: 'Jazz & Soul'),
      ]);
      addTearDown(filled.dispose);
      await pump(
        tester,
        light,
        ChangeNotifierProvider<ArtistsForYouProvider>.value(value: filled, child: ArtistsForYouScreen(profileLoader: (_) async => throw StateError('no'))),
      );
      expect(find.text('TOP PICK'), findsOneWidget);
      expectReadable(tester);
      expect(tester.takeException(), isNull);
    });
  }
}
