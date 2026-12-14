// Smart radio behavior of PlayerProvider: play first, fill the queue with
// similar songs in the background, top it up near the end, and let go of it
// when the user takes over. A fake RadioQueueSource stands in for the network;
// audio itself is not exercised, so assertions are on the queue and indexes.
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:kuro_music/models/radio_page.dart';
import 'package:kuro_music/models/song_model.dart';
import 'package:kuro_music/providers/player_provider.dart';
import 'package:kuro_music/services/radio_queue_source.dart';
import 'package:kuro_music/services/storage_service.dart';

SongModel _song(String id) => SongModel(
      id: id,
      title: 'Song $id',
      artist: 'Artist $id',
      thumbnailUrl: '',
      duration: const Duration(minutes: 3),
    );

List<SongModel> _songs(Iterable<String> ids) => ids.map(_song).toList();

/// Serves scripted pages. [gate], when given, holds back [initial] until the
/// test completes it, so "still loading" states can be observed.
class _FakeSource implements RadioQueueSource {
  _FakeSource({this.first = const [], this.pages = const [], this.gate});

  final List<SongModel> first;
  final List<List<SongModel>> pages;
  final Completer<void>? gate;
  SongModel? seededWith;
  int pageCalls = 0;

  @override
  bool get hasNext => pageCalls < pages.length;

  @override
  Future<RadioPage> initial(SongModel seed) async {
    seededWith = seed;
    await gate?.future;
    return RadioPage(songs: first);
  }

  @override
  Future<RadioPage> nextPage() async {
    if (!hasNext) return const RadioPage(songs: []);
    return RadioPage(songs: pages[pageCalls++]);
  }
}

/// A source that states a target queue length, like the curated source does.
class _TargetedSource extends _FakeSource implements TargetedRadioSource {
  _TargetedSource({super.first, super.pages, this.targetSize = 40});

  @override
  final int targetSize;
}

/// Hands out the given sources in order, then empty ones.
class _Factory {
  _Factory(this.sources);

  final List<_FakeSource> sources;
  int created = 0;

  RadioQueueSource call() => created < sources.length ? sources[created++] : _FakeSource();
}

Future<PlayerProvider> _make(_Factory factory) async {
  final provider = PlayerProvider(radioSourceFactory: factory.call);
  await pumpEventQueue();
  return provider;
}

