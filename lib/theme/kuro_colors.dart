import 'package:flutter/material.dart';

/// The colours of the current look (Midnight or Linen), read as
/// `context.kuro.ink` so screens never hard-code a colour for one theme only.
@immutable
class KuroColors extends ThemeExtension<KuroColors> {
  const KuroColors({
    required this.isLight,
    required this.background,
    required this.surface,
    required this.card,
    required this.pill,
    required this.glassFill,
    required this.glassRim,
    required this.ink,
    required this.inkSecondary,
    required this.inkMuted,
    required this.divider,
    required this.accent,
    required this.onAccent,
    required this.danger,
    required this.sheetFill,
  });

  final bool isLight;
  final Color background;
  final Color surface;
  final Color card;
  final Color pill;
  final Color glassFill;
  final Color glassRim;

  /// Main text and icons.
  final Color ink;
  final Color inkSecondary;
  final Color inkMuted;
  final Color divider;

  /// Already deepened on Linen so it reads on ivory.
  final Color accent;

  /// Text or icons on a filled accent surface.
  final Color onAccent;

  /// Destructive actions and errors (delete, remove download).
  final Color danger;

  /// Fill of sheets, dialogs and menus: more opaque than [glassFill] so text
  /// on them stays readable over whatever is behind.
  final Color sheetFill;

  /// A veil that sits over art: black on Midnight, near-black ink on Linen.
  Color get scrim => isLight ? const Color(0xFF1A1918) : Colors.black;

  /// A faint line or fill made from the ink.
  Color tint(double opacity) => ink.withOpacity(opacity);

  @override
  KuroColors copyWith({
    bool? isLight,
    Color? background,
    Color? surface,
    Color? card,
    Color? pill,
    Color? glassFill,
    Color? glassRim,
    Color? ink,
    Color? inkSecondary,
    Color? inkMuted,
    Color? divider,
    Color? accent,
    Color? onAccent,
    Color? danger,
    Color? sheetFill,
  }) =>
      KuroColors(
        isLight: isLight ?? this.isLight,
        background: background ?? this.background,
        surface: surface ?? this.surface,
        card: card ?? this.card,
        pill: pill ?? this.pill,
        glassFill: glassFill ?? this.glassFill,
        glassRim: glassRim ?? this.glassRim,
        ink: ink ?? this.ink,
        inkSecondary: inkSecondary ?? this.inkSecondary,
        inkMuted: inkMuted ?? this.inkMuted,
        divider: divider ?? this.divider,
        accent: accent ?? this.accent,
        onAccent: onAccent ?? this.onAccent,
        danger: danger ?? this.danger,
        sheetFill: sheetFill ?? this.sheetFill,
      );

  @override
  KuroColors lerp(ThemeExtension<KuroColors>? other, double t) {
    if (other is! KuroColors) return this;
    Color l(Color a, Color b) => Color.lerp(a, b, t)!;
    return KuroColors(
      isLight: t < 0.5 ? isLight : other.isLight,
      background: l(background, other.background),
      surface: l(surface, other.surface),
      card: l(card, other.card),
      pill: l(pill, other.pill),
      glassFill: l(glassFill, other.glassFill),
      glassRim: l(glassRim, other.glassRim),
      ink: l(ink, other.ink),
      inkSecondary: l(inkSecondary, other.inkSecondary),
      inkMuted: l(inkMuted, other.inkMuted),
      divider: l(divider, other.divider),
      accent: l(accent, other.accent),
      onAccent: l(onAccent, other.onAccent),
      danger: l(danger, other.danger),
      sheetFill: l(sheetFill, other.sheetFill),
    );
  }
}

extension KuroColorsContext on BuildContext {
  /// The colours of the current look; falls back to Midnight outside the app theme.
  KuroColors get kuro =>
      Theme.of(this).extension<KuroColors>() ??
      const KuroColors(
        isLight: false,
        background: Color(0xFF000000),
        surface: Color(0xFF0C0C0E),
        card: Color(0xFF161618),
        pill: Color(0xFF222226),
        glassFill: Color(0x35141728),
        glassRim: Color(0x28FFFFFF),
        ink: Color(0xFFFFFFFF),
        inkSecondary: Color(0xFF8E8E93),
        inkMuted: Color(0xFF636366),
        divider: Color(0xFF1C1C1E),
        accent: Color(0xFF6AF688),
        onAccent: Color(0xFF08080C),
        danger: Color(0xFFFF6B6B),
        sheetFill: Color(0xE6101114),
      );
}
