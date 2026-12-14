import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:kuro_music/providers/community_playlists_provider.dart';
import 'package:kuro_music/models/search_results.dart';
import 'package:kuro_music/models/song_model.dart';
import 'package:kuro_music/services/yt_music_home_parser.dart';
import 'package:kuro_music/providers/account_feed_provider.dart';
import 'package:kuro_music/providers/artists_for_you_provider.dart';
import 'package:kuro_music/providers/connectivity_provider.dart';
import 'package:kuro_music/providers/home_feed_provider.dart';
import 'package:kuro_music/providers/library_provider.dart';
import 'package:kuro_music/providers/player_provider.dart';
import 'package:kuro_music/services/artist_discovery_service.dart';
import 'package:kuro_music/services/storage_service.dart';
import 'package:kuro_music/services/yt_account.dart';
import 'support/fake_account_cookies.dart';
import 'package:kuro_music/theme/app_theme.dart';
import 'package:kuro_music/theme/kuro_colors.dart';
import 'package:kuro_music/ui/brand/kuro_logo.dart';
import 'package:kuro_music/ui/screens/home_screen.dart';

SongModel _song(String id) =>
    SongModel(id: id, title: 'Song $id', artist: 'Artist', thumbnailUrl: '', duration: const Duration(minutes: 3));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late LibraryProvider library;
  late PlayerProvider player;
  late ConnectivityProvider connectivity;
  late ArtistsForYouProvider artists;
  late HomeFeedProvider feed;
  late AccountFeedProvider accountFeed;
  var online = true;
  Duration? latency = const Duration(milliseconds: 80);

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    StorageService().resetForTesting();
    online = true;
    latency = const Duration(milliseconds: 80);
    library = LibraryProvider();
    await pumpEventQueue();
    player = PlayerProvider();
    connectivity = ConnectivityProvider(probe: () async => online, latencyProbe: () async => latency);
    artists = ArtistsForYouProvider(service: ArtistDiscoveryService(priority: const []));
    accountFeed = AccountFeedProvider(loader: (_) async => const []);
    feed = HomeFeedProvider(
      loader: () async => (quickPicks: [_song('q1')], trending: <SongModel>[], fresh: <SongModel>[]),
    );
    addTearDown(() {
      player.dispose();
      library.dispose();
      connectivity.dispose();
      artists.dispose();
      feed.dispose();
      accountFeed.dispose();
    });
  });

  Future<void> pumpHome(WidgetTester tester, {ThemeData? theme}) async {
    tester.view.physicalSize = const Size(1000, 4000);
    tester.view.devicePixelRatio = 2;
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
          ChangeNotifierProvider<AccountFeedProvider>.value(value: accountFeed),
        ],
        child: MaterialApp(theme: theme, home: const HomeScreen()),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
  }

  testWidgets('online home shows the mood grid and no offline notice', (tester) async {
    await pumpHome(tester);
    expect(find.text('Moods & Moments'), findsOneWidget);
    expect(find.text('Made for You'), findsOneWidget);
    expect(find.text("You're offline"), findsNothing);
    expect(find.text('Downloads'), findsNothing);
  });

  testWidgets('a signed-in listener sees the songs YouTube Music picked', (tester) async {
    await pumpHome(tester);
    expect(find.text('From your YouTube Music'), findsNothing);

    final signedIn = AccountFeedProvider(
      loader: (_) async => [
        AccountShelf(title: 'Quick picks', songs: [_song('yt1')]),
      ],
    );
    final cookies = FakeAccountCookies(value: FakeAccountCookies.signedIn);
    final account = YtAccountProvider(cookies: cookies);
    addTearDown(account.dispose);
    await account.refresh();
    accountFeed = signedIn;
    signedIn.sync(account);
    await tester.runAsync(() => pumpEventQueue());
    await pumpHome(tester);

    expect(find.text('Quick picks'), findsOneWidget, reason: 'the row keeps its own title');
    expect(find.text('Song yt1'), findsOneWidget);
  });

  testWidgets('a slow connection gets a notice, and Home still streams', (tester) async {
    latency = const Duration(seconds: 2);
    await connectivity.check();
    await pumpHome(tester);

    expect(find.text('Slow connection'), findsOneWidget);
    expect(find.text("You're offline"), findsNothing);
    expect(find.text('Moods & Moments'), findsOneWidget, reason: 'nothing is taken away');
    expect(find.text('Made for You'), findsOneWidget);
  });

  testWidgets('a very weak connection says so, and the notice goes when it improves', (tester) async {
    latency = const Duration(seconds: 5);
    await connectivity.check();
    await pumpHome(tester);
    expect(find.text('Very weak connection'), findsOneWidget);
    expect(find.text('Moods & Moments'), findsOneWidget);

    latency = const Duration(milliseconds: 100);
    await tester.runAsync(() async {
      await tester.tap(find.text('Very weak connection'));
      await Future<void>.delayed(const Duration(milliseconds: 50));
    });
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Very weak connection'), findsNothing);
  });

  testWidgets('a good connection shows no notice', (tester) async {
    await connectivity.check();
    await pumpHome(tester);
    expect(find.text('Slow connection'), findsNothing);
    expect(find.text('Very weak connection'), findsNothing);
  });

  testWidgets('offline home swaps the network rows for downloaded music', (tester) async {
    await library.markDownloaded(_song('d1'));
    online = false;
    await connectivity.check();
    await pumpHome(tester);

    expect(find.text("You're offline"), findsOneWidget);
    expect(find.text('Downloads'), findsOneWidget);
    expect(find.text('Song d1'), findsOneWidget);
    expect(find.text('Moods & Moments'), findsNothing);
    expect(find.text('Made for You'), findsNothing);
    expect(find.text('Quick picks'), findsNothing);
    expect(find.text('Your mixes'), findsNothing);
  });

  testWidgets('offline with nothing saved shows only the notice', (tester) async {
    online = false;
    await connectivity.check();
    await pumpHome(tester);

    expect(find.text("You're offline"), findsOneWidget);
    expect(find.textContaining('Downloads'), findsNothing);
    expect(find.text('Moods & Moments'), findsNothing);
  });

  testWidgets('the network rows come back when the connection does', (tester) async {
    online = false;
    await connectivity.check();
    await pumpHome(tester);
    expect(find.text('Moods & Moments'), findsNothing);

    online = true;
    await connectivity.check();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text("You're offline"), findsNothing);
    expect(find.text('Moods & Moments'), findsOneWidget);
  });

  ThemeData accented(Color accent, {bool light = false}) => AppTheme.createTheme(
    background: light ? AppTheme.linenBackground : AppTheme.midnightBackground,
    surface: light ? AppTheme.linenSurface : AppTheme.midnightSurface,
    cardSurface: light ? AppTheme.linenCardSurface : AppTheme.midnightCardSurface,
    primary: accent,
    primaryLight: accent,
    isLight: light,
  );

  Color dotOf(WidgetTester tester) {
    final dot = tester.widgetList<DecoratedBox>(find.descendant(of: find.byType(KuroLogo), matching: find.byType(DecoratedBox))).single;
    return (dot.decoration as BoxDecoration).color!;
  }

  for (final light in [false, true]) {
    testWidgets('${light ? 'Linen' : 'Midnight'}: the header is the KURO logo, and its dot follows the accent', (tester) async {
      await pumpHome(tester, theme: accented(const Color(0xFF6BF98A), light: light));
      expect(find.byType(KuroLogo), findsOneWidget);
      final first = dotOf(tester);
      expect(first, tester.element(find.byType(KuroLogo)).kuro.accent);

      await pumpHome(tester, theme: accented(const Color(0xFFE8704A), light: light));
      await tester.pump(const Duration(milliseconds: 300));
      final second = dotOf(tester);
      expect(second, isNot(first), reason: 'a new accent recolours the dot');
      expect(second, tester.element(find.byType(KuroLogo)).kuro.accent);
    });
  }
}
