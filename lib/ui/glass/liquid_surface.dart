import 'package:flutter/material.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

import '../../theme/kuro_colors.dart';

/// One piece of real liquid glass: the surface every glass piece of the kit
/// draws when Settings > Appearance > Liquid glass is on.
///
/// It uses the package's own shader (refraction at the edge, a lit rim, a soft
/// shadow) in the standard quality, which is made for many small surfaces and
/// for scrolling content. The tint is the look's own glass fill, so Midnight
/// stays dark and Linen stays milky.
class LiquidSurface extends StatelessWidget {
  const LiquidSurface({
    super.key,
    required this.child,
    this.width,
    this.height,
    this.padding,
    this.borderRadius = 24,
    this.isCircle = false,
    this.tint,
    this.thickness,
    this.blur = 8,
    this.quality = GlassQuality.standard,
  });

  final Widget child;
  final double? width;
  final double? height;
  final EdgeInsetsGeometry? padding;
  final double borderRadius;
  final bool isCircle;

  /// The colour of the glass itself; defaults to the look's glass fill.
  final Color? tint;

  /// How strongly the edge bends what is behind. Thin for small pieces.
  final double? thickness;

  /// How much the glass blurs what is behind it. 0 is clear glass: the edge
  /// still bends the light but the page shows through sharp (the dock).
  final double blur;
  final GlassQuality quality;

  @override
  Widget build(BuildContext context) {
    final kuro = context.kuro;
    return GlassContainer(
      width: width,
      height: height,
      padding: padding,
      useOwnLayer: true,
      quality: quality,
      shape: isCircle
          ? const LiquidOval()
          : LiquidRoundedSuperellipse(borderRadius: borderRadius),
      settings: LiquidGlassSettings(
        glassColor: tint ?? kuro.glassFill,
        thickness: thickness ?? (kuro.isLight ? 20 : 26),
        blur: blur,
        lightIntensity: kuro.isLight ? 0.9 : 0.7,
        saturation: 1.25,
      ),
      child: child,
    );
  }
}
