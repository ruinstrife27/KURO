// Learning from the listener: early skips of radio songs are remembered and
// clear out that artist's upcoming songs; the queue can be rebuilt from the
// song now playing. Radio sources and loading are scripted.
import 'dart:async';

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

List<String> _ids(Iterable<SongModel> songs) => songs.map((s) => s.id).toList();

/// Radio whose songs depend on the seed: seed id -> songs. Any other seed
/// gets nothing, which also keeps automatic top-ups from adding songs.
class _BySeed implements RadioQueueSource {
  _BySeed(this.lists);
  final Map<String, List<SongModel>> lists;
  List<SongModel> _songs = const [];

  @override
  bool get hasNext => false;

  @override
  Future<RadioPage> initial(SongModel seed) async {
    _songs = lists[seed.id] ?? const [];
    return RadioPage(songs: _songs);
  }

  @override
  Future<RadioPage> nextPage() async => const RadioPage(songs: []);
}

Future<PlayerProvider> _make(Map<String, List<SongModel>> lists, {Map<String, Completer<bool?>>? gates}) async {
  final provider = PlayerProvider(
    radioSourceFactory: () => _BySeed(lists),
    hooks: PlayerTestHooks(
      loadAudio: (song, isStale, progress) async {
        final gate = gates?[song.id];
        if (gate != null) return gate.future;
        return true;
      },
      loadStallTimeout: const Duration(hours: 1),
    ),
  );
  addTearDown(provider.dispose);
  await pumpEventQueue();
  return provider;
}

