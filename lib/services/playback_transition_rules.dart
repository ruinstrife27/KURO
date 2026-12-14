import 'package:just_audio/just_audio.dart';

/// Decisions about moving from one track to the next, kept free of the player
/// so they can be tested on their own.
class PlaybackTransitionRules {
  const PlaybackTransitionRules._();

  /// Whether the current audio must be paused before a new track loads.
  ///
  /// When a track has finished, the player is `completed` but still reports
  /// `playing`. Nothing is sounding then, and pausing would tell Android that
  /// playback stopped: the foreground service, its notification and its wake
  /// lock are released while the next stream is still being looked up. In the
  /// background the process can then lose the network and the next song never
  /// starts. So a finished track is left as it is; the new load replaces it.
  static bool shouldSilence({required bool playing, required ProcessingState state}) =>
      playing && state != ProcessingState.completed;

  /// A finished track is reported on every player state change while it stays
  /// finished (pause and play included). Each track generation is advanced
  /// from once only, or two reports would skip a song.
  static bool shouldHandleCompletion({required int handledFor, required int generation}) => handledFor != generation;

  /// How long to wait before each retry when the queue cannot move on (no
  /// connection, or several songs in a row failed). Stopping instead would
  /// release the foreground service, and a backgrounded app then never
  /// recovers when the connection returns.
  static const recoveryDelays = <Duration>[
    Duration(seconds: 4),
    Duration(seconds: 10),
    Duration(seconds: 20),
    Duration(seconds: 40),
    Duration(seconds: 60),
  ];

  /// The wait before retry number [attempt] (from 0), or null once the retries
  /// are used up and playback should stop for good.
  static Duration? recoveryDelay(int attempt) =>
      attempt >= 0 && attempt < recoveryDelays.length ? recoveryDelays[attempt] : null;
}
