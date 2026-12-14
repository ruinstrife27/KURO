import 'package:audio_service/audio_service.dart';

import '../models/song_model.dart';

/// Where playback stands, as far as the phone's media controls (the
/// notification, the lock screen, the island on some phones) are concerned.
enum SessionPhase { idle, loading, buffering, ready, completed }

/// Everything the media controls show: the song, whether it plays, how far it is
/// and whether it is a favourite. Plain data, so what the controls look like can
/// be tested without a phone.
class MediaSessionState {
  const MediaSessionState({
    required this.song,
    required this.playing,
    required this.phase,
    required this.position,
    required this.bufferedPosition,
    required this.duration,
    required this.isFavorite,
  });

  static const empty = MediaSessionState(
    song: null,
    playing: false,
    phase: SessionPhase.idle,
    position: Duration.zero,
    bufferedPosition: Duration.zero,
    duration: Duration.zero,
    isFavorite: false,
  );

  final SongModel? song;
  final bool playing;
  final SessionPhase phase;
  final Duration position;
  final Duration bufferedPosition;
  final Duration duration;
  final bool isFavorite;
}

/// What the media controls can ask the player to do.
class MediaSessionActions {
  const MediaSessionActions({
    required this.play,
    required this.pause,
    required this.next,
    required this.previous,
    required this.seek,
    required this.toggleFavorite,
    required this.stop,
  });

  final Future<void> Function() play;
  final Future<void> Function() pause;
  final Future<void> Function() next;
  final Future<void> Function() previous;
  final Future<void> Function(Duration position) seek;
  final Future<void> Function() toggleFavorite;

  /// Ends playback and takes the controls away until something plays again.
  final Future<void> Function() stop;
}

/// The seam between the player and the system's media controls. The player talks
/// to this; tests give it a fake and the app gives it [KuroAudioHandler].
abstract class MediaSessionPort {
  /// Takes the actions the controls may trigger.
  void bind(MediaSessionActions actions);

  /// Shows [state] in the controls.
  void update(MediaSessionState state);
}

/// How the media controls look for a given state: previous, play or pause, next,
/// a heart and stop. Pure.
class NotificationControls {
  const NotificationControls._();

  static const favoriteAction = 'toggleFavorite';

  static const _heartOutline = MediaControl(
    androidIcon: 'drawable/ic_kuro_favorite',
    label: 'Add to favourites',
    action: MediaAction.custom,
    customAction: CustomMediaAction(name: favoriteAction),
  );

  static const _heartFilled = MediaControl(
    androidIcon: 'drawable/ic_kuro_favorite_filled',
    label: 'Remove from favourites',
    action: MediaAction.custom,
    customAction: CustomMediaAction(name: favoriteAction),
  );

  /// The buttons, left to right. Previous, play/pause and next come first so the
  /// compact view (which shows the first three) is the usual trio; stop ends
  /// the list.
  static List<MediaControl> controls(MediaSessionState s) => [
        MediaControl.skipToPrevious,
        if (s.playing) MediaControl.pause else MediaControl.play,
        MediaControl.skipToNext,
        s.isFavorite ? _heartFilled : _heartOutline,
        MediaControl.stop,
      ];

  /// The buttons the compact view shows.
  static const compact = [0, 1, 2];

  static AudioProcessingState processing(SessionPhase phase) => switch (phase) {
        SessionPhase.idle => AudioProcessingState.idle,
        SessionPhase.loading => AudioProcessingState.loading,
        SessionPhase.buffering => AudioProcessingState.buffering,
        SessionPhase.ready => AudioProcessingState.ready,
        SessionPhase.completed => AudioProcessingState.completed,
      };

  /// The system's view of playback for [s]. With no song nothing is shown.
  static PlaybackState playback(MediaSessionState s) {
    if (s.song == null) return PlaybackState();
    return PlaybackState(
      controls: controls(s),
      androidCompactActionIndices: compact,
      systemActions: const {
        MediaAction.seek,
        MediaAction.skipToNext,
        MediaAction.skipToPrevious,
        MediaAction.play,
        MediaAction.pause,
        MediaAction.stop,
      },
      processingState: processing(s.phase),
      playing: s.playing,
      updatePosition: s.position,
      bufferedPosition: s.bufferedPosition,
      speed: 1,
    );
  }

  /// The song's card for the controls: its title, artist and cover, with the
  /// length the player found when it knows one.
  static MediaItem item(MediaSessionState s) {
    final song = s.song!;
    final known = s.duration > Duration.zero ? s.duration : song.duration;
    return song.toMediaItem().copyWith(duration: known);
  }
}

/// Feeds [MediaSessionState] to the system. Lives for the whole process, started
/// once in `main` with `AudioService.init`.
class KuroAudioHandler extends BaseAudioHandler implements MediaSessionPort {
  MediaSessionActions? _actions;

  @override
  void bind(MediaSessionActions actions) => _actions = actions;

  @override
  void update(MediaSessionState state) {
    if (state.song == null) {
      mediaItem.add(null);
      playbackState.add(PlaybackState());
      return;
    }
    final item = NotificationControls.item(state);
    final current = mediaItem.value;
    if (current == null || current.id != item.id || current.duration != item.duration) mediaItem.add(item);
    playbackState.add(NotificationControls.playback(state));
  }

  @override
  Future<void> play() async => _actions?.play();

  @override
  Future<void> pause() async => _actions?.pause();

  @override
  Future<void> stop() async => _actions?.stop();

  @override
  Future<void> skipToNext() async => _actions?.next();

  @override
  Future<void> skipToPrevious() async => _actions?.previous();

  @override
  Future<void> seek(Duration position) async => _actions?.seek(position);

  @override
  Future<dynamic> customAction(String name, [Map<String, dynamic>? extras]) async {
    if (name == NotificationControls.favoriteAction) await _actions?.toggleFavorite();
  }
}
