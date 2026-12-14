// The profile page: opened from Home in place of the settings button; a name,
// this week in numbers, followed artists (with Undo), shortcuts, taste and a
// way to Settings.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kuro_music/providers/account_feed_provider.dart';
import 'package:kuro_music/providers/community_playlists_provider.dart';
import 'package:kuro_music/models/search_results.dart';
import 'package:kuro_music/models/followed_artist.dart';
import 'package:kuro_music/models/onboarding_profile.dart';
import 'package:kuro_music/models/song_model.dart';
import 'package:kuro_music/providers/artists_for_you_provider.dart';
import 'package:kuro_music/providers/connectivity_provider.dart';
import 'package:kuro_music/providers/home_feed_provider.dart';
import 'package:kuro_music/providers/library_provider.dart';
import 'package:kuro_music/providers/player_provider.dart';
import 'package:kuro_music/providers/profile_provider.dart';
import 'package:kuro_music/providers/settings_provider.dart';
import 'package:kuro_music/services/artist_details_filler.dart';
import 'package:kuro_music/services/artist_discovery_service.dart';
import 'package:kuro_music/services/storage_service.dart';
import 'package:kuro_music/theme/app_theme.dart';
import 'package:kuro_music/ui/profile/recap_screen.dart';
import 'package:kuro_music/ui/screens/home_screen.dart';
import 'package:kuro_music/ui/screens/playlist_detail_screen.dart';
import 'package:kuro_music/ui/screens/profile_screen.dart';
import 'package:kuro_music/ui/screens/settings_screen.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:kuro_music/services/yt_account.dart';
import 'support/fake_account_cookies.dart';
import 'support/readability.dart';

SongModel _song(String id, [String artist = 'Artist']) => SongModel(
  id: id,
  title: 'Song $id',
  artist: artist,
  thumbnailUrl: '',
  duration: const Duration(minutes: 3),
);

/// Finds nothing: the service is not reached in these tests.
ArtistDetailsFiller _quiet() => ArtistDetailsFiller(
  profile: (_) async => throw StateError('offline'),
  search: (_) async => const [],
);

