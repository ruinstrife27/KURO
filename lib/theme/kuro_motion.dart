import 'dart:math' as math;

import 'package:flutter/animation.dart';

/// One place for how long things move and how they ease, so the app feels like
/// one piece. Durations are short; long motion is reserved for the navigation fold.
abstract final class KuroMotion {
  static const Duration fast = Duration(milliseconds: 160);
  static const Duration base = Duration(milliseconds: 260);
  static const Duration slow = Duration(milliseconds: 380);

  /// Screen push, as on iOS.
  static const Duration push = Duration(milliseconds: 400);

  /// The navigation folding to a circle and opening back up.
  static const Duration fold = Duration(milliseconds: 500);
  static const Duration unfold = Duration(milliseconds: 450);

  /// Starts fast and settles gently; the curve of iOS screen pushes.
  static const Curve pushCurve = Cubic(0.32, 0.72, 0, 1);

  /// Default for things entering and leaving.
  static const Curve standard = Curves.easeOutCubic;

  /// For things that settle with a little weight.
  static const Curve settle = Cubic(0.2, 0.9, 0.25, 1.0);

  /// A damped spring for sizes (the folding dock): reaches the end, overshoots by
  /// about 1.5% and comes to rest.
  static const Curve spring = DampedSpringCurve();
}

/// A spring that starts at 0, ends at exactly 1, and rings down in between.
/// [dampingRatio] below 1 overshoots a little; [frequency] is how many swings fit in the span.
class DampedSpringCurve extends Curve {
  const DampedSpringCurve({this.dampingRatio = 0.8, this.frequency = 1.0});

  final double dampingRatio;
  final double frequency;

  @override
  double transformInternal(double t) {
    final w0 = 2 * math.pi * frequency;
    final z = dampingRatio;
    final wd = w0 * math.sqrt(1 - z * z);
    return 1 - math.exp(-z * w0 * t) * (math.cos(wd * t) + (z * w0 / wd) * math.sin(wd * t));
  }
}
