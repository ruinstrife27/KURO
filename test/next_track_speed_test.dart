// Why Next was slow, and the proof that it no longer is:
//  - songs coming up are only looked up, never downloaded (a download of every
//    upcoming song, with its own lookup, was competing with the song the
//    listener was waiting for);
//  - the song that plays is saved for offline only after it has played a while,
//    and only if it is still the song on screen;
//  - starting a song makes ONE lookup, however many parts of the app ask.
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:kuro_music/models/song_model.dart';
import 'package:kuro_music/providers/player_provider.dart';
import 'package:kuro_music/services/music_service.dart';
import 'package:kuro_music/services/storage_service.dart';
import 'package:kuro_music/services/stream_preloader.dart';
import 'package:shared_preferences/shared_preferences.dart';

SongModel _song(String id) => SongModel(
  id: id,
  title: 'Song $id',
  artist: 'Artist $id',
  thumbnailUrl: '',
  duration: const Duration(minutes: 3),
);

List<SongModel> _list(int count) => [
  for (var i = 1; i <= count; i++) _song('s$i'),
];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({'kuro_smart_radio': false});
    StorageService().resetForTesting();
  });

  group('songs coming up', () {
    test('are looked up ahead of time but nothing is downloaded', () async {
      final looked = <String>[];
      final saved = <String>[];
      final player = PlayerProvider(
        streamPreloader: StreamPreloader(
          resolve: (id) async {
            looked.add(id);
            return ['https://example.invalid/$id'];
          },
        ),
        hooks: PlayerTestHooks(
          loadAudio: (s, i, p) async => true,
          loadStallTimeout: const Duration(hours: 1),
          saveForOffline: (id) async => saved.add(id),
          saveAfter: const Duration(milliseconds: 10),
        ),
      );
      addTearDown(player.dispose);
      await pumpEventQueue();

      final songs = _list(6);
      await player.playSong(songs.first, newQueue: songs);
      await pumpEventQueue();
      player.warmUpcoming();
      await pumpEventQueue();
      await Future<void>.delayed(const Duration(milliseconds: 80));

      expect(looked, isNotEmpty, reason: 'the next songs are made ready');
      expect(looked, isNot(contains('s1')));
      expect(saved, isEmpty, reason: 'looking a song up must not download it');
    });
  });

  group('saving the song that plays', () {
    late List<String> saved;
    late PlayerProvider player;

    setUp(() async {
      saved = [];
      player = PlayerProvider(
        streamPreloader: StreamPreloader(resolve: (id) async => const []),
        hooks: PlayerTestHooks(
          loadAudio: (s, i, p) async => true,
          loadStallTimeout: const Duration(hours: 1),
          saveForOffline: (id) async => saved.add(id),
          saveAfter: const Duration(milliseconds: 60),
        ),
      );
      addTearDown(player.dispose);
      await pumpEventQueue();
      final songs = _list(4);
      await player.playSong(songs.first, newQueue: songs);
      await pumpEventQueue();
    });

    test('waits, then saves the song that is still playing', () async {
      player.cacheSoon('s1');
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(saved, isEmpty, reason: 'not while it is still starting');
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(saved, ['s1']);
    });

    test('skipping away before the wait ends saves nothing', () async {
      player.cacheSoon('s1');
      await player.playNext();
      await pumpEventQueue();
      expect(player.currentSong?.id, 's2');
      await Future<void>.delayed(const Duration(milliseconds: 150));
      expect(saved, isEmpty, reason: 's1 is no longer the song on screen');
    });

    test('only the latest song asked for is saved', () async {
      player.cacheSoon('s1');
      await player.playNext();
      await pumpEventQueue();
      player.cacheSoon('s2');
      await Future<void>.delayed(const Duration(milliseconds: 150));
      expect(saved, ['s2']);
    });

    test('nothing is saved after the player is gone', () async {
      final other = PlayerProvider(
        streamPreloader: StreamPreloader(resolve: (id) async => const []),
        hooks: PlayerTestHooks(
          loadAudio: (s, i, p) async => true,
          loadStallTimeout: const Duration(hours: 1),
          saveForOffline: (id) async => saved.add(id),
          saveAfter: const Duration(milliseconds: 60),
        ),
      );
      await pumpEventQueue();
      final songs = _list(2);
      await other.playSong(songs.first, newQueue: songs);
      other.cacheSoon('s1');
      other.dispose();
      await Future<void>.delayed(const Duration(milliseconds: 150));
      expect(saved, isEmpty);
    });
  });

  group('starting a song makes one lookup', () {
    test('asking twice at once shares the lookup', () async {
      final service = MusicService.testable();
      var lookups = 0;
      final gate = Completer<List<String>>();
      service.directResolveForTesting = (id) {
        lookups++;
        return gate.future;
      };

      final first = service.resolveAudioStreamCandidates('abc');
      final second = service.resolveAudioStreamCandidates('abc');
      gate.complete(['https://example.invalid/abc']);

      expect(await first, ['https://example.invalid/abc']);
      expect(await second, ['https://example.invalid/abc']);
      expect(lookups, 1);
    });

    test('the quick start does not send a lookup of its own', () async {
      final service = MusicService.testable();
      var lookups = 0;
      service.directResolveForTesting = (id) async {
        lookups++;
        return ['https://example.invalid/$id'];
      };

      // Nothing known and nothing running: no quick candidate, and above all
      // no request of its own (it used to start one that was thrown away).
      final candidate = await service.getFastStartCandidate('fresh');
      expect(candidate, isNull);
      expect(lookups, 0);
    });

    test('a lookup already running is joined, not repeated', () async {
      final service = MusicService.testable();
      var lookups = 0;
      final gate = Completer<List<String>>();
      service.directResolveForTesting = (id) {
        lookups++;
        return gate.future;
      };

      final running = service.resolveAudioStreamCandidates('abc');
      final quick = service.getFastStartCandidate('abc');
      gate.complete(['https://example.invalid/abc']);

      expect(await quick, 'https://example.invalid/abc');
      await running;
      expect(lookups, 1);
    });

    test('a prefetched song starts at once from memory', () async {
      final service = MusicService.testable();
      var lookups = 0;
      service.directResolveForTesting = (id) async {
        lookups++;
        return ['https://example.invalid/$id'];
      };
      await service.resolveAudioStreamCandidates('next1'); // the prefetch

      final watch = Stopwatch()..start();
      final candidate = await service.getFastStartCandidate('next1');
      watch.stop();

      expect(candidate, 'https://example.invalid/next1');
      expect(lookups, 1, reason: 'Next does not look the song up again');
      expect(watch.elapsedMilliseconds, lessThan(100));
    });
  });
}
