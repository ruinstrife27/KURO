/// How a song eases out at its end and the next eases in, kept free of players
/// and widgets so it can be tested on its own.
///
/// This is a fade, not an overlap of two songs: the sound comes down over the
/// last seconds, the next song starts quiet and comes up. It needs no second
/// player, so it cannot disturb the media controls, the equalizer or gapless
/// loading.
class SongFadeRules {
  const SongFadeRules._();

  /// The lengths offered, in seconds. 0 is off.
  static const choices = [0, 2, 4, 6, 8, 12];

  /// A saved length that is not one of [choices] reads as off.
  static int sanitise(int? saved) =>
      saved != null && choices.contains(saved) ? saved : 0;

  /// The volume factor (0 to 1) with [remaining] left of the song: full until
  /// the last [seconds], then down to silence along a curve that settles gently.
  static double outVolume(Duration remaining, int seconds) {
    if (seconds <= 0) return 1;
    final left = remaining.inMilliseconds / (seconds * 1000);
    if (left >= 1) return 1;
    if (left <= 0) return 0;
    return left * left;
  }

  /// The volume factor [elapsed] after the fade-in began at [from]: it rises to
  /// full over [seconds] along a curve that eases in.
  static double inVolume(Duration elapsed, int seconds, {double from = 0}) {
    if (seconds <= 0) return 1;
    final done = elapsed.inMilliseconds / (seconds * 1000);
    if (done >= 1) return 1;
    if (done <= 0) return from;
    final eased = 1 - (1 - done) * (1 - done);
    return from + (1 - from) * eased;
  }

  /// Short label for a choice: "Off", "4 s".
  static String label(int seconds) => seconds == 0 ? 'Off' : '$seconds s';
}
