// The navigation: where the dock's capsules are at every point of the fold, when
// scrolling folds and opens it, and the app frame that hosts it.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:kuro_music/providers/account_feed_provider.dart';
import 'package:kuro_music/providers/community_playlists_provider.dart';
import 'package:kuro_music/models/search_results.dart';
import 'package:kuro_music/models/song_model.dart';
import 'package:kuro_music/providers/artists_for_you_provider.dart';
import 'package:kuro_music/providers/connectivity_provider.dart';
import 'package:kuro_music/providers/home_feed_provider.dart';
import 'package:kuro_music/providers/library_provider.dart';
import 'package:kuro_music/providers/player_provider.dart';
import 'package:kuro_music/providers/recommendation_provider.dart';
import 'package:kuro_music/providers/settings_provider.dart';
import 'package:kuro_music/services/storage_service.dart';
import 'package:kuro_music/theme/app_theme.dart';
import 'package:kuro_music/theme/kuro_motion.dart';
import 'package:kuro_music/ui/nav/dock_fold_rules.dart';
import 'package:kuro_music/ui/nav/dock_geometry.dart';
import 'package:kuro_music/ui/nav/kuro_dock.dart';
import 'package:kuro_music/ui/screens/home_screen.dart';
import 'package:kuro_music/ui/screens/main_scaffold.dart';

SongModel _song(String id) =>
    SongModel(id: id, title: 'Song $id', artist: 'Artist', thumbnailUrl: '', duration: const Duration(minutes: 3));

