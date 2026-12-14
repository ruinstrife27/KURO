import 'package:flutter/cupertino.dart' show CupertinoSliverRefreshControl;
import 'package:flutter/material.dart';

import 'kuro_loader.dart';

/// Pull-to-refresh for KURO: the glass lens forms as the list is pulled down,
/// spins while [onRefresh] runs, and slides away when it finishes.
///
/// Put it as the first sliver of a [CustomScrollView] whose physics let it
/// overscroll (`BouncingScrollPhysics`, with `AlwaysScrollableScrollPhysics` if
/// the content can be short).
class KuroRefreshControl extends StatelessWidget {
  const KuroRefreshControl({super.key, required this.onRefresh});

  final Future<void> Function() onRefresh;

  /// How far the list must be pulled before releasing refreshes.
  static const triggerDistance = 96.0;

  /// Room the lens keeps while refreshing.
  static const holdExtent = 84.0;

  /// The lens' diameter inside the control.
  static const lensSize = 52.0;

  @override
  Widget build(BuildContext context) {
    return CupertinoSliverRefreshControl(
      refreshTriggerPullDistance: triggerDistance,
      refreshIndicatorExtent: holdExtent,
      onRefresh: onRefresh,
      builder:
          (context, mode, pulledExtent, triggerPullDistance, indicatorExtent) {
            final progress = (pulledExtent / triggerPullDistance).clamp(
              0.0,
              1.0,
            );
            // The lens keeps its size and is revealed as the gap opens.
            return ClipRect(
              child: OverflowBox(
                alignment: Alignment.center,
                minHeight: lensSize * 1.5,
                maxHeight: lensSize * 1.5,
                child: KuroLoader(size: lensSize, progress: progress),
              ),
            );
          },
    );
  }
}
