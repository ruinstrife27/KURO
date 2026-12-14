// Small phones and big text. Every main screen is drawn at narrow widths and at
// the largest text size the app follows, with the real font, and none of them may
// overflow. A phone with a 320 dp wide screen, or a font size set high in the
// system settings, is what made rows and cards run out of their boxes.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:kuro_music/models/artist_suggestion.dart';
import 'package:kuro_music/models/playlist_model.dart';
import 'package:kuro_music/models/search_results.dart';
import 'package:kuro_music/models/song_model.dart';
import 'package:kuro_music/providers/account_feed_provider.dart';
import 'package:kuro_music/providers/artists_for_you_provider.dart';
import 'package:kuro_music/providers/community_playlists_provider.dart';
import 'package:kuro_music/providers/connectivity_provider.dart';
import 'package:kuro_music/providers/home_feed_provider.dart';
import 'package:kuro_music/providers/library_provider.dart';
import 'package:kuro_music/providers/player_provider.dart';
import 'package:kuro_music/providers/profile_provider.dart';
import 'package:kuro_music/providers/recommendation_provider.dart';
import 'package:kuro_music/providers/settings_provider.dart';
import 'package:kuro_music/services/storage_service.dart';
import 'package:kuro_music/theme/app_theme.dart';
import 'package:kuro_music/ui/home/see_all/favorite_artists_screen.dart';
import 'package:kuro_music/ui/home/see_all/mixes_screen.dart';
import 'package:kuro_music/ui/home/see_all/moods_screen.dart';
import 'package:kuro_music/ui/home/edit_home_screen.dart';
import 'package:kuro_music/ui/home/see_all/playlists_screen.dart';
import 'package:kuro_music/ui/home/see_all/song_feed_screen.dart';
import 'package:kuro_music/ui/screens/artists_for_you_screen.dart';
import 'package:kuro_music/ui/screens/downloaded_songs_screen.dart';
import 'package:kuro_music/ui/screens/library_screen.dart';
import 'package:kuro_music/services/library_sort.dart';
import 'package:kuro_music/ui/screens/main_scaffold.dart';
import 'package:kuro_music/ui/screens/player_screen.dart';
import 'package:kuro_music/ui/screens/playlist_detail_screen.dart';
import 'package:kuro_music/ui/screens/playlist_storage_screen.dart';
import 'package:kuro_music/ui/screens/profile_screen.dart';
import 'package:kuro_music/ui/screens/recently_played_screen.dart';
import 'package:kuro_music/ui/screens/settings_screen.dart';

import 'package:kuro_music/services/yt_account.dart';
import 'package:kuro_music/ui/home/home_track_carousel.dart';
import 'package:kuro_music/ui/widgets/song_tile.dart';
import 'support/fake_account_cookies.dart';
import 'package:kuro_music/ui/widgets/text_fit.dart';
import 'support/real_fonts.dart';

SongModel _song(String id) => SongModel(
  id: id,
  title: 'A Very Long Song Title That Goes On $id (Official Music Video)',
  artist: 'Some Artist With A Long Name, Another Artist',
  thumbnailUrl: '',
  duration: const Duration(minutes: 3, seconds: 45),
);

class _Suggestions extends ArtistsForYouProvider {
  _Suggestions(this._items);
  final List<ArtistSuggestion> _items;
  @override
  List<ArtistSuggestion> get suggestions => _items;
}

/// (width dp, height dp, density)
const sizes = <(double, double, double)>[
  (320, 640, 2.0),
  (360, 720, 2.0),
  (411, 890, 2.625),
];
const scales = <double>[1.0, 1.3, 1.5];

