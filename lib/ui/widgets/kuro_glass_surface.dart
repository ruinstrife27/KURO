import 'dart:ui';
import 'package:flutter/material.dart';
import '../../theme/app_theme.dart';
import '../glass/liquid_mode.dart';
import '../glass/liquid_surface.dart';
import 'bouncing_widget.dart';

/// KuroGlassSurface — Minimalist, high-performance optical glass surface
/// designed specifically for floating chrome elements (Navigation Dock, Mini-Player,
/// Floating Action Buttons, and Bottom Sheets).
///
/// Complies with KURO UI design system:
/// - Pure black / dark tint in KURO Midnight (`0x35141728`)
/// - Frosted milk acrylic in KURO Linen (`0x75FFFFFF`)
/// - Ultra-thin 0.5px optical rim with directional specular sheen
/// - Safe GPU fallback when BackdropFilter is unavailable
class KuroGlassSurface extends StatelessWidget {
  final Widget child;
  final double? width;
  final double? height;
  final EdgeInsetsGeometry padding;
  final EdgeInsetsGeometry? margin;
  final double borderRadius;
  final bool isCircle;
  final Color? surfaceColor;
  /// Live blur behind the surface. 0 (the default) is a flat frosted fill, which
  /// is what small and repeated pieces should use; only a few large surfaces blur.
  final double blurSigma;
  final VoidCallback? onTap;
  final bool hasShadow;

  /// With liquid glass on, the colour of the glass itself. A low-opacity colour
  /// makes the surface see-through (the dock); null keeps the look's default.
  final Color? liquidTint;

  /// With liquid glass on, how much it blurs what is behind it (0 is clear).
  final double? liquidBlur;

  const KuroGlassSurface({
    super.key,
    required this.child,
    this.width,
    this.height,
    this.padding = EdgeInsets.zero,
    this.margin,
    this.borderRadius = 24.0,
    this.isCircle = false,
    this.surfaceColor,
    this.blurSigma = 0.0,
    this.onTap,
    this.hasShadow = true,
    this.liquidTint,
    this.liquidBlur,
  });

  @override
  Widget build(BuildContext context) {
    if (LiquidGlassMode.of(context)) return _liquid(context);
    final isLight = Theme.of(context).brightness == Brightness.light;
    final defaultSurface = isLight ? AppTheme.linenGlassFill : AppTheme.midnightGlassFill;
    final effectiveSurface = surfaceColor ?? defaultSurface;

    final shapeBorderRadius = isCircle ? BorderRadius.circular(999) : BorderRadius.circular(borderRadius);

    // Inner glass body with gloss sheen highlight
    Widget glassBody = Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        color: effectiveSurface,
        borderRadius: shapeBorderRadius,
      ),
      child: Stack(
        fit: StackFit.passthrough,
        children: [
          // Directional top-down specular gloss sheen
          Positioned.fill(
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: shapeBorderRadius,
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    stops: const [0.0, 0.55],
                    // Fade to the same colour at zero opacity: fading to
                    // Colors.transparent (black) would pass through grey.
                    colors: [
                      Colors.white.withOpacity(isLight ? 0.45 : 0.08),
                      Colors.white.withOpacity(0),
                    ],
                  ),
                ),
              ),
            ),
          ),
          // Child content
          Padding(
            padding: padding,
            child: child,
          ),
        ],
      ),
    );

    // A hairline rim drawn only on the edge. (A gradient behind the translucent fill
    // would tint the whole surface, which looks dirty on the light look.)
    final Widget borderedContent = DecoratedBox(
      position: DecorationPosition.foreground,
      decoration: BoxDecoration(
        borderRadius: shapeBorderRadius,
        border: Border.all(
          color: isLight ? Colors.black.withOpacity(0.09) : Colors.white.withOpacity(0.13),
          width: 0.6,
        ),
      ),
      child: glassBody,
    );

    // Optical blur refraction wrapper
    // A sigma of 0 draws the flat frosted fill only: used where something else
    // already blurs behind it (the dock) and for lists, which must not blur live.
    Widget glassContainer = blurSigma <= 0
        ? ClipRRect(borderRadius: shapeBorderRadius, child: borderedContent)
        : ClipRRect(
            borderRadius: shapeBorderRadius,
            child: BackdropFilter(
              filter: ImageFilter.blur(sigmaX: blurSigma, sigmaY: blurSigma),
              child: borderedContent,
            ),
          );

    // Neutral soft optical shadow
    Widget result = Container(
      margin: margin,
      decoration: hasShadow
          ? BoxDecoration(
              borderRadius: shapeBorderRadius,
              boxShadow: [
                BoxShadow(
                  color: isLight ? Colors.black.withOpacity(0.06) : Colors.black.withOpacity(0.40),
                  blurRadius: isLight ? 12 : 20,
                  offset: const Offset(0, 6),
                ),
              ],
            )
          : null,
      child: glassContainer,
    );

    if (onTap != null) {
      result = BouncingWidget(
        onTap: onTap,
        scaleFactor: 0.96,
        child: result,
      );
    }

    return result;
  }

  /// The same surface as real liquid glass (Settings > Appearance): the shader
  /// replaces the flat fill, rim and shadow; size, padding, margin and the press
  /// feedback stay as they are.
  Widget _liquid(BuildContext context) {
    final tint = surfaceColor;
    Widget result = Padding(
      padding: margin ?? EdgeInsets.zero,
      child: LiquidSurface(
        width: width,
        height: height,
        padding: padding,
        borderRadius: borderRadius,
        isCircle: isCircle,
        // An accent button stays nearly solid so its label keeps its contrast.
        tint: liquidTint ?? tint?.withOpacity(0.92),
        blur: liquidBlur ?? 8,
        child: child,
      ),
    );
    if (onTap != null) {
      result = BouncingWidget(onTap: onTap, scaleFactor: 0.96, child: result);
    }
    return result;
  }
}
