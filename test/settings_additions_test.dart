// The settings added in the second pass: skip silence, what to do with
// age-restricted songs, playback alerts, Wi-Fi-only downloads, clearing the
// listening history, and the debug console row.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kuro_music/models/song_model.dart';
import 'package:kuro_music/providers/account_options_provider.dart';
import 'package:kuro_music/providers/library_provider.dart';
import 'package:kuro_music/providers/player_provider.dart';
import 'package:kuro_music/providers/settings_provider.dart';
import 'package:kuro_music/services/music_service.dart';
import 'package:kuro_music/services/network_kind.dart';
import 'package:kuro_music/services/storage_service.dart';
import 'package:kuro_music/services/yt_account.dart';
import 'package:kuro_music/theme/app_theme.dart';
import 'package:kuro_music/ui/screens/settings_screen.dart';
import 'package:kuro_music/ui/settings/settings_widgets.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:youtube_explode_dart/youtube_explode_dart.dart'
    show VideoUnplayableException;

import 'support/fake_account_cookies.dart';

SongModel _song(String id) => SongModel(
  id: id,
  title: 'Song $id',
  artist: 'Artist $id',
  thumbnailUrl: '',
  duration: const Duration(minutes: 3),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<void> reset([Map<String, Object> saved = const {}]) async {
    SharedPreferences.setMockInitialValues({
      'kuro_smart_radio': false,
      ...saved,
    });
    StorageService().resetForTesting();
  }

  tearDown(() => NetworkType.override = null);

  group('player preferences', () {
    test(
      'skip silence is off, can be switched, is saved, and reaches the player',
      () async {
        await reset();
        final seen = <bool>[];
        final player = PlayerProvider(
          hooks: PlayerTestHooks(
            loadAudio: (s, i, p) async => true,
            setSkipSilence: (on) async => seen.add(on),
          ),
        );
        addTearDown(player.dispose);
        await pumpEventQueue();

        expect(player.skipSilence, isFalse);
        await player.setSkipSilence(true);
        expect(player.skipSilence, isTrue);
        expect(seen, [true]);
        expect(await StorageService().getSkipSilence(), isTrue);
      },
    );

    test('a saved skip silence is applied when the app opens', () async {
      await reset({'kuro_skip_silence': true});
      final seen = <bool>[];
      final player = PlayerProvider(
        hooks: PlayerTestHooks(
          loadAudio: (s, i, p) async => true,
          setSkipSilence: (on) async => seen.add(on),
        ),
      );
      addTearDown(player.dispose);
      await pumpEventQueue(times: 40);

      expect(player.skipSilence, isTrue);
      expect(seen, [true]);
    });

    test(
      'age-restricted songs and alerts start on, and are saved when changed',
      () async {
        await reset();
        final player = PlayerProvider(
          hooks: PlayerTestHooks(loadAudio: (s, i, p) async => true),
        );
        addTearDown(player.dispose);
        await pumpEventQueue(times: 40);

        expect(player.ageAlternate, isTrue);
        expect(player.playbackAlerts, isTrue);
        await player.setAgeAlternate(false);
        await player.setPlaybackAlerts(false);
        expect(await StorageService().getAgeAlternate(), isFalse);
        expect(await StorageService().getPlaybackAlerts(), isFalse);
      },
    );

    test('with alerts off, a skipped song says nothing', () async {
      await reset();
      final player = PlayerProvider(
        hooks: PlayerTestHooks(
          loadAudio: (s, i, p) async => s.id != '1',
          isOnline: () async => true,
          recoveryDelays: const [],
          hasLocalCopy: (id) async => false,
          loadStallTimeout: const Duration(hours: 1),
        ),
      );
      addTearDown(player.dispose);
      await pumpEventQueue();
      await player.setPlaybackAlerts(false);
      await player.addToQueue(_song('1'));
      await player.addToQueue(_song('2'));
      await player.playAt(0);

      expect(player.currentSong?.id, '2', reason: 'it still moves on');
      expect(player.notice, isNull);
    });
  });

  group('age-restricted songs that may not switch', () {
    test('no other upload is looked for', () async {
      await reset();
      final service = MusicService.testable();
      var searched = false;
      service.directResolveForTesting = (id) async =>
          throw VideoUnplayableException('Reason: Sign in to confirm your age');
      service.alternateSearchForTesting = (q) async {
        searched = true;
        return [];
      };

      final urls = await service.resolveAudioStreamCandidates(
        'orig',
        title: 'Night Podium',
        artist: 'Aki',
        allowAlternate: false,
      );

      expect(urls, isEmpty);
      expect(searched, isFalse);
      expect(service.failureFor('orig')?.kind, StreamFailureKind.ageRestricted);
    });
  });

  group('Wi-Fi only downloads', () {
    Future<bool> allowed(NetworkKind kind) {
      NetworkType.override = () async => kind;
      return StorageService().downloadsAllowedNow();
    }

    test('off: always allowed, even on mobile data', () async {
      await reset({'kuro_wifi_only_downloads': false});
      expect(await allowed(NetworkKind.cellular), isTrue);
    });

    test('on by default: mobile data waits, Wi-Fi goes', () async {
      await reset();
      expect(await StorageService().getWifiOnlyDownloads(), isTrue);
      expect(await allowed(NetworkKind.cellular), isFalse);
      expect(await allowed(NetworkKind.wifi), isTrue);
    });

    Future<DownloadGate> gate(NetworkKind kind) {
      NetworkType.override = () async => kind;
      return StorageService().downloadGate();
    }

    test('the gate: wait, ask or go, by setting and connection', () async {
      await reset();
      expect(await gate(NetworkKind.cellular), DownloadGate.waitForWifi);
      expect(await gate(NetworkKind.wifi), DownloadGate.go);
      expect(await gate(NetworkKind.unknown), DownloadGate.go);

      await reset({'kuro_wifi_only_downloads': false});
      expect(await gate(NetworkKind.cellular), DownloadGate.askCellular);
      expect(await gate(NetworkKind.wifi), DownloadGate.go);
      expect(await gate(NetworkKind.none), DownloadGate.go);
      expect(await gate(NetworkKind.unknown), DownloadGate.go);
    });

    test(
      'on: waits on mobile data, goes on Wi-Fi, and when it cannot be told',
      () async {
        await reset({'kuro_wifi_only_downloads': true});
        expect(await allowed(NetworkKind.cellular), isFalse);
        expect(await allowed(NetworkKind.wifi), isTrue);
        expect(await allowed(NetworkKind.unknown), isTrue);
      },
    );

    test('the phone\'s words become kinds', () {
      expect(NetworkType.parse('wifi'), NetworkKind.wifi);
      expect(NetworkType.parse('cellular'), NetworkKind.cellular);
      expect(NetworkType.parse('none'), NetworkKind.none);
      expect(NetworkType.parse(null), NetworkKind.unknown);
      expect(NetworkType.parse('???'), NetworkKind.unknown);
    });

    test('the setting is kept', () async {
      await reset();
      final settings = SettingsProvider();
      await settings.whenReady;
      expect(settings.wifiOnlyDownloads, isTrue, reason: 'on by default');
      await settings.setWifiOnlyDownloads(false);
      expect(settings.wifiOnlyDownloads, isFalse);
      expect(await StorageService().getWifiOnlyDownloads(), isFalse);
    });
  });

  group('clearing the listening history', () {
    test('empties the list and the saved copy, and keeps favourites', () async {
      await reset();
      final library = LibraryProvider();
      addTearDown(library.dispose);
      await library.loadLibraryData();
      await library.addToHistory(_song('a'));
      await library.addToHistory(_song('b'));
      await library.toggleFavorite(_song('a'));
      expect(library.history, hasLength(2));

      await library.clearHistory();

      expect(library.history, isEmpty);
      expect(library.playedAt('a'), isNull);
      expect(await StorageService().loadHistory(), isEmpty);
      expect(await StorageService().loadHistoryPlayedAt(), isEmpty);
      expect(library.favorites.map((s) => s.id), ['a']);
    });
  });

  group('the settings pages', () {
    late SettingsProvider settings;
    late PlayerProvider player;
    late LibraryProvider library;

    setUp(() async {
      await reset();
      settings = SettingsProvider();
      library = LibraryProvider();
      player = PlayerProvider(
        hooks: PlayerTestHooks(
          loadAudio: (s, i, p) async => true,
          loadStallTimeout: const Duration(hours: 1),
          setSkipSilence: (on) async {},
        ),
      );
    });

    tearDown(() {
      player.dispose();
      library.dispose();
    });

    Future<void> openGroup(
      WidgetTester tester,
      String title, {
      YtAccountProvider? account,
      AccountOptions? options,
    }) async {
      tester.view.physicalSize = const Size(390, 3200);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<SettingsProvider>.value(value: settings),
            ChangeNotifierProvider<PlayerProvider>.value(value: player),
            ChangeNotifierProvider<LibraryProvider>.value(value: library),
            if (account != null)
              ChangeNotifierProvider<YtAccountProvider>.value(value: account),
            if (options != null)
              ChangeNotifierProvider<AccountOptions>.value(value: options),
          ],
          child: MaterialApp(
            theme: AppTheme.darkTheme,
            home: const SettingsScreen(),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(find.text(title).first);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
    }

    testWidgets('playback: skip silence, age-restricted songs and alerts', (
      tester,
    ) async {
      await openGroup(tester, 'Playback');
      expect(find.text('Skip silence'), findsOneWidget);
      expect(find.text('Age-restricted songs'), findsOneWidget);
      expect(find.text('Playback alerts'), findsOneWidget);

      expect(player.skipSilence, isFalse);
      await tester.ensureVisible(find.text('Skip silence'));
      await tester.tap(find.text('Skip silence'));
      await tester.pump(const Duration(milliseconds: 400));
      expect(player.skipSilence, isTrue);

      expect(player.ageAlternate, isTrue);
      await tester.ensureVisible(find.text('Skip'));
      await tester.tap(find.text('Skip'));
      await tester.pump(const Duration(milliseconds: 400));
      expect(player.ageAlternate, isFalse);

      await tester.ensureVisible(find.text('Playback alerts'));
      await tester.tap(find.text('Playback alerts'));
      await tester.pump(const Duration(milliseconds: 400));
      expect(player.playbackAlerts, isFalse);
    });

    testWidgets('playback: the sleep timer length and fade-out', (
      tester,
    ) async {
      await openGroup(tester, 'Playback');
      expect(find.text('Sleep timer length'), findsOneWidget);
      expect(find.text('Fade out'), findsOneWidget);

      expect(player.sleepDefaultMinutes, 30);
      await tester.ensureVisible(find.text('1h 30m'));
      await tester.tap(find.text('1h 30m'));
      await tester.pump(const Duration(milliseconds: 400));
      expect(player.sleepDefaultMinutes, 90);

      expect(player.sleepFadeOut, isTrue);
      await tester.ensureVisible(find.text('Fade out'));
      await tester.tap(find.text('Fade out'));
      await tester.pump(const Duration(milliseconds: 400));
      expect(player.sleepFadeOut, isFalse);
    });

    testWidgets('radio: the YouTube Music row says when you are signed in', (
      tester,
    ) async {
      final cookies = FakeAccountCookies(value: FakeAccountCookies.signedIn);
      final account = YtAccountProvider(cookies: cookies);
      addTearDown(account.dispose);
      await tester.runAsync(account.refresh);

      await openGroup(tester, 'Radio', account: account);
      expect(find.text('YouTube Music'), findsOneWidget);
      expect(find.text('Signed in'), findsOneWidget);
      expect(find.text('Not signed in'), findsNothing);
    });

    testWidgets('radio: signed in, the account switches are there and work', (
      tester,
    ) async {
      final account = YtAccountProvider(
        cookies: FakeAccountCookies(value: FakeAccountCookies.signedIn),
      );
      addTearDown(account.dispose);
      await tester.runAsync(account.refresh);
      final options = AccountOptions();
      addTearDown(options.dispose);
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );

      await openGroup(tester, 'Radio', account: account, options: options);
      expect(find.text('Age-restricted songs with my account'), findsOneWidget);
      expect(find.text('Use my YouTube history'), findsOneWidget);
      expect(find.text('Send my likes to YouTube'), findsOneWidget);
      expect(
        options.sendLikes,
        isFalse,
        reason: 'the only one that writes starts off',
      );

      await tester.ensureVisible(find.text('Send my likes to YouTube'));
      await tester.tap(find.text('Send my likes to YouTube'));
      await tester.pump(const Duration(milliseconds: 400));
      expect(options.sendLikes, isTrue);
      expect(find.textContaining('liked on YouTube Music too'), findsWidgets);

      await tester.ensureVisible(find.text('Use my YouTube history'));
      await tester.tap(find.text('Use my YouTube history'));
      await tester.pump(const Duration(milliseconds: 400));
      expect(options.useHistory, isFalse);
      await tester.pump(const Duration(seconds: 5));
    });

    testWidgets('radio: signed out, the account switches are not shown', (
      tester,
    ) async {
      final account = YtAccountProvider(cookies: FakeAccountCookies());
      addTearDown(account.dispose);
      await tester.runAsync(account.refresh);
      final options = AccountOptions();
      addTearDown(options.dispose);

      await openGroup(tester, 'Radio', account: account, options: options);
      expect(find.text('Send my likes to YouTube'), findsNothing);
    });

    testWidgets('radio: signed out it says so, and the sheet offers sign-in', (
      tester,
    ) async {
      final account = YtAccountProvider(cookies: FakeAccountCookies());
      addTearDown(account.dispose);
      await tester.runAsync(account.refresh);

      await openGroup(tester, 'Radio', account: account);
      expect(find.text('Not signed in'), findsOneWidget);

      await tester.ensureVisible(find.text('YouTube Music'));
      await tester.tap(find.text('YouTube Music'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text('Sign in with Google'), findsOneWidget);
    });

    testWidgets('radio: a page without the account provider simply skips it', (
      tester,
    ) async {
      await openGroup(tester, 'Radio');
      expect(find.text('Smart radio'), findsOneWidget);
      expect(find.text('YouTube Music'), findsNothing);
    });

    testWidgets('storage: the Wi-Fi switch flips the setting', (tester) async {
      await openGroup(tester, 'Storage');
      expect(find.text('Download over Wi-Fi only'), findsOneWidget);
      await tester.ensureVisible(find.text('Download over Wi-Fi only'));
      await tester.tap(find.text('Download over Wi-Fi only'));
      await tester.pump(const Duration(milliseconds: 400));
      expect(settings.wifiOnlyDownloads, isFalse, reason: 'it starts on');
      // Download switches (Wi-Fi, charging, favourites) + Privacy switches
      // (Pause listening history, Save search history).
      expect(find.byType(KuroSwitch), findsNWidgets(5));
    });

    testWidgets('storage: the favourites switch is off, flips, and is saved', (
      tester,
    ) async {
      await openGroup(tester, 'Storage');
      expect(settings.keepFavorites, isFalse);
      await tester.ensureVisible(find.text('Keep favourites offline'));
      await tester.tap(find.text('Keep favourites offline'));
      await tester.pump(const Duration(milliseconds: 400));
      expect(settings.keepFavorites, isTrue);
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 100));
        expect(await StorageService().getKeepFavorites(), isTrue);
      });
    });

    testWidgets('storage: clearing history asks, and Clear empties it', (
      tester,
    ) async {
      // Storage answers in real time, not in the test's fake time.
      await tester.runAsync(() async {
        await library.loadLibraryData();
        await library.addToHistory(_song('a'));
      });
      await openGroup(tester, 'Storage');

      await tester.ensureVisible(find.text('Clear listening history'));
      await tester.tap(find.text('Clear listening history'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('Clear listening history?'), findsOneWidget);

      // Cancel keeps it.
      await tester.tap(find.text('Cancel'));
      await tester.pump(const Duration(milliseconds: 400));
      expect(library.history, hasLength(1));

      await tester.tap(find.text('Clear listening history'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.tap(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.text('Clear'),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(library.history, isEmpty);
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 80)),
      );
      // The toast leaves on its own.
      await tester.pump(const Duration(seconds: 5));
    });

    testWidgets('storage: there is a debug console row', (tester) async {
      await openGroup(tester, 'Storage');
      await tester.ensureVisible(find.text('Debug console'));
      expect(find.text('Debug console'), findsOneWidget);
      expect(
        find.text('YouTube access, connection check and logs'),
        findsOneWidget,
      );
    });
  });
}
