// Home: the "On repeat" picks (most played and recent songs, downloads
// offline) and Edit Home (the sections in the listener's order, some hidden).

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kuro_music/models/search_results.dart';
import 'package:kuro_music/models/song_model.dart';
import 'package:kuro_music/providers/account_feed_provider.dart';
import 'package:kuro_music/providers/artists_for_you_provider.dart';
import 'package:kuro_music/providers/community_playlists_provider.dart';
import 'package:kuro_music/providers/connectivity_provider.dart';
import 'package:kuro_music/providers/home_feed_provider.dart';
import 'package:kuro_music/providers/library_provider.dart';
import 'package:kuro_music/providers/player_provider.dart';
import 'package:kuro_music/services/artist_discovery_service.dart';
import 'package:kuro_music/services/home_layout.dart';
import 'package:kuro_music/services/quick_picks_rules.dart';
import 'package:kuro_music/services/storage_service.dart';
import 'package:kuro_music/theme/app_theme.dart';
import 'package:kuro_music/ui/home/edit_home_screen.dart';
import 'package:kuro_music/ui/screens/home_screen.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

SongModel _song(String id) => SongModel(
  id: id,
  title: 'Song $id',
  artist: 'Artist',
  thumbnailUrl: '',
  duration: const Duration(minutes: 3),
);

List<SongModel> _songs(String ids) => [for (final c in ids.split('')) _song(c)];

List<String> _ids(List<SongModel> songs) => [for (final s in songs) s.id];

