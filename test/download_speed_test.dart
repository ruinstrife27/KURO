// Download speed: the numbers kept for the Debug screen, how many songs are
// fetched at once, and the streams looked up ahead of their turn.

import 'package:flutter_test/flutter_test.dart';
import 'package:kuro_music/models/song_model.dart';
import 'package:kuro_music/services/debug_report.dart';
import 'package:kuro_music/services/download_concurrency.dart';
import 'package:kuro_music/services/download_queue.dart';
import 'package:kuro_music/services/download_stats.dart';
import 'package:kuro_music/services/manifest_cache.dart';
import 'package:kuro_music/services/network_kind.dart';
import 'package:kuro_music/services/youtube_access.dart';

SongModel _song(String id) => SongModel(
  id: id,
  title: 'Song $id',
  artist: 'Artist',
  thumbnailUrl: '',
  duration: const Duration(minutes: 3),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('the download numbers', () {
    late DateTime now;
    late DownloadStats stats;

    setUp(() {
      now = DateTime(2026, 11, 15, 10);
      stats = DownloadStats(clock: () => now);
    });

    void fetch(String id, {int bytes = 1024 * 1024, int seconds = 4}) {
      stats.started(id);
      now = now.add(Duration(seconds: seconds));
      stats.saved(id, bytes);
      stats.finished(id, ok: true);
    }

    test('a song fetched whole has a time and a speed', () {
      fetch('a', bytes: 400 * 1024, seconds: 2);
      final r = stats.records.single;
      expect(r.took, const Duration(seconds: 2));
      expect(r.speed, 200 * 1024);
      expect(stats.averageSpeed, 200 * 1024);
      expect(stats.averageTime, const Duration(seconds: 2));
    });

    test('a reused or carried-on song does not count towards speed', () {
      stats.started('kept');
      stats.reusedCopy('kept', 5000000);
      stats.finished('kept', ok: true);
      stats.started('half');
      stats.resumed('half');
      now = now.add(const Duration(seconds: 1));
      stats.saved('half', 5000000);
      stats.finished('half', ok: true);
      expect(stats.averageSpeed, isNull);
      expect(stats.reusedCount, 1);
      expect(stats.resumedCount, 1);
    });

    test('failures are counted by reason, most first', () {
      for (final f in [
        DownloadFailure.timedOut,
        DownloadFailure.blocked,
        DownloadFailure.timedOut,
      ]) {
        final id = '${f.name}${stats.records.length}';
        stats.started(id);
        stats.finished(id, ok: false, failure: f, attempts: 3);
      }
      expect(stats.failuresByReason.first.key, DownloadFailure.timedOut);
      expect(stats.failuresByReason.first.value, 2);
      expect(stats.failedCount, 3);
      expect(stats.failuresText, contains('Connection dropped 2'));
    });

    test('a cancelled song counts neither way', () {
      stats.started('x');
      stats.cancelled('x');
      expect(stats.records, isEmpty);
    });

    test('a run adds up its songs and its speed over all of them', () {
      fetch('a', bytes: 1000 * 1024, seconds: 5);
      fetch('b', bytes: 1000 * 1024, seconds: 5);
      stats.runEnded();
      final run = stats.lastRun!;
      expect(run.saved, 2);
      expect(run.bytes, 2000 * 1024);
      expect(run.speedAt(now), 200 * 1024);
      expect(stats.runText(run), startsWith('2 saved'));
      expect(stats.currentRun, isNull);
    });

    test('old songs are forgotten', () {
      for (var i = 0; i < DownloadStats.maxRecords + 5; i++) {
        fetch('s$i', seconds: 0);
      }
      expect(stats.records, hasLength(DownloadStats.maxRecords));
      expect(stats.records.first.songId, 's${DownloadStats.maxRecords + 4}');
    });

    test('the debug report carries the numbers', () {
      stats.limit = 3;
      fetch('a');
      final text = DebugReport.build(
        version: '1',
        platform: 'test',
        at: now,
        monitor: YoutubeAccessMonitor(),
        checks: const [],
        logs: const [],
        downloads: stats.reportLines(),
      );
      expect(text, contains('Downloads:'));
      expect(text, contains('Songs at once: 3'));
      expect(text, contains('a: saved'));
    });
  });

  group('songs at once', () {
    final t0 = DateTime(2026, 11, 15, 10);
    DownloadSample fast() =>
        const DownloadSample(ok: true, speed: 400 * 1024.0);
    DownloadSample slow() => const DownloadSample(ok: true, speed: 20 * 1024.0);

    int next({
      bool mobile = false,
      bool blocking = false,
      int current = 2,
      List<DownloadSample> samples = const [],
      DateTime? lastBlock,
    }) => DownloadConcurrencyRules.next(
      mobileData: mobile,
      youtubeBlocking: blocking,
      current: current,
      sinceChange: samples,
      now: t0,
      lastBlock: lastBlock,
    );

    test('one on mobile data, whatever else', () {
      expect(
        next(mobile: true, current: 4, samples: [fast(), fast(), fast()]),
        1,
      );
    });

    test('two on Wi-Fi to start with', () {
      expect(next(current: 0), 2);
      expect(next(samples: [fast(), fast()]), 2, reason: 'too few to judge');
    });

    test('one more while songs keep arriving fast, up to four', () {
      expect(next(samples: [fast(), fast(), fast()]), 3);
      expect(next(current: 4, samples: [fast(), fast(), fast()]), 4);
    });

    test('one less when they crawl, down to two', () {
      expect(next(current: 4, samples: [slow(), slow(), slow()]), 3);
      expect(next(current: 2, samples: [slow(), slow(), slow()]), 2);
    });

    test('a failure among the last songs holds it where it is', () {
      expect(
        next(samples: [fast(), const DownloadSample(ok: false), fast()]),
        2,
      );
    });

    test('a refusal drops it to one for a while', () {
      final recent = t0.subtract(const Duration(minutes: 1));
      final old = t0.subtract(const Duration(minutes: 10));
      expect(next(current: 4, lastBlock: recent), 1);
      expect(next(current: 1, lastBlock: old), 2);
      expect(next(current: 3, blocking: true), 1);
    });

    test('the app limit learns from songs as they finish', () {
      var now = t0;
      var kind = NetworkKind.wifi;
      final limit = AdaptiveDownloadLimit(
        network: () async => kind,
        youtubeBlocking: () => false,
        clock: () => now,
      );
      expect(limit.decide(mobileData: false), 2);
      for (var i = 0; i < 3; i++) {
        limit.record(fast());
      }
      expect(limit.decide(mobileData: false), 3);
      // Counts start again at the new number.
      expect(limit.decide(mobileData: false), 3);
      limit.record(const DownloadSample(ok: false, blocked: true));
      expect(limit.decide(mobileData: false), 1);
      now = now.add(const Duration(minutes: 5));
      expect(limit.decide(mobileData: false), 2);
      expect(limit.decide(mobileData: true), 1);
      expect(limit.current, 2, reason: 'mobile data is not learnt');
    });

    test('a network that cannot be read means one at a time', () async {
      final limit = AdaptiveDownloadLimit(
        network: () async => throw StateError('no channel'),
        youtubeBlocking: () => false,
      );
      expect(await limit.limit(), 1);
    });

    test('the queue shows the number it chose and counts its songs', () async {
      final stats = DownloadStats();
      final queue = DownloadQueue(
        fetch: (song, handle) async => song.id != 'bad',
        limit: () async => 2,
        persist: (_) async {},
        loadSaved: () async => const [],
        persistFailed: (_) async {},
        persistReasons: (_) async {},
        stats: stats,
        maxAttempts: 1,
        retryDelay: Duration.zero,
      );
      addTearDown(queue.dispose);
      final done = queue.finished.first.timeout(const Duration(seconds: 5));
      queue.enqueue([_song('a'), _song('bad')]);
      await done;
      expect(stats.limit, 2);
      expect(stats.savedCount, 1);
      expect(stats.failedCount, 1);
      expect(stats.lastRun, isNotNull);
      expect(stats.currentRun, isNull);
    });
  });

  group('streams looked up early', () {
    test('a lookup is used once, then looked up again', () async {
      final cache = ManifestCache<String>();
      var calls = 0;
      cache.prefetch('a', () async => 'list ${++calls}');
      cache.prefetch('a', () async => 'list ${++calls}');
      expect(calls, 1, reason: 'one waiting already');
      expect(await cache.take('a'), 'list 1');
      expect(cache.take('a'), isNull);
    });

    test('an old lookup is not used', () {
      var now = DateTime(2026, 11, 15);
      final cache = ManifestCache<String>(clock: () => now);
      cache.prefetch('a', () async => 'list');
      now = now.add(const Duration(hours: 1));
      expect(cache.take('a'), isNull);
    });

    test('a failed lookup is dropped and caught', () async {
      final cache = ManifestCache<String>();
      cache.prefetch('a', () => Future<String>.error(StateError('refused')));
      await pumpEventQueue();
      expect(cache.length, 0);
      expect(cache.take('a'), isNull);
    });

    test('only a few are kept', () {
      final cache = ManifestCache<String>(maxEntries: 2);
      for (final id in ['a', 'b', 'c']) {
        cache.prefetch(id, () async => id);
      }
      expect(cache.length, 2);
      expect(cache.take('a'), isNull);
    });
  });
}
