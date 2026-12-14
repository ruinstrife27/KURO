import 'package:http/testing.dart';
import 'package:http/http.dart' as http;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:kuro_music/models/song_model.dart';
import 'package:kuro_music/models/playlist_model.dart';
import 'package:kuro_music/services/lyrics_service.dart';
import 'package:kuro_music/utils/formatters.dart';
import 'package:kuro_music/ui/widgets/album_art_hero.dart';
import 'package:kuro_music/providers/settings_provider.dart';
import 'package:kuro_music/providers/profile_provider.dart';
import 'package:kuro_music/services/yt_account.dart';
import 'support/fake_account_cookies.dart';
import 'package:kuro_music/providers/player_provider.dart';
import 'package:kuro_music/providers/library_provider.dart';
import 'package:kuro_music/providers/connectivity_provider.dart';
import 'package:kuro_music/providers/home_feed_provider.dart';
import 'package:kuro_music/providers/artists_for_you_provider.dart';
import 'package:kuro_music/services/debug_log_service.dart';
import 'package:kuro_music/services/recommendation_engine_service.dart';
import 'package:kuro_music/services/storage_service.dart';
import 'package:kuro_music/services/mood_catalog.dart';
import 'package:kuro_music/ui/widgets/mini_player.dart';
import 'package:kuro_music/ui/widgets/bouncing_widget.dart';
import 'package:kuro_music/ui/widgets/liquid_glass_box.dart';
import 'package:kuro_music/ui/widgets/liquid_glass_toast.dart';
import 'package:kuro_music/ui/widgets/synced_lyrics_view.dart';
import 'package:kuro_music/ui/widgets/kuro_glass_surface.dart';
import 'package:kuro_music/ui/nav/kuro_dock.dart';
import 'package:kuro_music/ui/screens/playlist_detail_screen.dart';
import 'package:kuro_music/ui/screens/mood_genre_detail_screen.dart';
import 'package:kuro_music/ui/widgets/custom_equalizer_sheet.dart';
import 'package:kuro_music/ui/screens/splash_screen.dart';
import 'package:kuro_music/ui/screens/onboarding_screen.dart';
import 'package:kuro_music/ui/brand/kuro_logo.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  // PlayerProvider no longer installs a mock preferences store itself, so each
  // test starts from an empty in-memory one. StorageService caches its
  // SharedPreferences handle, so that is reset too; otherwise a queue saved by
  // one test is restored into the next one. Tests that need specific values
  // call setMockInitialValues again inside the test body.
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    StorageService().resetForTesting();
  });

  group('KURO Models & Utilities Tests', () {
    test('SongModel serialization and copyWith', () {
      final song = SongModel(
        id: 'kuro_001',
        title: 'Cyberpunk City',
        artist: 'Lofi Producer',
        thumbnailUrl: 'https://example.com/art.jpg',
        duration: const Duration(minutes: 3, seconds: 45),
      );

      final map = song.toMap();
      expect(map['id'], 'kuro_001');
      expect(map['title'], 'Cyberpunk City');

      final revived = SongModel.fromMap(map);
      expect(revived.id, song.id);
      expect(revived.duration.inSeconds, 225);
      expect(Formatters.formatDuration(revived.duration), '3:45');

      final updated = song.copyWith(isFavorite: true);
      expect(updated.isFavorite, isTrue);
    });

    test('PlaylistModel serialization', () {
      final pl = PlaylistModel(
        id: 'pl_100',
        title: 'Late Night Chill',
        description: 'Atmospheric tunes',
      );

      final map = pl.toMap();
      expect(map['id'], 'pl_100');
      expect(map['title'], 'Late Night Chill');

      final revived = PlaylistModel.fromMap(map);
      expect(revived.title, 'Late Night Chill');
    });

    test('LyricLine and LRC Parser test', () {
      const sampleLrc = '''
[00:12.50] In the midnight rain
[00:15.20] Watching streetlights glow
[01:02.80] Dreaming of tomorrow
''';
      final lyrics = LyricsService().parseLrc(sampleLrc);
      expect(lyrics.length, 3);
      expect(lyrics[0].milliseconds, 12500);
      expect(lyrics[0].text, 'In the midnight rain');
      expect(lyrics[1].milliseconds, 15200);
      expect(lyrics[2].milliseconds, 62800);
    });

    test('Formatters test', () {
      expect(
        Formatters.formatDuration(const Duration(minutes: 4, seconds: 5)),
        '4:05',
      );
      expect(Formatters.formatViews(1500000), '1.5M');
      expect(Formatters.formatViews(24500), '24.5K');
      expect(Formatters.formatViews(850), '850');
    });

    test('SettingsProvider state transitions', () async {
      SharedPreferences.setMockInitialValues({});
      final provider = SettingsProvider();
      await provider.whenReady;

      expect(provider.themeModeIndex, 0);
      expect(provider.accentColorIndex, 0);
      expect(provider.currentThemeMode.name, 'KURO Midnight');
      expect(provider.currentAccentColor.name, 'KURO Mono');

      await provider.setThemeMode(1);
      expect(provider.themeModeIndex, 1);
      expect(provider.currentThemeMode.name, 'KURO Linen');
      expect(provider.isLightMode, isTrue);

      // Clamping test: index > 1 should clamp to 1 (Linen)
      await provider.setThemeMode(5);
      expect(provider.themeModeIndex, 1);
      expect(provider.currentThemeMode.name, 'KURO Linen');
      expect(provider.isLightMode, isTrue);

      await provider.setAccentColor(5);
      expect(provider.accentColorIndex, 5);
      expect(provider.currentAccentColor.name, 'Lo-Fi Purple');

      await provider.setAudioQuality('standard');
      expect(provider.audioQuality, 'standard');

      expect(provider.cacheBudgetMB, 1024);
      await provider.setCacheBudgetMB(500);
      expect(provider.cacheBudgetMB, 500);

      expect(provider.smartRadioEnabled, isTrue);
      await provider.setSmartRadio(false);
      expect(provider.smartRadioEnabled, isFalse);

      expect(provider.dynamicRecommendationsEnabled, isTrue);
      await provider.setDynamicRecommendations(false);
      expect(provider.dynamicRecommendationsEnabled, isFalse);

      // Phase 5 settings: font family, dockSize, miniPlayerSize, splash screen toggle, Pure Black accent
      await provider.setFontFamily('Space Grotesk');
      expect(provider.fontFamily, 'Space Grotesk');

      await provider.setDockSize('compact');
      expect(provider.dockSize, 'compact');

      await provider.setMiniPlayerSize('compact');
      expect(provider.miniPlayerSize, 'compact');

      await provider.setSplashScreenEnabled(false);
      expect(provider.splashScreenEnabled, isFalse);

      final pureBlackIndex = SettingsProvider.accentColors.indexWhere(
        (a) => a.name == 'Pure Black',
      );
      expect(pureBlackIndex, isNonNegative);
      await provider.setAccentColor(pureBlackIndex);
      expect(provider.currentAccentColor.name, 'Pure Black');
      expect(provider.currentAccentColor.primary, const Color(0xFF000000));
    });

    test('PlayerProvider queue and nextSong resolution', () {
      final player = PlayerProvider();
      final song1 = SongModel(
        id: 's1',
        title: 'Song 1',
        artist: 'Artist 1',
        thumbnailUrl: 'https://example.com/1.jpg',
        duration: const Duration(minutes: 3),
      );
      final song2 = SongModel(
        id: 's2',
        title: 'Song 2',
        artist: 'Artist 2',
        thumbnailUrl: 'https://example.com/2.jpg',
        duration: const Duration(minutes: 3),
      );

      expect(player.nextSong, isNull);
      player.addToQueue(song1);
      player.addToQueue(song2);

      player.playSong(song1, newQueue: [song1, song2]);
      expect(player.currentSong?.id, 's1');
      expect(player.nextSong?.id, 's2');
    });

    test('Playing a list makes that list the queue', () {
      final player = PlayerProvider();
      final queuedSong = SongModel(
        id: 'explicit',
        title: 'Explicit Queue Song',
        artist: 'Queue Artist',
        thumbnailUrl: 'https://example.com/explicit.jpg',
        duration: const Duration(minutes: 3),
      );
      final contextSong = SongModel(
        id: 'context',
        title: 'Context Song',
        artist: 'Context Artist',
        thumbnailUrl: 'https://example.com/context.jpg',
        duration: const Duration(minutes: 3),
      );
      final contextNext = contextSong.copyWith(
        id: 'context_next',
        title: 'Context Next',
      );

      player.addToQueue(queuedSong);
      player.playSong(contextSong, newQueue: [contextSong, contextNext]);

      expect(
        player.queue.map((song) => song.id),
        ['context', 'context_next'],
        reason: 'the earlier queue is replaced',
      );
      expect(player.currentSong?.id, 'context');
      expect(player.nextSong?.id, 'context_next');
    });

    test('DebugLogService records and exports logs', () {
      final service = DebugLogService();
      service.clear();
      expect(service.logs.isEmpty, isTrue);

      service.info('TestTag', 'Application started');
      service.stream('StreamTag', 'Manifest resolved');
      service.error('ErrorTag', 'Failed to connect');

      expect(service.logs.length, 3);
      expect(service.logs[0].level, LogLevel.info);
      expect(service.logs[1].level, LogLevel.stream);
      expect(service.logs[2].level, LogLevel.error);

      final exported = service.exportLogsAsString();
      expect(exported.contains('[INFO] [TestTag] Application started'), isTrue);
      expect(
        exported.contains('[STREAM] [StreamTag] Manifest resolved'),
        isTrue,
      );
    });

    test('LibraryProvider downloaded songs management', () async {
      SharedPreferences.setMockInitialValues({});
      final library = LibraryProvider();
      await library.loadLibraryData();

      expect(library.downloadedSongs, isEmpty);
      expect(library.downloadedSongIds, isEmpty);

      final testSong = SongModel(
        id: 'offline_01',
        title: 'Offline Beats',
        artist: 'KURO Artist',
        thumbnailUrl: 'https://example.com/art.jpg',
        duration: const Duration(minutes: 2),
      );

      await library.markDownloaded(testSong);
      expect(library.downloadedSongs.length, 1);
      expect(library.downloadedSongIds.contains('offline_01'), isTrue);
      expect(library.downloadedSongs.first.title, 'Offline Beats');

      await library.deleteDownload('offline_01');
      expect(library.downloadedSongs, isEmpty);
      expect(library.downloadedSongIds, isEmpty);
    });

    test(
      'RecommendationEngineService curated playlists & smart defaults',
      () async {
        SharedPreferences.setMockInitialValues({});
        final engine = RecommendationEngineService();

        final playlists = RecommendationEngineService.curatedPlaylists;
        expect(playlists.isNotEmpty, isTrue);
        expect(playlists.any((p) => p.title == 'OPM Indie'), isTrue);

        // Nothing played and no introduction picks: the row is empty, and no
        // songs are built in to fill it.
        final quickPicks = await engine.getQuickPicks();
        expect(quickPicks, isEmpty);

        final anchor = await engine.getAnchorArtist();
        expect(anchor.isNotEmpty, isTrue);

        final similar = await engine.getSimilarToArtist(anchor);
        expect(similar.isNotEmpty, isTrue);

        final playing = similar.first;
        final nextTrack = await engine.getNextRecommendedTrack(
          currentSong: playing,
          currentQueue: [playing],
        );
        expect(nextTrack, isNotNull);
      },
    );

    test('Mood catalog exposes diverse shared discovery profiles', () {
      expect(MoodCatalog.items.length, greaterThanOrEqualTo(6));
      expect(
        MoodCatalog.items.map((item) => item['title']).toSet().length,
        MoodCatalog.items.length,
      );
      expect(MoodCatalog.byTitle('Focus Mode')['energy'], 'low');
    });
  });

  group('KURO UI Widgets Tests', () {
    testWidgets('AlbumArtHero renders correctly', (WidgetTester tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: AlbumArtHero(imageUrl: '', size: 60, showShadow: false),
          ),
        ),
      );
      expect(find.byType(AlbumArtHero), findsOneWidget);
    });

    testWidgets('BouncingWidget reacts to pointer events cleanly', (
      WidgetTester tester,
    ) async {
      bool tapped = false;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: BouncingWidget(
              onTap: () => tapped = true,
              child: const Text('Bounce Target'),
            ),
          ),
        ),
      );

      expect(find.text('Bounce Target'), findsOneWidget);
      await tester.tap(find.text('Bounce Target'));
      await tester.pumpAndSettle();
      expect(tapped, isTrue);
    });

    testWidgets('MiniPlayer renders cleanly without active track', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider(create: (_) => PlayerProvider()),
            ChangeNotifierProvider(create: (_) => LibraryProvider()),
          ],
          child: const MaterialApp(home: Scaffold(body: MiniPlayer())),
        ),
      );
      expect(find.byType(MiniPlayer), findsOneWidget);
    });

    testWidgets('SplashScreen renders liquid logo cleanly', (
      WidgetTester tester,
    ) async {
      SharedPreferences.setMockInitialValues({'kuro_first_launch': false});
      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider(create: (_) => SettingsProvider()),
            ChangeNotifierProvider(create: (_) => PlayerProvider()),
            ChangeNotifierProvider(create: (_) => LibraryProvider()),
            ChangeNotifierProvider(
              create: (_) => ConnectivityProvider(probe: () async => false),
            ),
            ChangeNotifierProvider(
              create: (_) => HomeFeedProvider(
                loader: () async => throw StateError('no network'),
              ),
            ),
            ChangeNotifierProvider(create: (_) => ArtistsForYouProvider()),
          ],
          child: const MaterialApp(home: SplashScreen()),
        ),
      );

      expect(find.byType(SplashScreen), findsOneWidget);
    });

    testWidgets(
      'OnboardingScreen opens on the welcome step with a way to skip setup',
      (WidgetTester tester) async {
        SharedPreferences.setMockInitialValues({});
        await tester.pumpWidget(
          MultiProvider(
            providers: [
              ChangeNotifierProvider(create: (_) => ProfileProvider()),
              ChangeNotifierProvider(create: (_) => SettingsProvider()),
              ChangeNotifierProvider(
                create: (_) => YtAccountProvider(cookies: FakeAccountCookies()),
              ),
            ],
            child: MaterialApp(home: const OnboardingScreen(warmImages: false)),
          ),
        );

        expect(find.byType(KuroLogo), findsOneWidget);
        expect(find.text('Welcome to'), findsOneWidget);
        expect(find.text('Get started'), findsOneWidget);
      },
    );

    testWidgets('LiquidGlassBox renders cleanly with dark surface', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: LiquidGlassBox(child: const Text('Liquid Glass Content')),
          ),
        ),
      );

      expect(find.text('Liquid Glass Content'), findsOneWidget);
      expect(find.byType(LiquidGlassBox), findsOneWidget);
    });

    test(
      'LyricsService has no hand-typed lyrics: with nothing online there are none',
      () async {
        final offline = LyricsService.withClient(
          MockClient((_) async => http.Response('', 503)),
        );
        final lyrics = await offline.fetchLyrics(
          trackName: 'Dilaw',
          artistName: 'Maki',
          duration: const Duration(minutes: 3),
        );
        expect(lyrics, isEmpty);
      },
    );

    testWidgets('LiquidGlassToast displays overlay toast cleanly', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => ElevatedButton(
                onPressed: () {
                  LiquidGlassToast.show(
                    context,
                    message: 'Download complete',
                    subtitle: 'Dilaw - Maki',
                  );
                },
                child: const Text('Show Toast'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Show Toast'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.text('Download complete'), findsOneWidget);
      expect(find.text('Dilaw - Maki'), findsOneWidget);

      await tester.pump(const Duration(seconds: 4));
    });

    test(
      'LyricsService does not fabricate sync lyrics for unknown tracks',
      () async {
        final lyrics = await LyricsService().fetchLyrics(
          trackName: 'Unknown Indie Song 2026',
          artistName: 'Unknown Artist',
          duration: const Duration(minutes: 3),
        );
        expect(lyrics, isEmpty);
      },
    );

    testWidgets(
      'SyncedLyricsView shows a slim status line and the tune key, not a song heading',
      (WidgetTester tester) async {
        final dummySong = SongModel(
          id: 'test_song',
          title: 'Liquid Glass Anthem',
          artist: 'KURO Sound',
          thumbnailUrl:
              'https://images.unsplash.com/photo-1511671782779-c97d3d27a1d4?w=300',
          duration: const Duration(minutes: 3),
        );

        await tester.pumpWidget(
          MultiProvider(
            providers: [
              ChangeNotifierProvider(create: (_) => PlayerProvider()),
              ChangeNotifierProvider(create: (_) => LibraryProvider()),
            ],
            child: MaterialApp(
              home: Scaffold(
                body: SyncedLyricsView(
                  song: dummySong,
                  accentColor: const Color(0xFFD4E85B),
                ),
              ),
            ),
          ),
        );

        await tester.pump();

        // The song is in the page's header, not in the lyrics.
        expect(find.text('Liquid Glass Anthem'), findsNothing);
        expect(find.bySemanticsLabel('Lyrics options'), findsOneWidget);
        expect(find.byType(SyncedLyricsView), findsOneWidget);
      },
    );

    testWidgets('KuroGlassSurface renders smoothly in dark and light modes', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData.dark(),
          home: const Scaffold(
            body: KuroGlassSurface(
              width: 100,
              height: 100,
              child: Text('Glass Dark'),
            ),
          ),
        ),
      );
      await tester.pump();
      expect(find.text('Glass Dark'), findsOneWidget);

      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData.light(),
          home: const Scaffold(
            body: KuroGlassSurface(
              width: 100,
              height: 100,
              child: Text('Glass Light'),
            ),
          ),
        ),
      );
      await tester.pump();
      expect(find.text('Glass Light'), findsOneWidget);
    });

    testWidgets('KuroDock renders open and folded', (
      WidgetTester tester,
    ) async {
      int selectedTab = 0;
      var unfolded = 0;
      final fold = AnimationController(vsync: const TestVSync());
      addTearDown(fold.dispose);

      Widget app() => MultiProvider(
        providers: [
          ChangeNotifierProvider(create: (_) => SettingsProvider()),
          ChangeNotifierProvider(create: (_) => PlayerProvider()),
          ChangeNotifierProvider(create: (_) => LibraryProvider()),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: Align(
              alignment: Alignment.bottomCenter,
              child: KuroDock(
                currentIndex: 0,
                onTabSelected: (idx) => selectedTab = idx,
                fold: fold,
                onUnfold: () => unfolded++,
              ),
            ),
          ),
        ),
      );

      await tester.pumpWidget(app());
      await tester.pump();
      expect(find.text('Home'), findsOneWidget);
      expect(find.text('Search'), findsOneWidget);

      await tester.tap(find.text('Search'));
      await tester.pump();
      expect(selectedTab, 1);

      // Folded: only the current tab's icon, as a circle; tapping it opens the dock.
      fold.value = 1;
      await tester.pump();
      expect(find.text('Search'), findsNothing);
      expect(find.byIcon(Icons.home_rounded), findsOneWidget);
      await tester.tap(find.byIcon(Icons.home_rounded));
      expect(unfolded, 1);
    });

    testWidgets(
      'PlaylistDetailScreen renders playlist title and Play action',
      (WidgetTester tester) async {
        final samplePlaylist = PlaylistModel(
          id: 'test_pl',
          title: 'Midnight Focus',
          description: 'Atmospheric coding tracks',
          songs: [
            SongModel(
              id: 's_01',
              title: 'Ambient Flow',
              artist: 'Kuro Artist',
              thumbnailUrl:
                  'https://images.unsplash.com/photo-1511671782779-c97d3d27a1d4?w=300',
              duration: const Duration(minutes: 3, seconds: 30),
            ),
          ],
        );

        // A phone-shaped screen: the songs start under the big cover.
        tester.view.physicalSize = const Size(411, 891);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(
          MultiProvider(
            providers: [
              ChangeNotifierProvider(create: (_) => PlayerProvider()),
              ChangeNotifierProvider(create: (_) => LibraryProvider()),
            ],
            child: MaterialApp(
              home: PlaylistDetailScreen(playlist: samplePlaylist),
            ),
          ),
        );
        await tester.pump();

        expect(find.text('Midnight Focus'), findsOneWidget);
        expect(find.text('Play'), findsOneWidget);
        expect(find.text('Ambient Flow'), findsOneWidget);
      },
    );

    testWidgets('MoodGenreDetailScreen renders collage header and title', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider(create: (_) => PlayerProvider()),
            ChangeNotifierProvider(create: (_) => LibraryProvider()),
          ],
          child: MaterialApp(
            home: MoodGenreDetailScreen(
              title: 'Lo-Fi Chill',
              query: 'lofi beats chill study',
              coverImages: [
                'https://i.ytimg.com/vi/aJakSXHZROo/hqdefault.jpg',
                'https://i.ytimg.com/vi/QZ9g2dYp_xM/hqdefault.jpg',
                'https://i.ytimg.com/vi/Au6NULHAPXU/hqdefault.jpg',
                'https://i.ytimg.com/vi/kXYiU_JCYtU/hqdefault.jpg',
              ],
              initialTracks: [
                SongModel(
                  id: 'lofi_01',
                  title: 'Midnight Rain',
                  artist: 'Chilled Cow',
                  thumbnailUrl:
                      'https://i.ytimg.com/vi/aJakSXHZROo/hqdefault.jpg',
                  duration: Duration(minutes: 2, seconds: 45),
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pump();
      expect(find.text('Lo-Fi Chill'), findsOneWidget);
      expect(find.text('Midnight Rain'), findsOneWidget);
      expect(find.byType(MoodGenreDetailScreen), findsOneWidget);
    });

    testWidgets('CustomEqualizerSheet renders frequency sliders and presets', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(
        MultiProvider(
          providers: [ChangeNotifierProvider(create: (_) => PlayerProvider())],
          child: const MaterialApp(
            home: Scaffold(body: CustomEqualizerSheet()),
          ),
        ),
      );
      await tester.pump();
      expect(find.text('Equalizer'), findsOneWidget);
      expect(find.text('Flat'), findsOneWidget);
      expect(find.text('Bass Boost'), findsOneWidget);
      expect(find.text('60Hz'), findsOneWidget);
      expect(find.text('14kHz'), findsOneWidget);
    });

    test('PlayerProvider equalizer controls and presets', () async {
      final player = PlayerProvider();
      expect(player.isEqualizerEnabled, isFalse);
      expect(player.equalizerPreset, 'Flat');

      await player.setEqualizerEnabled(true);
      expect(player.isEqualizerEnabled, isTrue);

      await player.setEqualizerPreset('Bass Boost');
      expect(player.equalizerPreset, 'Bass Boost');
      expect(player.equalizerBands[0], greaterThan(0.0));

      await player.setEqualizerBandGain(0, 8.0);
      expect(player.equalizerBands[0], 8.0);
      expect(player.equalizerPreset, 'Custom');
    });
  });
}
