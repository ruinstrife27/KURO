// Screen readers. Every main screen is drawn with accessibility on, and every
// control that can be tapped must say what it does: a button with an icon and
// no words is silent to TalkBack.

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:kuro_music/models/listening_stats.dart';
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
import 'package:kuro_music/ui/screens/downloaded_songs_screen.dart';
import 'package:kuro_music/ui/screens/main_scaffold.dart';
import 'package:kuro_music/ui/screens/player_screen.dart';
import 'package:kuro_music/ui/screens/playlist_detail_screen.dart';
import 'package:kuro_music/ui/screens/profile_screen.dart';
import 'package:kuro_music/models/year_wrapped.dart';
import 'package:kuro_music/ui/profile/recap_screen.dart';
import 'package:kuro_music/ui/profile/wrapped_story_screen.dart';
import 'package:kuro_music/ui/screens/recently_played_screen.dart';
import 'package:kuro_music/ui/screens/settings_screen.dart';

import 'package:kuro_music/services/yt_account.dart';
import 'support/fake_account_cookies.dart';
import 'support/real_fonts.dart';

SongModel _song(String id) => SongModel(
  id: id,
  title: 'A Very Long Song Title That Goes On $id (Official Music Video)',
  artist: 'Some Artist With A Long Name, Another Artist',
  thumbnailUrl: '',
  duration: const Duration(minutes: 3, seconds: 45),
);

/// (width dp, height dp, density)
const sizes = <(double, double, double)>[(411, 890, 2.625)];
const scales = <double>[1.0];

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

  /// Things that can be tapped but have no words for a screen reader.
  Set<String> silent(WidgetTester tester) {
    final out = <String>{};
    void walk(SemanticsNode node) {
      if (node.isInvisible) return;
      final data = node.getSemanticsData();
      final tappable =
          data.hasAction(SemanticsAction.tap) ||
          data.hasAction(SemanticsAction.longPress);
      final words =
          data.label.trim().isNotEmpty ||
          data.value.trim().isNotEmpty ||
          data.hint.trim().isNotEmpty ||
          data.tooltip.trim().isNotEmpty;
      if (tappable && !words && !node.isMergedIntoParent) {
        var r = node.rect;
        for (var up = node.parent; up != null; up = up.parent) {
          final m = up.transform;
          if (m != null) r = MatrixUtils.transformRect(m, r);
        }
        out.add(
          'silent control ${r.width.round()}x${r.height.round()} '
          'at ${r.left.round()},${r.top.round()}',
        );
      }
      node.visitChildren((child) {
        walk(child);
        return true;
      });
    }

    final root = tester.binding.pipelineOwner.semanticsOwner?.rootSemanticsNode;
    if (root != null) walk(root);
    return out;
  }

  Future<void> check(
    WidgetTester tester,
    String name,
    Widget Function() build, {
    Future<void> Function(WidgetTester)? after,
  }) async {
    final handle = tester.ensureSemantics();
    await audit(
      tester,
      name,
      build,
      after: (t) async {
        if (after != null) await after(t);
        await t.pump(const Duration(milliseconds: 600));
        for (final problem in silent(t)) {
          findings.putIfAbsent(name, () => {}).add(problem);
          // ignore: avoid_print
          print('SILENT $name: $problem');
        }
      },
    );
    handle.dispose();
  }

  testWidgets('main tabs, with a song in the mini player', (tester) async {
    await tester.runAsync(seed);
    await tester.runAsync(() async {
      await player.playSong(
        _song('a'),
        newQueue: [_song('a'), _song('b')],
        label: 'Queue',
      );
      await pumpEventQueue(times: 30);
    });
    for (final tab in ['Home', 'Search', 'Library', 'Settings']) {
      await check(
        tester,
        'MainScaffold $tab',
        () => const MainScaffold(),
        after: (t) async {
          if (tab != 'Home') {
            await t.tap(find.text(tab).first);
            await t.pump(const Duration(milliseconds: 600));
          }
        },
      );
    }
  });

  testWidgets('pages', timeout: const Timeout(Duration(seconds: 120)), (
    tester,
  ) async {
    await tester.runAsync(seed);
    await check(tester, 'ProfileScreen', () => const ProfileScreen());
    await check(tester, 'SettingsScreen', () => const SettingsScreen());
    await check(tester, 'PlaylistsScreen', () => const PlaylistsScreen());
    await check(tester, 'EditHomeScreen', () => const EditHomeScreen());
    await check(tester, 'MoodsScreen', () => const MoodsScreen());
    await check(tester, 'MixesScreen', () => const MixesScreen());
    await check(
      tester,
      'FavoriteArtistsScreen',
      () => const FavoriteArtistsScreen(),
    );
    await check(
      tester,
      'DownloadedSongsScreen',
      () => const DownloadedSongsScreen(),
    );
    await check(
      tester,
      'PlaylistDetailScreen',
      () => PlaylistDetailScreen(
        playlist: PlaylistModel(
          id: 'pl',
          title: 'My music',
          songs: [for (var i = 0; i < 4; i++) _song('d$i')],
        ),
      ),
    );
    await check(
      tester,
      'RecentlyPlayedScreen',
      () => const RecentlyPlayedScreen(),
    );
    await check(
      tester,
      'RecapScreen',
      () => RecapScreen(
        recap:
            (ListeningStats()
                  ..recordPlay('Air', DateTime.now())
                  ..recordListened(
                    const Duration(minutes: 20),
                    DateTime.now(),
                    artist: 'Air',
                  ))
                .recap(DateTime.now()),
      ),
    );
    await check(
      tester,
      'WrappedStoryScreen',
      () => WrappedStoryScreen(
        autoAdvance: false,
        summary: YearWrappedSummary(
          year: 2026,
          minutes: 120,
          plays: 14,
          activeDays: 5,
          longestStreak: 3,
          topArtists: const [
            WrappedArtist(key: 'air', name: 'Air', seconds: 5400, plays: 10),
            WrappedArtist(key: 'rex', name: 'Rex', seconds: 1800, plays: 4),
          ],
          topSongs: [
            WrappedSong(song: _song('w1'), plays: 6),
          ],
        ),
      ),
    );
  });

  for (final look in ['cover', 'mesh']) {
    testWidgets(
      'player $look',
      timeout: const Timeout(Duration(seconds: 120)),
      (tester) async {
        SharedPreferences.setMockInitialValues({
          'kuro_smart_radio': false,
          'kuro_player_look': look,
        });
        StorageService().resetForTesting();
        settings = (await tester.runAsync(() async {
          final s = SettingsProvider();
          await s.whenReady;
          return s;
        }))!;
        await tester.runAsync(() async {
          final a = _song('a');
          await player.playSong(a, newQueue: [a, _song('b')], label: 'Queue');
          await pumpEventQueue(times: 30);
        });
        await check(tester, 'PlayerScreen $look', () => const PlayerScreen());
        await check(
          tester,
          'PlayerScreen $look (queue)',
          () => const PlayerScreen(),
          after: (t) async {
            await t.tap(find.bySemanticsLabel('Up next'));
            await t.pump(const Duration(milliseconds: 700));
          },
        );
        await check(
          tester,
          'PlayerScreen $look (lyrics)',
          () => const PlayerScreen(),
          after: (t) async {
            await t.tap(find.bySemanticsLabel('Lyrics'));
            await t.pump(const Duration(milliseconds: 700));
          },
        );
        player.setSleepTimer(null);
      },
    );
  }
}
