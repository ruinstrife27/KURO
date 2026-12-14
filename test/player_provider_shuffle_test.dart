// Shuffle: random order only while it is switched on, for the queue, for a list
// that was tapped, and for songs the radio adds later. Audio is not exercised;
// loading is stubbed and the tests read which song is current.
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:kuro_music/models/radio_page.dart';
import 'package:kuro_music/models/song_model.dart';
import 'package:kuro_music/providers/player_provider.dart';
import 'package:kuro_music/services/radio_queue_source.dart';
import 'package:kuro_music/services/storage_service.dart';

SongModel _song(String id, {String? artist}) => SongModel(
      id: id,
      title: 'Song $id',
      artist: artist ?? 'Artist $id',
      thumbnailUrl: '',
      duration: const Duration(minutes: 3),
    );

List<SongModel> _songs(int count) => List.generate(count, (i) => _song('${i + 1}'));

List<String> _ids(Iterable<SongModel> songs) => songs.map((s) => s.id).toList();

class _OnePageSource implements RadioQueueSource {
  _OnePageSource(this.songs);
  final List<SongModel> songs;

  @override
  bool get hasNext => false;

  @override
  Future<RadioPage> initial(SongModel seed) async => RadioPage(songs: songs);

  @override
  Future<RadioPage> nextPage() async => const RadioPage(songs: []);
}

Future<PlayerProvider> _make({RadioQueueSource Function()? radio}) async {
  final provider = PlayerProvider(
    radioSourceFactory: radio,
    hooks: PlayerTestHooks(
      loadAudio: (song, isStale, progress) async => true,
      loadStallTimeout: const Duration(hours: 1),
    ),
  );
  addTearDown(provider.dispose);
  await pumpEventQueue();
  return provider;
}

