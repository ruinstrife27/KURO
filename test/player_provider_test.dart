import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:kuro_music/providers/player_provider.dart';
import 'package:kuro_music/models/song_model.dart';
import 'package:kuro_music/services/storage_service.dart';
import 'dart:math';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    StorageService().resetForTesting();
  });

  group('PlayerProvider shuffle deterministic test', () {
    test('nextSong follows deterministic random when shuffle is enabled', () async {
      // Arrange: create provider and a simple queue of three songs
      // Loading is stubbed: this test is about order, not the network.
      final provider = PlayerProvider(
        hooks: PlayerTestHooks(
          loadAudio: (song, isStale, progress) async => true,
          loadStallTimeout: const Duration(hours: 1),
        ),
      );
      final songs = [
        SongModel(id: '1', title: 'Song1', artist: 'Artist1', thumbnailUrl: '', duration: Duration.zero),
        SongModel(id: '2', title: 'Song2', artist: 'Artist2', thumbnailUrl: '', duration: Duration.zero),
        SongModel(id: '3', title: 'Song3', artist: 'Artist3', thumbnailUrl: '', duration: Duration.zero),
      ];
      // Directly set internal queue via private fields using reflection is not possible;
      // instead we simulate by populating provider via playSong with newQueue.
      // Not awaited: the stream lookup behind it takes seconds and is not under test.
      unawaited(provider.playSong(songs[0], newQueue: songs));
      await pumpEventQueue();

      // Inject deterministic Random, then enable shuffle.
      provider.setTestRandom(Random(0));
      provider.setShuffle(true);

      // Act: the tapped song keeps playing, the rest of the list is mixed.
      final next = provider.nextSong;

      expect(provider.currentSong?.id, '1');
      expect(next?.id, anyOf('2', '3'));
      final order = <String>[provider.currentSong!.id];
      for (var i = 0; i < 2; i++) {
        await provider.playNext();
        order.add(provider.currentSong!.id);
      }
      expect(order.toSet(), {'1', '2', '3'});
      expect(order[1], next?.id, reason: 'the preview matches what Next plays');
    });
  });
}
