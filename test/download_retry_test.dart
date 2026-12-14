// Retry on a failed download keeps working: the failed songs are kept for the
// next start, come back as failed, and the Retry button on the notification
// opens the app and runs there (also when the app was closed).

import 'dart:async';

import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kuro_music/models/song_model.dart';
import 'package:kuro_music/services/download_notification_service.dart';
import 'package:kuro_music/services/download_queue.dart';

SongModel _song(String id) => SongModel(
  id: id,
  title: 'Song $id',
  artist: 'Artist',
  thumbnailUrl: '',
  duration: const Duration(minutes: 3),
);

class _FakePlugin extends Fake implements FlutterLocalNotificationsPlugin {
  NotificationDetails? shown;

  @override
  Future<void> show({
    required int id,
    String? title,
    String? body,
    NotificationDetails? notificationDetails,
    String? payload,
  }) async {
    shown = notificationDetails;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late List<List<String>> savedFailed;
  late bool succeed;

  DownloadQueue make({
    List<SongModel> waiting = const [],
    List<SongModel> failed = const [],
    bool restore = false,
  }) {
    final queue = DownloadQueue(
      fetch: (song, handle) async => succeed,
      limit: () async => 1,
      persist: (_) async {},
      loadSaved: () async => waiting,
      persistFailed: (songs) async =>
          savedFailed.add([for (final s in songs) s.id]),
      loadFailed: () async => failed,
      maxAttempts: 1,
      retryDelay: Duration.zero,
    );
    addTearDown(queue.dispose);
    if (restore) unawaited(queue.restore());
    return queue;
  }

  setUp(() {
    savedFailed = [];
    succeed = false;
  });

  group('failed songs are kept', () {
    test('a failed song is written for the next start', () async {
      final queue = make();
      final done = queue.finished.first.timeout(const Duration(seconds: 5));
      queue.enqueue([_song('a'), _song('b')]);
      await done;
      await pumpEventQueue();
      expect(savedFailed.last, ['a', 'b']);
    });

    test('the list is emptied once a retry works', () async {
      final queue = make();
      var done = queue.finished.first.timeout(const Duration(seconds: 5));
      queue.enqueue([_song('a')]);
      await done;
      await pumpEventQueue();
      expect(savedFailed.last, ['a']);

      succeed = true;
      done = queue.finished.first.timeout(const Duration(seconds: 5));
      expect(queue.retryFailed(), 1);
      await done;
      await pumpEventQueue();
      expect(savedFailed.last, isEmpty);
    });

    test(
      'a new start brings them back as failed, and Retry runs them',
      () async {
        final queue = make(failed: [_song('a'), _song('b')], restore: true);
        await queue.whenRestored;
        expect(queue.failedCount, 2);
        expect(queue.busy, isFalse);

        succeed = true;
        final done = queue.finished.first.timeout(const Duration(seconds: 5));
        expect(queue.retryFailed(), 2);
        final summary = await done;
        expect(summary.saved, 2);
        expect(queue.failedCount, 0);
      },
    );

    test('songs that were still waiting win over the failed ones', () async {
      succeed = true;
      final queue = make(
        waiting: [_song('w')],
        failed: [_song('f')],
        restore: true,
      );
      await queue.whenRestored;
      await queue.finished.first.timeout(const Duration(seconds: 5));
      expect(queue.failedCount, 0);
    });

    test('a start with nothing kept is ready at once', () async {
      final queue = make(restore: true);
      await queue.whenRestored.timeout(const Duration(seconds: 2));
      expect(queue.failedCount, 0);
    });

    test('a store that fails does not hold the queue', () async {
      final queue = DownloadQueue(
        fetch: (song, handle) async => true,
        limit: () async => 1,
        persist: (_) async {},
        loadSaved: () async => throw StateError('no disk'),
        persistFailed: (_) async {},
        loadFailed: () async => throw StateError('no disk'),
        maxAttempts: 1,
        retryDelay: Duration.zero,
      );
      addTearDown(queue.dispose);
      unawaited(queue.restore());
      await queue.whenRestored.timeout(const Duration(seconds: 2));
    });
  });

  group('the Retry button', () {
    test('opens the app, so it can reach the failed songs', () async {
      final plugin = _FakePlugin();
      final service = DownloadNotificationService(plugin: plugin);
      service.isInitialized = true;
      await service.showComplete(saved: 1, failed: [_song('x')]);
      final actions = plugin.shown!.android!.actions!;
      expect(actions, hasLength(1));
      expect(
        actions.single.id,
        DownloadNotificationService.actionRetryDownload,
      );
      expect(actions.single.showsUserInterface, isTrue);
    });

    test(
      'a button that started the app is done once the queue is back',
      () async {
        final restored = Completer<List<SongModel>>();
        final queue = DownloadQueue(
          fetch: (song, handle) async => succeed,
          limit: () async => 1,
          persist: (_) async {},
          loadSaved: () async => const [],
          persistFailed: (_) async {},
          loadFailed: () => restored.future,
          maxAttempts: 1,
          retryDelay: Duration.zero,
        );
        addTearDown(queue.dispose);
        unawaited(queue.restore());

        final service = DownloadNotificationService(isTesting: true);
        service.launchAction = DownloadNotificationService.actionRetryDownload;
        succeed = true;
        final run = service.runLaunchAction(queue);

        // Nothing to retry until the failed songs are back.
        await pumpEventQueue();
        expect(queue.busy, isFalse);

        final done = queue.finished.first.timeout(const Duration(seconds: 5));
        restored.complete([_song('a')]);
        await run;
        final summary = await done;
        expect(summary.saved, 1);
      },
    );

    test('with no button behind the start, nothing runs', () async {
      final queue = make(failed: [_song('a')], restore: true);
      final service = DownloadNotificationService(isTesting: true);
      await service.runLaunchAction(queue);
      await pumpEventQueue();
      expect(queue.failedCount, 1);
      expect(queue.busy, isFalse);
    });
  });
}
