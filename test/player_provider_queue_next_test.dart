// PlayerProvider.queueNext: "Play next" puts a song right after the current one.
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:kuro_music/models/song_model.dart';
import 'package:kuro_music/providers/player_provider.dart';
import 'package:kuro_music/services/storage_service.dart';

SongModel _song(String id) =>
    SongModel(id: id, title: 'Song $id', artist: 'Artist $id', thumbnailUrl: '', duration: const Duration(minutes: 3));

Future<PlayerProvider> _provider() async {
  final provider = PlayerProvider(
    hooks: PlayerTestHooks(
      loadAudio: (song, isStale, progress) async => true,
      loadStallTimeout: const Duration(hours: 1),
    ),
  );
  await pumpEventQueue();
  addTearDown(provider.dispose);
  return provider;
}

List<String> _ids(PlayerProvider p) => p.queue.map((s) => s.id).toList();

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    // Smart Radio off so a list reaching its end never touches the network.
    SharedPreferences.setMockInitialValues({'kuro_smart_radio': false});
    StorageService().resetForTesting();
  });

  test('inserts right after the current song, ahead of what was waiting', () async {
    final p = await _provider();
    await p.playSong(_song('1'), newQueue: [_song('1'), _song('2'), _song('3')]);

    await p.queueNext(_song('x'));
    expect(_ids(p), ['1', 'x', '2', '3']);
    expect(p.currentIndex, 0);
    expect(p.nextSong?.id, 'x');
  });

  test('two in a row: the newest plays first', () async {
    final p = await _provider();
    await p.playSong(_song('1'), newQueue: [_song('1'), _song('2')]);

    await p.queueNext(_song('a'));
    await p.queueNext(_song('b'));
    expect(_ids(p), ['1', 'b', 'a', '2']);
  });

  test('a song already waiting moves up instead of repeating', () async {
    final p = await _provider();
    await p.playSong(_song('1'), newQueue: [_song('1'), _song('2'), _song('3'), _song('4')]);

    await p.queueNext(_song('4'));
    expect(_ids(p), ['1', '4', '2', '3']);
  });

  test('a song that already played moves ahead, and the current song stays current', () async {
    final p = await _provider();
    await p.playSong(_song('3'), newQueue: [_song('1'), _song('2'), _song('3'), _song('4')]);
    expect(p.currentIndex, 2);

    await p.queueNext(_song('1'));
    expect(_ids(p), ['2', '3', '1', '4']);
    expect(p.currentSong?.id, '3');
    expect(p.currentIndex, 1);
  });

  test('the song playing now is left alone', () async {
    final p = await _provider();
    await p.playSong(_song('1'), newQueue: [_song('1'), _song('2')]);

    await p.queueNext(_song('1'));
    expect(_ids(p), ['1', '2']);
  });

  test('with an empty queue the song is just queued', () async {
    final p = await _provider();
    await p.queueNext(_song('a'));
    expect(_ids(p), ['a']);
  });

  test('is remembered across a restart', () async {
    final p = await _provider();
    await p.playSong(_song('1'), newQueue: [_song('1'), _song('2')]);
    await p.queueNext(_song('x'));

    final restarted = await _provider();
    expect(_ids(restarted), ['1', 'x', '2']);
  });

  test('with shuffle on it still plays next, and shuffle off keeps it after the current song', () async {
    final p = await _provider();
    await p.playSong(_song('1'), newQueue: [for (var i = 1; i <= 8; i++) _song('$i')]);
    p.toggleShuffle();
    expect(p.currentSong?.id, '1');

    await p.queueNext(_song('x'));
    expect(p.queue[p.currentIndex + 1].id, 'x');
    expect(p.nextSong?.id, 'x');

    p.toggleShuffle();
    final order = _ids(p);
    expect(order[order.indexOf('1') + 1], 'x', reason: 'turning shuffle off keeps it right after the song it was added behind');
    expect(p.currentSong?.id, '1');
  });
}
