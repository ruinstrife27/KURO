// The splash does not hand over to the app until Home's data has loaded.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:kuro_music/providers/account_feed_provider.dart';
import 'package:kuro_music/providers/profile_provider.dart';
import 'package:kuro_music/services/yt_account.dart';
import 'support/fake_account_cookies.dart';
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
import 'package:kuro_music/ui/screens/onboarding_screen.dart';
import 'package:kuro_music/ui/screens/splash_screen.dart';
import 'package:kuro_music/ui/widgets/kuro_loader.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  // These tests only pass through the introduction; it must not go online.
  OnboardingScreen.warmByDefault = false;

  late LibraryProvider library;
  late ConnectivityProvider connectivity;
  late ArtistsForYouProvider artists;
  late PlayerProvider player;
  late SettingsProvider settings;
  late RecommendationProvider recommendations;

  /// Builds the providers on a fresh preferences store holding [prefs]. The
  /// store must be set before any provider reads it.
  void makeProviders(Map<String, Object> prefs, {bool online = true}) {
    SharedPreferences.setMockInitialValues(prefs);
    StorageService().resetForTesting();
    library = LibraryProvider();
    artists = ArtistsForYouProvider();
    connectivity = ConnectivityProvider(probe: () async => online);
    player = PlayerProvider();
    settings = SettingsProvider();
    recommendations = RecommendationProvider();
    addTearDown(() {
      library.dispose();
      artists.dispose();
      connectivity.dispose();
      player.dispose();
      settings.dispose();
      recommendations.dispose();
    });
  }

  Future<void> pumpSplash(WidgetTester tester, HomeFeedProvider feed) async {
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
  }

  testWidgets(
    'a returning listener stays on the splash, with the loader, until the feed has loaded',
    (tester) async {
      makeProviders({'kuro_first_launch': false});
      final gate = Completer<HomeFeed>();
      final feed = HomeFeedProvider(loader: () => gate.future);
      addTearDown(feed.dispose);
      await pumpSplash(tester, feed);

      // Well past the logo animation, but the feed has not answered.
      await tester.pump(const Duration(seconds: 3));
      await tester.pump(const Duration(seconds: 3));
      expect(find.byType(SplashScreen), findsOneWidget);
      expect(find.byType(KuroLoader), findsOneWidget);

      gate.complete((
        quickPicks: [_song()],
        trending: <SongModel>[],
        fresh: <SongModel>[],
      ));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 1));
      expect(
        find.byType(SplashScreen),
        findsNothing,
        reason: 'handed over once loaded',
      );
      expect(
        feed.quickPicks,
        hasLength(1),
        reason: 'and the data was ready when it did',
      );
    },
  );

  testWidgets(
    'offline, the splash hands over after the logo without waiting for the network',
    (tester) async {
      makeProviders({'kuro_first_launch': false}, online: false);
      final feed = HomeFeedProvider(loader: () => Completer<HomeFeed>().future);
      addTearDown(feed.dispose);
      await pumpSplash(tester, feed);

      await tester.pump(const Duration(seconds: 2));
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 1));
      expect(find.byType(SplashScreen), findsNothing);
    },
  );

  testWidgets(
    'the first launch goes straight on to the onboarding, with nothing to wait for',
    (tester) async {
      makeProviders({});
      final feed = HomeFeedProvider(loader: () => Completer<HomeFeed>().future);
      addTearDown(feed.dispose);
      await pumpSplash(tester, feed);

      await tester.pump(const Duration(seconds: 2));
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 1));
      expect(find.byType(OnboardingScreen), findsOneWidget);
    },
  );

  testWidgets('a tap ends the logo early but does not skip the load', (
    tester,
  ) async {
    makeProviders({'kuro_first_launch': false});
    final gate = Completer<HomeFeed>();
    final feed = HomeFeedProvider(loader: () => gate.future);
    addTearDown(feed.dispose);
    await pumpSplash(tester, feed);
    await tester.pump(const Duration(milliseconds: 300));

    await tester.tap(find.byType(SplashScreen));
    await tester.pump(const Duration(seconds: 2));
    expect(find.byType(SplashScreen), findsOneWidget);

    // Let the load finish, so no time-limit timer outlives the test.
    gate.complete((
      quickPicks: [_song()],
      trending: <SongModel>[],
      fresh: <SongModel>[],
    ));
    await tester.pump();
    await tester.pump(const Duration(seconds: 2));
  });
}

SongModel _song() => SongModel(
  id: 'q',
  title: 'Q',
  artist: 'A',
  thumbnailUrl: '',
  duration: const Duration(minutes: 3),
);
