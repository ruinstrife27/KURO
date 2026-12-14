import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:kuro_music/models/song_model.dart';
import 'package:kuro_music/providers/home_feed_provider.dart';
import 'package:kuro_music/services/storage_service.dart';

SongModel _song(String id) =>
    SongModel(id: id, title: 'Song $id', artist: 'Artist', thumbnailUrl: '', duration: const Duration(minutes: 3));

HomeFeed _feed({List<String> quick = const [], List<String> trending = const [], List<String> fresh = const []}) => (
      quickPicks: [for (final id in quick) _song(id)],
      trending: [for (final id in trending) _song(id)],
      fresh: [for (final id in fresh) _song(id)],
    );

List<String> _ids(List<SongModel> songs) => songs.map((s) => s.id).toList();

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    StorageService().resetForTesting();
  });

  test('starts empty and unsettled', () {
    final feed = HomeFeedProvider(loader: () async => _feed());
    addTearDown(feed.dispose);
    expect(feed.quickPicks, isEmpty);
    expect(feed.settled, isFalse);
    expect(feed.isLoading, isFalse);
  });

  group('load', () {
    test('fills the rows, settles, and saves them for next time', () async {
      final feed = HomeFeedProvider(loader: () async => _feed(quick: ['q1'], trending: ['t1', 't2'], fresh: ['f1']));
      addTearDown(feed.dispose);
      await feed.load();

      expect(_ids(feed.quickPicks), ['q1']);
      expect(_ids(feed.trending), ['t1', 't2']);
      expect(_ids(feed.fresh), ['f1']);
      expect(feed.settled, isTrue);

      final cache = await StorageService().loadHomeCache();
      expect(cache?['quickPicks'], hasLength(1));
      expect(cache?['cachedAt'], isA<int>());
    });

    test('a row that comes back empty keeps its old songs', () async {
      var round = 0;
      final feed = HomeFeedProvider(
        loader: () async => ++round == 1 ? _feed(quick: ['q1'], trending: ['t1'], fresh: ['f1']) : _feed(trending: ['t2']),
      );
      addTearDown(feed.dispose);
      await feed.load();
      await feed.load();

      expect(_ids(feed.quickPicks), ['q1']);
      expect(_ids(feed.trending), ['t2']);
      expect(_ids(feed.fresh), ['f1']);
    });

    test('a failing loader still settles, and keeps what it had', () async {
      var fail = false;
      final feed = HomeFeedProvider(loader: () async {
        if (fail) throw StateError('network');
        return _feed(quick: ['q1']);
      });
      addTearDown(feed.dispose);
      await feed.load();
      fail = true;
      await feed.load();
      expect(feed.settled, isTrue);
      expect(_ids(feed.quickPicks), ['q1']);
    });

    test('settles even when the very first load fails', () async {
      final feed = HomeFeedProvider(loader: () async => throw StateError('network'));
      addTearDown(feed.dispose);
      await feed.load();
      expect(feed.settled, isTrue);
      expect(feed.quickPicks, isEmpty);
    });

    test('a feed with nothing in it is not saved over a good one', () async {
      var round = 0;
      final feed = HomeFeedProvider(loader: () async => ++round == 1 ? _feed(quick: ['q1']) : _feed());
      addTearDown(feed.dispose);
      await feed.load();
      await feed.load();
      final cache = await StorageService().loadHomeCache();
      expect(cache?['quickPicks'], hasLength(1));
    });

    test('calls made while loading share one request', () async {
      var calls = 0;
      final gate = Completer<HomeFeed>();
      final feed = HomeFeedProvider(loader: () {
        calls++;
        return gate.future;
      });
      addTearDown(feed.dispose);
      final a = feed.load();
      final b = feed.load();
      await pumpEventQueue();
      expect(feed.isLoading, isTrue);
      gate.complete(_feed(quick: ['q1']));
      await Future.wait([a, b]);
      expect(calls, 1);
      expect(feed.isLoading, isFalse);
    });

    test('notifies when it finishes', () async {
      final feed = HomeFeedProvider(loader: () async => _feed(quick: ['q1']));
      addTearDown(feed.dispose);
      var notified = 0;
      feed.addListener(() => notified++);
      await feed.load();
      expect(notified, greaterThan(0));
    });
  });

  group('hydrate', () {
    Future<void> saveCache(DateTime at, {String id = 'cached'}) => StorageService().saveHomeCache({
          'quickPicks': [_song(id).toMap()],
          'trending': [_song('${id}_t').toMap()],
          'newReleases': <Object>[],
          'cachedAt': at.millisecondsSinceEpoch,
        });

    test('shows a recent saved feed at once', () async {
      final now = DateTime(2026, 6, 15, 12);
      await saveCache(now.subtract(const Duration(minutes: 20)));
      final feed = HomeFeedProvider(loader: () async => _feed(), clock: () => now);
      addTearDown(feed.dispose);
      await feed.hydrate();

      expect(_ids(feed.quickPicks), ['cached']);
      expect(_ids(feed.trending), ['cached_t']);
      expect(feed.settled, isFalse, reason: 'it is not the live feed yet');
    });

    test('ignores a saved feed that is old', () async {
      final now = DateTime(2026, 6, 15, 12);
      await saveCache(now.subtract(const Duration(hours: 3)));
      final feed = HomeFeedProvider(loader: () async => _feed(), clock: () => now);
      addTearDown(feed.dispose);
      await feed.hydrate();
      expect(feed.quickPicks, isEmpty);
    });

    test('brings back the last played song', () async {
      await StorageService().saveLastPlayedSong(_song('last'));
      final feed = HomeFeedProvider(loader: () async => _feed());
      addTearDown(feed.dispose);
      await feed.hydrate();
      expect(feed.lastPlayed?.id, 'last');
    });

    test('a damaged saved feed is ignored', () async {
      SharedPreferences.setMockInitialValues({'kuro_home_cache': '{not json'});
      StorageService().resetForTesting();
      final feed = HomeFeedProvider(loader: () async => _feed());
      addTearDown(feed.dispose);
      await feed.hydrate();
      expect(feed.quickPicks, isEmpty);
    });

    test('never replaces live rows with older saved ones', () async {
      final now = DateTime(2026, 6, 15, 12);
      await saveCache(now.subtract(const Duration(minutes: 5)));
      final feed = HomeFeedProvider(loader: () async => _feed(quick: ['live']), clock: () => now);
      addTearDown(feed.dispose);
      await feed.load();
      await feed.hydrate();
      expect(_ids(feed.quickPicks), ['live']);
    });
  });

  group('ensureLoaded', () {
    test('hydrates and loads once, and does nothing when it is already done', () async {
      var calls = 0;
      final feed = HomeFeedProvider(loader: () async {
        calls++;
        return _feed(quick: ['q1']);
      });
      addTearDown(feed.dispose);
      await feed.ensureLoaded();
      await feed.ensureLoaded();
      expect(calls, 1);
      expect(_ids(feed.quickPicks), ['q1']);
    });
  });
}
