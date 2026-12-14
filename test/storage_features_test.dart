// The storage batch: play counts, the per-playlist size and "Remove downloads",
// the storage limit (least played go first), the download quality, "only while
// charging", "download my most played", and "Add all" on an album.

import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kuro_music/models/play_counts.dart';
import 'package:kuro_music/models/song_model.dart';
import 'package:kuro_music/providers/library_provider.dart';
import 'package:kuro_music/providers/player_provider.dart';
import 'package:kuro_music/providers/playlist_pick_session.dart';
import 'package:kuro_music/providers/settings_provider.dart';
import 'package:kuro_music/services/download_queue.dart';
import 'package:kuro_music/services/download_storage.dart';
import 'package:kuro_music/services/free_space.dart';
import 'package:kuro_music/services/network_kind.dart';
import 'package:kuro_music/services/offline_playlist_sync.dart';
import 'package:kuro_music/services/power_state.dart';
import 'package:kuro_music/services/storage_service.dart';
import 'package:kuro_music/services/stream_quality.dart';
import 'package:kuro_music/theme/app_theme.dart';
import 'package:kuro_music/ui/library/playlist_downloads.dart';
import 'package:kuro_music/ui/library/playlist_pick_scope.dart';
import 'package:kuro_music/ui/screens/playlist_storage_screen.dart';
import 'package:kuro_music/ui/screens/settings_screen.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

SongModel _song(String id, {int seconds = 180}) => SongModel(
  id: id,
  title: 'Song $id',
  artist: 'Artist',
  thumbnailUrl: '',
  duration: Duration(seconds: seconds),
);

