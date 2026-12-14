import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';

import '../../theme/kuro_colors.dart';
import '../../utils/haptics.dart';

/// Where a double tap on the cover seeks to: ten seconds back on the left
/// half, ten forward on the right, never before the start or past the end.
abstract final class CoverSeek {
  static const Duration step = Duration(seconds: 10);

  /// Double taps on the same side this close together add up ("20 s").
  static const Duration streakWindow = Duration(milliseconds: 1200);

  static Duration target(Duration position, Duration duration, int direction) {
    var to = position + step * direction.sign;
    if (to < Duration.zero) to = Duration.zero;
    if (duration > Duration.zero) {
      // Stop a second short of the end, so the song is not over at once.
      final last = duration - const Duration(seconds: 1);
      if (to > last) to = last < Duration.zero ? Duration.zero : last;
    }
    return to;
  }

  /// Which way a double tap at [x] on a cover [width] wide seeks.
  static int sideAt(double x, double width) => x < width / 2 ? -1 : 1;
}

/// Wraps the cover: a double tap on either half seeks, with a soft flash on
/// that half saying how far. Screen readers get the two jumps as actions.
class CoverSeekLayer extends StatefulWidget {
  const CoverSeekLayer({super.key, required this.child, required this.onSeek});

  final Widget child;

  /// Called with -1 (back) or 1 (forward).
  final ValueChanged<int> onSeek;

  @override
  State<CoverSeekLayer> createState() => _CoverSeekLayerState();
}

class _CoverSeekLayerState extends State<CoverSeekLayer>
    with SingleTickerProviderStateMixin {
  late final AnimationController _flash = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 700),
  );

  int _side = 1;
  int _pending = 1;
  int _streak = 0;
  DateTime _last = DateTime.fromMillisecondsSinceEpoch(0);

  @override
  void dispose() {
    _flash.dispose();
    super.dispose();
  }

  void _seek(int side) {
    final now = DateTime.now();
    final again =
        side == _side &&
        _flash.isAnimating &&
        now.difference(_last) < CoverSeek.streakWindow;
    _last = now;
    setState(() {
      _side = side;
      _streak = again ? _streak + 1 : 1;
    });
    KuroHaptics.tick();
    widget.onSeek(side);
    _flash.forward(from: 0);
  }

  @override
  Widget build(BuildContext context) {
    final kuro = context.kuro;
    return Semantics(
      customSemanticsActions: {
        const CustomSemanticsAction(label: 'Back 10 seconds'): () =>
            widget.onSeek(-1),
        const CustomSemanticsAction(label: 'Forward 10 seconds'): () =>
            widget.onSeek(1),
      },
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        // Judged on the cover's own width, whatever room it was given.
        onDoubleTapDown: (d) => _pending = CoverSeek.sideAt(
          d.localPosition.dx,
          context.size?.width ?? 0,
        ),
        onDoubleTap: () => _seek(_pending),
        child: Stack(
          fit: StackFit.passthrough,
          children: [
            widget.child,
            Positioned.fill(
              child: IgnorePointer(
                child: AnimatedBuilder(
                  animation: _flash,
                  builder: (context, _) {
                    final v = _flash.value;
                    if (!_flash.isAnimating) return const SizedBox.shrink();
                    // In fast, then a slow fade.
                    final o = v < 0.15 ? v / 0.15 : 1 - (v - 0.15) / 0.85;
                    return Opacity(
                      opacity: o.clamp(0.0, 1.0),
                      child: _Flash(
                        side: _side,
                        seconds: CoverSeek.step.inSeconds * _streak,
                        fill: kuro.scrim,
                        ink: kuro.ink,
                      ),
                    );
                  },
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The half of the cover that was double tapped, darkened, with the jump.
class _Flash extends StatelessWidget {
  const _Flash({
    required this.side,
    required this.seconds,
    required this.fill,
    required this.ink,
  });

  final int side;
  final int seconds;
  final Color fill;
  final Color ink;

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: side < 0 ? Alignment.centerLeft : Alignment.centerRight,
      child: FractionallySizedBox(
        widthFactor: 0.5,
        heightFactor: 1,
        child: LayoutBuilder(
          builder: (context, box) {
            final r = math.max(box.maxHeight, 1.0);
            return ClipRRect(
              borderRadius: side < 0
                  ? BorderRadius.horizontal(right: Radius.circular(r))
                  : BorderRadius.horizontal(left: Radius.circular(r)),
              child: ColoredBox(
                color: fill,
                child: Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        side < 0
                            ? Icons.fast_rewind_rounded
                            : Icons.fast_forward_rounded,
                        color: ink,
                        size: 34,
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '$seconds s',
                        style: TextStyle(
                          color: ink,
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}
