// Cancelling a playlist download must really stop it, even when a fetch is hung
// and never answers; a fetch that goes quiet is given up on; and the Downloads
// page shows how far each song is.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kuro_music/models/song_model.dart';
import 'package:kuro_music/services/download_queue.dart';
import 'package:kuro_music/services/storage_service.dart';
import 'package:kuro_music/theme/app_theme.dart';
import 'package:kuro_music/ui/screens/downloads_screen.dart';

SongModel _song(String id) => SongModel(
  id: id,
  title: 'Song $id',
  artist: 'Artist',
  thumbnailUrl: '',
  duration: const Duration(minutes: 3),
);

DownloadQueue _queue({
  required DownloadFetch fetch,
  int limit = 2,
  int attempts = 1,
  Duration stallLimit = const Duration(seconds: 75),
}) {
  final queue = DownloadQueue(
    fetch: fetch,
    limit: () async => limit,
    persist: (_) async {},
    loadSaved: () async => const [],
    maxAttempts: attempts,
    retryDelay: Duration.zero,
    stallLimit: stallLimit,
  );
  addTearDown(queue.dispose);
  return queue;
}

void main() {
  group('cancelling a hung download', () {
    test('Cancel all frees every song at once, even if the fetch never answers',
        () async {
      // Neither fetch ever completes and neither looks at the cancel flag.
      final queue = _queue(fetch: (song, handle) => Completer<bool>().future);
      final done = queue.finished.first.timeout(const Duration(seconds: 5));
      queue.enqueue([_song('a'), _song('b'), _song('c'), _song('d')]);
      await pumpEventQueue();
      expect(queue.downloadingCount, 2);

      queue.cancelAll();
      final summary = await done;

      expect(summary.cancelled, isTrue);
      expect(queue.busy, isFalse);
      expect(queue.tasks, isEmpty);
      expect(queue.downloadingCount, 0);
    });

    test('the slot of a cancelled song goes to the next one in line', () async {
      final started = <String>[];
      final queue = _queue(
        limit: 1,
        fetch: (song, handle) {
          started.add(song.id);
          return song.id == 'a'
              ? Completer<bool>().future // hangs for ever
              : Future.value(true);
        },
      );
      queue.enqueue([_song('a'), _song('b')]);
      await pumpEventQueue();
      expect(started, ['a']);

      queue.cancel('a');
      await pumpEventQueue();

      expect(started, ['a', 'b']);
      expect(queue.statusOf('a'), isNull);
      expect(queue.statusOf('b'), DownloadStatus.done);
    });

    test('a single running song can be cancelled again and again safely', () async {
      final queue = _queue(fetch: (song, handle) => Completer<bool>().future);
      queue.enqueue([_song('a')]);
      await pumpEventQueue();

      queue.cancel('a');
      queue.cancel('a');
      queue.cancelAll();
      await pumpEventQueue();

      expect(queue.tasks, isEmpty);
      expect(queue.busy, isFalse);
    });

    test('the fetch is told to stop', () async {
      late DownloadHandle seen;
      final queue = _queue(
        fetch: (song, handle) {
          seen = handle;
          return Completer<bool>().future;
        },
      );
      queue.enqueue([_song('a')]);
      await pumpEventQueue();
      expect(seen.stopped, isFalse);

      queue.cancelAll();
      expect(seen.cancelled, isTrue);
      expect(seen.stopped, isTrue);
    });

    test('a song cancelled and added again is fetched again', () async {
      var calls = 0;
      final queue = _queue(
        fetch: (song, handle) {
          calls++;
          return calls == 1
              ? Completer<bool>().future
              : Future.value(true);
        },
      );
      queue.enqueue([_song('a')]);
      await pumpEventQueue();
      queue.cancel('a');
      await pumpEventQueue();

      expect(queue.enqueue([_song('a')]), 1);
      await pumpEventQueue();
      expect(queue.statusOf('a'), DownloadStatus.done);
    });
  });

  group('a download that goes quiet', () {
    test('is given up on and kept as failed, not left as Downloading', () async {
      final queue = _queue(
        stallLimit: const Duration(milliseconds: 60),
        fetch: (song, handle) => Completer<bool>().future,
      );
      final done = queue.finished.first.timeout(const Duration(seconds: 5));
      queue.enqueue([_song('a')]);
      final summary = await done;

      expect(summary.failed.map((s) => s.id), ['a']);
      expect(queue.statusOf('a'), DownloadStatus.failed);
      expect(queue.busy, isFalse);
    });

    test('is tried again, and the fetch is told its first try is over', () async {
      final handles = <DownloadHandle>[];
      final queue = _queue(
        attempts: 2,
        stallLimit: const Duration(milliseconds: 60),
        fetch: (song, handle) {
          handles.add(handle);
          return handles.length == 1
              ? Completer<bool>().future
              : Future.value(true);
        },
      );
      final done = queue.finished.first.timeout(const Duration(seconds: 5));
      queue.enqueue([_song('a')]);
      final summary = await done;

      expect(summary.saved, 1);
      expect(handles, hasLength(2));
      expect(handles.first.stalled, isTrue);
      expect(handles.first.stopped, isTrue);
      expect(handles.last.stopped, isFalse);
    });

    test('a song that keeps reporting bytes is not given up on', () async {
      final queue = _queue(
        stallLimit: const Duration(milliseconds: 150),
        fetch: (song, handle) async {
          for (var i = 1; i <= 8; i++) {
            await Future<void>.delayed(const Duration(milliseconds: 40));
            handle.report(i / 8);
          }
          return true;
        },
      );
      final done = queue.finished.first.timeout(const Duration(seconds: 5));
      queue.enqueue([_song('a')]);
      expect((await done).saved, 1);
    });
  });

  group('the Downloads page', () {
    Future<void> pumpPage(WidgetTester tester, DownloadQueue queue) =>
        tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.darkTheme,
            home: DownloadsScreen(queue: queue, storage: StorageService()),
          ),
        );

    testWidgets('shows each song with its own progress', (tester) async {
      final handles = <String, DownloadHandle>{};
      final queue = _queue(
        fetch: (song, handle) {
          handles[song.id] = handle;
          return Completer<bool>().future;
        },
      );
      await pumpPage(tester, queue);
      await tester.runAsync(() async {
        queue.enqueue([_song('a'), _song('b'), _song('c')], label: 'Gym');
        await Future<void>.delayed(const Duration(milliseconds: 30));
      });
      await tester.pump();

      expect(find.text('Artist · Downloading'), findsNWidgets(2));
      expect(find.text('Artist · Waiting'), findsOneWidget);

      handles['a']!.report(0.42);
      handles['b']!.report(0.8);
      await tester.pump();
      expect(find.text('Artist · Downloading · 42%'), findsOneWidget);
      expect(find.text('Artist · Downloading · 80%'), findsOneWidget);
      final bars = tester
          .widgetList<LinearProgressIndicator>(
            find.byType(LinearProgressIndicator),
          )
          .map((b) => b.value)
          .toList();
      expect(bars, containsAll(<double?>[0.42, 0.8]));

      queue.cancelAll();
      await tester.pump();
    });

    testWidgets('keeps saved songs in the list with a mark', (tester) async {
      final queue = _queue(
        limit: 1,
        fetch: (song, handle) async => true,
      );
      await pumpPage(tester, queue);
      await tester.runAsync(() async {
        queue.enqueue([_song('a'), _song('b')]);
        await Future<void>.delayed(const Duration(milliseconds: 50));
      });
      await tester.pump();

      expect(find.text('All 2 saved'), findsOneWidget);
      expect(find.text('Song a'), findsOneWidget);
      expect(find.text('Song b'), findsOneWidget);
      expect(find.text('Artist · Saved'), findsNWidgets(2));
      expect(find.byIcon(Icons.check_circle_rounded), findsNWidgets(2));
    });

    testWidgets('Cancel all clears the page even if a fetch is stuck', (
      tester,
    ) async {
      final queue = _queue(fetch: (song, handle) => Completer<bool>().future);
      await pumpPage(tester, queue);
      await tester.runAsync(() async {
        queue.enqueue([_song('a'), _song('b'), _song('c')]);
        await Future<void>.delayed(const Duration(milliseconds: 30));
      });
      await tester.pump();
      expect(find.text('Cancel all'), findsOneWidget);

      await tester.tap(find.text('Cancel all'));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 30)),
      );
      await tester.pump();

      expect(find.textContaining('Downloading'), findsNothing);
      expect(find.text('Song a'), findsNothing);
      expect(queue.busy, isFalse);
    });
  });
}
