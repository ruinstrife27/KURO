import 'dart:async';

import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kuro_music/models/song_model.dart';
import 'package:kuro_music/services/download_notification_service.dart';
import 'package:kuro_music/services/download_queue.dart';

SongModel _song(String id, [String? title]) => SongModel(
      id: id,
      title: title ?? 'Song $id',
      artist: 'Artist',
      thumbnailUrl: '',
      duration: const Duration(minutes: 3),
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late DownloadNotificationService service;

  setUp(() {
    service = DownloadNotificationService(isTesting: true);
    service.isInitialized = true;
  });

  group('DownloadNotificationService', () {
    test('showProgress records correct title, body, and ongoing state', () async {
      await service.showProgress(
        done: 2,
        total: 10,
        currentSongTitle: 'Midnight City',
      );

      expect(service.testRecords.length, 1);
      final record = service.testRecords.first;
      expect(record.id, DownloadNotificationService.downloadNotificationId);
      expect(record.title, 'Downloading (2/10)');
      expect(record.body, 'Midnight City');
      expect(record.done, 2);
      expect(record.total, 10);
      expect(record.ongoing, isTrue);
    });

    test('showProgress formats single song download properly', () async {
      await service.showProgress(
        done: 0,
        total: 1,
        currentSongTitle: 'Single Song',
      );

      expect(service.testRecords.length, 1);
      final record = service.testRecords.first;
      expect(record.title, 'Downloading song');
      expect(record.body, 'Single Song');
      expect(record.done, 0);
      expect(record.total, 1);
      expect(record.ongoing, isTrue);
    });

    test('showComplete records success status correctly', () async {
      await service.showComplete(saved: 5, failed: const []);

      expect(service.testRecords.length, 1);
      final record = service.testRecords.first;
      expect(record.title, 'Download complete');
      expect(record.body, '5 songs saved offline');
      expect(record.done, 5);
      expect(record.total, 5);
      expect(record.ongoing, isFalse);
    });

    test('showComplete with playlistTitle records playlist downloaded title and body', () async {
      await service.showComplete(
        saved: 12,
        failed: const [],
        playlistTitle: 'Summer Hits',
      );

      expect(service.testRecords.length, 1);
      final record = service.testRecords.first;
      expect(record.title, 'Playlist downloaded');
      expect(record.body, '"Summer Hits" (12 songs) is ready offline');
      expect(record.done, 12);
      expect(record.total, 12);
      expect(record.ongoing, isFalse);
    });

    test('showComplete with playlistTitle and partial failures formats body cleanly', () async {
      await service.showComplete(
        saved: 10,
        failed: [_song('x'), _song('y')],
        playlistTitle: 'Roadtrip',
      );

      expect(service.testRecords.length, 1);
      final record = service.testRecords.first;
      expect(record.title, 'Playlist download finished');
      expect(record.body, '10 saved from "Roadtrip", 2 failed');
      expect(record.ongoing, isFalse);
    });

    test('showCancelled with playlistTitle records playlist title', () async {
      await service.showCancelled(saved: 3, playlistTitle: 'Workout Beats');

      expect(service.testRecords.length, 1);
      final record = service.testRecords.first;
      expect(record.title, 'Playlist download cancelled');
      expect(record.body, '3 songs saved');
      expect(record.ongoing, isFalse);
    });

    test('showComplete records partial failures correctly', () async {
      await service.showComplete(
        saved: 3,
        failed: [_song('a'), _song('b')],
      );

      expect(service.testRecords.length, 1);
      final record = service.testRecords.first;
      expect(record.title, 'Download finished');
      expect(record.body, '3 saved, 2 failed');
      expect(record.done, 3);
      expect(record.total, 5);
      expect(record.ongoing, isFalse);
    });

    test('showCancelled records cancellation status correctly', () async {
      await service.showCancelled(saved: 4);

      expect(service.testRecords.length, 1);
      final record = service.testRecords.first;
      expect(record.title, 'Download cancelled');
      expect(record.body, '4 songs saved');
      expect(record.done, 4);
      expect(record.ongoing, isFalse);
    });

    test('dismiss clears recorded notifications', () async {
      await service.showProgress(done: 1, total: 3);
      expect(service.testRecords.isNotEmpty, isTrue);

      await service.dismiss();
      expect(service.testRecords.isEmpty, isTrue);
    });

    test('showProgress shows a paused run, with how many failed', () async {
      await service.showProgress(
        done: 3,
        total: 9,
        currentSongTitle: 'Midnight City',
        paused: true,
        failed: 2,
      );
      final record = service.testRecords.single;
      expect(record.title, 'Download paused (3/9)');
      expect(record.body, 'Midnight City · 2 failed');
    });

    test('the buttons on the notification drive the queue', () async {
      final gate = Completer<bool>();
      final queue = DownloadQueue(
        fetch: (song, handle) => gate.future,
        limit: () async => 1,
        persist: (_) async {},
        retryDelay: Duration.zero,
        maxAttempts: 1,
      );
      addTearDown(queue.dispose);
      queue.enqueue([_song('a'), _song('b')]);
      await pumpEventQueue();

      DownloadNotificationService.runAction(
        DownloadNotificationService.actionPauseDownload,
        queue,
      );
      expect(queue.paused, isTrue);
      DownloadNotificationService.runAction(
        DownloadNotificationService.actionResumeDownload,
        queue,
      );
      expect(queue.paused, isFalse);

      // The same buttons pressed while the app is in the background arrive at
      // the top-level handler, which reaches the shared queue.
      DownloadQueue.shared.enqueue(const []);
      downloadNotificationActionHandler(
        const NotificationResponse(
          notificationResponseType:
              NotificationResponseType.selectedNotificationAction,
          actionId: DownloadNotificationService.actionPauseDownload,
        ),
      );
      expect(DownloadQueue.shared.paused, isTrue);
      DownloadQueue.shared.resume();

      DownloadNotificationService.runAction(
        DownloadNotificationService.actionCancelDownload,
        queue,
      );
      gate.complete(true);
      await pumpEventQueue();
      expect(queue.busy, isFalse);
    });
  });

  group('following a queue', () {
    late DownloadQueue queue;
    late Completer<bool> gate;

    setUp(() {
      gate = Completer<bool>();
      queue = DownloadQueue(
        fetch: (song, handle) async => song.id == 'a' ? gate.future : true,
        limit: () async => 1,
        persist: (_) async {},
        retryDelay: Duration.zero,
        maxAttempts: 1,
      );
      service.bind(queue);
    });

    tearDown(() {
      service.unbind();
      queue.dispose();
    });

    test('shows progress while it works and the result at the end', () async {
      queue.enqueue([_song('a', 'Track 1'), _song('b', 'Track 2')]);
      await Future<void>.delayed(const Duration(milliseconds: 60));

      final running = service.testRecords.where((r) => r.ongoing);
      expect(running, isNotEmpty);
      expect(running.last.title, 'Downloading (0/2)');
      expect(running.last.body, 'Track 1');

      gate.complete(true);
      await Future<void>.delayed(const Duration(milliseconds: 60));

      final last = service.testRecords.last;
      expect(last.ongoing, isFalse);
      expect(last.title, 'Download complete');
      expect(last.body, '2 songs saved offline');
    });

    test('names the playlist when the songs came from one', () async {
      queue.enqueue([_song('a'), _song('b')], label: 'Chill Vibes');
      gate.complete(true);
      await Future<void>.delayed(const Duration(milliseconds: 60));

      final last = service.testRecords.last;
      expect(last.title, 'Playlist downloaded');
      expect(last.body, '"Chill Vibes" (2 songs) is ready offline');
    });

    test('says so when the downloads were cancelled', () async {
      queue.enqueue([_song('a'), _song('b')]);
      await pumpEventQueue();
      queue.cancelAll();
      gate.complete(true);
      await Future<void>.delayed(const Duration(milliseconds: 60));

      expect(service.testRecords.last.title, 'Download cancelled');
    });
  });
}
