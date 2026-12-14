// The phone's media controls: which buttons they show, what they report, and
// that pressing them drives the player.

import 'package:audio_service/audio_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:kuro_music/models/song_model.dart';
import 'package:kuro_music/providers/player_provider.dart';
import 'package:kuro_music/services/media_session.dart';
import 'package:kuro_music/services/storage_service.dart';

SongModel _song(String id, {Duration duration = const Duration(minutes: 3)}) =>
    SongModel(id: id, title: 'Song $id', artist: 'Artist $id', thumbnailUrl: 'https://img/$id.jpg', duration: duration);

MediaSessionState _state({
  SongModel? song,
  bool playing = false,
  SessionPhase phase = SessionPhase.ready,
  bool favorite = false,
  Duration position = Duration.zero,
  Duration duration = Duration.zero,
}) =>
    MediaSessionState(
      song: song ?? _song('a'),
      playing: playing,
      phase: phase,
      position: position,
      bufferedPosition: position,
      duration: duration,
      isFavorite: favorite,
    );

/// Records what the player shows and lets a test press the buttons.
class _FakeSession implements MediaSessionPort {
  final updates = <MediaSessionState>[];
  late MediaSessionActions actions;

  @override
  void bind(MediaSessionActions a) => actions = a;

  @override
  void update(MediaSessionState state) => updates.add(state);

  MediaSessionState get last => updates.last;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('NotificationControls', () {
    test('shows previous, play, next, a heart and stop, in that order', () {
      final controls = NotificationControls.controls(_state());
      expect(controls.map((c) => c.label), ['Previous', 'Play', 'Next', 'Add to favourites', 'Stop']);
      expect(controls[0].action, MediaAction.skipToPrevious);
      expect(controls[2].action, MediaAction.skipToNext);
    });

    test('has a stop button last, playing or not, and the system may ask for it', () {
      for (final playing in [true, false]) {
        final controls = NotificationControls.controls(_state(playing: playing));
        expect(controls.last.action, MediaAction.stop);
        expect(controls.length, lessThanOrEqualTo(5), reason: 'the notification shows at most five');
      }
      final state = NotificationControls.playback(_state(playing: true));
      expect(state.systemActions, contains(MediaAction.stop));
    });

    test('shows pause while playing', () {
      expect(NotificationControls.controls(_state(playing: true))[1].action, MediaAction.pause);
      expect(NotificationControls.controls(_state(playing: false))[1].action, MediaAction.play);
    });

    test('the heart is filled for a favourite, and both hearts send the same action', () {
      final off = NotificationControls.controls(_state())[3];
      final on = NotificationControls.controls(_state(favorite: true))[3];
      expect(off.androidIcon, 'drawable/ic_kuro_favorite');
      expect(on.androidIcon, 'drawable/ic_kuro_favorite_filled');
      expect(on.label, 'Remove from favourites');
      expect(off.customAction?.name, NotificationControls.favoriteAction);
      expect(on.customAction?.name, NotificationControls.favoriteAction);
    });

    test('the compact view shows the first three buttons: previous, play/pause, next', () {
      expect(NotificationControls.compact, [0, 1, 2]);
      final controls = NotificationControls.controls(_state());
      expect([for (final i in NotificationControls.compact) controls[i].action], [
        MediaAction.skipToPrevious,
        MediaAction.play,
        MediaAction.skipToNext,
      ]);
    });
  });

  group('playback', () {
    test('carries position, playing and the phase', () {
      final state = NotificationControls.playback(
        _state(playing: true, phase: SessionPhase.buffering, position: const Duration(seconds: 42)),
      );
      expect(state.playing, isTrue);
      expect(state.processingState, AudioProcessingState.buffering);
      expect(state.updatePosition, const Duration(seconds: 42));
      expect(state.speed, 1);
      expect(state.systemActions, containsAll([MediaAction.seek, MediaAction.skipToNext, MediaAction.skipToPrevious]));
    });

    test('maps every phase', () {
      expect({for (final p in SessionPhase.values) p: NotificationControls.processing(p)}, {
        SessionPhase.idle: AudioProcessingState.idle,
        SessionPhase.loading: AudioProcessingState.loading,
        SessionPhase.buffering: AudioProcessingState.buffering,
        SessionPhase.ready: AudioProcessingState.ready,
        SessionPhase.completed: AudioProcessingState.completed,
      });
    });

    test('with no song nothing is shown', () {
      final state = NotificationControls.playback(MediaSessionState.empty);
      expect(state.controls, isEmpty);
      expect(state.playing, isFalse);
    });

    test('the card has title, artist and cover, and the real length once known', () {
      final item = NotificationControls.item(_state(duration: const Duration(minutes: 4)));
      expect(item.title, 'Song a');
      expect(item.artist, 'Artist a');
      expect(item.artUri.toString(), 'https://img/a.jpg');
      expect(item.duration, const Duration(minutes: 4));
      expect(NotificationControls.item(_state()).duration, const Duration(minutes: 3), reason: 'the song\'s own length until then');
    });
  });

