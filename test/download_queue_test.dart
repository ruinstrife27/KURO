// The download queue: songs wait in line, a couple are fetched at once, a
// failure is tried once more and then kept for a retry, the listener can pause
// or cancel, and the waiting songs are saved for the next start.

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:kuro_music/models/song_model.dart';
import 'package:kuro_music/services/download_queue.dart';
import 'package:kuro_music/services/stream_quality.dart';

SongModel _song(String id) => SongModel(
  id: id,
  title: 'Song $id',
  artist: 'Artist',
  thumbnailUrl: '',
  duration: const Duration(minutes: 3),
);

DownloadQueue _queue({
  required DownloadFetch fetch,
  int limit = 1,
  int attempts = 2,
  Future<void> Function(List<SongModel>)? persist,
  Future<List<SongModel>> Function()? loadSaved,
}) {
  final queue = DownloadQueue(
    fetch: fetch,
    limit: () async => limit,
    persist: persist ?? (_) async {},
    loadSaved: loadSaved ?? () async => const [],
    maxAttempts: attempts,
    retryDelay: Duration.zero,
  );
  addTearDown(queue.dispose);
  return queue;
}

/// Waits for the queue to go quiet and says how it ended.
Future<DownloadSummary> _end(DownloadQueue queue) =>
    queue.finished.first.timeout(const Duration(seconds: 5));