void main() {
  group('QuickPicksRules', () {
    test('most played and recent take turns, each song once', () {
      final picks = QuickPicksRules.pick(
        mostPlayed: _songs('abcd'),
        recent: _songs('xaye'),
      );
      expect(_ids(picks), ['a', 'x', 'b', 'c', 'y', 'd']);
    });

    test('leaves out the song the resume card shows', () {
      final picks = QuickPicksRules.pick(
        mostPlayed: _songs('abc'),
        recent: _songs('defg'),
        leaveOut: 'a',
      );
      expect(_ids(picks), ['d', 'b', 'e', 'c', 'f', 'g']);
    });

    test('too few songs (a new install) gives nothing', () {
      expect(
        QuickPicksRules.pick(mostPlayed: _songs('a'), recent: _songs('ab')),
        isEmpty,
      );
    });

    test('offline only downloaded songs, topped up with downloads', () {
      final picks = QuickPicksRules.pick(
        mostPlayed: _songs('abc'),
        recent: _songs('def'),
        downloaded: {'b', 'e', 'p', 'q', 'r', 's', 't'},
        fill: _songs('pbqrst'),
      );
      expect(_ids(picks), ['b', 'e', 'p', 'q', 'r', 's']);
    });

    test('offline with too few downloads gives nothing', () {
      expect(
        QuickPicksRules.pick(
          mostPlayed: _songs('abc'),
          recent: _songs('def'),
          downloaded: {'a', 'z'},
          fill: _songs('z'),
        ),
        isEmpty,
      );
    });
  });

  group('HomeLayout', () {
    test('the usual layout is every section, in the usual order', () {
      final layout = HomeLayout.standard;
      expect(layout.order, HomeSection.values);
      expect(layout.visible, HomeSection.values);
      expect(layout.isStandard, isTrue);
    });

    test('moves and hides sections', () {
      final layout = HomeLayout.standard
          .moved(HomeSection.fresh, 0)
          .toggled(HomeSection.moods);
      expect(layout.order.first, HomeSection.fresh);
      expect(layout.order.length, HomeSection.values.length);
      expect(layout.visible, isNot(contains(HomeSection.moods)));
      expect(layout.isStandard, isFalse);
      expect(
        layout.toggled(HomeSection.moods).visible,
        contains(HomeSection.moods),
      );
    });

    test('goes to a map and back', () {
      final layout = HomeLayout.standard
          .moved(HomeSection.trending, 1)
          .toggled(HomeSection.community);
      expect(HomeLayout.fromMap(layout.toMap()), layout);
    });

    test(
      'a saved order without a newer section puts it in its usual place',
      () {
        // Saved by a version that had no Quick picks or Fresh finds, with
        // Trending moved to the front and an unknown name.
        final layout = HomeLayout.fromMap({
          'order': [
            'trending',
            'keepListening',
            'account',
            'nope',
            'mixes',
            'favoriteArtists',
            'artistsForYou',
            'madeForYou',
            'playlists',
            'community',
            'moods',
          ],
          'hidden': ['mixes', 'gone'],
        });
        expect(layout.order.take(2), [
          HomeSection.quickPicks,
          HomeSection.trending,
        ]);
        expect(layout.order.last, HomeSection.fresh);
        expect(layout.hidden, {HomeSection.mixes});
        expect(layout.order.toSet().length, HomeSection.values.length);
      },
    );
  });

  group('on screen', () {
    late LibraryProvider library;
    late PlayerProvider player;
    late ConnectivityProvider connectivity;
    late ArtistsForYouProvider artists;
    late HomeFeedProvider feed;
    late AccountFeedProvider accountFeed;

    setUp(() async {
      SharedPreferences.setMockInitialValues({'kuro_smart_radio': false});
      StorageService().resetForTesting();
      await HomeLayoutStore.shared.load();
      library = LibraryProvider();
      await pumpEventQueue(times: 40);
      player = PlayerProvider(
        hooks: PlayerTestHooks(
          loadAudio: (s, i, p) async => true,
          loadStallTimeout: const Duration(hours: 1),
        ),
      );
      connectivity = ConnectivityProvider(probe: () async => true);
      artists = ArtistsForYouProvider(
        service: ArtistDiscoveryService(priority: const []),
      );
      accountFeed = AccountFeedProvider(loader: (_) async => const []);
      feed = HomeFeedProvider(
        loader: () async => (
          quickPicks: [_song('m1')],
          trending: [_song('t1')],
          fresh: [_song('f1')],
        ),
      );
    });

    tearDown(() async {
      player.dispose();
      library.dispose();
      connectivity.dispose();
      artists.dispose();
      feed.dispose();
      accountFeed.dispose();
      // The store is shared by the app; leave it as a new install has it.
      await HomeLayoutStore.shared.set(HomeLayout.standard);
    });

    Future<void> pumpHome(WidgetTester tester, {bool light = false}) async {
      tester.view.physicalSize = const Size(1000, 6000);
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.reset);
      await tester.runAsync(() => feed.load());
      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<LibraryProvider>.value(value: library),
            ChangeNotifierProvider<PlayerProvider>.value(value: player),
            ChangeNotifierProvider<ConnectivityProvider>.value(
              value: connectivity,
            ),
            ChangeNotifierProvider<ArtistsForYouProvider>.value(value: artists),
            ChangeNotifierProvider<CommunityPlaylistsProvider>(
              create: (_) => CommunityPlaylistsProvider(
                search: (_) async => SearchResults.empty,
              ),
            ),
            ChangeNotifierProvider<HomeFeedProvider>.value(value: feed),
            ChangeNotifierProvider<AccountFeedProvider>.value(
              value: accountFeed,
            ),
          ],
          child: MaterialApp(
            theme: light ? AppTheme.lightTheme : AppTheme.darkTheme,
            home: const HomeScreen(),
          ),
        ),
      );
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    double top(WidgetTester tester, String text) =>
        tester.getTopLeft(find.text(text)).dy;

    for (final light in [false, true]) {
      testWidgets(
        '${light ? 'Linen' : 'Midnight'}: On repeat shows six songs, and a tap plays them as the queue',
        (tester) async {
          await tester.runAsync(() async {
            for (final id in ['h1', 'h2', 'h3', 'h4', 'h5', 'h6', 'h7']) {
              await library.addToHistory(_song(id));
            }
          });
          await pumpHome(tester, light: light);

          expect(find.text('On repeat'), findsOneWidget);
          expect(find.byKey(const ValueKey('quick_pick_h7')), findsOneWidget);
          expect(
            find.byWidgetPredicate(
              (w) =>
                  w.key is ValueKey<String> &&
                  (w.key! as ValueKey<String>).value.startsWith('quick_pick_'),
            ),
            findsNWidgets(QuickPicksRules.count),
          );
          // Above the rest of Home.
          expect(
            top(tester, 'On repeat'),
            lessThan(top(tester, 'Made for You')),
          );

          await tester.tap(find.byKey(const ValueKey('quick_pick_h6')));
          await tester.pump(const Duration(milliseconds: 300));
          expect(player.currentSong?.id, 'h6');
          expect(player.queue.length, QuickPicksRules.count);
          // Playing one does not reshuffle the grid.
          await tester.runAsync(() => library.addToHistory(_song('h6')));
          await tester.pump(const Duration(milliseconds: 300));
          expect(find.byKey(const ValueKey('quick_pick_h6')), findsOneWidget);
          expect(tester.takeException(), isNull);
        },
      );
    }

    testWidgets('a new install has no On repeat', (tester) async {
      await pumpHome(tester);
      expect(find.text('On repeat'), findsNothing);
      expect(find.text('Made for You'), findsOneWidget);
    });

    testWidgets('Home follows the saved order and leaves hidden ones out', (
      tester,
    ) async {
      await tester.runAsync(
        () => HomeLayoutStore.shared.set(
          HomeLayout.standard
              .moved(HomeSection.fresh, 0)
              .toggled(HomeSection.moods),
        ),
      );
      await pumpHome(tester);

      expect(find.text('Moods & Moments'), findsNothing);
      expect(top(tester, 'Fresh Finds'), lessThan(top(tester, 'Made for You')));
      expect(
        top(tester, 'Made for You'),
        lessThan(top(tester, 'Trending Now')),
      );
    });

    testWidgets('Edit Home hides a section, and Reset brings it back', (
      tester,
    ) async {
      await pumpHome(tester);
      await tester.tap(find.byTooltip('Edit Home'));
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(find.byType(EditHomeScreen), findsOneWidget);
      expect(find.text('Reset to the usual order'), findsNothing);

      final moods = find.descendant(
        of: find.byKey(const ValueKey('edit_home_moods')),
        matching: find.byType(Switch),
      );
      await tester.tap(moods);
      await tester.pump(const Duration(milliseconds: 300));
      expect(HomeLayoutStore.shared.layout.hidden, {HomeSection.moods});
      final saved = await tester.runAsync(
        () => StorageService().loadHomeLayout(),
      );
      expect(saved!.hidden, {HomeSection.moods});
      expect(find.text('Reset to the usual order'), findsOneWidget);

      await tester.tap(find.text('Reset to the usual order'));
      await tester.pump(const Duration(milliseconds: 300));
      expect(HomeLayoutStore.shared.layout.isStandard, isTrue);

      await tester.pageBack();
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(find.text('Moods & Moments'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
