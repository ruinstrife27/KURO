import 'package:flutter/physics.dart';

/// How the player page moves between closed (0) and open (1).
///
/// All of it is plain numbers, so it can be tested without a widget: the
/// spring that settles the page, and the rule that decides whether a drag that
/// has been let go ends open or closed.
abstract final class PlayerSheetPhysics {
  /// A flick faster than this (pixels a second) decides on its own.
  static const double flickVelocity = 700;

  /// Without a flick, the page opens when it was dragged past this much.
  static const double halfway = 0.5;

  /// Critically damped: it arrives without bouncing, in roughly half a second.
  static final SpringDescription spring = SpringDescription.withDampingRatio(
    mass: 1,
    stiffness: 190,
    ratio: 1.0,
  );

  /// Close enough to rest: a fifth of a pixel on a phone-sized travel.
  static const Tolerance tolerance = Tolerance(
    distance: 0.0002,
    velocity: 0.01,
  );

  /// Whether a page let go at [progress] (0 closed .. 1 open) should open.
  /// [velocity] is in pixels a second, positive when moving down.
  static bool shouldOpen({required double progress, required double velocity}) {
    if (velocity.abs() >= flickVelocity) return velocity < 0;
    return progress >= halfway;
  }

  /// How far open the page is when a finger has pulled it [upwardPixels] up,
  /// across a travel of [travel] pixels. The page follows the finger 1:1.
  static double progressForPull(double upwardPixels, double travel) {
    if (travel <= 0) return 0;
    return (upwardPixels / travel).clamp(0.0, 1.0);
  }

  /// The spring from [from] to open or closed, carrying the finger's
  /// [velocity] (pixels a second, positive when moving down) over [travel].
  static SpringSimulation settle({
    required double from,
    required bool open,
    required double travel,
    double velocity = 0,
  }) {
    final perSecond = travel <= 0 ? 0.0 : -velocity / travel;
    return SpringSimulation(
      spring,
      from,
      open ? 1.0 : 0.0,
      perSecond,
      tolerance: tolerance,
    );
  }
}
