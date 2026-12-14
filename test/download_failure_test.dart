// Why a download failed: how errors are read, which reason is kept, when the
// queue tries again, and that the reason reaches the Downloads page and
// survives a restart.

import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:kuro_music/models/song_model.dart';
import 'package:kuro_music/providers/connectivity_provider.dart';
import 'package:kuro_music/services/download_failure.dart';
import 'package:kuro_music/services/download_queue.dart';
import 'package:kuro_music/services/download_reconnect.dart';
import 'package:youtube_explode_dart/youtube_explode_dart.dart';

SongModel _song(String id) => SongModel(
  id: id,
  title: 'Song $id',
  artist: 'Artist',
  thumbnailUrl: '',
  duration: const Duration(minutes: 3),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('reading an error', () {
    DownloadFailure read(Object e) => DownloadFailureRules.classify(e);

    test('a removed or private song is unavailable', () {
      expect(
        read(VideoUnavailableException('Video is private')),
        DownloadFailure.unavailable,
      );
      expect(
        read(VideoUnplayableException('This video is not available')),
        DownloadFailure.unavailable,
      );
    });

    test('a song that needs an adult account is age-restricted', () {
      expect(
        read(VideoUnplayableException('Sign in to confirm your age')),
        DownloadFailure.ageRestricted,
      );
    });

    test('a bot check is a block, not a missing song', () {
      expect(
        read(VideoUnplayableException("Sign in to confirm you're not a bot")),
        DownloadFailure.blocked,
      );
      expect(
        read(RequestLimitExceededException('slow down')),
        DownloadFailure.blocked,
      );
      expect(
        read(FatalFailureException('refused', 403)),
        DownloadFailure.blocked,
      );
    });

    test('a full disk is no space; other file errors are unknown', () {
      expect(
        read(
          const FileSystemException(
            'write failed',
            '/x.part',
            OSError('No space left on device', 28),
          ),
        ),
        DownloadFailure.noSpace,
      );
      expect(
        read(const FileSystemException('rename failed', '/x.part')),
        DownloadFailure.unknown,
      );
    });

    test('no route to the internet is offline', () {
      expect(
        read(const SocketException('Failed host lookup: youtube.com')),
        DownloadFailure.offline,
      );
      expect(
        read(http.ClientException('Failed host lookup: x')),
        DownloadFailure.offline,
      );
    });

    test('a connection that went quiet or dropped has timed out', () {
      expect(read(TimeoutException('quiet')), DownloadFailure.timedOut);
      expect(
        read(const SocketException('Connection reset by peer')),
        DownloadFailure.timedOut,
      );
      expect(
        read(TransientFailureException('try later')),
        DownloadFailure.timedOut,
      );
    });

    test('an HttpException carrying 403 or 429 is blocked, not timedOut', () {
      expect(
        read(const HttpException('Upstream chunk returned HTTP 403')),
        DownloadFailure.blocked,
      );
      expect(
        read(const HttpException('Invalid status code: 403')),
        DownloadFailure.blocked,
      );
      expect(
        read(const HttpException('Status 429 from origin')),
        DownloadFailure.blocked,
      );
    });

    test('anything else is unknown', () {
      expect(read(StateError('odd')), DownloadFailure.unknown);
    });

    test('of plain HTTP answers only refusals say something', () {
      expect(DownloadFailureRules.fromStatus(403), DownloadFailure.blocked);
      expect(DownloadFailureRules.fromStatus(429), DownloadFailure.blocked);
      expect(DownloadFailureRules.fromStatus(404), DownloadFailure.unknown);
    });
  });

  group('which reason is kept', () {
    test('the more telling of two wins, whatever the order', () {
      final w = DownloadFailureRules.worse;
      expect(w(null, DownloadFailure.timedOut), DownloadFailure.timedOut);
      expect(
        w(DownloadFailure.blocked, DownloadFailure.unknown),
        DownloadFailure.blocked,
      );
      expect(
        w(DownloadFailure.unknown, DownloadFailure.blocked),
        DownloadFailure.blocked,
      );
      expect(
        w(DownloadFailure.blocked, DownloadFailure.unavailable),
        DownloadFailure.unavailable,
      );
    });

    test('every reason has words for the Downloads page', () {
      for (final f in DownloadFailure.values) {
        expect(f.label, isNotEmpty);
      }
    });
  });

  group('when to try again', () {
    const base = Duration(seconds: 3);
    Duration? wait(DownloadFailure f, int attempt) =>
        DownloadFailureRules.retryDelay(f, attempt, base: base);

    test('a dropped connection waits 3 s, then 9 s', () {
      expect(wait(DownloadFailure.timedOut, 1), const Duration(seconds: 3));
      expect(wait(DownloadFailure.timedOut, 2), const Duration(seconds: 9));
      expect(wait(DownloadFailure.unknown, 1), const Duration(seconds: 3));
    });

    test('a refusal waits longer: 9 s, then 27 s', () {
      expect(wait(DownloadFailure.blocked, 1), const Duration(seconds: 9));
      expect(wait(DownloadFailure.blocked, 2), const Duration(seconds: 27));
    });

    test('nothing is tried again when another try cannot help', () {
      expect(wait(DownloadFailure.unavailable, 1), isNull);
      expect(wait(DownloadFailure.ageRestricted, 1), isNull);
      expect(wait(DownloadFailure.noSpace, 1), isNull);
      expect(wait(DownloadFailure.offline, 1), isNull);
    });

    test('only connection trouble waits for the phone to be online', () {
      expect(
        DownloadFailureRules.retriesWhenOnline(DownloadFailure.offline),
        isTrue,
      );
      expect(
        DownloadFailureRules.retriesWhenOnline(DownloadFailure.timedOut),
        isTrue,
      );
      expect(
        DownloadFailureRules.retriesWhenOnline(DownloadFailure.unavailable),
        isFalse,
      );
      expect(
        DownloadFailureRules.retriesWhenOnline(DownloadFailure.blocked),
        isFalse,
      );
    });
  });

  group('the queue', () {
    late Map<String, DownloadFailure> savedReasons;

    DownloadQueue make(
      DownloadFetch fetch, {
      int attempts = 3,
      Map<String, DownloadFailure> reasons = const {},
      List<SongModel> failed = const [],
      Duration stallLimit = const Duration(seconds: 75),
    }) {
      final q = DownloadQueue(
        fetch: fetch,
        limit: () async => 1,
        persist: (_) async {},
        loadSaved: () async => const [],
        persistFailed: (_) async {},
        loadFailed: () async => failed,
        persistReasons: (r) async => savedReasons = Map.of(r),
        loadReasons: () async => reasons,
        maxAttempts: attempts,
        retryDelay: Duration.zero,
        stallLimit: stallLimit,
      );
      addTearDown(q.dispose);
      return q;
    }

    setUp(() => savedReasons = {});

    Future<void> run(DownloadQueue q, List<SongModel> songs) async {
      final done = q.finished.first.timeout(const Duration(seconds: 5));
      q.enqueue(songs);
      await done;
      await pumpEventQueue();
    }

    test('keeps the reason the fetch gave', () async {
      final q = make((song, handle) async {
        handle.fail(DownloadFailure.blocked);
        return false;
      });
      await run(q, [_song('a')]);
      expect(q.tasks.single.failure, DownloadFailure.blocked);
      expect(savedReasons, {'a': DownloadFailure.blocked});
    });

    test('a song that is gone is tried once, not three times', () async {
      var calls = 0;
      final q = make((song, handle) async {
        calls++;
        handle.fail(DownloadFailure.unavailable);
        return false;
      });
      await run(q, [_song('a')]);
      expect(calls, 1);
      expect(q.tasks.single.failure, DownloadFailure.unavailable);
    });

    test('a dropped connection is tried every allowed time', () async {
      var calls = 0;
      final q = make((song, handle) async {
        calls++;
        handle.fail(DownloadFailure.timedOut);
        return false;
      });
      await run(q, [_song('a')]);
      expect(calls, 3);
    });

    test('a fetch that throws is read from the error', () async {
      final q = make(
        (song, handle) async =>
            throw const SocketException('Failed host lookup'),
        attempts: 1,
      );
      await run(q, [_song('a')]);
      expect(q.tasks.single.failure, DownloadFailure.offline);
    });

    test('a fetch that went quiet has timed out', () async {
      final q = make(
        (song, handle) => Completer<bool>().future,
        attempts: 1,
        stallLimit: const Duration(milliseconds: 50),
      );
      await run(q, [_song('a')]);
      expect(q.tasks.single.failure, DownloadFailure.timedOut);
    });

    test('a fetch that says nothing is unknown', () async {
      final q = make((song, handle) async => false, attempts: 1);
      await run(q, [_song('a')]);
      expect(q.tasks.single.failure, DownloadFailure.unknown);
    });

    test('Retry forgets the old reason', () async {
      var succeed = false;
      final q = make((song, handle) async {
        if (succeed) return true;
        handle.fail(DownloadFailure.blocked);
        return false;
      }, attempts: 1);
      await run(q, [_song('a')]);
      succeed = true;
      final done = q.finished.first.timeout(const Duration(seconds: 5));
      q.retry('a');
      expect(q.tasks.single.failure, isNull);
      await done;
      expect(q.tasks.single.status, DownloadStatus.done);
    });

    test(
      'back online, only the songs that lost the connection go again',
      () async {
        final reasons = {
          'off': DownloadFailure.offline,
          'drop': DownloadFailure.timedOut,
          'gone': DownloadFailure.unavailable,
        };
        final q = make((song, handle) async {
          handle.fail(reasons[song.id]!);
          return false;
        }, attempts: 1);
        await run(q, [_song('off'), _song('drop'), _song('gone')]);

        final again = <String>[];
        q.fetch = (song, handle) async {
          again.add(song.id);
          return true;
        };
        final done = q.finished.first.timeout(const Duration(seconds: 5));
        expect(q.retryWhenOnline(), 2);
        await done;
        expect(again, unorderedEquals(['off', 'drop']));
        expect(q.statusOf('gone'), DownloadStatus.failed);
      },
    );

    test('the reasons come back after a restart', () async {
      final q = make(
        (song, handle) async => true,
        failed: [_song('a'), _song('b')],
        reasons: {'a': DownloadFailure.noSpace},
      );
      await q.restore();
      final byId = {for (final t in q.tasks) t.song.id: t.failure};
      expect(byId, {'a': DownloadFailure.noSpace, 'b': null});
    });
  });

  group('back online', () {
    test(
      'songs that failed offline start again when the phone reconnects',
      () async {
        var online = false;
        final connectivity = ConnectivityProvider(
          probe: () async => online,
          observeLifecycle: false,
        );
        addTearDown(connectivity.dispose);
        await connectivity.check();
        expect(connectivity.isOffline, isTrue);

        var succeed = false;
        final q = DownloadQueue(
          fetch: (song, handle) async {
            if (succeed) return true;
            handle.fail(DownloadFailure.offline);
            return false;
          },
          limit: () async => 1,
          persist: (_) async {},
          loadSaved: () async => const [],
          persistFailed: (_) async {},
          loadFailed: () async => const [],
          persistReasons: (_) async {},
          loadReasons: () async => const {},
          maxAttempts: 1,
          retryDelay: Duration.zero,
        );
        addTearDown(q.dispose);
        final reconnect = DownloadReconnect(
          queue: q,
          connectivity: connectivity,
        );
        addTearDown(reconnect.dispose);

        var done = q.finished.first.timeout(const Duration(seconds: 5));
        q.enqueue([_song('a')]);
        await done;
        expect(q.statusOf('a'), DownloadStatus.failed);

        online = true;
        succeed = true;
        done = q.finished.first.timeout(const Duration(seconds: 5));
        await connectivity.check();
        await done;
        expect(q.statusOf('a'), DownloadStatus.done);
      },
    );

    test('a song that lost the connection while the app thought it was online '
        'is tried again after a short settle', () async {
      final connectivity = ConnectivityProvider(
        probe: () async => true,
        observeLifecycle: false,
      );
      addTearDown(connectivity.dispose);
      await connectivity.check();

      var calls = 0;
      final q = DownloadQueue(
        fetch: (song, handle) async {
          calls++;
          if (calls > 1) return true;
          handle.fail(DownloadFailure.timedOut);
          return false;
        },
        limit: () async => 1,
        persist: (_) async {},
        loadSaved: () async => const [],
        persistFailed: (_) async {},
        loadFailed: () async => const [],
        persistReasons: (_) async {},
        loadReasons: () async => const {},
        maxAttempts: 1,
        retryDelay: Duration.zero,
      );
      addTearDown(q.dispose);
      final reconnect = DownloadReconnect(
        queue: q,
        connectivity: connectivity,
        settle: const Duration(milliseconds: 20),
      );
      addTearDown(reconnect.dispose);

      q.enqueue([_song('a')]);
      await q.finished
          .where((s) => s.failed.isEmpty)
          .first
          .timeout(const Duration(seconds: 5));
      expect(calls, 2);
      expect(q.statusOf('a'), DownloadStatus.done);
    });
  });
}
