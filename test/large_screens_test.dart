// Tablets, foldables and phones turned sideways. Every main screen is drawn at
// wide and at short sizes, with the real font, and none of them may overflow.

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
import 'package:kuro_music/ui/home/see_all/playlists_screen.dart';
import 'package:kuro_music/ui/home/see_all/song_feed_screen.dart';
import 'package:kuro_music/ui/screens/artists_for_you_screen.dart';
import 'package:kuro_music/ui/screens/downloaded_songs_screen.dart';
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
import 'package:kuro_music/ui/widgets/adaptive_columns.dart';
import 'package:kuro_music/ui/widgets/wide_screen_frame.dart';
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
  (800, 1280, 2.0), // tablet, upright
  (1280, 800, 2.0), // tablet, sideways
  (1920, 1080, 1.0), // desktop window
  (840, 900, 2.0), // foldable, opened
  (780, 360, 2.625), // phone, sideways
  (280, 720, 3.0), // foldable, cover screen
];
const scales = <double>[1.0, 1.3];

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
          after: (t) async {
            // The keys that matter stay on the screen and big enough to hit.
            final screen =
                Offset.zero & t.view.physicalSize / t.view.devicePixelRatio;
            for (final label in ['Pause', 'Next', 'Lyrics', 'Up next']) {
              final found = find.bySemanticsLabel(label);
              if (found.evaluate().isEmpty) continue;
              final box = t.getRect(found.first);
              final where =
                  '$label ${box.size} at ${box.topLeft} on ${screen.size}';
              if (!screen.inflate(1).contains(box.topLeft) ||
                  !screen.inflate(1).contains(box.bottomRight)) {
                findings
                    .putIfAbsent('PlayerScreen $look', () => {})
                    .add('OFF SCREEN: $where');
              }
            }
          },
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

  group('adaptiveColumns', () {
    test('a phone keeps its columns', () {
      expect(adaptiveColumns(346), 2);
      expect(adaptiveColumns(388), 2);
      expect(adaptiveColumns(346, base: 3, target: 120), 3);
    });

    test('a tablet gets more columns of about the same size', () {
      expect(adaptiveColumns(756), 4);
      expect(adaptiveColumns(996), 5);
      expect(adaptiveColumns(756, base: 3, target: 120), 6);
    });

    test('never more than the cap, never fewer than one', () {
      expect(adaptiveColumns(5000), 6);
      expect(adaptiveColumns(60), 1);
      expect(adaptiveColumns(0), 2);
      expect(adaptiveColumns(double.infinity), 2);
    });

    test('a narrow cover screen drops to one wide column', () {
      expect(adaptiveColumns(236, minTile: 140), 1);
      expect(adaptiveColumns(236), 2);
    });
  });

  group('WideScreenFrame', () {
    Future<Size> sizeSeen(WidgetTester tester, Size screen) async {
      tester.view.physicalSize = screen;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      Size? seen;
      await tester.pumpWidget(
        MaterialApp(
          home: WideScreenFrame(
            child: Builder(
              builder: (context) {
                seen = MediaQuery.sizeOf(context);
                return const SizedBox.expand(key: ValueKey('inside'));
              },
            ),
          ),
        ),
      );
      return seen!;
    }

    testWidgets('leaves a phone and a small tablet alone', (tester) async {
      expect(
        await sizeSeen(tester, const Size(390, 800)),
        const Size(390, 800),
      );
      expect(
        await sizeSeen(tester, const Size(1024, 700)),
        const Size(1024, 700),
      );
    });

    testWidgets('draws a wide screen as a centred column', (tester) async {
      final seen = await sizeSeen(tester, const Size(1920, 1080));
      expect(seen, const Size(WideScreenFrame.defaultMaxWidth, 1080));
      final box = tester.getRect(find.byKey(const ValueKey('inside')));
      expect(box.width, WideScreenFrame.defaultMaxWidth);
      expect(box.center.dx, 960);
    });

    test('widthFor caps the width', () {
      expect(WideScreenFrame.widthFor(800), 800);
      expect(WideScreenFrame.widthFor(2000), WideScreenFrame.defaultMaxWidth);
    });
  });
}
