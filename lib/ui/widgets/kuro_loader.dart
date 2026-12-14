import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'kuro_glass_surface.dart';

/// KURO's loading indicator: a glass orb. A bright specular arc travels around
/// its rim, the accent glows softly behind it, and the glass refracts whatever
/// is underneath. Nothing spins inside it; the orb is the whole indicator.
///
/// [progress] (0..1) is for pull-to-refresh: the orb grows from a bead to its
/// full size as it is pulled. Everywhere else leave it at 1.
///
/// Below [compactBelow] the orb is meant for a button or a footer: no glow
/// around it, a footprint of exactly [size], and a small core of [color] so it
/// still reads on a solid background.
class KuroLoader extends StatefulWidget {
  const KuroLoader({
    super.key,
    this.size = 64,
    this.progress = 1,
    this.color,
    this.semanticLabel = 'Loading',
  });

  /// Diameter of the glass orb.
  final double size;

  /// How far the orb has formed, 0..1.
  final double progress;

  /// The glow and core colour; defaults to the theme accent.
  final Color? color;

  /// What a screen reader says; null leaves the orb silent (when a button
  /// around it already says what is happening).
  final String? semanticLabel;

  /// Orbs smaller than this are the compact kind.
  static const compactBelow = 30.0;

  /// The colour of the travelling rim highlight in [theme]'s look.
  static Color highlightFor(ThemeData theme) =>
      theme.brightness == Brightness.light
      ? theme.colorScheme.onSurface.withOpacity(0.78)
      : Colors.white.withOpacity(0.85);

  @override
  State<KuroLoader> createState() => _KuroLoaderState();
}

class _KuroLoaderState extends State<KuroLoader>
    with SingleTickerProviderStateMixin {
  late final AnimationController _rim = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2600),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // With animations off (an accessibility setting) the highlight rests.
    final still = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (still) {
      _rim.stop();
    } else if (!_rim.isAnimating) {
      _rim.repeat();
    }
  }

  @override
  void dispose() {
    _rim.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isLight = theme.brightness == Brightness.light;
    final accent = widget.color ?? theme.colorScheme.primary;
    final formed = Curves.easeOutCubic.transform(
      widget.progress.clamp(0.0, 1.0),
    );
    // Bright on Midnight; on Linen a white arc vanishes into the pale glass, so
    // it is dark ink there.
    final highlight = KuroLoader.highlightFor(theme);
    final size = widget.size;
    final compact = size < KuroLoader.compactBelow;
    final footprint = compact ? size : size * 1.5;

    final orb = SizedBox(
      width: footprint,
      height: footprint,
      child: Center(
        child: Opacity(
          opacity: formed,
          child: Transform.scale(
            scale: 0.35 + 0.65 * formed,
            child: Stack(
              alignment: Alignment.center,
              children: [
                // Accent glow under the glass.
                if (!compact)
                  Container(
                    width: size * 1.45,
                    height: size * 1.45,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: RadialGradient(
                        colors: [
                          accent.withOpacity(isLight ? 0.22 : 0.30),
                          accent.withOpacity(0),
                        ],
                      ),
                    ),
                  ),
                KuroGlassSurface(
                  width: size,
                  height: size,
                  isCircle: true,
                  blurSigma: compact ? 0 : 18,
                  hasShadow: !compact,
                  child: compact
                      ? Center(
                          child: Container(
                            width: size * 0.34,
                            height: size * 0.34,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: accent,
                            ),
                          ),
                        )
                      : const SizedBox.shrink(),
                ),
                // The travelling highlight on the rim.
                IgnorePointer(
                  child: AnimatedBuilder(
                    animation: _rim,
                    builder: (context, _) => CustomPaint(
                      size: Size.square(size),
                      painter: _RimPainter(
                        turn: _rim.value,
                        highlight: highlight,
                        width: compact ? 1.6 : 2,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );

    // It animates constantly; its own layer keeps that from repainting what is around it.
    final boxed = RepaintBoundary(child: orb);
    final label = widget.semanticLabel;
    return label == null
        ? ExcludeSemantics(child: boxed)
        : Semantics(label: label, child: boxed);
  }
}

class _RimPainter extends CustomPainter {
  const _RimPainter({
    required this.turn,
    required this.highlight,
    required this.width,
  });

  final double turn;
  final Color highlight;
  final double width;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final angle = turn * 2 * math.pi;
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = width
      ..strokeCap = StrokeCap.round
      ..shader = SweepGradient(
        transform: GradientRotation(angle),
        colors: [
          highlight.withOpacity(0),
          highlight.withOpacity(0),
          highlight,
          highlight.withOpacity(0),
        ],
        stops: const [0, 0.6, 0.85, 1],
      ).createShader(rect);
    canvas.drawArc(rect.deflate(width / 2), 0, 2 * math.pi, false, paint);
  }

  @override
  bool shouldRepaint(_RimPainter old) =>
      old.turn != turn || old.highlight != highlight || old.width != width;
}