Future<Map<String, int>> _recordedSkips() async =>
    (await StorageService().loadSkipMemory()).activeCounts(DateTime.now());

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    StorageService().resetForTesting();
  });

  group('skips', () {
    test('an early skip of a radio song is remembered for that artist', () async {
      final provider = await _make({
        'seed': [_song('x', artist: 'Xavier'), _song('y', artist: 'Yara')],
      });
      await provider.playFromSearch(_song('seed'));
      await pumpEventQueue();
      await provider.playNext(); // seed -> x
      provider.setPositionForTesting(const Duration(seconds: 5));

      await provider.playNext(); // x skipped after 5 s
      await pumpEventQueue();

      expect(await _recordedSkips(), {'xavier': 1});
    });

    test('a song that played a while, or finished by itself, is not a rejection', () async {
      final provider = await _make({
        'seed': [_song('x', artist: 'Xavier'), _song('y', artist: 'Yara'), _song('z', artist: 'Zed')],
      });
      await provider.playFromSearch(_song('seed'));
      await pumpEventQueue();
      await provider.playNext(); // -> x
      provider.setPositionForTesting(const Duration(seconds: 45));
      await provider.playNext(); // x skipped after 45 s
      provider.setPositionForTesting(const Duration(seconds: 5));
      await provider.playNext(automatic: true); // y ended on its own
      await pumpEventQueue();

      expect(await _recordedSkips(), isEmpty);
    });

    test('the song that was searched for, and songs the user queued, do not count', () async {
      final provider = await _make({
        'seed': [_song('x', artist: 'Xavier')],
      });
      await provider.playFromSearch(_song('seed'));
      await pumpEventQueue();
      provider.setPositionForTesting(const Duration(seconds: 5));

      await provider.playNext(); // the searched song, skipped early
      await pumpEventQueue();

      expect(await _recordedSkips(), isEmpty);
    });

    test('pressing Next while the song is still loading is not a rejection', () async {
      final gates = {'x': Completer<bool?>()};
      final provider = await _make({
        'seed': [_song('x', artist: 'Xavier'), _song('y', artist: 'Yara')],
      }, gates: gates);
      await provider.playFromSearch(_song('seed'));
      await pumpEventQueue();
      unawaited(provider.playNext()); // -> x, which never finishes loading
      await pumpEventQueue();
      provider.setPositionForTesting(const Duration(seconds: 5));

      await provider.playNext();
      await pumpEventQueue();

      expect(await _recordedSkips(), isEmpty);
      gates['x']!.complete(true);
    });

    test('a second early skip of one artist takes their upcoming radio songs out', () async {
      final provider = await _make({
        'seed': [
          _song('a1', artist: 'Aria'),
          _song('a2', artist: 'Aria'),
          _song('b1', artist: 'Bo'),
          _song('a3', artist: 'Aria'),
          _song('c1', artist: 'Cy'),
        ],
      });
      await provider.playFromSearch(_song('seed'));
      await pumpEventQueue();
      await provider.addToQueue(_song('mine', artist: 'Aria')); // chosen by the user
      await provider.playNext(); // seed -> a1
      provider.setPositionForTesting(const Duration(seconds: 5));
      await provider.playNext(); // a1 skipped (first)
      provider.setPositionForTesting(const Duration(seconds: 5));

      await provider.playNext(); // a2 skipped (second)

      final ids = _ids(provider.queue);
      expect(ids, isNot(contains('a3')), reason: 'a later Aria radio song is gone');
      expect(ids, containsAll(['seed', 'a1', 'a2', 'b1', 'c1', 'mine']), reason: 'played, other artists and the user\'s own stay');
      expect(provider.currentSong?.id, 'b1');
      expect(await _recordedSkips(), {'aria': 2});
    });

    test('one skip alone takes nothing out', () async {
      final provider = await _make({
        'seed': [_song('a1', artist: 'Aria'), _song('a2', artist: 'Aria'), _song('b1', artist: 'Bo')],
      });
      await provider.playFromSearch(_song('seed'));
      await pumpEventQueue();
      await provider.playNext(); // -> a1
      provider.setPositionForTesting(const Duration(seconds: 5));

      await provider.playNext(); // a1 skipped

      expect(_ids(provider.queue), containsAll(['a1', 'a2', 'b1']));
    });

    test('a new radio starts the count again', () async {
      final provider = await _make({
        'seed': [_song('a1', artist: 'Aria'), _song('a2', artist: 'Aria')],
        'seed2': [_song('a4', artist: 'Aria'), _song('a5', artist: 'Aria'), _song('a6', artist: 'Aria')],
      });
      await provider.playFromSearch(_song('seed'));
      await pumpEventQueue();
      await provider.playNext(); // -> a1
      provider.setPositionForTesting(const Duration(seconds: 5));
      await provider.playNext(); // a1 skipped (first)

      await provider.playFromSearch(_song('seed2'));
      await pumpEventQueue();
      await provider.playNext(); // -> a4
      provider.setPositionForTesting(const Duration(seconds: 5));
      await provider.playNext(); // a4 skipped: first in this radio

      expect(_ids(provider.queue), containsAll(['a5', 'a6']));
    });
  });

  group('listening history', () {
    test('a song is reported once it has played long enough, and only once', () async {
      final provider = await _make({
        'seed': [_song('x')],
      });
      final played = <String>[];
      provider.onSongPlayed = (song) => played.add(song.id);
      await provider.playFromSearch(_song('seed'));
      await pumpEventQueue();

      provider.positionChangedForTesting(const Duration(seconds: 10));
      expect(played, isEmpty);

      provider.positionChangedForTesting(const Duration(seconds: 31));
      provider.positionChangedForTesting(const Duration(seconds: 40));
      provider.positionChangedForTesting(const Duration(seconds: 90));

      expect(played, ['seed']);
    });

    test('each song is reported on its own, radio songs included', () async {
      final provider = await _make({
        'seed': [_song('x'), _song('y')],
      });
      final played = <String>[];
      provider.onSongPlayed = (song) => played.add(song.id);
      await provider.playFromSearch(_song('seed'));
      await pumpEventQueue();
      provider.positionChangedForTesting(const Duration(seconds: 35));
      await provider.playNext();
      provider.positionChangedForTesting(const Duration(seconds: 35));
      await provider.playNext();
      provider.positionChangedForTesting(const Duration(seconds: 5)); // skipped early

      expect(played, ['seed', 'x']);
    });

    test('nothing is reported for a song that is still loading', () async {
      final gates = {'seed': Completer<bool?>()};
      final provider = await _make({}, gates: gates);
      final played = <String>[];
      provider.onSongPlayed = (song) => played.add(song.id);
      unawaited(provider.playFromSearch(_song('seed')));
      await pumpEventQueue();

      provider.positionChangedForTesting(const Duration(seconds: 50)); // left over from the last song

      expect(played, isEmpty);
      gates['seed']!.complete(true);
    });

    test('a failing history callback does not disturb playback', () async {
      final provider = await _make({});
      provider.onSongPlayed = (song) => throw StateError('disk full');
      await provider.playFromSearch(_song('seed'));
      await pumpEventQueue();

      provider.positionChangedForTesting(const Duration(seconds: 40));

      expect(provider.currentSong?.id, 'seed');
    });
  });

  group('new radio from the playing song', () {
    test('the radio is labelled with the song it came from', () async {
      final provider = await _make({
        'seed': [_song('x')],
      });
      expect(provider.radioSeed, isNull);

      await provider.playFromSearch(_song('seed'));
      await pumpEventQueue();

      expect(provider.radioSeed?.id, 'seed');

      provider.stopRadio();
      expect(provider.radioSeed, isNull);
    });

    test('replaces the upcoming radio songs and keeps the rest', () async {
      final provider = await _make({
        'seed': [_song('x'), _song('old1'), _song('cur'), _song('old2')],
        'cur': [_song('new1'), _song('new2')],
      });
      await provider.playFromSearch(_song('seed'));
      await pumpEventQueue();
      await provider.addToQueue(_song('mine'));
      await provider.playAt(3); // 'cur'
      expect(provider.currentSong?.id, 'cur');

      await provider.refreshRadio();
      await pumpEventQueue();

      final ids = _ids(provider.queue);
      expect(ids.take(4), ['seed', 'x', 'old1', 'cur'], reason: 'what played and the current song stay');
      expect(ids, isNot(contains('old2')));
      expect(ids, containsAll(['new1', 'new2', 'mine']));
      expect(provider.radioSeed?.id, 'cur');
      expect(provider.currentSong?.id, 'cur');
    });

    test('does nothing when no radio is running', () async {
      final provider = await _make({});
      await provider.addToQueue(_song('only'));
      await provider.playAt(0);

      await provider.refreshRadio();

      expect(_ids(provider.queue), ['only']);
      expect(provider.radioSeed, isNull);
    });

    test('with shuffle on, the replaced songs are gone from the original order too', () async {
      final provider = await _make({
        'seed': [_song('x'), _song('old1'), _song('old2')],
        'x': [_song('new1')],
      });
      await provider.playFromSearch(_song('seed'));
      await pumpEventQueue();
      await provider.playNext(); // -> x
      provider.setShuffle(true);

      await provider.refreshRadio();
      await pumpEventQueue();
      provider.setShuffle(false);

      final ids = _ids(provider.queue);
      expect(ids, isNot(contains('old1')));
      expect(ids, isNot(contains('old2')));
      expect(ids, contains('new1'));
    });
  });
}