void main() {
  group('fetching', () {
    test('one at a time on a slow connection, in order', () async {
      final order = <String>[];
      var inFlight = 0;
      var most = 0;
      final queue = _queue(
        fetch: (song, handle) async {
          inFlight++;
          most = inFlight > most ? inFlight : most;
          await Future<void>.delayed(const Duration(milliseconds: 5));
          order.add(song.id);
          inFlight--;
          return true;
        },
      );
      final done = _end(queue);
      expect(queue.enqueue([_song('a'), _song('b'), _song('c')]), 3);
      final summary = await done;

      expect(order, ['a', 'b', 'c']);
      expect(most, 1);
      expect(summary.saved, 3);
      expect(summary.allSaved, isTrue);
      expect(queue.busy, isFalse);
    });

    test('two at once when the connection allows, never more', () async {
      var inFlight = 0;
      var most = 0;
      final queue = _queue(
        limit: 2,
        fetch: (song, handle) async {
          inFlight++;
          most = inFlight > most ? inFlight : most;
          await Future<void>.delayed(const Duration(milliseconds: 10));
          inFlight--;
          return true;
        },
      );
      final done = _end(queue);
      queue.enqueue([for (final id in 'abcde'.split('')) _song(id)]);
      await done;
      expect(most, 2);
    });

    test('a song is tried again once, then kept as failed', () async {
      final tries = <String, int>{};
      final queue = _queue(
        fetch: (song, handle) async {
          tries[song.id] = (tries[song.id] ?? 0) + 1;
          if (song.id == 'a') return false;
          if (song.id == 'b') throw StateError('network');
          if (song.id == 'c') return tries['c']! > 1; // works on the 2nd try
          return true;
        },
      );
      final done = _end(queue);
      queue.enqueue([_song('a'), _song('b'), _song('c'), _song('d')]);
      final summary = await done;

      expect(tries, {'a': 2, 'b': 2, 'c': 2, 'd': 1});
      expect(summary.saved, 2);
      expect(summary.failed.map((s) => s.id), ['a', 'b']);
      expect(summary.allSaved, isFalse);
      expect(queue.statusOf('a'), DownloadStatus.failed);
      expect(queue.statusOf('c'), DownloadStatus.done);
    });

    test('songs already waiting, already saved or blank are not added', () async {
      final gate = Completer<bool>();
      final queue = _queue(fetch: (song, handle) => gate.future);
      expect(queue.enqueue([_song('a'), _song('a'), _song('')]), 1);
      expect(queue.enqueue([_song('a'), _song('b')], skip: {'b'}), 0);
      expect(queue.total, 1);
      gate.complete(true);
      await _end(queue);
    });

    test('reports how far a song is, and how far the whole run is', () async {
      final gate = Completer<bool>();
      late DownloadHandle seen;
      final queue = _queue(
        fetch: (song, handle) {
          seen = handle;
          return gate.future;
        },
      );
      queue.enqueue([_song('a'), _song('b')]);
      await pumpEventQueue();

      seen.report(0.5);
      expect(queue.current.single.progress, 0.5);
      expect(queue.overallProgress, 0.25);
      expect(queue.statusOf('a'), DownloadStatus.downloading);
      expect(queue.statusOf('b'), DownloadStatus.queued);
      gate.complete(true);
      await _end(queue);
      expect(queue.overallProgress, 1);
    });
  });

  group('pause, cancel, retry', () {
    test('pausing lets the running song finish and starts no more', () async {
      final gate = Completer<bool>();
      final fetched = <String>[];
      final queue = _queue(
        fetch: (song, handle) async {
          fetched.add(song.id);
          return song.id == 'a' ? gate.future : true;
        },
      );
      queue.enqueue([_song('a'), _song('b')]);
      await pumpEventQueue();
      queue.pause();
      gate.complete(true);
      await pumpEventQueue();

      expect(fetched, ['a']);
      expect(queue.statusOf('b'), DownloadStatus.queued);
      expect(queue.busy, isTrue);

      final done = _end(queue);
      queue.resume();
      await done;
      expect(fetched, ['a', 'b']);
    });

    test('cancelling drops the waiting songs and stops the running one', () async {
      final gate = Completer<bool>();
      final fetched = <String>[];
      late DownloadHandle seen;
      final queue = _queue(
        fetch: (song, handle) async {
          fetched.add(song.id);
          seen = handle;
          return gate.future;
        },
      );
      final done = _end(queue);
      queue.enqueue([_song('a'), _song('b'), _song('c')], label: 'Mix');
      await pumpEventQueue();

      queue.cancelAll();
      expect(seen.cancelled, isTrue);
      expect(queue.statusOf('b'), isNull);
      gate.complete(false);
      final summary = await done;

      expect(summary.cancelled, isTrue);
      expect(summary.saved, 0);
      expect(summary.label, 'Mix');
      expect(fetched, ['a']);
      expect(queue.busy, isFalse);
    });

    test('one song can be cancelled while the rest go on', () async {
      final queue = _queue(
        fetch: (song, handle) async {
          await Future<void>.delayed(const Duration(milliseconds: 5));
          return true;
        },
      );
      final done = _end(queue);
      queue.enqueue([_song('a'), _song('b'), _song('c')]);
      queue.cancel('b');
      final summary = await done;
      expect(summary.saved, 2);
      expect(queue.statusOf('b'), isNull);
    });

    test('failed songs go back in line on retry', () async {
      var healthy = false;
      final queue = _queue(
        attempts: 1,
        fetch: (song, handle) async => healthy,
      );
      var done = _end(queue);
      queue.enqueue([_song('a'), _song('b')]);
      expect((await done).failed, hasLength(2));

      healthy = true;
      done = _end(queue);
      expect(queue.retryFailed(), 2);
      final summary = await done;
      expect(summary.saved, 2);
      expect(summary.allSaved, isTrue);
    });

    test('one failed song can be retried or forgotten on its own', () async {
      var healthy = false;
      final queue = _queue(
        attempts: 1,
        fetch: (song, handle) async => healthy,
      );
      var done = _end(queue);
      queue.enqueue([_song('a'), _song('b')]);
      await done;

      queue.dismissFailed('a');
      expect(queue.statusOf('a'), isNull);

      healthy = true;
      done = _end(queue);
      queue.retry('b');
      await done;
      expect(queue.statusOf('b'), DownloadStatus.done);
    });

    test('a new run forgets how the last one ended', () async {
      final queue = _queue(fetch: (song, handle) async => true);
      var done = _end(queue);
      queue.enqueue([_song('a')], label: 'One');
      await done;
      expect(queue.total, 1);

      done = _end(queue);
      queue.enqueue([_song('b')], label: 'Two');
      final summary = await done;
      expect(queue.total, 1);
      expect(summary.label, 'Two');
    });
  });

  group('remembering what is waiting', () {
    test('saves the songs not finished, and nothing once all are', () async {
      final saves = <List<String>>[];
      final gate = Completer<bool>();
      final queue = _queue(
        fetch: (song, handle) => song.id == 'a' ? gate.future : Future.value(true),
        persist: (songs) async => saves.add([for (final s in songs) s.id]),
      );
      final done = _end(queue);
      queue.enqueue([_song('a'), _song('b')]);
      await pumpEventQueue();
      expect(saves.last, ['a', 'b']);

      gate.complete(true);
      await done;
      await pumpEventQueue();
      expect(saves.last, isEmpty);
    });
  });

  group('what a download tries first', () {
    // [id, bits per second]
    int bits((String, int) s) => s.$2;

    test('sound-only streams by the quality setting, then the lightest picture', () {
      final order = StreamQuality.downloadOrder<(String, int)>(
        soundOnly: const [('std', 128000), ('lo', 50000)],
        withPicture: const [('v720', 900000), ('v360', 400000)],
        quality: StreamQuality.standard,
        bitsPerSecond: bits,
      );
      expect(order.map((s) => s.$1), ['std', 'lo', 'v360']);
    });

    test('three or more sound-only streams still leave a try for the picture', () {
      final order = StreamQuality.downloadOrder<(String, int)>(
        soundOnly: const [
          ('hi', 160000),
          ('std', 128000),
          ('std-drc', 128000),
          ('lo', 50000),
        ],
        withPicture: const [('v720', 900000), ('v360', 400000)],
        quality: StreamQuality.standard,
        bitsPerSecond: bits,
      );
      expect(order, hasLength(StreamQuality.downloadTries));
      expect(order.map((s) => s.$1), ['std', 'std-drc', 'v360']);
    });

    test('with no picture stream every try goes to sound-only streams', () {
      final order = StreamQuality.downloadOrder<(String, int)>(
        soundOnly: const [('hi', 160000), ('std', 128000), ('lo', 50000)],
        withPicture: const [],
        quality: StreamQuality.standard,
        bitsPerSecond: bits,
      );
      expect(order.map((s) => s.$1), ['std', 'lo', 'hi']);
    });

    test('with no sound-only stream the lightest picture streams are tried', () {
      final order = StreamQuality.downloadOrder<(String, int)>(
        soundOnly: const [],
        withPicture: const [
          ('v1080', 2000000),
          ('v720', 900000),
          ('v360', 400000),
          ('v144', 100000),
        ],
        quality: StreamQuality.standard,
        bitsPerSecond: bits,
      );
      expect(order.map((s) => s.$1), ['v144', 'v360', 'v720']);
    });

    test('high quality starts with the best sound-only stream', () {
      final order = StreamQuality.downloadOrder<(String, int)>(
        soundOnly: const [('std', 128000), ('hi', 160000)],
        withPicture: const [('v360', 400000)],
        quality: StreamQuality.high,
        bitsPerSecond: bits,
      );
      expect(order.first.$1, 'hi');
      expect(order.last.$1, 'v360');
    });
  });
}