const _rex = FollowedArtist(browseId: 'UC1', name: 'Rex');
const _air = FollowedArtist(browseId: 'UC2', name: 'Air');
const _bo = FollowedArtist(browseId: 'UC3', name: 'Bo');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late LibraryProvider library;
  late ProfileProvider profile;
  late FakeAccountCookies cookies;
  late YtAccountProvider account;
  late PlayerProvider player;
  late SettingsProvider settings;
  late ConnectivityProvider connectivity;
  late ArtistsForYouProvider artists;
  late HomeFeedProvider feed;
  var feedLoads = 0;

  setUp(() async {
    SharedPreferences.setMockInitialValues({'kuro_smart_radio': false});
    StorageService().resetForTesting();
    feedLoads = 0;
    library = LibraryProvider();
    profile = ProfileProvider(clock: () => DateTime(2026, 11, 8));
    cookies = FakeAccountCookies();
    account = YtAccountProvider(cookies: cookies);
    settings = SettingsProvider();
    await pumpEventQueue(times: 60);
    player = PlayerProvider();
    connectivity = ConnectivityProvider(probe: () async => true);
    artists = ArtistsForYouProvider(
      service: ArtistDiscoveryService(priority: const []),
    );
    feed = HomeFeedProvider(
      loader: () async {
        feedLoads++;
        return (
          quickPicks: <SongModel>[],
          trending: <SongModel>[],
          fresh: <SongModel>[],
        );
      },
    );
    addTearDown(() {
      player.dispose();
      library.dispose();
      profile.dispose();
      settings.dispose();
      connectivity.dispose();
      artists.dispose();
      feed.dispose();
    });
  });

  Future<void> pump(
    WidgetTester tester,
    Widget home, {
    bool light = false,
  }) async {
    // Tall, so the whole page below the banner is built.
    tester.view.physicalSize = const Size(1080, 6000);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<LibraryProvider>.value(value: library),
          ChangeNotifierProvider<ProfileProvider>.value(value: profile),
          ChangeNotifierProvider<PlayerProvider>.value(value: player),
          ChangeNotifierProvider<SettingsProvider>.value(value: settings),
          ChangeNotifierProvider<ConnectivityProvider>.value(
            value: connectivity,
          ),
          ChangeNotifierProvider<ArtistsForYouProvider>.value(value: artists),
          // Community playlists search nothing in these tests.
          ChangeNotifierProvider<CommunityPlaylistsProvider>(
            create: (_) => CommunityPlaylistsProvider(
              search: (_) async => SearchResults.empty,
            ),
          ),
          ChangeNotifierProvider<HomeFeedProvider>.value(value: feed),
          ChangeNotifierProvider<AccountFeedProvider>(
            create: (_) => AccountFeedProvider(loader: (_) async => const []),
          ),
          ChangeNotifierProvider<YtAccountProvider>.value(value: account),
        ],
        child: MaterialApp(
          theme: light ? AppTheme.lightTheme : AppTheme.darkTheme,
          home: home,
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
  }

  Future<void> realTime(WidgetTester tester) async {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 120)),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
  }

  Future<void> settle(WidgetTester tester) async {
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
  }

  group('Home', () {
    testWidgets('has a profile button, and no settings button', (tester) async {
      await pump(tester, const HomeScreen());
      expect(find.byIcon(Icons.person_outline_rounded), findsOneWidget);
      expect(find.byIcon(Icons.tune_rounded), findsNothing);
    });

    testWidgets('the profile button opens the profile page', (tester) async {
      await pump(tester, const HomeScreen());
      await tester.tap(find.byIcon(Icons.person_outline_rounded));
      await settle(tester);
      expect(find.byType(ProfileScreen), findsOneWidget);
    });

    testWidgets('liked songs and downloads are not shown on Home', (
      tester,
    ) async {
      await tester.runAsync(() async {
        await library.toggleFavorite(_song('1'));
        await library.markDownloaded(_song('2'));
      });
      await pump(tester, const HomeScreen());
      expect(find.text('Liked songs'), findsNothing);
      expect(find.text('Downloads'), findsNothing);
    });
  });

  group('YouTube Music account', () {
    testWidgets('is an optional row; signing in from it shows Signed in', (
      tester,
    ) async {
      var opened = 0;
      await pump(
        tester,
        ProfileScreen(
          detailsFiller: _quiet(),
          signIn: (_) async {
            opened++;
            cookies.value = FakeAccountCookies.signedIn;
            return true;
          },
        ),
      );
      expect(find.text('YouTube Music'), findsOneWidget);
      expect(find.text('Sign in to bring your library here'), findsOneWidget);

      await tester.tap(find.text('YouTube Music'));
      await settle(tester);
      expect(find.text('Sign in with Google'), findsOneWidget);
      expect(find.text('Sign out'), findsNothing);

      await tester.tap(find.text('Sign in with Google'));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await account.refresh();
      await tester.pump();
      expect(opened, 1);
      expect(find.text('Signed in to YouTube Music'), findsWidgets);
      expect(find.text('YOUR DATA IS SAFE'), findsOneWidget);
      expect(find.text('Sign out'), findsOneWidget);
    });

    testWidgets('when signed in, the row says so and the sheet signs out', (
      tester,
    ) async {
      cookies.value = FakeAccountCookies.signedIn;
      await tester.runAsync(account.refresh);
      await pump(tester, ProfileScreen(detailsFiller: _quiet()));
      expect(find.text('Signed in to YouTube Music'), findsOneWidget);
      expect(find.text('Use my Google name and photo'), findsOneWidget);

      await tester.tap(find.text('Signed in to YouTube Music'));
      await settle(tester);
      await tester.tap(find.text('Sign out'));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(account.signedIn, isFalse);
      expect(cookies.value, isNull);
      expect(find.text('Sign in with Google'), findsOneWidget);
    });
  });

  group('the page', () {
    for (final light in [false, true]) {
      final look = light ? 'Linen' : 'Midnight';

      testWidgets('$look: a new listener sees plain, quiet empty states', (
        tester,
      ) async {
        await pump(tester, ProfileScreen(detailsFiller: _quiet()), light: light);
        // The banner shows the name large, and again in its bar.
        expect(find.text('You'), findsWidgets);
        expect(find.text('Add your name'), findsNothing, reason: 'it is in the menu');
        expect(find.text('Listening since Nov 2026'), findsOneWidget);
        expect(find.byTooltip('Edit profile'), findsOneWidget);
        expect(find.textContaining('Play something'), findsOneWidget);
        expect(find.textContaining('Follow an artist'), findsOneWidget);
        expect(find.text('Edit'), findsNothing, reason: 'nothing to edit yet');
        expect(unreadableTexts(tester), isEmpty);
        expect(tester.takeException(), isNull);
      });

      testWidgets('$look: with listening and artists the text is readable', (
        tester,
      ) async {
        await tester.runAsync(() async {
          await library.toggleFollow(_rex);
          await library.addToHistory(_song('1', 'Rex'));
          await library.addListened(const Duration(seconds: 200));
          await profile.setName('Rvn');
        });
        await pump(tester, ProfileScreen(detailsFiller: _quiet()), light: light);
        expect(unreadableTexts(tester), isEmpty);
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('top songs by month and when you listen', (tester) async {
      await tester.runAsync(() async {
        await library.addToHistory(_song('1', 'Rex'));
        await library.addToHistory(_song('1', 'Rex'));
        await library.addListened(const Duration(minutes: 3));
      });
      await pump(tester, ProfileScreen(detailsFiller: _quiet()));
      expect(find.text('TOP SONGS BY MONTH'), findsOneWidget);
      expect(find.byKey(const ValueKey('listening_clock')), findsOneWidget);
      expect(find.textContaining('Most around'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a name is added from the sheet and shown', (tester) async {
      await pump(tester, ProfileScreen(detailsFiller: _quiet()));
      await tester.tap(find.byTooltip('Edit profile'));
      await settle(tester);
      await tester.tap(find.text('Add your name'));
      await settle(tester);
      expect(find.text('Your name'), findsOneWidget);

      await tester.enterText(find.byType(TextField), '  Rvn  ');
      await tester.tap(find.text('Save'));
      await tester.pump();
      await realTime(tester);

      expect(profile.name, 'Rvn');
      expect(find.text('Rvn'), findsWidgets);
      expect(find.text('You'), findsNothing);
      await tester.tap(find.byTooltip('Edit profile'));
      await settle(tester);
      expect(find.text('Change name'), findsOneWidget);
      await tester.tap(find.text('Change name'));
      await settle(tester);
      expect(
        find.text('R'),
        findsOneWidget,
        reason: 'the letter on the picture',
      );
    });

    testWidgets('this week shows songs, minutes and the top artist', (
      tester,
    ) async {
      await tester.runAsync(() async {
        await library.addToHistory(_song('1', 'Rex'));
        await library.addToHistory(_song('2', 'Rex'));
        await library.addToHistory(_song('3', 'Air'));
        await library.addListened(const Duration(seconds: 600));
      });
      await pump(tester, ProfileScreen(detailsFiller: _quiet()));
      expect(find.text('3'), findsOneWidget);
      expect(find.text('Songs'), findsOneWidget);
      expect(find.text('10'), findsOneWidget);
      expect(find.text('Minutes'), findsOneWidget);
      expect(find.text('Rex'), findsWidgets);
      expect(find.text('Top artist'), findsOneWidget);
      expect(find.textContaining('Play something'), findsNothing);
    });

    testWidgets('Your recap is not offered before anything was played', (
      tester,
    ) async {
      await pump(tester, ProfileScreen(detailsFiller: _quiet()));
      expect(find.byKey(const ValueKey('profile_recap_row')), findsNothing);
    });

    testWidgets('Your recap row opens the recap page', (tester) async {
      await tester.runAsync(() async {
        await library.addToHistory(_song('1', 'Rex'));
        await library.addListened(const Duration(seconds: 600));
      });
      await pump(tester, ProfileScreen(detailsFiller: _quiet()));
      final row = find.byKey(const ValueKey('profile_recap_row'));
      expect(row, findsOneWidget);
      await tester.ensureVisible(row);
      await tester.tap(row);
      await settle(tester);
      expect(find.byType(RecapScreen), findsOneWidget);
      expect(find.byKey(const ValueKey('recap_total')), findsOneWidget);
    });

    testWidgets('followed artists show as a grid and open on a tap', (
      tester,
    ) async {
      await tester.runAsync(() async {
        await library.toggleFollow(_bo);
        await library.toggleFollow(_air);
        await library.toggleFollow(_rex);
      });
      await pump(tester, ProfileScreen(detailsFiller: _quiet()));

      expect(find.text('FOLLOWED ARTISTS · 3'), findsOneWidget);
      // Newest first, three to a row.
      final rex = tester.getTopLeft(find.byKey(const ValueKey('followed_UC1')));
      final air = tester.getTopLeft(find.byKey(const ValueKey('followed_UC2')));
      final bo = tester.getTopLeft(find.byKey(const ValueKey('followed_UC3')));
      expect(air.dy, rex.dy);
      expect(bo.dy, rex.dy);
      expect(air.dx, greaterThan(rex.dx));
      expect(bo.dx, greaterThan(air.dx));
      expect(find.textContaining('Follow an artist'), findsNothing);
    });

    testWidgets('Edit lets an artist go, and Undo brings them back', (
      tester,
    ) async {
      await tester.runAsync(() async {
        await library.toggleFollow(_air);
        await library.toggleFollow(_rex);
      });
      await pump(tester, ProfileScreen(detailsFiller: _quiet()));

      await tester.tap(find.text('Edit'));
      await tester.pump();
      expect(find.text('Done'), findsOneWidget);
      expect(find.byIcon(Icons.remove_rounded), findsNWidgets(2));

      await tester.tap(find.text('Rex'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(library.followedArtists.map((a) => a.name), ['Air']);
      expect(find.text('Unfollowed'), findsOneWidget);

      await tester.tap(find.text('Undo'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(library.followedArtists.map((a) => a.name), contains('Rex'));
      expect(library.followedArtists.length, 2);

      await tester.tap(find.text('Done'));
      await tester.pump();
      expect(find.byIcon(Icons.remove_rounded), findsNothing);
      await tester.pump(const Duration(seconds: 8));
    });

    testWidgets('your music rows count the songs and open the list', (
      tester,
    ) async {
      await tester.runAsync(() async {
        await library.toggleFavorite(_song('f1'));
        await library.toggleFavorite(_song('f2'));
        await library.markDownloaded(_song('d1'));
      });
      await pump(tester, ProfileScreen(detailsFiller: _quiet()));
      expect(find.text('2 songs'), findsOneWidget);
      expect(find.text('1 song'), findsOneWidget);
      expect(
        find.text('0 songs'),
        findsOneWidget,
        reason: 'nothing played yet',
      );

      await tester.tap(find.text('Favorites'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(find.byType(PlaylistDetailScreen), findsOneWidget);
      expect(find.text('Song f1'), findsOneWidget);
    });

    testWidgets('the settings row opens Settings', (tester) async {
      await pump(tester, ProfileScreen(detailsFiller: _quiet()));
      await tester.ensureVisible(find.text('Settings'));
      await tester.tap(find.text('Settings'));
      await settle(tester);
      expect(find.byType(SettingsScreen), findsOneWidget);
    });
  });

  group('your taste', () {
    Future<void> saveTaste(
      WidgetTester tester,
      List<String> genres, {
      List<String> artists = const [],
    }) => tester.runAsync(
      () => StorageService().saveOnboardingProfile(
        OnboardingProfile(
          genres: genres,
          moods: const ['Chill'],
          artists: artists,
        ),
      ),
    );

    testWidgets('says what was picked', (tester) async {
      await saveTaste(tester, [
        'Pop & Hits',
        'Pinoy R&B',
        'Rock & Alternative',
        'Jazz & Soul',
        'Lo-Fi & Chill',
      ]);
      await pump(tester, ProfileScreen(detailsFiller: _quiet()));
      await realTime(tester);
      expect(
        find.text('Pop & Hits, Pinoy R&B, Rock & Alternative and 2 more'),
        findsOneWidget,
      );
    });

    testWidgets(
      'saving a change keeps the artists and moments, and remakes Home',
      (tester) async {
        await saveTaste(
          tester,
          ['Pop & Hits', 'Pinoy R&B', 'Rock & Alternative'],
          artists: ['Rex'],
        );
        await pump(tester, ProfileScreen(detailsFiller: _quiet()));
        await realTime(tester);

        await tester.ensureVisible(find.text('Your taste'));
        await tester.tap(find.text('Your taste'));
        await tester.pump();
        await realTime(tester);
        expect(find.text('Save'), findsOneWidget);

        // Take one off: fewer than three, so it cannot be saved.
        await tester.tap(find.text('Rock & Alternative'));
        await tester.pump();
        expect(find.text('Pick 1 more'), findsOneWidget);

        // Put another on, and save.
        await tester.tap(find.text('Jazz & Soul'));
        await tester.pump();
        await tester.tap(find.text('Save'));
        await tester.pump();
        await realTime(tester);

        final saved = await tester.runAsync(
          () => StorageService().loadOnboardingProfile(),
        );
        expect(saved!.genres.toSet(), {
          'Pop & Hits',
          'Pinoy R&B',
          'Jazz & Soul',
        });
        expect(saved.artists, ['Rex']);
        expect(saved.moods, ['Chill']);
        expect(feedLoads, 1, reason: 'Home is made again from the new taste');
        expect(find.text('Taste saved'), findsOneWidget);
        await tester.pump(const Duration(seconds: 5));
      },
    );
  });
}