List<String> _ids(PlayerProvider p) => p.queue.map((s) => s.id).toList();

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  void setSmartRadio(bool on) {
    SharedPreferences.setMockInitialValues({'kuro_smart_radio': on});
    StorageService().resetForTesting();
  }

  setUp(() => setSmartRadio(true));

  group('playFromSearch', () {
    test('queues the seed at once and the similar songs when they arrive', () async {
      final gate = Completer<void>();
      final provider = await _make(_Factory([
        _FakeSource(first: _songs(['a', 'b', 'c']), gate: gate),
      ]));

      unawaited(provider.playFromSearch(_song('seed')));
      await pumpEventQueue();

      expect(provider.currentSong?.id, 'seed');
      expect(_ids(provider), ['seed']);
      expect(provider.isLoadingRadio, isTrue);

      gate.complete();
      await pumpEventQueue();

      expect(_ids(provider), ['seed', 'a', 'b', 'c']);
      expect(provider.currentIndex, 0);
      expect(provider.isLoadingRadio, isFalse);
    });

    test('never queues the same song twice', () async {
      final provider = await _make(_Factory([
        _FakeSource(first: _songs(['seed', 'a', 'a', 'b'])),
      ]));

      unawaited(provider.playFromSearch(_song('seed')));
      await pumpEventQueue();

      expect(_ids(provider), ['seed', 'a', 'b']);
    });

    test('with Smart Radio off plays only the song and builds no source', () async {
      setSmartRadio(false);
      final factory = _Factory([_FakeSource(first: _songs(['a']))]);
      final provider = await _make(factory);

      unawaited(provider.playFromSearch(_song('seed')));
      await pumpEventQueue();

      expect(_ids(provider), ['seed']);
      expect(factory.created, 0);
      expect(provider.isLoadingRadio, isFalse);
    });

    test('a failing source leaves the song playing and the queue as it was', () async {
      final provider = PlayerProvider(radioSourceFactory: () => throw StateError('boom'));
      await pumpEventQueue();

      unawaited(provider.playFromSearch(_song('seed')));
      await pumpEventQueue();

      expect(_ids(provider), ['seed']);
      expect(provider.isLoadingRadio, isFalse);
    });

    test('a newer search drops the older radio\'s late answer', () async {
      final slow = Completer<void>();
      final factory = _Factory([
        _FakeSource(first: _songs(['old1', 'old2']), gate: slow),
        _FakeSource(first: _songs(['new1'])),
      ]);
      final provider = await _make(factory);

      unawaited(provider.playFromSearch(_song('first')));
      await pumpEventQueue();
      unawaited(provider.playFromSearch(_song('second')));
      await pumpEventQueue();
      slow.complete();
      await pumpEventQueue();

      expect(_ids(provider), ['second', 'new1']);
    });
  });

  group('Next', () {
    test('at the end of a still-loading radio waits for it and plays its first song', () async {
      final gate = Completer<void>();
      final provider = await _make(_Factory([
        _FakeSource(first: _songs(['a', 'b']), gate: gate),
      ]));

      unawaited(provider.playFromSearch(_song('seed')));
      await pumpEventQueue();
      unawaited(provider.playNext());
      await pumpEventQueue();
      expect(provider.currentSong?.id, 'seed', reason: 'nothing to move to yet');

      gate.complete();
      await pumpEventQueue();

      expect(provider.currentSong?.id, 'a');
    });

    test('moves straight on when the radio has already filled the queue', () async {
      final provider = await _make(_Factory([
        _FakeSource(first: _songs(['a', 'b'])),
      ]));
      unawaited(provider.playFromSearch(_song('seed')));
      await pumpEventQueue();

      unawaited(provider.playNext());
      expect(provider.currentSong?.id, 'a', reason: 'the index moves before any await');
    });
  });

  group('topping up', () {
    test('does not fetch while more than five remain', () async {
      final source = _FakeSource(
        first: _songs(['a', 'b', 'c', 'd', 'e', 'f', 'g', 'h']),
        pages: [_songs(['i', 'j', 'k'])],
      );
      final provider = await _make(_Factory([source]));
      unawaited(provider.playFromSearch(_song('seed')));
      await pumpEventQueue();
      // Queue is seed + 8: moving to index 2 leaves 6 behind the current song.
      for (var i = 0; i < 2; i++) {
        unawaited(provider.playNext());
        await pumpEventQueue();
      }

      expect(provider.currentIndex, 2);
      expect(source.pageCalls, 0);
    });

    test('fetches when exactly five remain, and appends the page', () async {
      final source = _FakeSource(
        first: _songs(['a', 'b', 'c', 'd', 'e', 'f', 'g', 'h']),
        pages: [_songs(['i', 'j', 'k'])],
      );
      final provider = await _make(_Factory([source]));
      unawaited(provider.playFromSearch(_song('seed')));
      await pumpEventQueue();
      for (var i = 0; i < 3; i++) {
        unawaited(provider.playNext());
        await pumpEventQueue();
      }

      expect(provider.currentIndex, 3);
      expect(source.pageCalls, 1);
      expect(_ids(provider).sublist(9), ['i', 'j', 'k']);
    });

    test('starts a new radio from an early queued song when a short radio has no more pages', () async {
      final first = _FakeSource(first: _songs(['a', 'b', 'c']));
      final second = _FakeSource(first: _songs(['x', 'y']));
      final factory = _Factory([first, second]);
      final provider = await _make(factory);
      unawaited(provider.playFromSearch(_song('seed')));
      await pumpEventQueue();

      // Three songs is already within the refill range, so no Next is needed.
      expect(second.seededWith?.id, 'a', reason: 'rotates through the first songs, not the far end');
      expect(_ids(provider), ['seed', 'a', 'b', 'c', 'x', 'y']);
    });

    test('gives up quietly when the refill finds nothing new', () async {
      final factory = _Factory([
        _FakeSource(first: _songs(['a'])),
        _FakeSource(first: _songs(['seed', 'a'])),
      ]);
      final provider = await _make(factory);
      unawaited(provider.playFromSearch(_song('seed')));
      await pumpEventQueue();

      unawaited(provider.playNext());
      await pumpEventQueue();
      unawaited(provider.playPrevious());
      await pumpEventQueue();
      unawaited(provider.playNext());
      await pumpEventQueue();

      expect(_ids(provider), ['seed', 'a']);
      expect(factory.created, 2, reason: 'no third attempt once exhausted');
    });
  });

  group('taking over', () {
    test('playAt jumps inside the queue and keeps every entry', () async {
      final provider = await _make(_Factory([
        _FakeSource(first: _songs(['a', 'b', 'c'])),
      ]));
      unawaited(provider.playFromSearch(_song('seed')));
      await pumpEventQueue();

      unawaited(provider.playAt(2));
      await pumpEventQueue();

      expect(provider.currentSong?.id, 'b');
      expect(_ids(provider), ['seed', 'a', 'b', 'c']);
    });

    test('playAt ignores an index outside the queue', () async {
      final provider = await _make(_Factory([_FakeSource(first: _songs(['a']))]));
      unawaited(provider.playFromSearch(_song('seed')));
      await pumpEventQueue();
      final generation = provider.playGeneration;

      await provider.playAt(9);
      await provider.playAt(-1);

      expect(provider.currentSong?.id, 'seed');
      expect(provider.playGeneration, generation);
    });

    test('playing a list stops a radio that is still loading and keeps its songs out', () async {
      final gate = Completer<void>();
      final provider = await _make(_Factory([
        _FakeSource(first: _songs(['late1', 'late2']), gate: gate),
      ]));
      unawaited(provider.playFromSearch(_song('seed')));
      await pumpEventQueue();

      unawaited(provider.playSong(_song('p1'), newQueue: _songs(['p1', 'p2'])));
      await pumpEventQueue();
      gate.complete();
      await pumpEventQueue();

      expect(_ids(provider), ['p1', 'p2'], reason: 'the list is the queue; the old radio added nothing');
      expect(provider.currentSong?.id, 'p1');
      expect(provider.isLoadingRadio, isFalse);
    });

    test('stopRadio removes what the radio added but keeps the playing and user-added songs', () async {
      final provider = await _make(_Factory([
        _FakeSource(first: _songs(['a', 'b', 'c'])),
      ]));
      unawaited(provider.playFromSearch(_song('seed')));
      await pumpEventQueue();
      await provider.addToQueue(_song('mine'));
      unawaited(provider.playAt(3)); // 'c', added by the radio
      await pumpEventQueue();

      provider.stopRadio();

      expect(_ids(provider), ['seed', 'c', 'mine']);
      expect(provider.currentSong?.id, 'c');
    });

    test('stopRadio on a queue the radio never touched changes nothing', () async {
      final provider = await _make(_Factory([]));
      await provider.addToQueue(_song('mine'));

      provider.stopRadio();

      expect(_ids(provider), ['mine']);
    });

    test('clearQueue stops a radio that is still loading', () async {
      final gate = Completer<void>();
      final provider = await _make(_Factory([
        _FakeSource(first: _songs(['late']), gate: gate),
      ]));
      unawaited(provider.playFromSearch(_song('seed')));
      await pumpEventQueue();

      await provider.clearQueue();
      gate.complete();
      await pumpEventQueue();

      expect(provider.queue, isEmpty);
    });
  });

  group('reaching the target', () {
    List<SongModel> batch(String prefix, int count) => _songs([for (var i = 0; i < count; i++) '$prefix$i']);

    test('keeps taking pages until the queue reaches the target', () async {
      final source = _TargetedSource(
        first: batch('a', 10),
        pages: [batch('b', 10), batch('c', 10), batch('d', 10), batch('e', 10)],
        targetSize: 40,
      );
      final provider = await _make(_Factory([source]));

      unawaited(provider.playFromSearch(_song('seed')));
      await pumpEventQueue();

      expect(provider.queue.length, 41, reason: 'seed + 10 + three pages of 10');
      expect(source.pageCalls, 3);
    });

    test('stops as soon as the target is met', () async {
      final source = _TargetedSource(
        first: batch('a', 10),
        pages: [batch('b', 10), batch('c', 10), batch('d', 10)],
        targetSize: 20,
      );
      final provider = await _make(_Factory([source]));

      unawaited(provider.playFromSearch(_song('seed')));
      await pumpEventQueue();

      expect(provider.queue.length, 21);
      expect(source.pageCalls, 1);
    });

    test('a source without a target keeps the old behavior', () async {
      final source = _FakeSource(first: batch('a', 10), pages: [batch('b', 10)]);
      final provider = await _make(_Factory([source]));

      unawaited(provider.playFromSearch(_song('seed')));
      await pumpEventQueue();

      expect(provider.queue.length, 11);
      expect(source.pageCalls, 0, reason: 'plenty of songs ahead, nothing to top up');
    });

    test('starts fresh radios when short of the target, at most four', () async {
      final factory = _Factory([
        _TargetedSource(first: _songs(['a'])),
        for (var i = 1; i <= 8; i++) _TargetedSource(first: _songs(['r$i'])),
      ]);
      final provider = await _make(factory);

      unawaited(provider.playFromSearch(_song('seed')));
      await pumpEventQueue();

      expect(factory.created, 5, reason: 'the first radio plus four refills');
      expect(_ids(provider), ['seed', 'a', 'r1', 'r2', 'r3', 'r4']);
    });

    test('refills start from the early part of the queue, not its far end', () async {
      final sources = [
        _TargetedSource(first: _songs(['a', 'b', 'c', 'd', 'e', 'f', 'g'])),
        _TargetedSource(first: _songs(['x1'])),
        _TargetedSource(first: _songs(['x2'])),
      ];
      final provider = await _make(_Factory(sources));

      unawaited(provider.playFromSearch(_song('seed')));
      await pumpEventQueue();

      expect(sources[1].seededWith?.id, 'a');
      expect(sources[2].seededWith?.id, 'b');
    });
  });
}