  group('KuroAudioHandler', () {
    late KuroAudioHandler handler;
    var calls = <String>[];

    setUp(() {
      calls = [];
      handler = KuroAudioHandler()
        ..bind(
          MediaSessionActions(
            play: () async => calls.add('play'),
            pause: () async => calls.add('pause'),
            next: () async => calls.add('next'),
            previous: () async => calls.add('previous'),
            seek: (p) async => calls.add('seek ${p.inSeconds}'),
            toggleFavorite: () async => calls.add('favorite'),
            stop: () async => calls.add('stop'),
          ),
        );
    });

    test('every button reaches the player', () async {
      await handler.play();
      await handler.pause();
      await handler.skipToNext();
      await handler.skipToPrevious();
      await handler.seek(const Duration(seconds: 30));
      await handler.customAction(NotificationControls.favoriteAction);
      expect(calls, ['play', 'pause', 'next', 'previous', 'seek 30', 'favorite']);
    });

    test('stop ends playback instead of only pausing', () async {
      await handler.stop();
      expect(calls, ['stop']);
    });

    test('an unknown custom action does nothing', () async {
      await handler.customAction('something else');
      expect(calls, isEmpty);
    });

    test('shows what it is given, and clears when there is no song', () {
      handler.update(_state(playing: true, favorite: true));
      expect(handler.mediaItem.value?.id, 'a');
      expect(handler.playbackState.value.controls[3].label, 'Remove from favourites');

      handler.update(MediaSessionState.empty);
      expect(handler.mediaItem.value, isNull);
      expect(handler.playbackState.value.controls, isEmpty);
    });
  });

  group('PlayerProvider and the media controls', () {
    late PlayerProvider provider;
    late _FakeSession session;
    final favorites = <String>{};
    var toggled = <String>[];

    setUp(() async {
      SharedPreferences.setMockInitialValues({'kuro_smart_radio': false});
      StorageService().resetForTesting();
      favorites.clear();
      toggled = [];
      provider = PlayerProvider(
        hooks: PlayerTestHooks(
          loadAudio: (song, isStale, progress) async => true,
          loadStallTimeout: const Duration(hours: 1),
        ),
      );
      await pumpEventQueue();
      session = _FakeSession();
      provider.attachMediaSession(
        session,
        isFavorite: favorites.contains,
        toggleFavorite: (song) async {
          toggled.add(song.id);
          if (!favorites.remove(song.id)) favorites.add(song.id);
        },
      );
    });

    tearDown(() => provider.dispose());

    test('starts empty, then shows the song that is chosen', () async {
      expect(session.last.song, isNull);
      await provider.playSong(_song('1'), newQueue: [_song('1'), _song('2')]);
      await pumpEventQueue();
      expect(session.last.song?.id, '1');
    });

    test('follows the song when the queue moves on and back', () async {
      await provider.playSong(_song('1'), newQueue: [_song('1'), _song('2'), _song('3')]);
      await pumpEventQueue();
      await session.actions.next();
      await pumpEventQueue();
      expect(session.last.song?.id, '2');
      await session.actions.previous();
      await pumpEventQueue();
      expect(session.last.song?.id, '1');
    });

    test('the favourite button toggles the current song and the heart follows', () async {
      await provider.playSong(_song('1'), newQueue: [_song('1'), _song('2')]);
      await pumpEventQueue();
      expect(session.last.isFavorite, isFalse);

      await session.actions.toggleFavorite();
      expect(toggled, ['1']);
      expect(session.last.isFavorite, isTrue);

      await session.actions.toggleFavorite();
      expect(session.last.isFavorite, isFalse);
    });

    test('a change to the favourites made elsewhere updates the heart', () async {
      await provider.playSong(_song('1'), newQueue: [_song('1')]);
      await pumpEventQueue();
      favorites.add('1');
      provider.refreshMediaSession();
      expect(session.last.isFavorite, isTrue);
    });

    test('stop ends playback, removes the controls, and play brings them back', () async {
      await provider.playSong(_song('1'), newQueue: [_song('1'), _song('2')]);
      await pumpEventQueue();
      expect(session.last.song?.id, '1');

      await session.actions.stop();
      await pumpEventQueue();
      expect(session.last.song, isNull, reason: 'the notification goes away');
      expect(provider.isPlaying, isFalse);
      expect(provider.position, Duration.zero);
      expect(provider.currentSong?.id, '1', reason: 'the queue is kept for the app');

      await provider.togglePlayPause();
      await pumpEventQueue();
      expect(session.last.song?.id, '1', reason: 'playing again shows the controls again');
    });

    test('choosing another song after stop shows the controls for it', () async {
      await provider.playSong(_song('1'), newQueue: [_song('1'), _song('2')]);
      await pumpEventQueue();
      await session.actions.stop();
      await pumpEventQueue();
      expect(session.last.song, isNull);

      await provider.playSong(_song('2'), newQueue: [_song('1'), _song('2')]);
      await pumpEventQueue();
      expect(session.last.song?.id, '2');
    });

    test('nothing is pushed again while nothing it shows has changed', () async {
      await provider.playSong(_song('1'), newQueue: [_song('1')]);
      await pumpEventQueue();
      final before = session.updates.length;
      provider.setPositionForTesting(const Duration(seconds: 10));
      provider.notifyListeners();
      provider.notifyListeners();
      expect(session.updates.length, before);
    });
  });
}
