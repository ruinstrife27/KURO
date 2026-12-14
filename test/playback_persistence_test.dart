import 'package:flutter_test/flutter_test.dart';
import 'package:kuro_music/models/playback_snapshot.dart';
import 'package:kuro_music/models/radio_page.dart';
import 'package:kuro_music/models/song_model.dart';
import 'package:kuro_music/providers/player_provider.dart';
import 'package:kuro_music/services/radio_queue_source.dart';
import 'package:kuro_music/services/storage_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

SongModel _song(String id, [String artist = 'Artist']) => SongModel(
  id: id,
  title: 'Song $id',
  artist: artist,
  thumbnailUrl: '',
  duration: const Duration(minutes: 3),
);

class _FakeRadio implements RadioQueueSource {
  _FakeRadio(this.songs);

  final List<SongModel> songs;

  @override
  bool get hasNext => false;

  @override
  Future<RadioPage> initial(SongModel seed) async => RadioPage(songs: songs);

  @override
  Future<RadioPage> nextPage() async => const RadioPage(songs: []);
}

PlayerProvider _makePlayer({
  RadioQueueSource Function()? radioSourceFactory,
}) {
  return PlayerProvider(
    radioSourceFactory: radioSourceFactory,
    hooks: PlayerTestHooks(
      loadAudio: (song, isStale, progress) async => true,
      loadStallTimeout: const Duration(hours: 1),
      recommendNext: (_, _) async => null,
    ),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({'kuro_smart_radio': true});
    StorageService().resetForTesting();
  });

  group('PlaybackSnapshot', () {
    test('round-trips full queue, shuffle order, radio metadata, and position', () {
      final original = [_song('a'), _song('b'), _song('c')];
      final shuffled = [_song('b'), _song('c'), _song('a')];
      final snap = PlaybackSnapshot(
        queue: shuffled,
        originalQueue: original,
        currentIndex: 1,
        queueLabel: 'Liked Songs',
        isShuffle: true,
        repeatMode: RepeatMode.all,
        positionMs: 42500,
        radioSeed: _song('a'),
        radioAddedIds: ['c'],
        extendWithRadio: true,
        savedAtMs: 1700000000000,
      );

      final decoded = PlaybackSnapshot.fromJson(snap.toJson());
      expect(decoded, isNotNull);
      expect(decoded!.queue.map((s) => s.id), ['b', 'c', 'a']);
      expect(decoded.originalQueue?.map((s) => s.id), ['a', 'b', 'c']);
      expect(decoded.currentIndex, 1);
      expect(decoded.queueLabel, 'Liked Songs');
      expect(decoded.isShuffle, isTrue);
      expect(decoded.repeatMode, RepeatMode.all);
      expect(decoded.positionMs, 42500);
      expect(decoded.radioSeed?.id, 'a');
      expect(decoded.radioAddedIds, ['c']);
      expect(decoded.extendWithRadio, isTrue);
    });

    test('bounded() caps huge queues around currentIndex', () {
      final huge = [for (var i = 0; i < 260; i++) _song('s$i')];
      final snap = PlaybackSnapshot(queue: huge, currentIndex: 150);
      final trimmed = snap.bounded();
      expect(trimmed.queue.length, PlaybackSnapshot.maxPersistedSongs);
      expect(trimmed.queue[trimmed.currentIndex].id, 's150');
    });

    test('empty marker survives roundtrip', () {
      final decoded = PlaybackSnapshot.fromJson(PlaybackSnapshot.empty.toJson());
      expect(decoded, isNotNull);
      expect(decoded!.isEmpty, isTrue);
    });
  });

  group('PlayerProvider full persistence', () {
    test('playSong persists queue, index, and label across restarts', () async {
      final list = [_song('a'), _song('b'), _song('c')];
      final first = _makePlayer();
      await first.restoreReady;
      await first.playSong(list[1], newQueue: list, label: 'Night Drive');
      await first.flushPlaybackState();
      first.dispose();

      final second = _makePlayer();
      await second.restoreReady;
      expect(second.queue.map((s) => s.id), ['a', 'b', 'c']);
      expect(second.currentIndex, 1);
      expect(second.currentSong?.id, 'b');
      expect(second.queueLabel, 'Night Drive');
      expect(second.isPlaying, isFalse);
      second.dispose();
    });

    test('playFromSearch + radio fill persists seed and radio tracks', () async {
      final first = _makePlayer(
        radioSourceFactory: () => _FakeRadio([_song('r1'), _song('r2')]),
      );
      await first.restoreReady;
      await first.playFromSearch(_song('seed'));
      await Future<void>.delayed(const Duration(milliseconds: 80));
      await first.flushPlaybackState();
      first.dispose();

      final second = _makePlayer();
      await second.restoreReady;
      expect(second.queue.map((s) => s.id), ['seed', 'r1', 'r2']);
      expect(second.currentSong?.id, 'seed');
      expect(second.radioSeed?.id, 'seed');
      second.dispose();
    });

    test('shuffle, repeat, and playNext persist and restore cleanly', () async {
      final list = [_song('a', 'A1'), _song('b', 'A2'), _song('c', 'A3')];
      final first = _makePlayer();
      await first.restoreReady;
      await first.playSong(list[0], newQueue: list, label: 'Mix');
      first.toggleShuffle();
      first.toggleRepeat();
      await first.playNext();
      await first.flushPlaybackState();
      final savedOrder = [for (final s in first.queue) s.id];
      final savedIndex = first.currentIndex;
      final savedSongId = first.currentSong?.id;
      first.dispose();

      final second = _makePlayer();
      await second.restoreReady;
      expect(second.queue.map((s) => s.id), savedOrder);
      expect(second.currentIndex, savedIndex);
      expect(second.currentSong?.id, savedSongId);
      expect(second.isShuffle, isTrue);
      expect(second.repeatMode, RepeatMode.all);

      // Turning shuffle off restores the original unshuffled order.
      second.toggleShuffle();
      expect(second.queue.map((s) => s.id), ['a', 'b', 'c']);
      expect(second.currentSong?.id, savedSongId);
      second.dispose();
    });

    test('persists and restores playback position and resumes from it', () async {
      final first = _makePlayer();
      await first.restoreReady;
      await first.playSong(_song('a'));
      await first.seek(const Duration(seconds: 75));
      await first.flushPlaybackState();
      first.dispose();

      final second = _makePlayer();
      await second.restoreReady;
      expect(second.currentSong?.id, 'a');
      expect(second.position, const Duration(seconds: 75));

      // Resuming from cold start seeks to the saved position.
      await second.togglePlayPause();
      expect(second.position, const Duration(seconds: 75));

      // Playing a brand-new track resets position to 0.
      await second.playSong(_song('b'));
      expect(second.position, Duration.zero);
      second.dispose();
    });

    test('clearQueue clears persisted queue even if legacy queue existed', () async {
      await StorageService().saveQueue([_song('legacy1'), _song('legacy2')]);
      final first = _makePlayer();
      await first.restoreReady;
      expect(first.queue, hasLength(2));
      await first.clearQueue();
      first.dispose();

      final second = _makePlayer();
      await second.restoreReady;
      expect(second.queue, isEmpty);
      expect(second.currentSong, isNull);
      second.dispose();
    });

    test('user action before restoreReady finishes is not overwritten', () async {
      final first = _makePlayer();
      await first.restoreReady;
      await first.playSong(_song('old'), newQueue: [_song('old'), _song('old2')]);
      await first.flushPlaybackState();
      first.dispose();

      final second = _makePlayer();
      // Immediately start playing a new song without awaiting restoreReady first.
      await second.playSong(_song('fresh'));
      await second.restoreReady;
      expect(second.queue.map((s) => s.id), ['fresh']);
      expect(second.currentSong?.id, 'fresh');
      second.dispose();
    });
  });
}
