// Tests for Phase 0 (Home Linen light-mode Wrapped backdrop & system bar
// contrast) and Phases 1–4 Settings enhancements.

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:kuro_music/models/app_update.dart';
import 'package:kuro_music/models/playback_snapshot.dart';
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
import 'package:kuro_music/providers/search_session.dart';
import 'package:kuro_music/providers/settings_provider.dart';
import 'package:kuro_music/services/library_backup.dart';
import 'package:kuro_music/services/music_service.dart';
import 'package:kuro_music/services/network_kind.dart';
import 'package:kuro_music/services/screen_wake.dart';
import 'package:kuro_music/services/sleep_timer_rules.dart';
import 'package:kuro_music/services/storage_service.dart';
import 'package:kuro_music/services/stream_quality.dart';
import 'package:kuro_music/services/update_checker.dart';
import 'package:kuro_music/services/update_watch.dart';
import 'package:kuro_music/services/web_remix_player_client.dart';
import 'package:kuro_music/services/whats_new.dart';
import 'package:kuro_music/services/youtube_ejs_solver.dart';
import 'package:kuro_music/services/yt_account.dart';
import 'package:kuro_music/services/yt_music_next_client.dart';
import 'package:kuro_music/theme/app_theme.dart';
import 'package:kuro_music/ui/home/wrapped_banner.dart';
import 'package:kuro_music/ui/profile/wrapped_stage.dart';
import 'package:kuro_music/ui/screens/home_screen.dart';
import 'package:kuro_music/ui/screens/player_screen.dart';
import 'package:kuro_music/ui/screens/settings_screen.dart';
import 'package:kuro_music/utils/constants.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fake_account_cookies.dart';
import 'support/readability.dart';

SongModel _song(String id, {String title = 'Track', String artist = 'Maki'}) =>
    SongModel(
      id: id,
      title: '$title $id',
      artist: artist,
      thumbnailUrl: '',
      duration: const Duration(minutes: 3, seconds: 20),
    );

class _FakeWebRemixClient extends WebRemixPlayerClient {
  _FakeWebRemixClient(this._result);

  final WebRemixLookupResult _result;
  int calls = 0;

  @override
  Future<WebRemixLookupResult> resolve(
    String videoId, {
    bool bypassCooldown = false,
    Map<String, String>? authHeaders,
    SolverPriority priority = SolverPriority.playback,
  }) async {
    calls++;
    return _result;
  }
}

class _SimPlayerProvider extends PlayerProvider {
  _SimPlayerProvider({super.hooks});

  bool simulatedPlaying = false;

  @override
  bool get isPlaying => simulatedPlaying;
}

const _ytPage = '''
<html><script>ytcfg.set({"INNERTUBE_API_KEY":"test-key","INNERTUBE_CONTEXT_CLIENT_VERSION":"1.20260101.00.00","VISITOR_DATA":"visitor-1"});</script></html>
''';

