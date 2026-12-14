import 'package:flutter/material.dart';

/// The KURO logo: the letters as a tintable image, and the mint dot of the "O"
/// drawn natively so it can take the accent, pulse, or stay still.
///
/// The letters take [color] (white on Midnight, ink on Linen by default); the dot
/// takes [dotColor] (the accent by default).
class KuroLogo extends StatelessWidget {
  const KuroLogo({
    super.key,
    this.height = 28,
    this.color,
    this.dotColor,
    this.lettersOpacity = 1,
    this.dotScale = 1,
  });

  /// Height of the artwork; the width follows its proportions.
  final double height;

  /// Letter colour; defaults to the theme's main text colour.
  final Color? color;

  /// Dot colour; defaults to the theme's accent.
  final Color? dotColor;

  /// 0..1, for the opening animation.
  final double lettersOpacity;

  /// Scale of the dot, 1 at rest; the opening pulses it.
  final double dotScale;

  static const assetPath = 'assets/images/kuro_logo_letters.png';

  /// Width over height of the artwork.
  static const aspect = 4.653;

  // Where the dot sits inside the "O", as fractions of the artwork.
  static const _dotCenterX = 0.8914;
  static const _dotCenterY = 0.4973;
  static const _dotRadiusOfHeight = 0.1518;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final letters = color ?? theme.colorScheme.onSurface;
    final dot = dotColor ?? theme.colorScheme.primary;
    final width = height * aspect;
    final radius = height * _dotRadiusOfHeight;

    return Semantics(
      label: 'KURO',
      image: true,
      child: ExcludeSemantics(
        child: SizedBox(
          width: width,
          height: height,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              Positioned.fill(
                child: Opacity(
                  opacity: lettersOpacity.clamp(0.0, 1.0),
                  child: Image.asset(
                    assetPath,
                    fit: BoxFit.fill,
                    color: letters,
                    colorBlendMode: BlendMode.srcIn,
                    filterQuality: FilterQuality.medium,
                    gaplessPlayback: true,
                  ),
                ),
              ),
              Positioned(
                left: width * _dotCenterX - radius,
                top: height * _dotCenterY - radius,
                width: radius * 2,
                height: radius * 2,
                child: Transform.scale(
                  scale: dotScale,
                  child: DecoratedBox(decoration: BoxDecoration(color: dot, shape: BoxShape.circle)),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
