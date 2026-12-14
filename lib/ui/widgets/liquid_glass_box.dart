import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'bouncing_widget.dart';

/// A pure neutral Liquid Glass container inspired by visionOS.
/// Features pure achromatic white specular gradient borders, optical blur refraction,
/// top-down gloss sheen highlights, and neutral optical drop shadows (zero colored halos).
class LiquidGlassBox extends StatelessWidget {
  final Widget child;
  final double? width;
  final double? height;
  final EdgeInsetsGeometry padding;
  final EdgeInsetsGeometry? margin;
  final double borderRadius;
  final Color? surfaceColor;
  final VoidCallback? onTap;

  const LiquidGlassBox({
    super.key,
    required this.child,
    this.width,
    this.height,
    this.padding = const EdgeInsets.all(16),
    this.margin,
    this.borderRadius = 22,
    this.surfaceColor,
    this.onTap,
    // Deprecated parameters preserved for backward compatibility
    Color? borderColor,
    Color? glowColor,
    double glowRadius = 0,
  });

  @override
  Widget build(BuildContext context) {
    final isLight = Theme.of(context).brightness == Brightness.light;
    final defaultSurface = isLight ? const Color(0x60FFFFFF) : const Color(0x280D0E16);
    final effectiveSurface = surfaceColor ?? defaultSurface;

    // Inner glass body with gloss sheen highlight
    Widget glassBody = Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        color: effectiveSurface,
        borderRadius: BorderRadius.circular(borderRadius > 1 ? borderRadius - 0.5 : borderRadius),
      ),
      child: Stack(
        fit: StackFit.passthrough,
        children: [
          // Top gloss sheen reflection layer (soft achromatic gloss)
          Positioned.fill(
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(borderRadius > 1 ? borderRadius - 0.5 : borderRadius),
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    stops: const [0.0, 0.55],
                    colors: [
                      isLight ? Colors.white.withOpacity(0.25) : Colors.white.withOpacity(0.09),
                      Colors.transparent,
                    ],
                  ),
                ),
              ),
            ),
          ),
          // Actual content
          Padding(
            padding: padding,
            child: child,
          ),
        ],
      ),
    );

    // Seamless soft optical rim (soft blended highlight with zero obvious hard stroke line)
    Widget borderedContent = Container(
      padding: const EdgeInsets.all(0.5),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(borderRadius),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          stops: const [0.0, 0.5, 1.0],
          colors: [
            isLight ? Colors.white.withOpacity(0.40) : Colors.white.withOpacity(0.08),
            isLight ? Colors.white.withOpacity(0.12) : Colors.white.withOpacity(0.02),
            Colors.transparent,
          ],
        ),
      ),
      child: glassBody,
    );

    // Optical blur refraction wrapper
    Widget glassContainer;
    try {
      glassContainer = ClipRRect(
        borderRadius: BorderRadius.circular(borderRadius),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 24, sigmaY: 24),
          child: GlassContainer(
            useOwnLayer: true,
            padding: EdgeInsets.zero,
            shape: LiquidRoundedSuperellipse(borderRadius: borderRadius),
            settings: const LiquidGlassSettings(
              thickness: 35.0,
              blur: 16.0,
              glassColor: Colors.transparent,
              lightIntensity: 2.2,
            ),
            child: borderedContent,
          ),
        ),
      );
    } catch (_) {
      glassContainer = ClipRRect(
        borderRadius: BorderRadius.circular(borderRadius),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 24, sigmaY: 24),
          child: borderedContent,
        ),
      );
    }

    // Pure neutral optical shadow (soft depth, zero colored glow)
    Widget result = Container(
      margin: margin,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(borderRadius),
        boxShadow: [
          BoxShadow(
            color: isLight ? Colors.black.withOpacity(0.07) : Colors.black.withOpacity(0.35),
            blurRadius: isLight ? 14 : 18,
            offset: const Offset(0, 5),
          ),
        ],
      ),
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
}
