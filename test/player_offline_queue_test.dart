// Playing downloads: a list made only of songs saved on the phone is played as
// it is. No similar songs are fetched after it and no streams are looked up for
// the next songs, so listening to downloads uses no mobile data.
import 'package:flutter_test/flutter_test.dart';
import 'package:kuro_music/models/radio_page.dart';
import 'package:kuro_music/models/song_model.dart';
import 'package:kuro_music/providers/player_provider.dart';
import 'package:kuro_music/services/radio_queue_source.dart';
import 'package:kuro_music/services/storage_service.dart';
import 'package:kuro_music/services/stream_preloader.dart';
import 'package:shared_preferences/shared_preferences.dart';

SongModel _song(String id, {bool downloaded = false}) => SongModel(
  id: id,
  title: 'Song $id',
  artist: 'Artist $id',
  thumbnailUrl: '',
  duration: const Duration(minutes: 3),
  isDownloaded: downloaded,
);

List<SongModel> _list(String prefix, int count, {bool downloaded = false}) => [
  for (var i = 1; i <= count; i++) _song('$prefix$i', downloaded: downloaded),
];

class _Radio implements RadioQueueSource {
  _Radio(this.seeds);
  final List<String> seeds;

  @override
  bool get hasNext => false;

  @override
  Future<RadioPage> initial(SongModel seed) async {
    seeds.add(seed.id);
    return RadioPage(songs: [_song('r1'), _song('r2')]);
  }

  @override
  Future<RadioPage> nextPage() async => const RadioPage(songs: []);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late List<String> seeds;
  late List<String> looked;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    StorageService().resetForTesting();
    seeds = [];
    looked = [];
  });

  Future<PlayerProvider> make({Set<String> onPhone = const {}}) async {
    final provider = PlayerProvider(
      radioSourceFactory: () => _Radio(seeds),
      streamPreloader: StreamPreloader(
        resolve: (id) async {
          looked.add(id);
          return const <String>[];
        },
      ),
      hooks: PlayerTestHooks(
        loadAudio: (song, isStale, progress) async => true,
        loadStallTimeout: const Duration(hours: 1),
      ),
    )..isSongDownloaded = onPhone.contains;
    addTearDown(provider.dispose);
    await pumpEventQueue();
    return provider;
  }

  test('a list of downloads is not followed by similar songs', () async {
    final songs = _list('d', 3, downloaded: true);
    final player = await make();

    await player.playSong(songs.first, newQueue: songs, label: 'Downloads');
    await pumpEventQueue();

    expect(seeds, isEmpty, reason: 'no similar songs are fetched');
    expect(player.queue.map((s) => s.id), ['d1', 'd2', 'd3']);
  });

  test(
    'songs the library says are saved count too, without the flag',
    () async {
      final songs = _list('d', 3);
      final player = await make(onPhone: {'d1', 'd2', 'd3'});

      await player.playSong(songs[1], newQueue: songs);
      await pumpEventQueue();

      expect(seeds, isEmpty);
      expect(player.queue.map((s) => s.id), ['d1', 'd2', 'd3']);
    },
  );

  test(
    'one song that is not saved is enough for the usual similar songs',
    () async {
      final songs = [..._list('d', 2, downloaded: true), _song('online')];
      final player = await make();

      await player.playSong(songs.first, newQueue: songs);
      await pumpEventQueue();

      expect(seeds, isNotEmpty, reason: 'a mixed list behaves like any list');
    },
  );

  test('streams are not looked up for the next downloaded songs', () async {
    final songs = _list('d', 6, downloaded: true);
    final player = await make();

    await player.playSong(songs.first, newQueue: songs);
    await pumpEventQueue();
    player.warmUpcoming();
    await pumpEventQueue();

    expect(looked, isEmpty);
  });

  test('streams are looked up for the next songs that are online', () async {
    final songs = _list('o', 6);
    final player = await make();

    await player.playSong(songs.first, newQueue: songs);
    await pumpEventQueue();
    player.warmUpcoming();
    await pumpEventQueue();

    expect(looked, isNotEmpty);
    expect(
      looked,
      isNot(contains('o1')),
      reason: 'not the song already playing',
    );
  });

  test('in a mix, only the online songs are looked up', () async {
    final songs = [
      _song('o1'),
      _song('d2', downloaded: true),
      _song('o3'),
      _song('d4', downloaded: true),
    ];
    final player = await make();

    await player.playSong(songs.first, newQueue: songs);
    await pumpEventQueue();
    player.warmUpcoming();
    await pumpEventQueue();

    expect(looked, isNot(contains('d2')));
    expect(looked, isNot(contains('d4')));
    expect(looked, contains('o3'));
  });
}
