/// The sleep timer's choices and how its fade-out sounds, kept free of widgets
/// and players so they can be tested on their own.
class SleepTimerRules {
  const SleepTimerRules._();

  /// Sentinel default/choice meaning playback stops when the current song ends.
  static const endOfSong = -1;

  /// The lengths offered as one tap in the quick grid, in minutes.
  static const choices = [15, 30, 45, 60, 90, 120];

  /// Choices offered for the default sleep timer in Settings.
  static const defaultChoices = [endOfSong, ...choices];

  /// The length used when the listener has not chosen another.
  static const defaultMinutes = 30;

  /// The shortest and longest a custom length can be, in minutes.
  static const minMinutes = 5;
  static const maxMinutes = 480;

  /// The step of the custom picker, in minutes.
  static const stepMinutes = 5;

  /// How long the volume takes to come down before playback stops.
  static const fadeSeconds = 30;

  /// [minutes] kept inside what a custom length can be.
  static int clampMinutes(int minutes) =>
      minutes.clamp(minMinutes, maxMinutes).toInt();

  /// The saved default, or [defaultMinutes] when it is missing or out of range.
  static int sanitiseDefault(int? saved) {
    if (saved == endOfSong) return endOfSong;
    if (saved == null || saved < minMinutes || saved > maxMinutes) {
      return defaultMinutes;
    }
    return saved;
  }

  /// A length in words: "End of song", "45 min", "1 h", "1 h 30 min".
  static String label(int minutes) {
    if (minutes == endOfSong) return 'End of song';
    final h = minutes ~/ 60;
    final m = minutes % 60;
    if (h == 0) return '$m min';
    if (m == 0) return '$h h';
    return '$h h $m min';
  }

  /// A short form for a button: "Song end", "45m", "1h", "1h 30m".
  static String shortLabel(int minutes) {
    if (minutes == endOfSong) return 'Song end';
    final h = minutes ~/ 60;
    final m = minutes % 60;
    if (h == 0) return '${m}m';
    if (m == 0) return '${h}h';
    return '${h}h ${m}m';
  }

  /// The volume (0 to 1) with [remaining] left on the timer. Full until the
  /// last [fadeSeconds], then down to silence along a curve that settles
  /// gently at the end.
  static double volumeAt(Duration remaining, {required bool fade}) {
    if (!fade) return 1;
    final left = remaining.inMilliseconds / (fadeSeconds * 1000);
    if (left >= 1) return 1;
    if (left <= 0) return 0;
    return left * left;
  }
}
