// Next / Previous behavior of PlayerProvider: pure peeking, playback-context
// awareness, and quick repeated presses. Audio itself is not exercised here;
// these tests assert on indexes, the current song and the load generation.
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:kuro_music/models/song_model.dart';
import 'package:kuro_music/providers/player_provider.dart';
import 'package:kuro_music/services/music_service.dart';
import 'package:kuro_music/services/storage_service.dart';

SongModel _song(String id) => SongModel(
      id: id,
      title: 'Song $id',
      artist: 'Artist $id',
      thumbnailUrl: '',
      duration: const Duration(minutes: 3),
    );

List<SongModel> _songs(int count) => List.generate(count, (i) => _song('${i + 1}'));

Future<PlayerProvider> _makeProvider() async {
  // Loading is stubbed: these tests are about which track is current, not
  // about reaching the network.
  final provider = PlayerProvider(
    hooks: PlayerTestHooks(
      loadAudio: (song, isStale, progress) async => true,
      loadStallTimeout: const Duration(hours: 1),
    ),
  );
  // Let the constructor's async queue and preference loads finish first.
  await pumpEventQueue();
  return provider;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    // Smart Radio off so reaching the end of a list never touches the network.
    SharedPreferences.setMockInitialValues({'kuro_smart_radio': false});
    // StorageService caches its SharedPreferences handle; without this a queue
    // saved by one test would be restored into the next.
    StorageService().resetForTesting();
  });

  group('nextSong', () {
    test('is pure: reading it never moves the queue index', () async {
      final provider = await _makeProvider();
      for (final song in _songs(3)) {
        await provider.addToQueue(song);
      }
      final indexBefore = provider.currentIndex;

      expect(provider.nextSong?.id, '1');
      expect(provider.nextSong?.id, '1');
      expect(provider.nextSong?.id, '1');
      expect(provider.currentIndex, indexBefore);
    });

    test('is null for an empty queue', () async {
      final provider = await _makeProvider();
      expect(provider.nextSong, isNull);
    });

    test('wraps to the first track when repeat-all is on', () async {
      final provider = await _makeProvider();
      final songs = _songs(2);
      provider.toggleRepeat(); // off -> all
      await provider.playSong(songs[1], newQueue: songs);

      expect(provider.nextSong?.id, '1');
    });

    test('is null at the end of the list when repeat is off', () async {
      final provider = await _makeProvider();
      final songs = _songs(2);
      await provider.playSong(songs[1], newQueue: songs);

      expect(provider.nextSong, isNull);
    });
  });

  group('playNext / playPrevious when a list is played', () {
    test('follow the list, which is now the queue', () async {
      final provider = await _makeProvider();
      final songs = _songs(3);

      final started = provider.playSong(songs[0], newQueue: songs);
      expect(provider.currentSong?.id, '1');

      final next = provider.playNext();
      expect(provider.currentSong?.id, '2', reason: 'the index moves before any await');

      final back = provider.playPrevious();
      expect(provider.currentSong?.id, '1');

      await Future.wait([started, next, back]);
      expect(provider.currentSong?.id, '1');
      expect(provider.queue.map((s) => s.id), ['1', '2', '3']);
    });

    test('Next at the end does nothing when repeat and Smart Radio are off', () async {
      final provider = await _makeProvider();
      final songs = _songs(2);
      await provider.playSong(songs[1], newQueue: songs);
      final generation = provider.playGeneration;

      await provider.playNext();

      expect(provider.currentSong?.id, '2');
      expect(provider.playGeneration, generation, reason: 'no track change, so no new generation');
    });

    test('Next at the end wraps to the first track when repeat-all is on', () async {
      final provider = await _makeProvider();
      final songs = _songs(2);
      provider.toggleRepeat(); // off -> all
      await provider.playSong(songs[1], newQueue: songs);

      // Smart Radio is off, so the wrap-around path is taken.
      final next = provider.playNext();
      await next;

      expect(provider.currentSong?.id, '1');
    });
  });

  group('rapid Next presses', () {
    test('each press advances one track and ends on the last one pressed', () async {
      final provider = await _makeProvider();
      final songs = _songs(5);

      final started = provider.playSong(songs[0], newQueue: songs);
      final baseline = provider.playGeneration;

      final presses = [provider.playNext(), provider.playNext(), provider.playNext()];

      expect(provider.currentSong?.id, '4');
      expect(provider.playGeneration, baseline + 3, reason: 'one generation per press');

      await Future.wait([started, ...presses]);
      expect(provider.currentSong?.id, '4');
    });
  });

  group('shuffle', () {
    test('setShuffle only toggles when the value changes and restores order', () async {
      final provider = await _makeProvider();
      for (final song in _songs(5)) {
        await provider.addToQueue(song);
      }
      provider.setTestRandom(Random(7));

      provider.setShuffle(true);
      expect(provider.isShuffle, isTrue);
      expect(provider.queue.map((s) => s.id).toSet(), {'1', '2', '3', '4', '5'});

      provider.setShuffle(true); // already on: must not toggle it back off
      expect(provider.isShuffle, isTrue);

      provider.setShuffle(false);
      expect(provider.isShuffle, isFalse);
      expect(provider.queue.map((s) => s.id).toList(), ['1', '2', '3', '4', '5']);
    });
  });

  group('MusicService.dedupeTracks', () {
    test('keeps the first occurrence and skips empty ids', () {
      final result = MusicService.dedupeTracks([
        _song('a'),
        _song('b'),
        _song('a'),
        _song(''),
        _song('c'),
      ]);
      expect(result.map((s) => s.id).toList(), ['a', 'b', 'c']);
    });

    test('stops at the limit', () {
      final result = MusicService.dedupeTracks(
        [_song('a'), _song('b'), _song('c')],
        limit: 2,
      );
      expect(result.map((s) => s.id).toList(), ['a', 'b']);
    });

    test('never pads a short list', () {
      final result = MusicService.dedupeTracks([_song('a')], limit: 50);
      expect(result.length, 1);
    });
  });
}