/// Presses Next until playback stops moving; returns the ids in play order,
/// starting with the current song.
Future<List<String>> _playThrough(PlayerProvider provider, {int max = 200}) async {
  final order = <String>[provider.currentSong!.id];
  for (var i = 0; i < max; i++) {
    final before = provider.playGeneration;
    await provider.playNext();
    if (provider.playGeneration == before) break;
    order.add(provider.currentSong!.id);
  }
  return order;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    // Smart Radio off: only the radio tests turn it on.
    SharedPreferences.setMockInitialValues({'kuro_smart_radio': false});
    StorageService().resetForTesting();
  });

  group('shuffle off', () {
    test('a tapped list plays in its own order', () async {
      final provider = await _make();
      final songs = _songs(8);

      await provider.playSong(songs[2], newQueue: songs);
      final order = await _playThrough(provider);

      expect(order, ['3', '4', '5', '6', '7', '8']);
    });

    test('songs the radio adds follow in the order they arrive', () async {
      SharedPreferences.setMockInitialValues({});
      StorageService().resetForTesting();
      final provider = await _make(radio: () => _OnePageSource(_songs(0) + [_song('a'), _song('b'), _song('c'), _song('d')]));

      await provider.playFromSearch(_song('seed'));
      await pumpEventQueue();

      expect(_ids(provider.queue), ['seed', 'a', 'b', 'c', 'd']);
    });

    test('turning it on and off again changes nothing', () async {
      final provider = await _make();
      for (final song in _songs(10)) {
        await provider.addToQueue(song);
      }
      await provider.playAt(3);
      provider.setTestRandom(Random(5));

      provider.setShuffle(true);
      provider.setShuffle(false);

      expect(_ids(provider.queue), _ids(_songs(10)));
      expect(provider.currentSong?.id, '4');
      expect(provider.currentIndex, 3);
    });
  });

  group('shuffle on: the queue', () {
    test('keeps what was played and the current song, mixes only what is to come', () async {
      final provider = await _make();
      for (final song in _songs(12)) {
        await provider.addToQueue(song);
      }
      await provider.playAt(3);
      provider.setTestRandom(Random(11));

      provider.setShuffle(true);

      final ids = _ids(provider.queue);
      expect(ids.sublist(0, 4), ['1', '2', '3', '4'], reason: 'played songs and the current one stay');
      expect(provider.currentSong?.id, '4');
      expect(provider.currentIndex, 3);
      expect(ids.sublist(4).toSet(), {for (var i = 5; i <= 12; i++) '$i'}, reason: 'nothing lost or doubled');
      expect(ids.sublist(4), isNot(['5', '6', '7', '8', '9', '10', '11', '12']));
    });

    test('Next then follows the mixed order and plays every song once', () async {
      final provider = await _make();
      for (final song in _songs(12)) {
        await provider.addToQueue(song);
      }
      await provider.playAt(0);
      provider.setTestRandom(Random(2));
      provider.setShuffle(true);
      final planned = _ids(provider.queue);

      final order = await _playThrough(provider);

      expect(order, planned);
      expect(order.toSet(), hasLength(12));
    });

    test('switching it off puts the original order back and keeps the current song', () async {
      final provider = await _make();
      for (final song in _songs(12)) {
        await provider.addToQueue(song);
      }
      await provider.playAt(0);
      provider.setTestRandom(Random(4));
      provider.setShuffle(true);
      await provider.playNext();
      await provider.playNext();
      final playing = provider.currentSong!.id;

      provider.setShuffle(false);

      expect(_ids(provider.queue), _ids(_songs(12)));
      expect(provider.currentSong?.id, playing);
      expect(provider.queue[provider.currentIndex].id, playing);
    });

    test('a song removed or added while shuffled stays removed or added after switching off', () async {
      final provider = await _make();
      for (final song in _songs(8)) {
        await provider.addToQueue(song);
      }
      await provider.playAt(0);
      provider.setTestRandom(Random(9));
      provider.setShuffle(true);

      final victim = provider.queue.last.id;
      await provider.removeFromQueueAt(provider.queue.length - 1);
      await provider.addToQueue(_song('new'));
      provider.setShuffle(false);

      final ids = _ids(provider.queue);
      expect(ids, isNot(contains(victim)));
      expect(ids.last, 'new');
      expect(ids, hasLength(8));
    });
  });

  group('shuffle on: a tapped list', () {
    test('the tapped song plays first and the rest follow in random order, each once', () async {
      final provider = await _make();
      provider.setTestRandom(Random(21));
      provider.setShuffle(true);
      final songs = _songs(10);

      await provider.playSong(songs[4], newQueue: songs);
      final order = await _playThrough(provider);

      expect(order.first, '5');
      expect(order.toSet(), hasLength(10), reason: 'every song once, none twice');
      expect(order, isNot(['5', '6', '7', '8', '9', '10']), reason: 'not the list order');
      expect(order.length, 10, reason: 'songs before the tapped one are part of the shuffle too');
    });

    test('toggling it on while a list plays shuffles the rest of that list', () async {
      final provider = await _make();
      final songs = _songs(10);
      await provider.playSong(songs[0], newQueue: songs);
      provider.setTestRandom(Random(8));

      provider.setShuffle(true);
      final order = await _playThrough(provider);

      expect(order.first, '1');
      expect(order.toSet(), hasLength(10));
      expect(order, isNot(_ids(songs)));
    });

    test('switching it off returns the list order from the current song on', () async {
      final provider = await _make();
      final songs = _songs(10);
      await provider.playSong(songs[0], newQueue: songs);
      provider.setTestRandom(Random(8));
      provider.setShuffle(true);
      await provider.playNext();
      await provider.playNext();
      final playing = int.parse(provider.currentSong!.id);

      provider.setShuffle(false);

      expect(provider.currentSong?.id, '$playing');
      expect(provider.nextSong?.id, playing < 10 ? '${playing + 1}' : isNull);
    });

    test('the Shuffle button turns shuffle on and plays a song of the list', () async {
      final provider = await _make();
      provider.setTestRandom(Random(3));
      final songs = _songs(10);

      await provider.playShuffled(songs);

      expect(provider.isShuffle, isTrue);
      expect(provider.currentSong, isNotNull);
      final order = await _playThrough(provider);
      expect(order.toSet(), hasLength(10));
    });
  });

  group('shuffle on: songs the radio adds', () {
    test('are spread through the queue, not stacked at the end, and none are lost', () async {
      SharedPreferences.setMockInitialValues({});
      StorageService().resetForTesting();
      final radioSongs = [for (var i = 0; i < 30; i++) _song('r$i')];
      final provider = await _make(radio: () => _OnePageSource(radioSongs));
      provider.setTestRandom(Random(1));
      provider.setShuffle(true);

      await provider.playFromSearch(_song('seed'));
      await pumpEventQueue();

      final ids = _ids(provider.queue);
      expect(ids.first, 'seed', reason: 'the song that was searched keeps playing');
      expect(ids, hasLength(31));
      expect(ids.toSet(), hasLength(31), reason: 'no song twice');
      expect(ids.sublist(1), isNot(_ids(radioSongs)), reason: 'not in the order they arrived');

      provider.setShuffle(false);
      expect(_ids(provider.queue), ['seed', ..._ids(radioSongs)], reason: 'original order returns');
    });

    test('songs that arrive later go only into the part still to come', () async {
      SharedPreferences.setMockInitialValues({});
      StorageService().resetForTesting();
      final provider = await _make(radio: () => _OnePageSource([_song('x1'), _song('x2'), _song('x3')]));
      provider.setTestRandom(Random(6));
      provider.setShuffle(true);
      await provider.playFromSearch(_song('seed'));
      await pumpEventQueue();
      final playedSoFar = _ids(provider.queue).take(1).toList();

      expect(_ids(provider.queue).take(1).toList(), playedSoFar);
      expect(provider.currentSong?.id, 'seed');
    });
  });

  group('spacing and safety', () {
    test('every shuffle is a permutation and keeps the current song put (many seeds)', () async {
      for (var seed = 0; seed < 40; seed++) {
        SharedPreferences.setMockInitialValues({'kuro_smart_radio': false});
        StorageService().resetForTesting();
        final provider = await _make();
        for (final song in _songs(15)) {
          await provider.addToQueue(song);
        }
        await provider.playAt(5);
        provider.setTestRandom(Random(seed));

        provider.setShuffle(true);

        final ids = _ids(provider.queue);
        expect(ids.toSet(), hasLength(15), reason: 'seed $seed');
        expect(ids[5], '6', reason: 'seed $seed');
        expect(ids.sublist(0, 6), ['1', '2', '3', '4', '5', '6'], reason: 'seed $seed');
        expect(provider.currentSong?.id, '6', reason: 'seed $seed');
      }
    });

    test('the same artist is not played back to back when avoidable', () async {
      final provider = await _make();
      final artists = ['A', 'B', 'C', 'D', 'E'];
      for (var i = 0; i < 20; i++) {
        await provider.addToQueue(_song('$i', artist: artists[i % 5]));
      }
      await provider.playAt(0);
      provider.setTestRandom(Random(12));

      provider.setShuffle(true);

      final queue = provider.queue;
      var clashes = 0;
      for (var i = 1; i < queue.length; i++) {
        if (queue[i].artist == queue[i - 1].artist) clashes++;
      }
      expect(clashes, 0);
    });

    test('shuffling nothing, or one song, is harmless', () async {
      final provider = await _make();
      provider.setShuffle(true);
      expect(provider.queue, isEmpty);

      await provider.addToQueue(_song('only'));
      provider.setShuffle(false);
      provider.setShuffle(true);
      expect(_ids(provider.queue), ['only']);
    });
  });
}
