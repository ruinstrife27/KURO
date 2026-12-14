import 'package:flutter/animation.dart';

/// The opening, as pure maths over one 0..1 animation value: the letters of the
/// logo fade in and settle, then the mint dot appears with one soft pulse.
abstract final class SplashTimeline {
  /// How long the whole opening takes.
  static const Duration duration = Duration(milliseconds: 1400);

  /// The splash stays up at least this long so it never flashes past.
  static const Duration minimum = Duration(milliseconds: 1500);

  /// The loader only appears when loading takes longer than this.
  static const Duration loaderDelay = Duration(milliseconds: 1200);

  static const double _lettersEnd = 0.45;

  /// Opacity of the letters, 0..1.
  static double letters(double t) => Curves.easeOutCubic.transform((t / _lettersEnd).clamp(0.0, 1.0));

  /// How far the letters have risen into place: 1 at the start, 0 when settled.
  static double lift(double t) => 1 - letters(t);

  /// Scale of the dot: hidden, one pulse past full size, and rest at 1.
  static double dot(double t) {
    final u = ((t - _lettersEnd) / (1 - _lettersEnd)).clamp(0.0, 1.0);
    if (u <= 0) return 0;
    if (u >= 1) return 1;
    if (u < 0.55) return Curves.easeOutCubic.transform(u / 0.55) * 1.22;
    return 1.22 - 0.22 * Curves.easeInOut.transform((u - 0.55) / 0.45);
  }
}