final findings = <String, Set<String>>{};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async => await loadRealFonts());

  late LibraryProvider library;
  late PlayerProvider player;
  late SettingsProvider settings;

  setUp(() async {
    SharedPreferences.setMockInitialValues({
      'kuro_smart_radio': false,
      'kuro_player_look_banner': true,
    });
    StorageService().resetForTesting();
    library = LibraryProvider();
    await pumpEventQueue();
    player = PlayerProvider(
      hooks: PlayerTestHooks(
        loadAudio: (s, i, p) async => true,
        loadStallTimeout: const Duration(hours: 1),
        recommendNext: (c, q) async => null,
      ),
    );
    settings = SettingsProvider();
    await settings.whenReady;
  });

  Future<void> audit(
    WidgetTester tester,
    String name,
    Widget Function() build, {
    Future<void> Function(WidgetTester)? after,
    bool light = false,
    List<double>? onlyScales,
  }) async {
    final previous = FlutterError.onError;
    String current = '';
    FlutterError.onError = (details) {
      final text = details.toString();
      final msg = details.exceptionAsString();
      final where = RegExp(r'(file:///\S+?\.dart):(\d+)')
          .allMatches(text)
          .map((m) => '${m.group(1)!.split('/').last}:${m.group(2)}')
          .toSet()
          .take(3)
          .join(' ');
      final kind = msg.contains('overflowed')
          ? msg.split('\n').first.replaceAll('A RenderFlex ', '')
          : 'OTHER: ${msg.split('\n').first}';
      findings.putIfAbsent(name, () => {}).add('$current -> $kind [$where]');
    };
    addTearDown(() => FlutterError.onError = previous);
    for (final (w, h, dpr) in sizes) {
      for (final s in onlyScales ?? scales) {
        current = '${w.toInt()}x${h.toInt()} x$s';
        tester.view.physicalSize = Size(w * dpr, h * dpr);
        tester.view.devicePixelRatio = dpr;
        tester.platformDispatcher.textScaleFactorTestValue = s;
        await tester.pumpWidget(
          MultiProvider(
            providers: [
              ChangeNotifierProvider<LibraryProvider>.value(value: library),
              ChangeNotifierProvider<PlayerProvider>.value(value: player),
              ChangeNotifierProvider<ConnectivityProvider>(
                create: (_) => ConnectivityProvider(probe: () async => true),
              ),
              ChangeNotifierProvider<ArtistsForYouProvider>(
                create: (_) => ArtistsForYouProvider(),
              ),
              ChangeNotifierProvider<CommunityPlaylistsProvider>(
                create: (_) => CommunityPlaylistsProvider(
                  search: (_) async => SearchResults.empty,
                ),
              ),
              ChangeNotifierProvider<HomeFeedProvider>(
                create: (_) => HomeFeedProvider(
                  loader: () async => (
                    quickPicks: [for (var i = 0; i < 8; i++) _song('q$i')],
                    trending: [for (var i = 0; i < 8; i++) _song('t$i')],
                    fresh: [for (var i = 0; i < 8; i++) _song('f$i')],
                  ),
                ),
              ),
              ChangeNotifierProvider<AccountFeedProvider>(
                create: (_) =>
                    AccountFeedProvider(loader: (_) async => const []),
              ),
              ChangeNotifierProvider<SettingsProvider>.value(value: settings),
              ChangeNotifierProvider<RecommendationProvider>(
                create: (_) => RecommendationProvider(),
              ),
              ChangeNotifierProvider<YtAccountProvider>(
                create: (_) => YtAccountProvider(cookies: FakeAccountCookies()),
              ),
              ChangeNotifierProvider<ProfileProvider>(
                create: (_) => ProfileProvider(),
              ),
            ],
            child: MaterialApp(
              theme: light ? AppTheme.lightTheme : AppTheme.darkTheme,
              home: build(),
            ),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 600));
        if (after != null) await after(tester);
        await tester.pumpWidget(const SizedBox());
        await tester.pump(const Duration(milliseconds: 100));
      }
    }
    tester.platformDispatcher.clearTextScaleFactorTestValue();
    tester.view.reset();
    FlutterError.onError = previous;
    expect(findings[name] ?? <String>{}, isEmpty, reason: name);
  }

  Future<void> seed() async {
    for (var i = 0; i < 3; i++) {
      final id = await library.createPlaylist(
        'Playlist number $i with a long name',
      );
      for (var j = 0; j < 6; j++) {
        await library.addSongToPlaylist(id, _song('p$i$j'));
      }
    }
    for (var j = 0; j < 8; j++) {
      await library.addToHistory(_song('h$j'));
      await library.toggleFavorite(_song('f$j'));
    }
  }

  Future<void> tabs(WidgetTester tester) async {
    for (final tab in ['Search', 'Library', 'Settings']) {
      await tester.tap(find.text(tab));
      await tester.pump(const Duration(milliseconds: 600));
    }
  }

  testWidgets('song tile and carousel', (tester) async {
    await audit(
      tester,
      'SongTile plain',
      () => Scaffold(
        body: Column(children: [SongTile(song: _song('t1'))]),
      ),
    );
    await audit(
      tester,
      'SongTile add+download',
      () => Scaffold(
        body: Column(
          children: [
            SongTile(song: _song('t2'), showAdd: true, showDownload: true),
          ],
        ),
      ),
    );
    await audit(
      tester,
      'HomeTrackCarousel',
      () => Scaffold(
        body: Column(
          children: [
            HomeTrackCarousel(
              songs: [for (var i = 0; i < 4; i++) _song('c$i')],
              queueLabel: 'x',
            ),
          ],
        ),
      ),
    );
  });
  testWidgets('main tabs', (tester) async {
    await tester.runAsync(seed);
    await audit(
      tester,
      'MainScaffold tabs',
      () => const MainScaffold(),
      after: tabs,
    );
  });
  testWidgets('library grid, sort rows and the selection bar', (tester) async {
    await tester.runAsync(seed);
    await tester.runAsync(
      () => StorageService().saveLibraryView(
        const LibraryView(playlistGrid: true),
      ),
    );
    await tester.runAsync(
      () => library.togglePin(library.playlists.first.id),
    );
    for (final light in [false, true]) {
      await audit(
        tester,
        'Library grid ${light ? 'Linen' : 'Midnight'}',
        () => const LibraryScreen(),
        light: light,
      );
      await audit(
        tester,
        'Library choosing ${light ? 'Linen' : 'Midnight'}',
        () => const LibraryScreen(),
        light: light,
        after: (t) async {
          await t.tap(find.text('Favorites'));
          await t.pump(const Duration(milliseconds: 300));
          // Press the title: on a narrow row the middle is a button.
          await t.longPress(
            find
                .descendant(
                  of: find.byType(SongTile).first,
                  matching: find.byType(Text),
                )
                .first,
          );
          await t.pump(const Duration(milliseconds: 300));
          // No expect here: the audit is holding FlutterError.onError.
          if (find.text('1 song chosen').evaluate().isEmpty) {
            findings
                .putIfAbsent(
                  'Library choosing ${light ? 'Linen' : 'Midnight'}',
                  () => {},
                )
                .add('no selection bar');
          }
        },
      );
    }
  });
  testWidgets('playlist detail', (tester) async {
    final pl = PlaylistModel(
      id: 'pl',
      title: 'My music with a long name',
      description: 'quiet',
      songs: [for (var i = 0; i < 8; i++) _song('d$i')],
    );
    await audit(
      tester,
      'PlaylistDetailScreen',
      () => PlaylistDetailScreen(playlist: pl),
    );
  });
  testWidgets('see all pages', (tester) async {
    await tester.runAsync(seed);
    await audit(
      tester,
      'SongFeedScreen',
      () => SongFeedScreen(
        title: 'Made for You',
        queueLabel: 'x',
        initial: [for (var i = 0; i < 8; i++) _song('m$i')],
      ),
    );
    await audit(tester, 'PlaylistsScreen', () => const PlaylistsScreen());
    await audit(tester, 'EditHomeScreen', () => const EditHomeScreen());
    await audit(tester, 'MixesScreen', () => const MixesScreen());
    await audit(
      tester,
      'FavoriteArtistsScreen',
      () => const FavoriteArtistsScreen(),
    );
    await audit(tester, 'MoodsScreen', () => const MoodsScreen());
  });
  testWidgets('artists page', (tester) async {
    final filled = _Suggestions([
      const ArtistSuggestion(
        name: 'Top Artist With A Long Name',
        browseId: 'UC_T',
        becauseOf: 'Rex',
        audience: '9M monthly audience',
        supporters: 3,
      ),
      const ArtistSuggestion(
        name: 'Second',
        browseId: 'UC_2',
        becauseOf: 'Rex',
      ),
      const ArtistSuggestion(name: 'Third', browseId: 'UC_3', becauseOf: 'Rex'),
      const ArtistSuggestion(
        name: 'Nearby',
        browseId: 'UC_4',
        becauseOf: 'Second',
        related: true,
      ),
      const ArtistSuggestion(
        name: 'Jazzer',
        browseId: 'UC_5',
        becauseOf: '',
        topic: 'Jazz & Soul',
      ),
    ]);
    await audit(
      tester,
      'ArtistsForYouScreen',
      () => ChangeNotifierProvider<ArtistsForYouProvider>.value(
        value: filled,
        child: ArtistsForYouScreen(
          profileLoader: (_) async => throw StateError('no'),
        ),
      ),
    );
  });
  for (final entry in <String, Widget Function()>{
    'SettingsScreen': () => const SettingsScreen(),
    'RecentlyPlayedScreen': () => const RecentlyPlayedScreen(),
    'DownloadedSongsScreen': () => const DownloadedSongsScreen(),
    'PlaylistStorageScreen': () => PlaylistStorageScreen(
      sizes: () async => {'Playlist number 0 with a long name': 5000000},
      capMB: 500,
    ),
    'ProfileScreen': () => const ProfileScreen(),
  }.entries) {
    testWidgets(
      'page ${entry.key}',
      timeout: const Timeout(Duration(seconds: 90)),
      (tester) async {
        await tester.runAsync(seed);
        await audit(
          tester,
          entry.key,
          entry.value,
          onlyScales: const [1.0, 1.5],
          after: (t) => t.pump(const Duration(seconds: 6)),
        );
      },
    );
  }
  for (final look in ['cover', 'mesh']) {
    testWidgets(
      'player $look',
      timeout: const Timeout(Duration(seconds: 120)),
      (tester) async {
        SharedPreferences.setMockInitialValues({
          'kuro_smart_radio': false,
          'kuro_player_look': look,
          'kuro_player_look_banner': true,
        });
        StorageService().resetForTesting();
        settings = (await tester.runAsync(() async {
          final s = SettingsProvider();
          await s.whenReady;
          return s;
        }))!;
        await tester.runAsync(() async {
          final a = _song('a');
          await player.playSong(
            a,
            newQueue: [a, _song('b'), _song('c')],
            label: 'A fairly long label for the queue',
          );
          await pumpEventQueue(times: 30);
        });
        await audit(
          tester,
          'PlayerScreen $look',
          () => const PlayerScreen(),
          onlyScales: const [1.0, 1.3, 1.5],
        );
        await audit(
          tester,
          'PlayerScreen $look (queue face)',
          () => const PlayerScreen(),
          onlyScales: const [1.0, 1.3, 1.5],
          after: (t) async {
            await t.tap(find.bySemanticsLabel('Up next'));
            await t.pump(const Duration(milliseconds: 700));
          },
        );
        await audit(
          tester,
          'PlayerScreen $look (lyrics face)',
          () => const PlayerScreen(),
          onlyScales: const [1.0, 1.3, 1.5],
          after: (t) async {
            await t.tap(find.bySemanticsLabel('Lyrics'));
            await t.pump(const Duration(milliseconds: 700));
          },
        );
        player.setSleepTimer(null);
      },
    );
  }

  testWidgets('a row of cards grows with the text size', (tester) async {
    Future<double> measure(double scale) async {
      double? height;
      await tester.pumpWidget(
        MediaQuery(
          data: MediaQueryData(textScaler: TextScaler.linear(scale)),
          child: Builder(
            builder: (context) {
              height = scaledRowHeight(context, 214, text: 29);
              return const SizedBox();
            },
          ),
        ),
      );
      return height!;
    }

    final normal = await measure(1.0);
    final big = await measure(1.5);
    expect(
      normal,
      closeTo(218, 0.01),
      reason: 'a little room at the normal size',
    );
    expect(big, greaterThan(normal + 15), reason: 'the extra lines get room');
  });
}
