import '../models/song_model.dart';

/// Decisions the home screen makes about what to show, kept free of widgets so
/// they can be tested on their own.
class HomeFeedRules {
  const HomeFeedRules._();

  /// How many previous tracks the "Keep listening" row shows.
  static const keepListeningLimit = 20;

  /// The song the hero card is about: what is loaded now, else what was played
  /// last. Null on a fresh install, where no hero should be shown at all (there
  /// is deliberately no editorial fallback).
  static SongModel? heroSong({
    SongModel? current,
    SongModel? lastPlayed,
    SongModel? mostRecentHistory,
  }) => current ?? lastPlayed ?? mostRecentHistory;

  /// How long the app must have been in the background before the resume card
  /// is offered again. A short trip to another app does not bring it back.
  static const heroAwayLimit = Duration(minutes: 30);

  /// Whether coming back after [away] offers the resume card again.
  static bool heroOfferedAgain(Duration away) => away >= heroAwayLimit;

  /// The hero is an invitation to resume, so it only makes sense when there is
  /// something to resume, nothing is playing or about to play, and it is still
  /// on offer: it is offered when the app starts (or after a long time away)
  /// and is spent once the listener plays anything.
  static bool heroWanted({
    required SongModel? song,
    required bool isActive,
    bool offered = true,
  }) => song != null && !isActive && offered;

  /// Previous tracks for the "Keep listening" row: most recent first, without
  /// [anchorId] (the song the hero or the player is already showing) and
  /// without repeats.
  static List<SongModel> keepListening(
    List<SongModel> history, {
    String? anchorId,
    int limit = keepListeningLimit,
  }) {
    final seen = <String>{};
    final out = <SongModel>[];
    for (final song in history) {
      if (song.id == anchorId) continue;
      if (!seen.add(song.id)) continue;
      out.add(song);
      if (out.length >= limit) break;
    }
    return out;
  }
}
