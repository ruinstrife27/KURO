import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../providers/settings_provider.dart';

/// Whether the glass shaders started. `main` sets this to false when they could
/// not (an old phone, a renderer without shader support), and then the Liquid
/// glass setting has no effect: the flat frosted look is kept.
abstract final class LiquidGlassSupport {
  static bool shadersReady = true;
}

/// Whether the glass pieces draw as real liquid glass (refraction, a lit rim,
/// a soft shadow) instead of a flat frosted fill. Read it with
/// [LiquidGlassMode.of]; with no scope above, or with the shaders not started,
/// the answer is no, which is the flat look every test and screen already has.
class LiquidGlassMode extends InheritedWidget {
  const LiquidGlassMode({
    super.key,
    required this.enabled,
    required super.child,
  });

  final bool enabled;

  static bool of(BuildContext context) {
    final mode = context.dependOnInheritedWidgetOfExactType<LiquidGlassMode>();
    return (mode?.enabled ?? false) && LiquidGlassSupport.shadersReady;
  }

  @override
  bool updateShouldNotify(LiquidGlassMode old) => enabled != old.enabled;
}

/// Puts the Settings choice above the whole app, so only the glass pieces
/// rebuild when it flips, not every screen.
class LiquidGlassModeScope extends StatelessWidget {
  const LiquidGlassModeScope({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => LiquidGlassMode(
    enabled: context.select<SettingsProvider, bool>((s) => s.liquidGlass),
    child: child,
  );
}
