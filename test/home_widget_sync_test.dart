// The home-screen widget is told what plays: the song and the play state, once
// per change, and a resting state when nothing is loaded.

import 'package:flutter_test/flutter_test.dart';
import 'package:kuro_music/models/song_model.dart';
import 'package:kuro_music/providers/player_provider.dart';
import 'package:kuro_music/services/home_widget_sync.dart';
import 'package:kuro_music/services/storage_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

SongModel _song(String id) => SongModel(
  id: id,
  title: 'Song $id',
  artist: 'Artist $id',
  thumbnailUrl: '',
  duration: const Duration(minutes: 3),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('HomeWidgetState', () {
    test('idle has no song', () {
      expect(HomeWidgetState.idle.hasSong, isFalse);
      expect(HomeWidgetState.idle.toMap(), {
        'title': '',
        'artist': '',
        'playing': false,
      });
    });

    test('compares by what it shows', () {
      const a = HomeWidgetState(title: 'T', artist: 'A', playing: true);
      const b = HomeWidgetState(title: 'T', artist: 'A', playing: true);
      expect(a, b);
      expect(a.hashCode, b.hashCode);
      expect(a == const HomeWidgetState(title: 'T', artist: 'A'), isFalse);
    });
  });

  group('HomeWidgetSync', () {
    late List<Map<String, Object?>> sent;
    late PlayerProvider player;
    late HomeWidgetSync sync;

    // The sync waits a moment before sending, in real time.
    Future<void> settle() =>
        Future<void>.delayed(const Duration(milliseconds: 80));

    Future<void> play(List<SongModel> queue) async {
      await player.playSong(queue.first, newQueue: queue);
      await pumpEventQueue(times: 30);
      await settle();
    }

    setUp(() {
      SharedPreferences.setMockInitialValues({'kuro_smart_radio': false});
      StorageService().resetForTesting();
      sent = [];
      player = PlayerProvider(
        hooks: PlayerTestHooks(
          loadAudio: (s, i, p) async => true,
          loadStallTimeout: const Duration(hours: 1),
        ),
      );
      sync = HomeWidgetSync(
        send: (state) async => sent.add(state),
        settle: const Duration(milliseconds: 20),
      );
    });

    tearDown(() {
      sync.dispose();
      player.dispose();
    });

    test('nothing is sent for a player with nothing loaded', () async {
      sync.attach(player);
      await settle();
      expect(sent.every((s) => s['title'] == ''), isTrue);
      expect(sent.length, lessThanOrEqualTo(1));
    });

    test('a song starting is sent with its name and artist', () async {
      sync.attach(player);
      await play([_song('a')]);
      expect(sent.last['title'], 'Song a');
      expect(sent.last['artist'], 'Artist a');
    });

    test('the same state is not sent twice', () async {
      sync.attach(player);
      await play([_song('a')]);
      final count = sent.length;
      expect(count, greaterThan(0));
      player.toggleShuffle();
      await settle();
      expect(sent.length, count);
    });

    test('a burst of changes sends once', () async {
      sync.attach(player);
      await settle();
      sent.clear();
      await play([_song('a'), _song('b')]);
      expect(sent.length, 1);
    });

    test('stopping listening sends nothing more', () async {
      sync.attach(player);
      await play([_song('a')]);
      sync.dispose();
      final count = sent.length;
      await play([_song('b')]);
      expect(sent.length, count);
    });
  });
}
