import 'dart:ui';

import 'package:flutter/animation.dart';

import '../../theme/kuro_motion.dart';

/// Where the dock's two capsules are for a given fold position. Pure maths, so
/// the folding can be tested without drawing anything.
///
/// Fold 0 is open: the mini player capsule sits above the tab capsule. Fold 1 is
/// folded: the tab capsule has shrunk to a circle at the left and the mini player
/// sits beside it on the same row. Going from 0 to 1 the tab capsule shrinks first,
/// the mini player slides sideways, and only then drops into the row.
class DockLayout {
  const DockLayout({required this.height, required this.tab, required this.mini});

  /// Height of the whole dock at this moment.
  final double height;
  final Rect tab;

  /// Null when nothing is playing.
  final Rect? mini;
}

abstract final class DockGeometry {
  /// Gap between the two capsules when open.
  static const double gap = 6;

  /// Gap between the circle and the mini player when folded.
  static const double foldedGap = 8;

  /// Height of the mini player when folded.
  static const double foldedMiniHeight = 50;

  /// Width of the mini player when open (and the left edge it shares with the circle).
  static double miniWidth(double width) => (width < 420 ? width : 420) - 32;

  /// Width of the tab capsule when open.
  static double tabWidth(double width) => (width < 390 ? width : 390) - 40;

  static const Curve _slide = Interval(0, 0.6, curve: Curves.easeOutCubic);
  static const Curve _drop = Interval(0.3, 1, curve: Curves.easeOutCubic);

  /// How much of the shrink the tab capsule has done: it finishes by 75% of the
  /// fold, with a slight spring so it settles rather than stops.
  static double tabProgress(double fold) => KuroMotion.spring.transform((fold / 0.75).clamp(0.0, 1.0));

  static double slideProgress(double fold) => _slide.transform(fold.clamp(0.0, 1.0));

  static double dropProgress(double fold) => _drop.transform(fold.clamp(0.0, 1.0));

  static DockLayout compute({
    required double width,
    required double fold,
    required double tabHeight,
    required double miniHeight,
    required bool hasMini,
  }) {
    final mw = miniWidth(width);
    final tw = tabWidth(width);
    final left0 = (width - mw) / 2;
    final circle = tabHeight;

    final tabP = tabProgress(fold);
    final slideP = slideProgress(fold);
    final dropP = dropProgress(fold);

    final tabW = lerpDouble(tw, circle, tabP)!;
    final tabLeft = lerpDouble((width - tw) / 2, left0, tabP)!;

    if (!hasMini) {
      return DockLayout(
        height: tabHeight,
        tab: Rect.fromLTWH(tabLeft, 0, tabW, tabHeight),
        mini: null,
      );
    }

    final openHeight = miniHeight + gap + tabHeight;
    final height = lerpDouble(openHeight, tabHeight, dropP)!;
    final foldedMini = foldedMiniHeight < tabHeight ? foldedMiniHeight : tabHeight;

    final miniH = lerpDouble(miniHeight, foldedMini, dropP)!;
    final miniTop = lerpDouble(0, (tabHeight - foldedMini) / 2, dropP)!;
    final miniLeft = lerpDouble(left0, left0 + circle + foldedGap, slideP)!;
    final miniW = lerpDouble(mw, mw - circle - foldedGap, slideP)!;

    return DockLayout(
      height: height,
      tab: Rect.fromLTWH(tabLeft, height - tabHeight, tabW, tabHeight),
      mini: Rect.fromLTWH(miniLeft, miniTop, miniW, miniH),
    );
  }
}
