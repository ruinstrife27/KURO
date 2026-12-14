// StreamPreloader scheduling, plus how PlayerProvider and MusicService use it.
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:kuro_music/models/radio_page.dart';
import 'package:kuro_music/models/song_model.dart';
import 'package:kuro_music/providers/player_provider.dart';
import 'package:kuro_music/services/music_service.dart';
import 'package:kuro_music/services/radio_queue_source.dart';
import 'package:kuro_music/services/storage_service.dart';
import 'package:kuro_music/services/stream_preloader.dart';

SongModel _song(String id) => SongModel(
      id: id,
      title: 'Song $id',
      artist: 'Artist $id',
      thumbnailUrl: '',
      duration: const Duration(minutes: 3),
    );

/// A resolver that records calls and lets the test finish each one by hand.
class _Resolver {
  final List<String> calls = [];
  final Map<String, Completer<List<String>>> _pending = {};

  Future<List<String>> call(String id) {
    calls.add(id);
    return (_pending[id] = Completer<List<String>>()).future;
  }

  void finish(String id, [List<String> result = const ['https://stream']]) => _pending[id]!.complete(result);
  void fail(String id) => _pending[id]!.completeError(Exception('boom'));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('StreamPreloader', () {
    late _Resolver resolver;
    late DateTime now;
    late List<String> resolved;
    late StreamPreloader preloader;

    setUp(() {
      resolver = _Resolver();
      now = DateTime(2026, 1, 1);
      resolved = [];
      preloader = StreamPreloader(
        resolve: resolver.call,
        onResolved: (id, _) => resolved.add(id),
        maxConcurrent: 2,
        clock: () => now,
      );
    });

    test('looks songs up in order, at most two at a time', () async {
      preloader.warm(['a', 'b', 'c']);
      expect(resolver.calls, ['a', 'b']);

      resolver.finish('a');
      await pumpEventQueue();
      expect(resolver.calls, ['a', 'b', 'c']);
    });

    test('asking again for a song that is running or ready does nothing', () async {
      preloader.warm(['a']);
      preloader.warm(['a']);
      expect(resolver.calls, ['a']);

      resolver.finish('a');
      await pumpEventQueue();
      preloader.warm(['a']);

      expect(resolver.calls, ['a']);
      expect(preloader.isReady('a'), isTrue);
      expect(resolved, ['a']);
    });

    test('a new request drops songs still waiting but not ones already running', () async {
      preloader.warm(['a', 'b', 'c']);
      preloader.warm(['d']);

      resolver.finish('a');
      resolver.finish('b');
      await pumpEventQueue();

      expect(resolver.calls, ['a', 'b', 'd'], reason: 'c was dropped, a and b kept running');
    });

    test('ignores empty and repeated ids', () {
      preloader.warm(['', 'a', 'a']);
      expect(resolver.calls, ['a']);
    });

    test('a result goes stale and the song is looked up again', () async {
      preloader.warm(['a']);
      resolver.finish('a');
      await pumpEventQueue();

      now = now.add(const Duration(hours: 4));
      expect(preloader.isReady('a'), isFalse);
      preloader.warm(['a']);

      expect(resolver.calls, ['a', 'a']);
    });

    test('a failed or empty lookup is left alone for a while, then retried', () async {
      preloader.warm(['a', 'b']);
      resolver.fail('a');
      resolver.finish('b', const []);
      await pumpEventQueue();
      expect(resolved, isEmpty);

      preloader.warm(['a', 'b']);
      expect(resolver.calls, ['a', 'b'], reason: 'too soon to retry');

      now = now.add(const Duration(seconds: 31));
      preloader.warm(['a']);
      expect(resolver.calls, ['a', 'b', 'a']);
    });

    test('clear forgets ready songs', () async {
      preloader.warm(['a']);
      resolver.finish('a');
      await pumpEventQueue();

      preloader.clear();

      expect(preloader.isReady('a'), isFalse);
    });
  });

  group('PlayerProvider preloading', () {
    late _Resolver resolver;

    setUp(() {
      SharedPreferences.setMockInitialValues({'kuro_smart_radio': false});
      StorageService().resetForTesting();
      resolver = _Resolver();
    });

    Future<PlayerProvider> make() async {
      final provider = PlayerProvider(streamPreloader: StreamPreloader(resolve: resolver.call));
      await pumpEventQueue();
      return provider;
    }

    test('warms the next two tracks, not the current one', () async {
      final provider = await make();
      for (final id in ['1', '2', '3', '4']) {
        await provider.addToQueue(_song(id));
      }
      unawaited(provider.playAt(1));
      await pumpEventQueue();

      provider.warmUpcoming();

      expect(resolver.calls, ['3', '4']);
    });

    test('in a playback context it follows the context', () async {
      final provider = await make();
      unawaited(provider.playSong(_song('x2'), newQueue: [_song('x1'), _song('x2'), _song('x3'), _song('x4')]));
      await pumpEventQueue();

      provider.warmUpcoming();

      expect(resolver.calls, ['x3', 'x4']);
    });

    test('with repeat-all it wraps to the start of the list', () async {
      final provider = await make();
      await provider.addToQueue(_song('1'));
      await provider.addToQueue(_song('2'));
      unawaited(provider.playAt(1));
      await pumpEventQueue();
      provider.toggleRepeat(); // off -> all

      provider.warmUpcoming();

      expect(resolver.calls, ['1'], reason: 'the current track is never preloaded');
    });

    test('nothing to warm at the end of the list with repeat off', () async {
      final provider = await make();
      await provider.addToQueue(_song('1'));
      unawaited(provider.playAt(0));
      await pumpEventQueue();

      provider.warmUpcoming();

      expect(resolver.calls, isEmpty);
    });

    test('songs added by the radio are warmed as soon as they arrive', () async {
      SharedPreferences.setMockInitialValues({'kuro_smart_radio': true});
      StorageService().resetForTesting();
      final provider = PlayerProvider(
        streamPreloader: StreamPreloader(resolve: resolver.call),
        radioSourceFactory: () => _OneShotSource([_song('a'), _song('b'), _song('c')]),
      );
      await pumpEventQueue();

      unawaited(provider.playFromSearch(_song('seed')));
      await pumpEventQueue();

      expect(resolver.calls, ['a', 'b']);
    });
  });

  group('MusicService', () {
    test('two requests for the same song share one lookup', () async {
      final service = MusicService.testable();
      SharedPreferences.setMockInitialValues({});
      StorageService().resetForTesting();

      final first = service.resolveAudioStreamCandidates('not a real id');
      final second = service.resolveAudioStreamCandidates('not a real id');

      expect(identical(first, second), isTrue);
      await first;

      // Once it has finished, the next request starts a fresh lookup.
      final third = service.resolveAudioStreamCandidates('not a real id');
      expect(identical(first, third), isFalse);
      await third;
    });
  });
}

class _OneShotSource implements RadioQueueSource {
  _OneShotSource(this.songs);

  final List<SongModel> songs;

  @override
  bool get hasNext => false;

  @override
  Future<RadioPage> initial(SongModel seed) async => RadioPage(songs: songs);

  @override
  Future<RadioPage> nextPage() async => const RadioPage(songs: []);
}
