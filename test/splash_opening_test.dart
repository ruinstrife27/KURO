// The splash's opening: the logo's letters fade in and its dot pulses once; a
// loader shows only when loading is slow; the setting that turns the splash off
// skips only the animation.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kuro_music/providers/account_feed_provider.dart';
import 'package:kuro_music/providers/profile_provider.dart';
import 'package:kuro_music/services/yt_account.dart';
import 'support/fake_account_cookies.dart';
import 'package:kuro_music/providers/community_playlists_provider.dart';
import 'package:kuro_music/models/search_results.dart';
import 'package:kuro_music/ui/screens/onboarding_screen.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:kuro_music/models/song_model.dart';
import 'package:kuro_music/providers/artists_for_you_provider.dart';
import 'package:kuro_music/providers/connectivity_provider.dart';
import 'package:kuro_music/providers/home_feed_provider.dart';
import 'package:kuro_music/providers/library_provider.dart';
import 'package:kuro_music/providers/player_provider.dart';
import 'package:kuro_music/providers/recommendation_provider.dart';
import 'package:kuro_music/providers/settings_provider.dart';
import 'package:kuro_music/services/storage_service.dart';
import 'package:kuro_music/ui/screens/splash_screen.dart';
import 'package:kuro_music/ui/brand/kuro_logo.dart';
import 'package:kuro_music/ui/splash/splash_timeline.dart';
import 'package:kuro_music/ui/widgets/kuro_loader.dart';

SongModel _song() => SongModel(
  id: 'q',
  title: 'Q',
  artist: 'A',
  thumbnailUrl: '',
  duration: const Duration(minutes: 3),
);