YtMusicNextClient _stubSearchClient() => YtMusicNextClient(
  httpClient: MockClient((request) async {
    if (request.method == 'GET') return http.Response(_ytPage, 200);
    return http.Response.bytes(
      utf8.encode('{"contents":{}}'),
      200,
      headers: {'content-type': 'application/json'},
    );
  }),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({'kuro_smart_radio': false});
    StorageService().resetForTesting();
    NetworkType.override = null;
    ScreenWakeService.resetForTesting();
  });

  tearDown(() {
    NetworkType.override = null;
    ScreenWakeService.resetForTesting();
  });

  group('Phase 0 — Home light mode Wrapped backdrop & system overlay', () {
    late LibraryProvider decLibrary;
    late PlayerProvider decPlayer;
    late SettingsProvider decSettings;

    DateTime decNow() => DateTime(2026, 12, 15, 14, 0);

    setUp(() async {
      decLibrary = LibraryProvider(clock: decNow);
      await pumpEventQueue();
      await decLibrary.addToHistory(_song('w1'));
      await decLibrary.addListened(
        const Duration(minutes: 45),
        artist: 'Maki',
      );
      decPlayer = PlayerProvider(
        hooks: PlayerTestHooks(
          loadAudio: (s, i, p) async => true,
          loadStallTimeout: const Duration(hours: 1),
        ),
      );
      decSettings = SettingsProvider();
      await decSettings.whenReady;
      await decSettings.setThemeMode(1); // KURO Linen
    });

    tearDown(() {
      decPlayer.dispose();
      decSettings.dispose();
    });

    test('overlayStyleFor switches icon brightness for Linen vs Midnight', () {
      final light = AppTheme.overlayStyleFor(
        isLight: true,
        surface: AppTheme.linenBackground,
      );
      final dark = AppTheme.overlayStyleFor(
        isLight: false,
        surface: AppTheme.midnightBackground,
      );
      expect(light.statusBarIconBrightness, Brightness.dark);
      expect(light.systemNavigationBarIconBrightness, Brightness.dark);
      expect(dark.statusBarIconBrightness, Brightness.light);
      expect(dark.systemNavigationBarIconBrightness, Brightness.light);
    });

    testWidgets(
      'Home in KURO Linen during December Wrapped season uses Linen canvas fade and stays readable',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        expect(decLibrary.wrappedForYear(2026).isEmpty, isFalse);

        await tester.pumpWidget(
          MultiProvider(
            providers: [
              ChangeNotifierProvider<LibraryProvider>.value(value: decLibrary),
              ChangeNotifierProvider<PlayerProvider>.value(value: decPlayer),
              ChangeNotifierProvider<SettingsProvider>.value(
                value: decSettings,
              ),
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
                    quickPicks: [_song('q1'), _song('q2')],
                    trending: [_song('t1')],
                    fresh: [_song('f1')],
                  ),
                ),
              ),
              ChangeNotifierProvider<AccountFeedProvider>(
                create: (_) => AccountFeedProvider(
                  loader: (_) async => const [],
                  historyLoader: (_) async => const [],
                ),
              ),
              ChangeNotifierProvider<RecommendationProvider>(
                create: (_) => RecommendationProvider(),
              ),
              ChangeNotifierProvider<YtAccountProvider>(
                create: (_) =>
                    YtAccountProvider(cookies: FakeAccountCookies()),
              ),
              ChangeNotifierProvider<ProfileProvider>(
                create: (_) => ProfileProvider(),
              ),
            ],
            child: MaterialApp(
              theme: AppTheme.lightTheme,
              home: HomeScreen(clock: decNow),
            ),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));

        final backdropPaints = tester
            .widgetList<CustomPaint>(find.byType(CustomPaint))
            .map((p) => p.painter)
            .whereType<WrappedHomeContourPainter>()
            .where((p) => p.isScreenBackdrop)
            .toList();
        expect(backdropPaints, isNotEmpty);
        expect(backdropPaints.first.isLight, isTrue);
        expect(
          backdropPaints.first.screenCanvasColor,
          AppTheme.linenBackground,
        );
        expect(unreadableTexts(tester, skip: const [WrappedBanner]), isEmpty);
        expect(tester.takeException(), isNull);

        await tester.pumpWidget(const SizedBox());
        await tester.pump(const Duration(milliseconds: 100));
      },
    );
  });

  group('Phase 1 — Privacy, mobile data quality, and cache off', () {
    test('Pause listening history blocks history and listening stats', () async {
      DateTime clock() => DateTime(2026, 6, 10, 12, 0);
      final library = LibraryProvider(clock: clock);
      await pumpEventQueue();

      await StorageService().setPauseListeningHistory(true);
      await library.addToHistory(_song('p1'));
      await library.addListened(const Duration(minutes: 10), artist: 'Maki');
      expect(library.history, isEmpty);
      expect(library.thisWeek.minutes, 0);

      await StorageService().setPauseListeningHistory(false);
      await library.addToHistory(_song('p1'));
      await library.addListened(const Duration(minutes: 10), artist: 'Maki');
      expect(library.history.map((s) => s.id), ['p1']);
      expect(library.thisWeek.minutes, 10);
    });

    test('MusicService picks mobileAudioQuality on cellular vs audioQuality on Wi-Fi', () async {
      await StorageService().setAudioQuality(StreamQuality.high);
      await StorageService().setMobileAudioQuality(StreamQuality.low);

      final lowAudio = WebRemixStream(
        tag: 249,
        url: Uri.parse('https://example.com/low.webm'),
        mimeType: 'audio/webm',
        isMuxed: false,
        bitrate: 64000,
      );
      final highAudio = WebRemixStream(
        tag: 251,
        url: Uri.parse('https://example.com/high.webm'),
        mimeType: 'audio/webm',
        isMuxed: false,
        bitrate: 160000,
      );
      final service = MusicService.testable(
        webRemixClient: _FakeWebRemixClient(
          WebRemixLookupResult(audioOnly: [lowAudio, highAudio]),
        ),
        youtubeFactory: (client) => throw StateError('unused'),
      );

      NetworkType.override = () async => NetworkKind.cellular;
      final cellular = await service.resolveAudioStreamCandidates('dQw4w9WgXcQ');
      expect(cellular.first, 'https://example.com/low.webm');

      service.forgetStreams();
      NetworkType.override = () async => NetworkKind.wifi;
      final wifi = await service.resolveAudioStreamCandidates('dQw4w9WgXcQ');
      expect(wifi.first, 'https://example.com/high.webm');
    });

    test('Cache limit Off (-1) skips autoCacheTrack without network activity', () async {
      final spyRemix = _FakeWebRemixClient(const WebRemixLookupResult());
      StorageService().webRemixClientForTesting = spyRemix;
      StorageService().allowExternalStreamLookup = false;

      await StorageService().setCacheBudgetMB(-1);
      await StorageService().autoCacheTrack('vid_no_cache');
      expect(spyRemix.calls, 0);
    });

    test('Save search history toggle and Clear search history update live SearchSession', () async {
      final session = SearchSession(client: _stubSearchClient());
      addTearDown(session.dispose);
      await session.load();

      await session.submit('city pop');
      await pumpEventQueue();
      expect(session.recents, ['city pop']);

      await StorageService().setSaveSearchHistory(false);
      await session.submit('incognito query');
      await pumpEventQueue();
      expect(session.recents, ['city pop']);

      await StorageService().clearRecentSearches();
      expect(session.recents, isEmpty);
      expect(await StorageService().loadRecentSearches(), isEmpty);
    });
  });

  group('Phase 2 — Match phone theme & Keep screen on for lyrics', () {
    late SettingsProvider p2Settings;
    late LibraryProvider p2Library;
    late _SimPlayerProvider simPlayer;

    setUp(() async {
      p2Settings = SettingsProvider();
      await p2Settings.whenReady;
      p2Library = LibraryProvider();
      await pumpEventQueue();
      simPlayer = _SimPlayerProvider(
        hooks: PlayerTestHooks(
          loadAudio: (s, i, p) async => true,
          loadStallTimeout: const Duration(hours: 1),
        ),
      );
      await simPlayer.playSong(_song('ly1'));
      simPlayer.simulatedPlaying = true;
    });

    tearDown(() {
      simPlayer.dispose();
      p2Settings.dispose();
    });

    test('followSystemTheme tracks platform brightness and resets on manual pick', () async {
      // Pick a Linen-only dark accent while in Linen.
      await p2Settings.setThemeMode(1);
      await p2Settings.setAccentColor(SettingsProvider.accentColors.length - 1);
      expect(p2Settings.isLightMode, isTrue);

      await p2Settings.setFollowSystemTheme(true);
      p2Settings.debugSetPlatformBrightness(Brightness.dark);
      expect(p2Settings.followSystemTheme, isTrue);
      expect(p2Settings.isLightMode, isFalse);
      expect(p2Settings.currentThemeMode.name, 'KURO Midnight');
      // Dark mode safely falls back from Pure Black accent without erasing saved choice.
      expect(p2Settings.currentAccentColor.name, 'KURO Mono');

      p2Settings.debugSetPlatformBrightness(Brightness.light);
      expect(p2Settings.isLightMode, isTrue);
      expect(p2Settings.currentThemeMode.name, 'KURO Linen');
      expect(p2Settings.currentAccentColor.name, 'Pure Black');

      // Manual theme selection turns Match phone off.
      await p2Settings.setThemeMode(0);
      expect(p2Settings.followSystemTheme, isFalse);
      expect(await StorageService().getFollowSystemTheme(), isFalse);
    });

    testWidgets('PlayerScreen holds screen wake only while playing on Lyrics face', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final calls = <bool>[];
      ScreenWakeService.debugHandler = (enabled) async => calls.add(enabled);

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<PlayerProvider>.value(value: simPlayer),
            ChangeNotifierProvider<SettingsProvider>.value(value: p2Settings),
            ChangeNotifierProvider<LibraryProvider>.value(value: p2Library),
          ],
          child: MaterialApp(
            theme: AppTheme.darkTheme,
            home: const PlayerScreen(),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 200));
      expect(ScreenWakeService.isKeptOn, isFalse, reason: 'Cover face at start');

      // Open Lyrics face while playing -> screen stays awake.
      await tester.tap(find.byTooltip('Lyrics'));
      await tester.pump(const Duration(milliseconds: 500));
      expect(ScreenWakeService.isKeptOn, isTrue);
      expect(calls.last, isTrue);

      // Turning off setting releases wake immediately.
      await p2Settings.setKeepScreenOnLyrics(false);
      await tester.pump();
      expect(ScreenWakeService.isKeptOn, isFalse);
      expect(calls.last, isFalse);

      // Turning back on reacquires wake, and disposing PlayerScreen releases it.
      await p2Settings.setKeepScreenOnLyrics(true);
      await tester.pump();
      expect(ScreenWakeService.isKeptOn, isTrue);

      await tester.pumpWidget(const SizedBox());
      await tester.pump();
      expect(ScreenWakeService.isKeptOn, isFalse);
    });
  });

  group('Phase 3 — End-of-song sleep timer & Resume on headphones', () {
    test('SleepTimerRules supports endOfSong sentinel without altering quick grid choices', () {
      expect(SleepTimerRules.choices, [15, 30, 45, 60, 90, 120]);
      expect(SleepTimerRules.defaultChoices.first, SleepTimerRules.endOfSong);
      expect(SleepTimerRules.sanitiseDefault(SleepTimerRules.endOfSong), -1);
      expect(SleepTimerRules.label(SleepTimerRules.endOfSong), 'End of song');
      expect(SleepTimerRules.shortLabel(SleepTimerRules.endOfSong), 'Song end');
    });

    test('setStopAtEndOfSong pauses on track completion even in RepeatMode.one', () async {
      final loaded = <String>[];
      final player = PlayerProvider(
        hooks: PlayerTestHooks(
          loadAudio: (song, isStale, progress) async {
            loaded.add(song.id);
            return true;
          },
          loadStallTimeout: const Duration(hours: 1),
        ),
      );
      addTearDown(player.dispose);

      final s1 = _song('s1');
      final s2 = _song('s2');
      await player.playSong(s1, newQueue: [s1, s2]);
      // Cycle repeat: off -> all -> one
      player.toggleRepeat();
      player.toggleRepeat();
      expect(player.repeatMode, RepeatMode.one);

      player.setStopAtEndOfSong(true);
      expect(player.stopAtEndOfSong, isTrue);

      loaded.clear();
      player.completeTrackForTesting();
      await pumpEventQueue();

      expect(player.stopAtEndOfSong, isFalse);
      expect(player.currentSong?.id, 's1');
      expect(loaded, isEmpty, reason: 'did not advance or restart');

      // Normal completion works again afterwards when repeat is off.
      player.toggleRepeat(); // one -> off
      player.completeTrackForTesting();
      await pumpEventQueue();
      expect(player.currentSong?.id, 's2');
    });

    test('handleHeadsetConnected resumes paused song only when enabled', () async {
      await StorageService().savePlaybackState(
        PlaybackSnapshot(
          queue: [_song('h1')],
          currentIndex: 0,
          isShuffle: false,
          repeatMode: RepeatMode.off,
          positionMs: 12000,
          savedAtMs: DateTime(2026, 6, 1).millisecondsSinceEpoch,
        ),
      );

      final loaded = <String>[];
      final player = PlayerProvider(
        hooks: PlayerTestHooks(
          loadAudio: (song, isStale, progress) async {
            loaded.add(song.id);
            return true;
          },
          loadStallTimeout: const Duration(hours: 1),
        ),
      );
      addTearDown(player.dispose);
      await player.restoreReady;

      expect(player.currentSong?.id, 'h1');
      expect(player.isPlaying, isFalse);

      // Default Off -> does nothing.
      await player.handleHeadsetConnected();
      expect(loaded, isEmpty);

      // Enabled -> resumes current song.
      await StorageService().setResumeOnHeadphones(true);
      await player.handleHeadsetConnected();
      expect(loaded, ['h1']);
    });
  });

  group('Phase 4 — Backup keys, cached WhatsNew, and Settings UI search', () {
    late SettingsProvider p4Settings;
    late PlayerProvider p4Player;
    late LibraryProvider p4Library;

    setUp(() async {
      p4Settings = SettingsProvider();
      await p4Settings.whenReady;
      p4Player = PlayerProvider(
        hooks: PlayerTestHooks(
          loadAudio: (s, i, p) async => true,
          loadStallTimeout: const Duration(hours: 1),
        ),
      );
      p4Library = LibraryProvider();
      await pumpEventQueue();
    });

    tearDown(() {
      p4Player.dispose();
      p4Settings.dispose();
    });

    test('LibraryBackup exports and restores all new settings keys', () async {
      SharedPreferences.setMockInitialValues({
        AppConstants.keyAutoUpdateCheck: false,
        AppConstants.keyPauseListeningHistory: true,
        AppConstants.keyMobileAudioQuality: StreamQuality.low,
        AppConstants.keySaveSearchHistory: false,
        AppConstants.keyFollowSystemTheme: true,
        AppConstants.keyKeepScreenOnLyrics: false,
        AppConstants.keyResumeOnHeadphones: true,
      });
      final prefs = await SharedPreferences.getInstance();
      final backupJson = await LibraryBackup.export(
        appVersion: '1.1.1',
        prefs: prefs,
      );
      final summary = LibraryBackup.inspect(backupJson);
      expect(summary?.settings, 7);

      SharedPreferences.setMockInitialValues({});
      StorageService().resetForTesting();
      final freshPrefs = await SharedPreferences.getInstance();
      await LibraryBackup.restore(backupJson, prefs: freshPrefs);

      expect(await StorageService().getAutoUpdateCheck(), isFalse);
      expect(await StorageService().getPauseListeningHistory(), isTrue);
      expect(await StorageService().getMobileAudioQuality(), StreamQuality.low);
      expect(await StorageService().getSaveSearchHistory(), isFalse);
      expect(await StorageService().getFollowSystemTheme(), isTrue);
      expect(await StorageService().getKeepScreenOnLyrics(), isFalse);
      expect(await StorageService().getResumeOnHeadphones(), isTrue);
    });

    test('WhatsNew caches release notes locally for offline Settings re-open', () async {
      final whatsNew = WhatsNew(
        fetchRelease: (_) async => (LatestOutcome.unreachable, null),
      );
      await whatsNew.remember(
        const AppUpdate(
          version: '1.1.1',
          title: 'KURO 1.1.1',
          notes: '### Fixed\n- Linen Home backdrop in December',
          pageUrl: 'https://github.com/ruinstrife27/KURO/releases/tag/v1.1.1',
        ),
      );
      final cached = await whatsNew.notesForVersion(
        '1.1.1',
        allowNetwork: false,
      );
      expect(cached, contains('Linen Home backdrop in December'));
    });

    testWidgets('Settings search finds every new row and Whats new opens cached notes', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(390, 1800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final realWatch = UpdateWatch.shared;
      addTearDown(() => UpdateWatch.shared = realWatch);
      UpdateWatch.shared = UpdateWatch(
        checker: UpdateChecker.withClient(
          MockClient((_) async => http.Response('offline', 503)),
        ),
      );

      await StorageService().saveCachedReleaseNotes(
        version: kuroVersion,
        notes: '### New\n- Match phone theme and lyrics screen wake',
      );

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<SettingsProvider>.value(value: p4Settings),
            ChangeNotifierProvider<PlayerProvider>.value(value: p4Player),
            ChangeNotifierProvider<LibraryProvider>.value(value: p4Library),
          ],
          child: MaterialApp(
            theme: AppTheme.lightTheme,
            home: const SettingsScreen(),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 300));

      for (final (query, expectedTitle) in [
        ('match phone', 'Match phone'),
        ('lyrics', 'Keep screen on for lyrics'),
        ('headphones', 'Resume on headphones'),
        ('mobile data', 'Mobile data quality'),
        ('pause listening', 'Pause listening history'),
        ('save search', 'Save search history'),
        ('clear search', 'Clear search history'),
        ('automatic update', 'Automatic update checks'),
        ('changelog', "What's new"),
      ]) {
        await tester.enterText(find.byType(TextField), query);
        await tester.pump();
        expect(find.text(expectedTitle), findsOneWidget, reason: query);
      }

      // Clear search and tap "What's new" to open cached release notes offline.
      await tester.tap(find.byTooltip('Clear search'));
      await tester.pump();
      await tester.tap(find.text("What's new"));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      expect(find.text('Version $kuroVersion'), findsOneWidget);
      expect(
        find.textContaining('Match phone theme and lyrics screen wake'),
        findsOneWidget,
      );
      expect(unreadableTexts(tester), isEmpty);
    });
  });
}
