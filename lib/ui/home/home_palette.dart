import '../../theme/kuro_colors.dart';
import 'package:flutter/material.dart';


/// The few colors the home sections share, resolved once per build.
class HomePalette {
  const HomePalette({required this.primary, required this.isLight, required this.textPrimary, required this.textMuted});

  factory HomePalette.of(BuildContext context) {
    final theme = Theme.of(context);
    final isLight = theme.brightness == Brightness.light;
    return HomePalette(
      primary: theme.colorScheme.primary,
      isLight: isLight,
      textPrimary: context.kuro.ink,
      textMuted: context.kuro.inkMuted,
    );
  }

  final Color primary;
  final bool isLight;
  final Color textPrimary;
  final Color textMuted;
}