HomeFeed _feed() =>
    (quickPicks: [_song()], trending: <SongModel>[], fresh: <SongModel>[]);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  // These tests only pass through the introduction; it must not go online.
  OnboardingScreen.warmByDefault = false;

  Future<HomeFeedProvider> pump(
    WidgetTester tester,
    Map<String, Object> prefs, {
    bool online = true,
    Completer<HomeFeed>? gate,
  }) async {
    SharedPreferences.setMockInitialValues(prefs);
    StorageService().resetForTesting();
    final library = LibraryProvider();
    final artists = ArtistsForYouProvider();
    final connectivity = ConnectivityProvider(probe: () async => online);
    final player = PlayerProvider();
    final settings = SettingsProvider();
    final recommendations = RecommendationProvider();
    final feed = HomeFeedProvider(
      loader: () => (gate ?? Completer<HomeFeed>()).future,
    );
    addTearDown(() {
      library.dispose();
      artists.dispose();
      connectivity.dispose();
      player.dispose();
      settings.dispose();
      recommendations.dispose();
      feed.dispose();
    });
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<LibraryProvider>.value(value: library),
          ChangeNotifierProvider<ConnectivityProvider>.value(
            value: connectivity,
          ),
          ChangeNotifierProvider<HomeFeedProvider>.value(value: feed),
          ChangeNotifierProvider<ArtistsForYouProvider>.value(value: artists),
          // Community playlists search nothing in these tests.
          ChangeNotifierProvider<CommunityPlaylistsProvider>(
            create: (_) => CommunityPlaylistsProvider(
              search: (_) async => SearchResults.empty,
            ),
          ),
          ChangeNotifierProvider<PlayerProvider>.value(value: player),
          ChangeNotifierProvider<SettingsProvider>.value(value: settings),
          ChangeNotifierProvider<ProfileProvider>(create: (_) => ProfileProvider()),
          ChangeNotifierProvider<YtAccountProvider>(
            create: (_) => YtAccountProvider(cookies: FakeAccountCookies()),
          ),
          ChangeNotifierProvider<AccountFeedProvider>(
            create: (_) => AccountFeedProvider(loader: (_) async => const []),
          ),
          ChangeNotifierProvider<RecommendationProvider>.value(
            value: recommendations,
          ),
        ],
        child: const MaterialApp(home: SplashScreen()),
      ),
    );
    // The splash reads its settings from storage first; let that finish.
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 100)),
    );
    await tester.pump();
    return feed;
  }

  double dotScale(WidgetTester tester) => tester
      .widget<Transform>(
        find.descendant(
          of: find.byType(KuroLogo),
          matching: find.byType(Transform),
        ),
      )
      .transform
      .storage[0];

  double lettersOpacity(WidgetTester tester) => tester
      .widget<Opacity>(
        find
            .descendant(
              of: find.byType(KuroLogo),
              matching: find.byType(Opacity),
            )
            .first,
      )
      .opacity;

  test(
    'timeline: letters first, then one pulse of the dot that comes to rest',
    () {
      expect(SplashTimeline.letters(0), 0);
      expect(SplashTimeline.letters(0.45), 1);
      expect(
        SplashTimeline.dot(0.3),
        0,
        reason: 'no dot while the letters are still arriving',
      );
      expect(SplashTimeline.dot(1), closeTo(1, 1e-9));
      final peak = [
        for (var i = 0; i <= 100; i++) SplashTimeline.dot(i / 100),
      ].reduce((a, b) => a > b ? a : b);
      expect(peak, greaterThan(1.1));
      expect(peak, lessThan(1.3));
      // After the peak it only comes down: one pulse, not a wobble.
      var last = peak;
      for (var t = 0.75; t <= 1; t += 0.01) {
        final v = SplashTimeline.dot(t);
        expect(v, lessThanOrEqualTo(last + 1e-9));
        last = v;
      }
      expect(SplashTimeline.lift(0), 1);
      expect(SplashTimeline.lift(1), 0);
    },
  );

  testWidgets(
    'fades the letters in, then the dot, with no tagline and no loader at first',
    (tester) async {
      final gate = Completer<HomeFeed>();
      await pump(tester, {'kuro_first_launch': false}, gate: gate);
      await tester.pump(const Duration(milliseconds: 150));

      expect(find.bySemanticsLabel('KURO'), findsOneWidget);
      expect(lettersOpacity(tester), inExclusiveRange(0, 1));
      expect(dotScale(tester), 0);
      expect(find.text('LISTEN CLOSER'), findsNothing);
      expect(find.byType(KuroLoader), findsNothing);

      await tester.pump(const Duration(milliseconds: 1350));
      expect(lettersOpacity(tester), 1);
      expect(dotScale(tester), closeTo(1, 0.05));

      gate.complete(_feed());
      await tester.pump();
      await tester.pump(const Duration(seconds: 2));
    },
  );

  testWidgets('the loader appears only when loading takes long', (
    tester,
  ) async {
    final gate = Completer<HomeFeed>();
    await pump(tester, {'kuro_first_launch': false}, gate: gate);
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.byType(KuroLoader), findsNothing);

    await tester.pump(const Duration(milliseconds: 800));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byType(KuroLoader), findsOneWidget);

    gate.complete(_feed());
    await tester.pump();
    await tester.pump(const Duration(seconds: 2));
  });

  testWidgets('a quick load goes straight on with no loader', (tester) async {
    final gate = Completer<HomeFeed>()..complete(_feed());
    await pump(tester, {'kuro_first_launch': false}, gate: gate);
    await tester.pump(const Duration(milliseconds: 800));
    expect(find.byType(KuroLoader), findsNothing);
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(SplashScreen), findsNothing);
  });

  testWidgets('offline there is nothing slow to wait for, so no loader', (
    tester,
  ) async {
    await pump(tester, {'kuro_first_launch': false}, online: false);
    for (var i = 0; i < 15; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.byType(KuroLoader), findsNothing);
    await tester.pump(const Duration(seconds: 3));
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets(
    'with the splash turned off there is no animation, only the finished logo',
    (tester) async {
      final gate = Completer<HomeFeed>();
      await pump(tester, {
        'kuro_first_launch': false,
        'kuro_splash_enabled': false,
      }, gate: gate);
      await tester.pump(const Duration(milliseconds: 50));
      await tester.pump(const Duration(milliseconds: 50));

      expect(
        find.byType(SplashScreen),
        findsOneWidget,
        reason: 'it still waits for the load',
      );
      expect(lettersOpacity(tester), 1);
      expect(dotScale(tester), 1);

      gate.complete(_feed());
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 1));
      expect(find.byType(SplashScreen), findsNothing);
    },
  );

  testWidgets(
    'a first launch shows no loader, since there is nothing to load',
    (tester) async {
      await pump(tester, {});
      await tester.pump(const Duration(milliseconds: 1400));
      expect(find.byType(KuroLoader), findsNothing);
      await tester.pump(const Duration(seconds: 3));
      await tester.pump(const Duration(seconds: 1));
    },
  );

  testWidgets('a tap finishes the animation at once', (tester) async {
    final gate = Completer<HomeFeed>();
    await pump(tester, {'kuro_first_launch': false}, gate: gate);
    await tester.pump(const Duration(milliseconds: 200));
    expect(dotScale(tester), lessThan(1));

    await tester.tap(find.byType(SplashScreen));
    await tester.pump(const Duration(milliseconds: 16));
    expect(lettersOpacity(tester), 1);
    expect(dotScale(tester), 1);

    gate.complete(_feed());
    await tester.pump();
    await tester.pump(const Duration(seconds: 2));
  });
}
