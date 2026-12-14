// Playlists kept offline, the room check before a batch, and the notification
// tap that opens the Downloads page.

import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kuro_music/models/playlist_model.dart';
import 'package:kuro_music/models/song_model.dart';
import 'package:kuro_music/providers/library_provider.dart';
import 'package:kuro_music/providers/player_provider.dart';
import 'package:kuro_music/services/download_notification_service.dart';
import 'package:kuro_music/services/download_queue.dart';
import 'package:kuro_music/services/free_space.dart';
import 'package:kuro_music/services/network_kind.dart';
import 'package:kuro_music/services/offline_playlist_sync.dart';
import 'package:kuro_music/services/storage_service.dart';
import 'package:kuro_music/theme/app_theme.dart';
import 'package:kuro_music/ui/nav/app_navigator.dart';
import 'package:kuro_music/ui/player/download_all.dart';
import 'package:kuro_music/ui/player/download_gate.dart';
import 'package:kuro_music/ui/screens/downloads_screen.dart';
import 'package:kuro_music/ui/screens/playlist_detail_screen.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

SongModel _song(String id, {int seconds = 180}) => SongModel(
  id: id,
  title: 'Song $id',
  artist: 'Artist',
  thumbnailUrl: '',
  duration: Duration(seconds: seconds),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late LibraryProvider library;

  setUp(() async {
    SharedPreferences.setMockInitialValues({'kuro_smart_radio': false});
    StorageService().resetForTesting();
    NetworkType.override = () async => NetworkKind.wifi;
    FreeSpace.override = null;
    library = LibraryProvider();
    await pumpEventQueue(times: 40);
  });

  tearDown(() {
    NetworkType.override = null;
    FreeSpace.override = null;
    library.dispose();
  });

  group('the playlist model', () {
    test('remembers "Keep offline", and old saved playlists are not kept', () {
      final kept = PlaylistModel(id: 'a', title: 'A', keepOffline: true);
      expect(PlaylistModel.fromMap(kept.toMap()).keepOffline, isTrue);
      expect(kept.copyWith(title: 'B').keepOffline, isTrue);

      final old = PlaylistModel(id: 'b', title: 'B').toMap()
        ..remove('keepOffline');
      expect(PlaylistModel.fromMap(old).keepOffline, isFalse);
    });
  });

  group('the library', () {
    late String gym;

    setUp(() async {
      gym = await library.createPlaylist('Gym');
      await library.addSongsToPlaylist(gym, [_song('a'), _song('b')]);
    });

    test('lists what a playlist kept offline is missing, each song once', () async {
      final run = await library.createPlaylist('Run');
      await library.addSongsToPlaylist(run, [_song('b'), _song('c')]);
      expect(library.songsToKeepOffline(), isEmpty);

      await library.setKeepOffline(gym, true);
      await library.setKeepOffline(run, true);
      expect(library.songsToKeepOffline().map((s) => s.id), ['a', 'b', 'c']);

      await library.markDownloaded(_song('a'));
      expect(library.songsToKeepOffline().map((s) => s.id), ['b', 'c']);
      expect(library.keptOfflineWithMissing.map((p) => p.title), ['Gym', 'Run']);
    });

    test('the choice is saved', () async {
      await library.setKeepOffline(gym, true);
      expect(library.isKeptOffline(gym), isTrue);

      final again = LibraryProvider();
      addTearDown(again.dispose);
      await pumpEventQueue(times: 40);
      expect(again.isKeptOffline(gym), isTrue);
    });

    test('adding songs to a kept playlist asks for them to be fetched', () async {
      var asked = 0;
      library.onOfflineWanted = () => asked++;

      await library.addSongsToPlaylist(gym, [_song('x')]);
      expect(asked, 0, reason: 'not kept offline yet');

      await library.setKeepOffline(gym, true);
      expect(asked, 0, reason: 'switching on leaves the download to the caller');

      await library.addSongsToPlaylist(gym, [_song('y')]);
      await library.addSongToPlaylist(gym, _song('z'));
      expect(asked, 2);
    });

    test('a song deleted by hand is not fetched again, until asked for', () async {
      await library.setKeepOffline(gym, true);
      await library.markDownloaded(_song('a'));
      await library.deleteDownload('a');
      expect(library.songsToKeepOffline().map((s) => s.id), ['b']);

      // Switching the playlist off and on again is asking for all of it.
      await library.setKeepOffline(gym, false);
      await library.setKeepOffline(gym, true);
      expect(library.songsToKeepOffline().map((s) => s.id), ['a', 'b']);
    });

    test('deleting a download that no kept playlist holds leaves no trace', () async {
      await library.markDownloaded(_song('lone'));
      await library.deleteDownload('lone');
      await library.setKeepOffline(gym, true);
      expect(library.songsToKeepOffline().map((s) => s.id), ['a', 'b']);
    });
  });

  group('syncing playlists kept offline', () {
    late DownloadQueue queue;
    late Completer<bool> gate;
    late OfflinePlaylistSync sync;

    setUp(() async {
      gate = Completer<bool>();
      queue = DownloadQueue(
        fetch: (song, handle) => gate.future,
        limit: () async => 1,
        persist: (_) async {},
        maxAttempts: 1,
      );
      sync = OfflinePlaylistSync(
        library,
        queue: queue,
        delay: const Duration(milliseconds: 20),
      );
      final id = await library.createPlaylist('Gym');
      await library.addSongsToPlaylist(id, [_song('a'), _song('b')]);
      await library.setKeepOffline(id, true);
    });

    tearDown(() {
      gate.complete(true);
      sync.dispose();
      queue.dispose();
    });

    test('queues the missing songs under the playlist name', () async {
      expect(await sync.sync(), 2);
      expect(queue.total, 2);
      expect(queue.label, 'Gym');
    });

    test('does nothing when there is nothing missing', () async {
      await library.markDownloaded(_song('a'));
      await library.markDownloaded(_song('b'));
      expect(await sync.sync(), 0);
    });

    test('never spends mobile data, whatever the setting', () async {
      SharedPreferences.setMockInitialValues({'kuro_wifi_only_downloads': false});
      StorageService().resetForTesting();
      NetworkType.override = () async => NetworkKind.cellular;
      expect(await sync.sync(), 0);
      expect(queue.total, 0);
    });

    test('does nothing with no connection', () async {
      NetworkType.override = () async => NetworkKind.none;
      expect(await sync.sync(), 0);
    });

    test('does nothing when the phone is short of room', () async {
      FreeSpace.override = () async => 10 * 1024 * 1024;
      expect(await sync.sync(), 0);
      expect(queue.total, 0);
    });

    test('a burst of changes makes one sync', () async {
      library.onOfflineWanted = sync.schedule;
      final id = library.playlists.single.id;
      await library.addSongsToPlaylist(id, [_song('c')]);
      await library.addSongsToPlaylist(id, [_song('d')]);
      await library.addSongToPlaylist(id, _song('e'));
      expect(queue.total, 0, reason: 'waits for the burst to end');

      await Future<void>.delayed(const Duration(milliseconds: 80));
      expect(queue.total, 5);
    });
  });

  group('room for the songs', () {
    test('estimates by the length of the songs and the quality chosen', () {
      final songs = [_song('a'), _song('b')];
      // 180 s at 128 kbit/s is about 2.9 MB, a tenth more for the container.
      expect(FreeSpace.estimate(songs, 'standard'), 2 * 3168000);
      expect(FreeSpace.estimate(songs, 'low'), 2 * 1584000);
      expect(FreeSpace.estimate(songs, 'high'), 2 * 3960000);
      expect(
        FreeSpace.estimate([_song('x', seconds: 0)], 'standard'),
        FreeSpace.unknownSongBytes,
      );
    });

    test('is low when the songs and a reserve do not fit, never when unknown', () async {
      final songs = List.generate(10, (i) => _song('s$i'));
      final needed = FreeSpace.estimate(songs, 'standard');

      FreeSpace.override = () async => needed + FreeSpace.reserveBytes - 1;
      expect((await FreeSpace.check(songs)).low, isTrue);
      FreeSpace.override = () async => needed + FreeSpace.reserveBytes;
      expect((await FreeSpace.check(songs)).low, isFalse);
      FreeSpace.override = () async => null;
      expect((await FreeSpace.check(songs)).low, isFalse);
    });

    Future<void> pumpApp(
      WidgetTester tester,
      Future<void> Function(BuildContext context) onTap,
    ) => tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.darkTheme,
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () => onTap(context),
                child: const Text('Go'),
              ),
            ),
          ),
        ),
      ),
    );

    Future<void> press(WidgetTester tester) async {
      await tester.runAsync(() async {
        await tester.tap(find.text('Go'));
        await Future<void>.delayed(const Duration(milliseconds: 100));
      });
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
    }

    testWidgets('plenty of room: no question, and the toast says how much', (
      tester,
    ) async {
      FreeSpace.override = () async => 50 * 1024 * 1024 * 1024;
      final gate = Completer<bool>();
      final queue = DownloadQueue(
        fetch: (s, h) => gate.future,
        limit: () async => 1,
        persist: (_) async {},
      );
      addTearDown(queue.dispose);
      await pumpApp(
        tester,
        (context) => downloadAllOffline(
          context,
          [_song('a'), _song('b')],
          library,
          playlistTitle: 'Gym',
          queue: queue,
        ),
      );
      await press(tester);

      expect(find.text('Not much space left'), findsNothing);
      expect(find.text('Gym · about 6.0 MB'), findsOneWidget);
      expect(queue.total, 2);
      gate.complete(true);
      await tester.pump(const Duration(seconds: 5));
    });

    testWidgets('short of room: says so, and Cancel queues nothing', (
      tester,
    ) async {
      FreeSpace.override = () async => 20 * 1024 * 1024;
      final queue = DownloadQueue(
        fetch: (s, h) async => true,
        limit: () async => 1,
        persist: (_) async {},
      );
      addTearDown(queue.dispose);
      await pumpApp(
        tester,
        (context) => downloadAllOffline(
          context,
          [_song('a'), _song('b')],
          library,
          queue: queue,
        ),
      );
      await press(tester);

      expect(find.text('Not much space left'), findsOneWidget);
      expect(find.textContaining('These 2 songs need about 6.0 MB'), findsOneWidget);
      expect(find.textContaining('20.0 MB free'), findsOneWidget);

      await tester.tap(find.text('Cancel'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(queue.total, 0);
    });

    testWidgets('short of room: "Download anyway" goes ahead', (tester) async {
      FreeSpace.override = () async => 20 * 1024 * 1024;
      final gate = Completer<bool>();
      final queue = DownloadQueue(
        fetch: (s, h) => gate.future,
        limit: () async => 1,
        persist: (_) async {},
      );
      addTearDown(queue.dispose);
      await pumpApp(
        tester,
        (context) => queueSongDownload(context, _song('a'), library, queue: queue),
      );
      await press(tester);
      expect(find.textContaining('This song needs about'), findsOneWidget);

      await tester.runAsync(() async {
        await tester.tap(find.text('Download anyway'));
        await Future<void>.delayed(const Duration(milliseconds: 100));
      });
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(queue.total, 1);
      gate.complete(true);
      await tester.pump(const Duration(seconds: 5));
    });

    testWidgets('the question is the same for any caller', (tester) async {
      FreeSpace.override = () async => 1024;
      bool? answer;
      await pumpApp(tester, (context) async {
        answer = await haveRoomFor(context, [_song('a')]);
      });
      await press(tester);
      await tester.runAsync(() async {
        await tester.tap(find.text('Cancel'));
        await Future<void>.delayed(const Duration(milliseconds: 100));
      });
      await tester.pump();
      expect(answer, isFalse);
    });
  });

  group('the switch on the playlist page', () {
    testWidgets('keeps the playlist offline and shows it', (tester) async {
      tester.view.physicalSize = const Size(800, 2000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final id = await library.createPlaylist('Mix');
      final playlist = library.playlists.single;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
            const MethodChannel('plugins.flutter.io/path_provider'),
            (call) async => Directory.systemTemp.path,
          );
      addTearDown(
        () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(
              const MethodChannel('plugins.flutter.io/path_provider'),
              null,
            ),
      );
      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<PlayerProvider>(
              create: (_) => PlayerProvider(),
            ),
            ChangeNotifierProvider<LibraryProvider>.value(value: library),
          ],
          child: MaterialApp(
            theme: AppTheme.darkTheme,
            home: PlaylistDetailScreen(playlist: playlist),
          ),
        ),
      );
      await tester.pump();
      expect(find.text('Kept offline'), findsNothing);

      await tester.tap(find.bySemanticsLabel('More').first);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.text('Keep offline'), findsOneWidget);

      await tester.runAsync(() async {
        await tester.tap(find.byType(Switch));
        await Future<void>.delayed(const Duration(milliseconds: 100));
      });
      await tester.pump(const Duration(milliseconds: 400));

      expect(library.isKeptOffline(id), isTrue);
      expect(find.text('Kept offline'), findsWidgets);
      await tester.pump(const Duration(seconds: 5));
    });
  });

  group('tapping the notification', () {
    late DownloadNotificationService service;

    setUp(() => service = DownloadNotificationService(isTesting: true));

    test('opens the Downloads page; its buttons do not', () {
      var opened = 0;
      service.onOpenRequested = () => opened++;

      service.handleResponse(
        const NotificationResponse(
          notificationResponseType: NotificationResponseType.selectedNotification,
        ),
      );
      expect(opened, 1);

      service.handleResponse(
        const NotificationResponse(
          notificationResponseType:
              NotificationResponseType.selectedNotificationAction,
          actionId: DownloadNotificationService.actionPauseDownload,
        ),
      );
      expect(opened, 1);
      DownloadQueue.shared.resume();
    });

    testWidgets('the page opens from outside, once', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          navigatorKey: appNavigatorKey,
          theme: AppTheme.darkTheme,
          home: const Scaffold(body: Text('Home')),
        ),
      );

      openDownloadsFromOutside();
      await tester.pumpAndSettle();
      expect(find.byType(DownloadsScreen), findsOneWidget);

      openDownloadsFromOutside();
      await tester.pumpAndSettle();
      expect(find.byType(DownloadsScreen), findsOneWidget);

      appNavigatorKey.currentState!.pop();
      await tester.pumpAndSettle();
      expect(find.text('Home'), findsOneWidget);
    });

    test('a start from the notification is reported once', () {
      expect(service.takeLaunchedFromNotification(), isFalse);
    });
  });
}
