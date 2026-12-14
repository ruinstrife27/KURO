// At start the player brings back the saved queue. The song it stands on must
// be the one the listener last played, which is also what Home's "Continue
// listening" card shows, not whatever happens to be first in the saved queue.

import 'package:flutter_test/flutter_test.dart';
import 'package:kuro_music/models/song_model.dart';
import 'package:kuro_music/providers/player_provider.dart';
import 'package:kuro_music/services/storage_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

SongModel _song(String id) => SongModel(
  id: id,
  title: 'Song $id',
  artist: 'Artist',
  thumbnailUrl: '',
  duration: const Duration(minutes: 3),
);

void main() {
  group('restoredQueue / restoredIndex', () {
    final saved = [_song('a'), _song('b'), _song('c')];

    test('the last played song is found in the queue and becomes current', () {
      final queue = PlayerProvider.restoredQueue(saved, _song('c'));
      expect(queue.map((s) => s.id), ['a', 'b', 'c']);
      expect(PlayerProvider.restoredIndex(queue, _song('c')), 2);
    });

    test('a last played song that is not in the queue is put in front', () {
      final queue = PlayerProvider.restoredQueue(saved, _song('z'));
      expect(queue.map((s) => s.id), ['z', 'a', 'b', 'c']);
      expect(PlayerProvider.restoredIndex(queue, _song('z')), 0);
    });

    test('with no last played song the queue starts at its first song', () {
      final queue = PlayerProvider.restoredQueue(saved, null);
      expect(queue.map((s) => s.id), ['a', 'b', 'c']);
      expect(PlayerProvider.restoredIndex(queue, null), 0);
    });
  });

  group('PlayerProvider at start', () {
    setUp(() {
      SharedPreferences.setMockInitialValues({});
      StorageService().resetForTesting();
    });

    Future<PlayerProvider> started() async {
      final provider = PlayerProvider();
      addTearDown(provider.dispose);
      await Future<void>.delayed(const Duration(milliseconds: 50));
      return provider;
    }

    test('stands on the last played song of the saved queue', () async {
      final storage = StorageService();
      await storage.saveQueue([_song('a'), _song('b'), _song('c')]);
      await storage.saveLastPlayedSong(_song('b'));

      final player = await started();
      expect(player.currentSong?.id, 'b');
      expect(player.queue.map((s) => s.id), ['a', 'b', 'c']);
    });

    test('puts a last played song that the queue lacks in front of it', () async {
      final storage = StorageService();
      await storage.saveQueue([_song('a'), _song('b')]);
      await storage.saveLastPlayedSong(_song('z'));

      final player = await started();
      expect(player.currentSong?.id, 'z');
      expect(player.queue.map((s) => s.id), ['z', 'a', 'b']);
    });

    test('with nothing played it keeps the old behaviour', () async {
      await StorageService().saveQueue([_song('a'), _song('b')]);

      final player = await started();
      expect(player.currentSong?.id, 'a');
    });

    test('with no saved queue there is no current song', () async {
      await StorageService().saveLastPlayedSong(_song('b'));

      final player = await started();
      expect(player.currentSong, isNull);
    });
  });
}
