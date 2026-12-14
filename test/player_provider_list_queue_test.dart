// Playing a list (playlist, library, mood page): the list becomes the queue,
// shows up in every view of it, and similar songs follow when it runs low.
// Loading and the radio source are scripted.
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

List<SongModel> _list(String prefix, int count) => [for (var i = 1; i <= count; i++) _song('$prefix$i')];

List<String> _ids(Iterable<SongModel> songs) => songs.map((s) => s.id).toList();

/// Radio that records the seeds it was asked for and answers from [lists].
class _Radio implements RadioQueueSource {
  _Radio(this.lists, this.seeds);
  final Map<String, List<SongModel>> lists;
  final List<String> seeds;

  @override
  bool get hasNext => false;

  @override
  Future<RadioPage> initial(SongModel seed) async {
    seeds.add(seed.id);
    return RadioPage(songs: lists[seed.id] ?? const []);
  }

  @override
  Future<RadioPage> nextPage() async => const RadioPage(songs: []);
}

class _Fixture {
  _Fixture(this.provider, this.seeds);
  final PlayerProvider provider;
  final List<String> seeds;
}

Future<_Fixture> _make({Map<String, List<SongModel>> radio = const {}}) async {
  final seeds = <String>[];
  final provider = PlayerProvider(
    radioSourceFactory: () => _Radio(radio, seeds),
    hooks: PlayerTestHooks(
      loadAudio: (song, isStale, progress) async => true,
      loadStallTimeout: const Duration(hours: 1),
    ),
  );
  addTearDown(provider.dispose);
  await pumpEventQueue();
  return _Fixture(provider, seeds);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    StorageService().resetForTesting();
  });

  group('the list is the queue', () {
    test('the whole list is queued and the tapped song is the current one', () async {
      final f = await _make();
      final songs = _list('p', 8);

      await f.provider.playSong(songs[3], newQueue: songs);

      expect(_ids(f.provider.queue), _ids(songs));
      expect(f.provider.currentSong?.id, 'p4');
      expect(f.provider.currentIndex, 3);
      expect(f.provider.upNextCount, 4);
    });

    test('it replaces whatever was queued before', () async {
      final f = await _make();
      await f.provider.addToQueue(_song('old'));

      await f.provider.playSong(_song('p1'), newQueue: _list('p', 3));

      expect(_ids(f.provider.queue), ['p1', 'p2', 'p3']);
    });

    test('a song twice in the list is queued once; a tapped song missing from it goes first', () async {
      final f = await _make();

      await f.provider.playSong(_song('extra'), newQueue: [_song('a'), _song('b'), _song('a')]);

      expect(_ids(f.provider.queue), ['extra', 'a', 'b']);
      expect(f.provider.currentSong?.id, 'extra');
    });

    test('Next and Previous walk the list', () async {
      final f = await _make();
      final songs = _list('p', 4);
      await f.provider.playSong(songs[1], newQueue: songs);

      await f.provider.playNext();
      expect(f.provider.currentSong?.id, 'p3');
      await f.provider.playPrevious();
      await f.provider.playPrevious();
      expect(f.provider.currentSong?.id, 'p1');
    });

    test('removing and reordering work on the playing list', () async {
      final f = await _make();
      await f.provider.playSong(_song('p1'), newQueue: _list('p', 5));

      await f.provider.removeFromQueueAt(4);
      await f.provider.moveInQueue(1, 3);

      expect(_ids(f.provider.queue), ['p1', 'p3', 'p4', 'p2']);
      expect(f.provider.currentSong?.id, 'p1');
    });

    test('moving songs around the playing one never changes which song is playing', () async {
      final f = await _make();
      await f.provider.playSong(_song('p2'), newQueue: _list('p', 5));
      expect(f.provider.currentSong?.id, 'p2');

      await f.provider.moveInQueue(0, 3); // a played song to after the playing one
      expect(_ids(f.provider.queue), ['p2', 'p3', 'p4', 'p1', 'p5']);
      expect(f.provider.currentSong?.id, 'p2');
      expect(f.provider.currentIndex, 0);

      await f.provider.moveInQueue(3, 0); // a later song to before it
      expect(_ids(f.provider.queue), ['p1', 'p2', 'p3', 'p4', 'p5']);
      expect(f.provider.currentSong?.id, 'p2');

      await f.provider.moveInQueue(1, 4); // the playing song itself
      expect(_ids(f.provider.queue), ['p1', 'p3', 'p4', 'p5', 'p2']);
      expect(f.provider.currentSong?.id, 'p2');
      expect(f.provider.currentIndex, 4);
    });

    test('the list keeps its name until something else is played', () async {
      final f = await _make();

      await f.provider.playSong(_song('p1'), newQueue: _list('p', 3), label: 'Chill Mix');
      expect(f.provider.queueLabel, 'Chill Mix');

      await f.provider.playFromSearch(_song('seed'));
      expect(f.provider.queueLabel, isNull);

      await f.provider.playSong(_song('p1'), newQueue: _list('p', 3), label: 'Chill Mix');
      await f.provider.clearQueue();
      expect(f.provider.queueLabel, isNull);
    });

    test('a single song played on its own is a queue of one with no name', () async {
      final f = await _make();
      await f.provider.playSong(_song('p1'), newQueue: _list('p', 3), label: 'Chill Mix');

      await f.provider.playSong(_song('solo'));

      expect(_ids(f.provider.queue), ['solo']);
      expect(f.provider.queueLabel, isNull);
    });
  });

  group('similar songs follow the list', () {
    test('a short list is followed by a radio seeded from its last song', () async {
      final f = await _make(radio: {
        'p3': [_song('r1'), _song('r2'), _song('r3')],
      });

      await f.provider.playSong(_song('p1'), newQueue: _list('p', 3), label: 'Chill Mix');
      await pumpEventQueue();

      expect(f.seeds.first, 'p3');
      expect(_ids(f.provider.queue), ['p1', 'p2', 'p3', 'r1', 'r2', 'r3']);
      expect(f.provider.radioSeed?.id, 'p3');
      expect(f.provider.queueLabel, 'Chill Mix', reason: 'the list keeps its name; the radio follows it');
    });

    test('songs the list already holds are not added again', () async {
      final f = await _make(radio: {
        'p3': [_song('p1'), _song('r1')],
      });

      await f.provider.playSong(_song('p1'), newQueue: _list('p', 3));
      await pumpEventQueue();

      expect(_ids(f.provider.queue), ['p1', 'p2', 'p3', 'r1']);
    });

    test('a long list gets its radio only when it nears the end', () async {
      final f = await _make(radio: {
        'p20': [_song('r1'), _song('r2')],
      });
      final songs = _list('p', 20);

      await f.provider.playSong(songs[0], newQueue: songs);
      await pumpEventQueue();
      expect(f.seeds, isEmpty, reason: 'nineteen songs to go: nothing to fetch yet');

      await f.provider.playAt(10);
      await pumpEventQueue();
      expect(f.seeds, isEmpty);

      await f.provider.playAt(15); // four left
      await pumpEventQueue();

      expect(f.seeds, ['p20']);
      expect(_ids(f.provider.queue).skip(20), ['r1', 'r2']);
    });

    test('Next at the end of the list continues into the radio songs', () async {
      final f = await _make(radio: {
        'p2': [_song('r1')],
      });
      await f.provider.playSong(_song('p1'), newQueue: _list('p', 2));
      await pumpEventQueue();

      await f.provider.playNext();
      await f.provider.playNext();

      expect(f.provider.currentSong?.id, 'r1');
    });

    test('with Smart Radio off the list just plays', () async {
      SharedPreferences.setMockInitialValues({'kuro_smart_radio': false});
      StorageService().resetForTesting();
      final f = await _make(radio: {
        'p3': [_song('r1')],
      });

      await f.provider.playSong(_song('p1'), newQueue: _list('p', 3));
      await pumpEventQueue();

      expect(_ids(f.provider.queue), ['p1', 'p2', 'p3']);
      expect(f.provider.radioSeed, isNull);
    });

    test('the radio is started once, not on every track change', () async {
      final f = await _make(radio: {
        'p3': [_song('r1')],
      });
      await f.provider.playSong(_song('p1'), newQueue: _list('p', 3));
      await pumpEventQueue();
      final asked = f.seeds.length;

      await f.provider.playNext();
      await f.provider.playNext();
      await pumpEventQueue();

      expect(f.seeds.where((s) => s == 'p3'), hasLength(1));
      expect(f.seeds.length, greaterThanOrEqualTo(asked));
    });

    test('playing another list or searching forgets the old list radio', () async {
      final f = await _make(radio: {
        'p20': [_song('late')],
      });
      final songs = _list('p', 20);
      await f.provider.playSong(songs[0], newQueue: songs);
      await f.provider.playSong(_song('solo'));
      await f.provider.playAt(0);
      await pumpEventQueue();

      expect(f.seeds, isEmpty);
      expect(_ids(f.provider.queue), ['solo']);
    });
  });

  group('shuffle with a list', () {
    test('the tapped song plays first, the rest are mixed, and radio songs land among them', () async {
      final f = await _make(radio: {
        'p6': [for (var i = 1; i <= 6; i++) _song('r$i')],
      });
      f.provider.setShuffle(true);
      final songs = _list('p', 6);

      await f.provider.playSong(songs[2], newQueue: songs);
      await pumpEventQueue();

      final ids = _ids(f.provider.queue);
      expect(ids.first, 'p3');
      expect(ids.toSet(), hasLength(12));
      expect(ids.toSet().containsAll([..._ids(songs), for (var i = 1; i <= 6; i++) 'r$i']), isTrue);

      f.provider.setShuffle(false);
      expect(_ids(f.provider.queue), [..._ids(songs), for (var i = 1; i <= 6; i++) 'r$i']);
      expect(f.provider.currentSong?.id, 'p3');
    });
  });
}