DockLayout _at(double fold, {double width = 360, bool mini = true, double tab = 58, double miniHeight = 60}) =>
    DockGeometry.compute(width: width, fold: fold, tabHeight: tab, miniHeight: miniHeight, hasMini: mini);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('dock geometry', () {
    test('open: the mini player sits above the tab capsule, both centred', () {
      final l = _at(0);
      expect(l.tab.width, DockGeometry.tabWidth(360));
      expect(l.tab.height, 58);
      expect(l.mini!.bottom + DockGeometry.gap, closeTo(l.tab.top, 1e-9));
      expect(l.height, 60 + DockGeometry.gap + 58);
      expect(l.tab.center.dx, closeTo(180, 1e-9));
      expect(l.mini!.center.dx, closeTo(180, 1e-9));
    });

    test('folded: the tab capsule is a circle at the left and the mini player is beside it', () {
      final l = _at(1);
      expect(l.tab.width, 58);
      expect(l.tab.height, 58);
      expect(l.height, 58);
      expect(l.tab.left, closeTo((360 - DockGeometry.miniWidth(360)) / 2, 1e-9));
      expect(l.mini!.left, closeTo(l.tab.right + DockGeometry.foldedGap, 1e-9));
      expect(l.mini!.right, closeTo((360 + DockGeometry.miniWidth(360)) / 2, 1e-9));
      expect(l.mini!.height, DockGeometry.foldedMiniHeight);
      expect(l.mini!.center.dy, closeTo(l.tab.center.dy, 1e-9), reason: 'the same row');
    });

    test('without a song the dock is only the tab capsule', () {
      for (final f in [0.0, 0.5, 1.0]) {
        final l = _at(f, mini: false);
        expect(l.mini, isNull);
        expect(l.height, 58);
        expect(l.tab.top, 0);
      }
    });

    test('the mini player slides sideways before it drops', () {
      // Part-way through, it has mostly moved across but is still high.
      final l = _at(0.3);
      final openMini = _at(0).mini!;
      final foldedMini = _at(1).mini!;
      final across = (l.mini!.left - openMini.left) / (foldedMini.left - openMini.left);
      expect(across, greaterThan(0.6));
      expect(l.mini!.top, lessThan(2), reason: 'not yet dropping');
      expect(l.height, greaterThan(100));
    });

    test('the tab capsule has finished folding before the end', () {
      final l = _at(0.8);
      expect(l.tab.width, closeTo(58, 1.5));
    });

    test('while folding, the dock never leaves the screen and the capsules stay inside it', () {
      for (var i = 0; i <= 100; i++) {
        final f = i / 100;
        final l = _at(f);
        expect(l.tab.left, greaterThanOrEqualTo(0));
        expect(l.tab.right, lessThanOrEqualTo(360 + 4));
        expect(l.mini!.left, greaterThanOrEqualTo(0));
        expect(l.mini!.right, lessThanOrEqualTo(360));
        expect(l.tab.bottom, closeTo(l.height, 1e-9), reason: 'the tab row stays on the bottom edge');
        expect(l.mini!.top, greaterThanOrEqualTo(0));
      }
    });

    test('height only ever shrinks as it folds', () {
      var last = double.infinity;
      for (var i = 0; i <= 100; i++) {
        final h = _at(i / 100).height;
        expect(h, lessThanOrEqualTo(last + 1e-9));
        last = h;
      }
    });

    test('wide screens keep the dock a comfortable width', () {
      expect(DockGeometry.miniWidth(1000), 388);
      expect(DockGeometry.tabWidth(1000), 350);
    });

    test('the spring settles at exactly the end and overshoots only slightly', () {
      expect(KuroMotion.spring.transform(0), 0);
      expect(KuroMotion.spring.transform(1), 1);
      var peak = 0.0;
      for (var i = 0; i <= 200; i++) {
        final v = KuroMotion.spring.transform(i / 200);
        if (v > peak) peak = v;
      }
      expect(peak, greaterThan(1.0));
      expect(peak, lessThan(1.05));
    });
  });

  group('when scrolling folds the dock', () {
    test('scrolling down far enough folds it; a little does not', () {
      final r = DockFoldRules();
      expect(r.update(pixels: 100, delta: 20), isFalse);
      expect(r.update(pixels: 130, delta: 30), isTrue);
    });

    test('scrolling up a little does not open it, scrolling up enough does', () {
      final r = DockFoldRules()..update(pixels: 300, delta: 60);
      expect(r.folded, isTrue);
      expect(r.update(pixels: 270, delta: -30), isTrue);
      expect(r.update(pixels: 230, delta: -40), isFalse);
    });

    test('near the top it is always open', () {
      final r = DockFoldRules()..update(pixels: 300, delta: 60);
      expect(r.update(pixels: 10, delta: -5), isFalse);
      expect(r.update(pixels: 0, delta: 3), isFalse);
      expect(r.update(pixels: -40, delta: -40), isFalse, reason: 'pulling past the top');
    });

    test('a change of direction starts counting again', () {
      final r = DockFoldRules();
      r.update(pixels: 100, delta: 30);
      r.update(pixels: 90, delta: -10);
      expect(r.update(pixels: 120, delta: 30), isFalse, reason: '30 then 30 is not 40 in one go');
      expect(r.update(pixels: 140, delta: 20), isTrue);
    });

    test('tiny movements are ignored', () {
      final r = DockFoldRules();
      for (var i = 0; i < 200; i++) {
        r.update(pixels: 200, delta: 0.3);
      }
      expect(r.folded, isFalse);
    });

    test('with no song it never folds, however far it is scrolled', () {
      final r = DockFoldRules();
      expect(r.update(pixels: 300, delta: 120, enabled: false), isFalse);
      expect(r.update(pixels: 600, delta: 300, enabled: false), isFalse);
      expect(r.folded, isFalse);
    });

    test('a song going away opens a folded dock and forgets the scroll', () {
      final r = DockFoldRules()..update(pixels: 300, delta: 60);
      expect(r.folded, isTrue);
      expect(r.update(pixels: 330, delta: 30, enabled: false), isFalse);
      expect(r.update(pixels: 360, delta: 30), isFalse, reason: 'counting starts again from nothing');
    });

    test('reset opens it and forgets the scroll so far', () {
      final r = DockFoldRules()..update(pixels: 300, delta: 60);
      r.reset();
      expect(r.folded, isFalse);
      expect(r.update(pixels: 330, delta: 30), isFalse);
    });
  });

  group('the dock with a song playing', () {
    late PlayerProvider player;
    late LibraryProvider library;

    setUp(() {
      SharedPreferences.setMockInitialValues({});
      StorageService().resetForTesting();
      library = LibraryProvider();
      player = PlayerProvider(
        hooks: PlayerTestHooks(
          loadAudio: (song, isStale, progress) async => true,
          loadStallTimeout: const Duration(hours: 1),
          recommendNext: (current, queue) async => null,
        ),
      );
      addTearDown(() {
        player.dispose();
        library.dispose();
      });
    });

    Future<AnimationController> pumpDock(WidgetTester tester, {int index = 0, ValueChanged<int>? onTab, VoidCallback? onUnfold}) async {
      final fold = AnimationController(vsync: const TestVSync());
      addTearDown(fold.dispose);
      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<PlayerProvider>.value(value: player),
            ChangeNotifierProvider<LibraryProvider>.value(value: library),
          ],
          child: MaterialApp(
            theme: AppTheme.darkTheme,
            home: Scaffold(
              body: Align(
                alignment: Alignment.bottomCenter,
                child: KuroDock(currentIndex: index, onTabSelected: onTab ?? (_) {}, fold: fold, onUnfold: onUnfold ?? () {}),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      return fold;
    }

    testWidgets('open: song title above the four tabs', (tester) async {
      player.playSong(_song('a'), newQueue: [_song('a'), _song('b')]);
      await pumpDock(tester);
      expect(find.text('Song a'), findsOneWidget);
      for (final label in ['Home', 'Search', 'Library', 'Settings']) {
        expect(find.text(label), findsOneWidget);
      }
      final title = tester.getRect(find.text('Song a'));
      final home = tester.getRect(find.text('Home'));
      expect(title.bottom, lessThan(home.top));
    });

    testWidgets('folded: the circle shows the current tab, and the song moves into its row', (tester) async {
      player.playSong(_song('a'), newQueue: [_song('a'), _song('b')]);
      final fold = await pumpDock(tester, index: 2);
      fold.value = 1;
      await tester.pump();

      expect(find.text('Library'), findsNothing);
      expect(find.byIcon(Icons.library_music_rounded), findsOneWidget);
      final title = tester.getRect(find.text('Song a'));
      final circle = tester.getRect(find.byIcon(Icons.library_music_rounded));
      expect(title.left, greaterThan(circle.right));
      expect((title.center.dy - circle.center.dy).abs(), lessThan(14));
    });

    testWidgets('halfway through the fold nothing overflows', (tester) async {
      player.playSong(_song('a'), newQueue: [_song('a'), _song('b')]);
      final fold = await pumpDock(tester);
      for (final v in [0.1, 0.25, 0.4, 0.55, 0.7, 0.85, 1.0, 0.5, 0.0]) {
        fold.value = v;
        await tester.pump();
        expect(tester.takeException(), isNull, reason: 'at $v');
      }
    });

    testWidgets('tapping a tab selects it; tapping the circle asks to unfold, not to change tab', (tester) async {
      var tab = -1;
      var unfolded = 0;
      final fold = await pumpDock(tester, onTab: (i) => tab = i, onUnfold: () => unfolded++);
      await tester.tap(find.text('Library'));
      expect(tab, 2);

      fold.value = 1;
      await tester.pump();
      tab = -1;
      await tester.tap(find.byIcon(Icons.home_rounded));
      expect(unfolded, 1);
      expect(tab, -1);
    });

    testWidgets('large text does not overflow the open dock', (tester) async {
      player.playSong(_song('a'), newQueue: [_song('a'), _song('b')]);
      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<PlayerProvider>.value(value: player),
            ChangeNotifierProvider<LibraryProvider>.value(value: library),
          ],
          child: MaterialApp(
            theme: AppTheme.lightTheme,
            builder: (context, child) =>
                MediaQuery(data: MediaQuery.of(context).copyWith(textScaler: const TextScaler.linear(1.6)), child: child!),
            home: Scaffold(
              body: Align(
                alignment: Alignment.bottomCenter,
                child: KuroDock(currentIndex: 0, onTabSelected: (_) {}, fold: const AlwaysStoppedAnimation(0), onUnfold: () {}),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      expect(tester.takeException(), isNull);
    });
  });

  group('the app frame', () {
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
          quickPicks: [for (var i = 0; i < 20; i++) _song('q$i')],
          trending: [for (var i = 0; i < 20; i++) _song('t$i')],
          fresh: [for (var i = 0; i < 20; i++) _song('f$i')],
        ),
      );
      addTearDown(() {
        player.dispose();
        library.dispose();
        connectivity.dispose();
        artists.dispose();
        feed.dispose();
        settings.dispose();
        recommendations.dispose();
      });
    });

    Future<void> pumpApp(WidgetTester tester) async {
      tester.view.physicalSize = const Size(1080, 2000);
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
          child: MaterialApp(theme: AppTheme.darkTheme, home: const MainScaffold()),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
    }

    // A ticker starts on the frame after it is asked to, so give it one first.
    Future<void> settle(WidgetTester tester) async {
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
    }

    testWidgets('opens on Home with the dock open', (tester) async {
      await pumpApp(tester);
      expect(find.byType(HomeScreen), findsOneWidget);
      expect(find.text('Library'), findsOneWidget);
    });

    Future<void> playSomething(WidgetTester tester) async {
      await tester.runAsync(() => player.playSong(_song('q0'), newQueue: [_song('q0')]));
      await tester.pump();
    }

    testWidgets('with a song, scrolling down folds the dock, tapping the circle opens it again', (tester) async {
      await pumpApp(tester);
      await playSomething(tester);
      await tester.drag(find.byType(CustomScrollView).first, const Offset(0, -500));
      await settle(tester);
      expect(find.text('Library'), findsNothing, reason: 'folded');

      await tester.tap(find.byIcon(Icons.home_rounded));
      await settle(tester);
      expect(find.text('Library'), findsOneWidget, reason: 'open again');
    });

    testWidgets('with no song, scrolling never folds the dock', (tester) async {
      await pumpApp(tester);
      await tester.drag(find.byType(CustomScrollView).first, const Offset(0, -500));
      await settle(tester);
      expect(find.text('Library'), findsOneWidget, reason: 'nothing to make room for');
    });

    testWidgets('the song going away opens a folded dock', (tester) async {
      await pumpApp(tester);
      await playSomething(tester);
      await tester.drag(find.byType(CustomScrollView).first, const Offset(0, -500));
      await settle(tester);
      expect(find.text('Library'), findsNothing);

      await tester.runAsync(player.clearQueue);
      await settle(tester);
      await settle(tester);
      expect(find.text('Library'), findsOneWidget);
    });

    testWidgets('scrolling back to the top opens it', (tester) async {
      await pumpApp(tester);
      await playSomething(tester);
      final list = find.byType(CustomScrollView).first;
      await tester.drag(list, const Offset(0, -500));
      await settle(tester);
      expect(find.text('Library'), findsNothing);

      await tester.drag(list, const Offset(0, 900));
      await settle(tester);
      expect(find.text('Library'), findsOneWidget);
    });

    testWidgets('switching tabs keeps each tab alive, with its scroll position', (tester) async {
      await pumpApp(tester);
      final homeState = tester.state(find.byType(HomeScreen));
      await tester.drag(find.byType(CustomScrollView).first, const Offset(0, -200));
      await settle(tester);

      await tester.tap(find.byIcon(Icons.home_rounded)); // unfold
      await settle(tester);
      await tester.tap(find.text('Library'));
      await tester.pump(const Duration(milliseconds: 400));
      // The test font is wider than the real one and overflows two fixed-height Library cards.
      tester.takeException();
      await tester.tap(find.text('Home'));
      await tester.pump(const Duration(milliseconds: 400));

      expect(tester.state(find.byType(HomeScreen)), same(homeState), reason: 'not rebuilt from scratch');
      final position = tester.state<ScrollableState>(find.byType(Scrollable).first).position.pixels;
      expect(position, greaterThan(100), reason: 'still scrolled');
    });

    testWidgets('a tab is not built until it is first opened', (tester) async {
      await pumpApp(tester);
      expect(find.byType(HomeScreen), findsOneWidget);
      // Only Home exists so far: Search's field is not in the tree.
      expect(find.text('Search'), findsOneWidget, reason: 'the dock label only');
      await tester.tap(find.text('Search'));
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byType(TextField), findsWidgets);
    });
  });
}