const _mb = 1024 * 1024;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory home;
  late LibraryProvider library;

  setUp(() async {
    home = await Directory.systemTemp.createTemp('kuro_storage_test');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          (call) async => home.path,
        );
    SharedPreferences.setMockInitialValues({'kuro_smart_radio': false});
    StorageService().resetForTesting();
    NetworkType.override = () async => NetworkKind.wifi;
    FreeSpace.override = () async => 100 * 1024 * _mb;
    PowerState.override = null;
    OfflinePlaylistSync.lowSpace.value = null;
    library = LibraryProvider();
    await pumpEventQueue(times: 40);
  });

  tearDown(() async {
    NetworkType.override = null;
    FreeSpace.override = null;
    PowerState.override = null;
    OfflinePlaylistSync.lowSpace.value = null;
    library.dispose();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          null,
        );
    await home.delete(recursive: true);
  });

  /// Puts a saved file of [bytes] where playback finds it and lists the song
  /// as downloaded.
  Future<void> download(String id, int bytes) async {
    final dir = Directory('${home.path}/kuro_cache')
      ..createSync(recursive: true);
    File('${dir.path}/$id.m4a').writeAsBytesSync(List.filled(bytes, 1));
    await library.markDownloaded(_song(id));
  }

  Future<void> plays(String id, int times) async {
    for (var i = 0; i < times; i++) {
      await library.addToHistory(_song(id));
    }
  }

  group('play counts', () {
    test('count plays and list the most played first', () {
      final counts = PlayCounts();
      for (var i = 0; i < 3; i++) {
        counts.record(_song('a'));
      }
      for (var i = 0; i < 5; i++) {
        counts.record(_song('b'));
      }
      counts.record(_song('c'));
      expect(counts.countOf('b'), 5);
      expect(counts.countOf('zzz'), 0);
      expect(counts.top(10).map((s) => s.id), [
        'b',
        'a',
      ], reason: 'one play is not "most played"');
      expect(counts.top(10, minPlays: 1).map((s) => s.id), ['b', 'a', 'c']);
      expect(counts.top(1).map((s) => s.id), ['b']);
      expect(counts.top(0), isEmpty);
    });

    test('keep only the most played songs', () {
      final counts = PlayCounts();
      for (var i = 0; i < PlayCounts.maxSongs; i++) {
        counts.record(_song('s$i'));
        counts.record(_song('s$i'));
      }
      counts.record(_song('new'));
      expect(counts.length, PlayCounts.maxSongs);
      expect(counts.countOf('new'), 0, reason: 'the least played goes');
    });

    test('survive being saved, and bad data', () {
      final counts = PlayCounts()
        ..record(_song('a'))
        ..record(_song('a'));
      final back = PlayCounts.fromJson(counts.toJson());
      expect(back.countOf('a'), 2);
      expect(back.top(5).single.title, 'Song a');
      expect(PlayCounts.fromJson('not json').length, 0);
      expect(PlayCounts.fromJson(null).length, 0);
    });

    test(
      'are kept by the library across restarts and cleared with history',
      () async {
        await plays('a', 3);
        expect(library.playCount('a'), 3);
        expect(library.topPlayed(5).single.id, 'a');

        final again = LibraryProvider();
        addTearDown(again.dispose);
        await pumpEventQueue(times: 40);
        expect(again.playCount('a'), 3);

        await again.clearHistory();
        expect(again.playCount('a'), 0);
      },
    );
  });

  group('which downloads go first', () {
    Map<String, int> sizes(Map<String, int> mb) => {
      for (final e in mb.entries) e.key: e.value * _mb,
    };

    test('nothing happens under the limit, or with none', () {
      expect(
        chooseEvictions(
          capBytes: 10 * _mb,
          sizes: sizes({'a': 4, 'b': 4}),
          plays: const {},
          newestFirst: const ['a', 'b'],
        ),
        isEmpty,
      );
      expect(
        chooseEvictions(
          capBytes: 0,
          sizes: sizes({'a': 400}),
          plays: const {},
          newestFirst: const ['a'],
        ),
        isEmpty,
      );
    });

    test(
      'the least played go first, then the oldest, and it stops once under',
      () {
        final chosen = chooseEvictions(
          capBytes: 6 * _mb,
          sizes: sizes({'new': 4, 'old': 4, 'loved': 4}),
          plays: const {'loved': 9, 'new': 1, 'old': 1},
          newestFirst: const ['new', 'old', 'loved'],
        );
        expect(chosen, ['old', 'new'], reason: '12 MB down to 4 MB');
        expect(
          chooseEvictions(
            capBytes: 9 * _mb,
            sizes: sizes({'new': 4, 'old': 4, 'loved': 4}),
            plays: const {'loved': 9, 'new': 1, 'old': 1},
            newestFirst: const ['new', 'old', 'loved'],
          ),
          ['old'],
        );
      },
    );

    test('never touch what is kept offline or was saved just now', () {
      final chosen = chooseEvictions(
        capBytes: 1 * _mb,
        sizes: sizes({'kept': 4, 'fresh': 4, 'spare': 4}),
        plays: const {},
        newestFirst: const ['kept', 'fresh', 'spare'],
        protectedIds: const {'kept'},
        recentIds: const {'fresh'},
      );
      expect(chosen, ['spare']);
    });
  });

  group('size of each playlist', () {
    test('counts the downloaded songs of each, biggest first', () async {
      final big = await library.createPlaylist('Big');
      final small = await library.createPlaylist('Small');
      await library.createPlaylist('Empty');
      await library.addSongsToPlaylist(big, [
        _song('a'),
        _song('b'),
        _song('x'),
      ]);
      await library.addSongsToPlaylist(small, [_song('b')]);
      final rows = playlistStorage(
        library.playlists,
        downloaded: const {'a', 'b'},
        sizes: {'a': 3 * _mb, 'b': 2 * _mb},
      );
      expect(rows.map((r) => r.playlist.title), ['Big', 'Small']);
      expect(rows.first.songs, 2);
      expect(rows.first.bytes, 5 * _mb);
      expect(rows.last.bytes, 2 * _mb, reason: 'a shared song counts in both');
    });
  });

  group('Remove downloads', () {
    test(
      'removes a playlist\'s downloads and turns Keep offline off',
      () async {
        final id = await library.createPlaylist('Gym');
        await library.addSongsToPlaylist(id, [_song('a'), _song('b')]);
        await library.setKeepOffline(id, true);
        await download('a', 2048);
        await download('b', 2048);
        await download('other', 2048);

        expect(await library.removePlaylistDownloads(id), 2);

        expect(library.downloadedSongIds, {'other'});
        expect(library.isKeptOffline(id), isFalse);
        expect(library.songsToKeepOffline(), isEmpty);
        expect(
          File('${home.path}/kuro_cache/a.m4a').existsSync(),
          isFalse,
          reason: 'the file is gone, not just the listing',
        );
        expect(
          library.playlists.single.songs,
          hasLength(2),
          reason: 'the songs stay in the playlist',
        );
      },
    );

    test('keeps a song another playlist kept offline still needs', () async {
      final gym = await library.createPlaylist('Gym');
      final road = await library.createPlaylist('Road');
      await library.addSongsToPlaylist(gym, [_song('a'), _song('b')]);
      await library.addSongsToPlaylist(road, [_song('b')]);
      await library.setKeepOffline(road, true);
      await download('a', 2048);
      await download('b', 2048);

      expect(library.removableDownloads(gym), {'a'});
      expect(await library.removePlaylistDownloads(gym), 1);
      expect(library.downloadedSongIds, {'b'});
    });

    test(
      'a hand-deleted most played song is not fetched straight back',
      () async {
        await plays('a', 3);
        await download('a', 2048);
        await library.deleteDownload('a');
        expect(library.isSkippedOffline('a'), isTrue);
      },
    );

    test('a song deleted by the storage limit is remembered', () async {
      await download('a', 2048);
      await library.deleteDownloads(['a'], remember: true);
      expect(library.isSkippedOffline('a'), isTrue);
      await library.markDownloaded(_song('a'));
      expect(
        library.isSkippedOffline('a'),
        isFalse,
        reason: 'downloading it again by hand forgets that',
      );
    });
  });

  group('the storage limit', () {
    test('deletes the least played downloads on disk until under it', () async {
      await plays('loved', 5);
      await plays('some', 2);
      await download('loved', 400 * 1024);
      await download('some', 400 * 1024);
      await download('never', 400 * 1024);
      await StorageService().setDownloadCapMB(1);

      // Everything was saved a moment ago, so nothing counts as "recent" here.
      final storage = DownloadStorage(library, recentFor: Duration.zero);
      final removed = await storage.enforceCap();

      expect(removed, ['never']);
      expect(library.downloadedSongIds, {'loved', 'some'});
      expect(File('${home.path}/kuro_cache/never.m4a').existsSync(), isFalse);
      expect(await storage.usedBytes(), 2 * 400 * 1024);
    });

    test('leaves songs saved in the last day alone', () async {
      await download('a', 600 * 1024);
      await download('b', 600 * 1024);
      await StorageService().setDownloadCapMB(1);
      expect(await DownloadStorage(library).enforceCap(), isEmpty);
      expect(library.downloadedSongIds, {'a', 'b'});
    });

    test('does nothing with no limit', () async {
      await download('a', 600 * 1024);
      expect(
        await DownloadStorage(library, recentFor: Duration.zero).enforceCap(),
        isEmpty,
      );
    });
  });

  group('download quality', () {
    test('follows the stream quality until one is chosen', () async {
      final storage = StorageService();
      expect(
        await storage.getDownloadQuality(),
        DownloadQuality.sameAsStreaming,
      );
      await storage.setAudioQuality(StreamQuality.low);
      expect(await storage.getEffectiveDownloadQuality(), StreamQuality.low);

      await storage.setDownloadQuality(StreamQuality.high);
      expect(await storage.getEffectiveDownloadQuality(), StreamQuality.high);
      expect(
        await storage.getAudioQuality(),
        StreamQuality.low,
        reason: 'streaming is untouched',
      );
    });

    test('an unknown saved value means "same as streaming"', () {
      expect(
        DownloadQuality.normalise('weird'),
        DownloadQuality.sameAsStreaming,
      );
      expect(DownloadQuality.normalise(null), DownloadQuality.sameAsStreaming);
      expect(DownloadQuality.normalise('high'), 'high');
    });

    test('the room check estimates with the download quality', () async {
      await StorageService().setAudioQuality(StreamQuality.low);
      await StorageService().setDownloadQuality(StreamQuality.high);
      final space = await FreeSpace.check([_song('a')]);
      expect(
        space.needed,
        FreeSpace.estimate([_song('a')], StreamQuality.high),
      );
    });
  });

  group('syncing with the new settings', () {
    late DownloadQueue queue;
    late OfflinePlaylistSync sync;

    setUp(() {
      queue = DownloadQueue(
        fetch: (song, handle) => Completer<bool>().future,
        limit: () async => 5,
        persist: (_) async {},
        maxAttempts: 1,
      );
      sync = OfflinePlaylistSync(library, queue: queue);
    });

    tearDown(() {
      queue.cancelAll();
      sync.dispose();
      queue.dispose();
    });

    Future<String> keptPlaylist() async {
      final id = await library.createPlaylist('Gym');
      await library.addSongsToPlaylist(id, [_song('a'), _song('b')]);
      await library.setKeepOffline(id, true);
      return id;
    }

    test(
      'only while charging: waits on battery, goes when plugged in',
      () async {
        await keptPlaylist();
        await StorageService().setChargingOnly(true);

        PowerState.override = () async => false;
        expect(await sync.sync(), 0);

        PowerState.override = () async => true;
        expect(await sync.sync(), 2);
      },
    );

    test('only while charging: not knowing is no reason to wait', () async {
      await keptPlaylist();
      await StorageService().setChargingOnly(true);
      PowerState.override = () async => null;
      expect(await sync.sync(), 2);
    });

    test('off by default: battery makes no difference', () async {
      await keptPlaylist();
      PowerState.override = () async => false;
      expect(await sync.sync(), 2);
    });

    test(
      'most played songs are fetched when asked for, not otherwise',
      () async {
        await plays('hit', 4);
        await plays('ok', 2);
        await plays('once', 1);
        expect(await sync.sync(), 0, reason: 'off by default');

        await StorageService().setAutoDownloadCount(1);
        expect(await sync.sync(), 1);
        expect(queue.tasks.single.song.id, 'hit');
        expect(queue.label, 'Most played');
      },
    );

    test(
      'most played skips what is on the phone or was deleted by hand',
      () async {
        await plays('hit', 4);
        await plays('ok', 3);
        await download('hit', 2048);
        await StorageService().setAutoDownloadCount(5);
        expect(await sync.sync(), 1);
        expect(queue.tasks.single.song.id, 'ok');
        queue.cancelAll();

        await download('ok', 2048);
        await library.deleteDownloads(['ok'], remember: true);
        expect(library.isSkippedOffline('ok'), isTrue);
        expect(await sync.sync(), 0);
      },
    );

    test('most played is trimmed to the room under the storage limit', () async {
      await plays('a', 5);
      await plays('b', 4);
      await plays('c', 3);
      await StorageService().setAutoDownloadCount(10);
      // About 4 MB a song at 3 minutes (standard: 3168000 bytes): room for one.
      await StorageService().setDownloadCapMB(4);
      expect(await sync.sync(), 1);
      expect(queue.tasks.single.song.id, 'a');
    });

    Future<void> like(String id) => library.toggleFavorite(_song(id));

    test('favourites are fetched when asked for, not otherwise', () async {
      await like('a');
      await like('b');
      expect(await sync.sync(), 0, reason: 'off by default');

      await StorageService().setKeepFavorites(true);
      expect(await sync.sync(), 2);
      expect(queue.tasks.map((t) => t.song.id).toSet(), {'a', 'b'});
      expect(queue.label, 'Favourites');
    });

    test(
      'favourites wait for Wi-Fi and for the charger like the rest',
      () async {
        await like('a');
        await StorageService().setKeepFavorites(true);

        NetworkType.override = () async => NetworkKind.cellular;
        expect(await sync.sync(), 0);

        NetworkType.override = () async => NetworkKind.wifi;
        await StorageService().setChargingOnly(true);
        PowerState.override = () async => false;
        expect(await sync.sync(), 0);
        PowerState.override = () async => true;
        expect(await sync.sync(), 1);
      },
    );

    test('favourites on the phone or deleted by hand are left alone', () async {
      await like('a');
      await like('b');
      await download('a', 2048);
      await StorageService().setKeepFavorites(true);
      expect(await sync.sync(), 1);
      expect(queue.tasks.single.song.id, 'b');
      queue.cancelAll();

      await download('b', 2048);
      await library.deleteDownloads(['b'], remember: true);
      expect(await sync.sync(), 0);
    });

    test(
      'favourites get the room under the limit before most played',
      () async {
        await plays('hit', 5);
        await like('fav');
        await StorageService().setAutoDownloadCount(10);
        await StorageService().setKeepFavorites(true);
        // Room for one song only.
        await StorageService().setDownloadCapMB(4);
        expect(await sync.sync(), 1);
        expect(queue.tasks.single.song.id, 'fav');
      },
    );

    test('a liked song that is also most played is fetched once', () async {
      await plays('hit', 5);
      await like('hit');
      await StorageService().setAutoDownloadCount(10);
      await StorageService().setKeepFavorites(true);
      expect(await sync.sync(), 1);
      expect(queue.label, 'Favourites');
    });

    test('both sources together are named for both', () async {
      await plays('hit', 5);
      await like('fav');
      await StorageService().setAutoDownloadCount(10);
      await StorageService().setKeepFavorites(true);
      expect(await sync.sync(), 2);
      expect(queue.label, 'Favourites and most played');
    });

    test(
      'a playlist kept offline that does not fit the limit says so',
      () async {
        await keptPlaylist();
        await StorageService().setDownloadCapMB(1);
        expect(await sync.sync(), 0);
        final notice = OfflinePlaylistSync.lowSpace.value;
        expect(notice, isNotNull);
        expect(notice!.overLimit, isTrue);
        expect(notice.songs, 2);
        expect(notice.message, 'Storage limit reached, 2 songs are waiting');
        expect(notice.detail, contains('Raise the limit'));
      },
    );

    test('changing a setting applies the limit at once', () async {
      await download('a', 600 * 1024);
      await download('b', 600 * 1024);
      await StorageService().setDownloadCapMB(1);
      final strict = OfflinePlaylistSync(
        library,
        queue: queue,
        downloads: DownloadStorage(library, recentFor: Duration.zero),
      );
      addTearDown(strict.dispose);
      final told = strict.removedForLimit.first;
      await strict.settingsChanged();
      expect(await told, 1);
      expect(library.downloadedSongIds, hasLength(1));
    });
  });

  group('the settings', () {
    test('start off, and are saved', () async {
      final settings = SettingsProvider();
      addTearDown(settings.dispose);
      await settings.whenReady;
      expect(settings.downloadQuality, DownloadQuality.sameAsStreaming);
      expect(settings.downloadCapMB, 0);
      expect(settings.chargingOnly, isFalse);
      expect(settings.autoDownloadCount, 0);

      await settings.setDownloadQuality(StreamQuality.high);
      await settings.setDownloadCapMB(5120);
      await settings.setChargingOnly(true);
      await settings.setAutoDownloadCount(25);

      final again = SettingsProvider();
      addTearDown(again.dispose);
      await again.whenReady;
      expect(again.downloadQuality, StreamQuality.high);
      expect(again.downloadCapMB, 5120);
      expect(again.chargingOnly, isTrue);
      expect(again.autoDownloadCount, 25);
    });
  });

  group('on screen', () {
    Future<void> pump(WidgetTester tester, Widget home) async {
      tester.view.physicalSize = const Size(900, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<LibraryProvider>.value(value: library),
            ChangeNotifierProvider<PlayerProvider>.value(
              value: PlayerProvider(
                hooks: PlayerTestHooks(
                  loadAudio: (song, isStale, progress) async => true,
                  loadStallTimeout: const Duration(hours: 1),
                ),
              ),
            ),
          ],
          child: MaterialApp(theme: AppTheme.darkTheme, home: home),
        ),
      );
      await tester.pump();
    }

    testWidgets('the storage page lists playlists with their size', (
      tester,
    ) async {
      final id = await library.createPlaylist('Gym');
      await library.addSongsToPlaylist(id, [_song('a'), _song('b')]);
      await library.markDownloaded(_song('a'));
      await library.markDownloaded(_song('b'));
      await pump(
        tester,
        PlaylistStorageScreen(
          sizes: () async => {'a': 3 * _mb, 'b': 2 * _mb},
          capMB: 10,
        ),
      );
      await tester.pump();
      await tester.pump();

      expect(find.text('5.0 MB of downloads'), findsOneWidget);
      expect(find.text('Gym'), findsOneWidget);
      expect(find.textContaining('2 songs · 5.0 MB'), findsOneWidget);
      expect(find.byType(LinearProgressIndicator), findsOneWidget);
    });

    testWidgets('Remove asks first, then frees the playlist', (tester) async {
      final id = await library.createPlaylist('Gym');
      await library.addSongsToPlaylist(id, [_song('a')]);
      await download('a', 2048);
      await pump(
        tester,
        PlaylistStorageScreen(sizes: () async => {'a': 2 * _mb}, capMB: 0),
      );
      await tester.pump();
      await tester.pump();

      await tester.tap(find.text('Remove'));
      await tester.pump();
      await tester.pump();
      expect(find.text('Remove 1 download?'), findsOneWidget);
      expect(find.textContaining('frees 2.0 MB'), findsOneWidget);

      await tester.tap(find.text('Cancel'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(library.downloadedSongIds, {'a'});

      await tester.tap(find.text('Remove'));
      await tester.pump();
      await tester.pump();
      await tester.tap(find.widgetWithText(TextButton, 'Remove'));
      await tester.pump();
      // Each file step finishes in real time, then is handed on by a pump.
      for (var i = 0; i < 25; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 15)),
        );
        await tester.pump();
      }
      await tester.pump(const Duration(seconds: 4));

      expect(library.downloadedSongIds, isEmpty);
    });

    testWidgets('a playlist says how much of it is downloaded', (tester) async {
      final id = await library.createPlaylist('Gym');
      await library.addSongsToPlaylist(id, [_song('a'), _song('b')]);
      await library.markDownloaded(_song('a'));
      await pump(
        tester,
        Scaffold(
          body: PlaylistDownloadsInfo(
            playlist: library.playlists.single,
            library: library,
            sizes: () async => {'a': 3 * _mb},
          ),
        ),
      );
      await tester.pump();
      expect(find.text('1 song downloaded · 3.0 MB'), findsOneWidget);
    });

    testWidgets('the Storage settings show the new rows and save changes', (
      tester,
    ) async {
      late SettingsProvider settings;
      await tester.runAsync(() async {
        settings = SettingsProvider();
        await settings.whenReady;
      });
      addTearDown(settings.dispose);
      tester.view.physicalSize = const Size(390, 3000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<SettingsProvider>.value(value: settings),
            ChangeNotifierProvider<LibraryProvider>.value(value: library),
            ChangeNotifierProvider<PlayerProvider>.value(
              value: PlayerProvider(
                hooks: PlayerTestHooks(
                  loadAudio: (s, i, p) async => true,
                  loadStallTimeout: const Duration(hours: 1),
                ),
              ),
            ),
          ],
          child: MaterialApp(
            theme: AppTheme.darkTheme,
            home: const SettingsScreen(),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(find.text('Storage').first);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      expect(find.text('Download quality'), findsOneWidget);
      expect(find.text('Storage limit for downloads'), findsOneWidget);
      expect(find.text('Only while charging'), findsOneWidget);
      expect(find.text('Download my most played'), findsOneWidget);
      expect(find.text('No limit'), findsOneWidget);

      await tester.ensureVisible(find.text('Only while charging'));
      await tester.tap(find.text('Only while charging'));
      await tester.pump(const Duration(milliseconds: 400));
      expect(settings.chargingOnly, isTrue);

      await tester.ensureVisible(find.text('Storage limit for downloads'));
      await tester.tap(find.text('Storage limit for downloads'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.tap(find.text('5.0 GB'));
      await tester.pump();
      expect(settings.downloadCapMB, 5120);
      for (var i = 0; i < 10; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 15)),
        );
        await tester.pump();
      }
    });
  });

  group('Add all', () {
    late String playlistId;

    setUp(() async {
      playlistId = await library.createPlaylist('Gym');
      await library.addSongsToPlaylist(playlistId, [_song('a')]);
    });

    Future<void> pumpButton(
      WidgetTester tester,
      List<SongModel> songs, {
      PlaylistPickSession? session,
    }) async {
      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<LibraryProvider>.value(value: library),
          ],
          child: MaterialApp(
            theme: AppTheme.darkTheme,
            home: Scaffold(
              body: PlaylistPickScope(
                session: session,
                child: Center(child: AddAllButton(songs: songs)),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
    }

    testWidgets('adds the whole album to the playlist used last', (
      tester,
    ) async {
      await library.rememberPlaylist(playlistId);
      await pumpButton(tester, [_song('a'), _song('b'), _song('c')]);
      await tester.tap(find.byTooltip('Add all to playlist'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(library.playlists.single.songs.map((s) => s.id), ['a', 'b', 'c']);
      expect(find.text('Added 2 songs'), findsOneWidget);
      expect(find.text('Gym · 1 already there'), findsOneWidget);
      await tester.pump(const Duration(seconds: 5));
    });

    testWidgets('in add-songs mode it adds to that playlist and counts it', (
      tester,
    ) async {
      final other = await library.createPlaylist('Other');
      final session = PlaylistPickSession(
        playlistId: other,
        playlistTitle: 'Other',
      );
      addTearDown(session.dispose);
      await pumpButton(tester, [_song('b'), _song('c')], session: session);
      await tester.tap(find.byTooltip('Add all to playlist'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(session.addedCount, 2);
      expect(library.playlistHasSong(other, 'b'), isTrue);
      expect(find.text('Added 2 songs'), findsOneWidget);
      await tester.pump(const Duration(seconds: 5));
    });

    testWidgets('with no playlist used yet it asks which one', (tester) async {
      await pumpButton(tester, [_song('b')]);
      await tester.tap(find.byTooltip('Add all to playlist'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      expect(find.text('Add to playlist'), findsOneWidget);
      await tester.tap(find.text('Gym'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      expect(library.playlistHasSong(playlistId, 'b'), isTrue);
      await tester.pump(const Duration(seconds: 5));
    });
  });
}
