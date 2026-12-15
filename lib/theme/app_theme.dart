import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';

import 'kuro_colors.dart';

class AppTheme {
  // KURO Midnight (Pure Black Dark Theme)
  static const Color midnightBackground = Color(0xFF000000);
  static const Color midnightSurface = Color(0xFF0C0C0E);
  static const Color midnightCardSurface = Color(0xFF161618);
  static const Color midnightPillSurface = Color(0xFF222226);
  static const Color midnightGlassFill = Color(0x35141728);
  static const Color midnightGlassRim = Color(0x28FFFFFF);

  // KURO Linen (clean light gray, neutral: no warm or cool cast)
  static const Color linenBackground = Color(0xFFF5F5F6);
  static const Color linenSurface = Color(0xFFECECEE);
  static const Color linenCardSurface = Color(0xFFE4E4E7);
  static const Color linenPillSurface = Color(0xFFDADADE);
  static const Color linenGlassFill = Color(0xB8FFFFFF);
  static const Color linenGlassRim = Color(0x60FFFFFF);

  // The default accent: white on Midnight, graphite on Linen, so a fresh
  // install is white and gray with no colour at all.
  static const Color kuroMono = Color(0xFFEDEDEF);
  static const Color kuroMonoLight = Color(0xFFFFFFFF);
  static const Color kuroMonoDeep = Color(0xFF2B2B2F);
  static const Color kuroMonoDeepLight = Color(0xFF45454B);

  // Brand accent (still selectable)
  static const Color kuroMint = Color(0xFF6AF688); // KURO default accent
  static const Color kuroMintLight = Color(0xFF9CFAB2);
  // Mint is too pale to read on ivory; Linen uses this deeper one instead.
  static const Color kuroMintDeep = Color(0xFF1C9E55);
  static const Color kuroMintDeepLight = Color(0xFF34B56B);
  static const Color neonLime = Color(
    0xFFA3E635,
  ); // earlier default, still selectable
  static const Color neonLimeLight = Color(0xFFBEF264);
  static const Color terracotta = Color(0xFFC85A4E); // KURO Linen Accent
  static const Color terracottaLight = Color(0xFFE07A6F);

  // Backward compatibility aliases
  static const Color background = midnightBackground;
  static const Color surface = midnightSurface;
  static const Color cardSurface = midnightCardSurface;
  static const Color pillSurface = midnightPillSurface;
  static const Color primary = kuroMono;
  static const Color primaryLight = kuroMonoLight;
  static const Color secondary = Color(0xFF38BDF8);

  // Typography Colors (Dark Mode - KURO Midnight)
  static const Color textPrimary = Color(0xFFFFFFFF);
  static const Color textSecondary = Color(0xFF8E8E93);
  static const Color textMuted = Color(0xFF636366);
  static const Color divider = Color(0xFF1C1C1E);

  // Typography Colors (Light Mode - KURO Linen)
  static const Color lightTextPrimary = Color(0xFF1A1A1C);
  static const Color lightTextSecondary = Color(0xFF66666B);
  static const Color lightTextMuted = Color(0xFF86868B);
  static const Color lightDivider = Color(0xFFE0E0E3);

  // Genre Colors (Browse Grid in Search & Home)
  static const Color genreTrending = Color(0xFFF97316); // Orange Flame
  static const Color genreEdm = Color(0xFF0EA5E9); // Cyan Waveform
  static const Color genrePhonk = Color(0xFF94A3B8); // Silver Car
  static const Color genreLofi = Color(0xFFA855F7); // Purple Cloud
  static const Color genreChill = Color(0xFF10B981); // Emerald Leaf
  static const Color genreRock = Color(0xFFF43F5E); // Coral Guitar
  static const Color genreAnime = Color(0xFFEC4899); // Pink Cat
  static const Color genreInstrumental = Color(0xFFF59E0B); // Amber Piano

  // WCAG AA Luminance clamping for Linen light mode
  static Color ensureReadableAccent(Color accent, bool isLight) {
    if (!isLight) return accent;
    if (accent == kuroMono) return kuroMonoDeep;
    if (accent == kuroMonoLight) return kuroMonoDeepLight;
    if (accent == kuroMint) return kuroMintDeep;
    if (accent == kuroMintLight) return kuroMintDeepLight;
    // If the accent is too light on the Linen gray, darken it so contrast >= 3.0:1
    final lum = accent.computeLuminance();
    if (lum > 0.45) {
      final hsl = HSLColor.fromColor(accent);
      return hsl
          .withLightness((hsl.lightness * 0.65).clamp(0.25, 0.50))
          .toColor();
    }
    return accent;
  }

  static ThemeData get darkTheme => createTheme(
    background: midnightBackground,
    surface: midnightSurface,
    cardSurface: midnightCardSurface,
    primary: kuroMint,
    primaryLight: kuroMintLight,
    isLight: false,
  );

  static ThemeData get lightTheme => createTheme(
    background: linenBackground,
    surface: linenSurface,
    cardSurface: linenCardSurface,
    primary: kuroMint,
    primaryLight: kuroMintLight,
    isLight: true,
  );

  /// System status & navigation bar style matching Midnight (light icons) or
  /// Linen (dark icons).
  static SystemUiOverlayStyle overlayStyleFor({
    required bool isLight,
    required Color surface,
  }) => SystemUiOverlayStyle(
    statusBarColor: Colors.transparent,
    statusBarIconBrightness: isLight ? Brightness.dark : Brightness.light,
    statusBarBrightness: isLight ? Brightness.light : Brightness.dark,
    systemNavigationBarColor: surface,
    systemNavigationBarIconBrightness:
        isLight ? Brightness.dark : Brightness.light,
  );

  static ThemeData createTheme({
    required Color background,
    required Color surface,
    required Color cardSurface,
    required Color primary,
    required Color primaryLight,
    bool isLight = false,
    String fontFamily = 'Default',
  }) {
    final effectivePrimary = ensureReadableAccent(primary, isLight);
    final effectivePrimaryLight = ensureReadableAccent(primaryLight, isLight);
    final effectiveTextPrimary = isLight ? lightTextPrimary : textPrimary;
    final effectiveTextSecondary = isLight ? lightTextSecondary : textSecondary;
    final effectiveTextMuted = isLight ? lightTextMuted : textMuted;
    final effectiveDivider = isLight ? lightDivider : divider;
    final onAccent = effectivePrimary.computeLuminance() > 0.4
        ? const Color(0xFF08080C)
        : Colors.white;
    final glassFill = isLight ? linenGlassFill : midnightGlassFill;
    final rim = isLight
        ? Colors.black.withOpacity(0.08)
        : Colors.white.withOpacity(0.12);
    final sheet = isLight ? const Color(0xF5FFFFFF) : const Color(0xF2141418);

    final baseTextTheme = TextTheme(
      bodyLarge: TextStyle(color: effectiveTextPrimary),
      bodyMedium: TextStyle(color: effectiveTextSecondary),
      bodySmall: TextStyle(color: effectiveTextMuted),
    );

    final styledTextTheme = _applyFont(baseTextTheme, fontFamily);
    TextStyle f(TextStyle style) => _fontStyle(fontFamily, style);

    return ThemeData(
      useMaterial3: true,
      // Screens slide in as on iOS everywhere, with the edge swipe to go back.
      pageTransitionsTheme: const PageTransitionsTheme(
        builders: {
          TargetPlatform.android: CupertinoPageTransitionsBuilder(),
          TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
          TargetPlatform.fuchsia: CupertinoPageTransitionsBuilder(),
          TargetPlatform.linux: CupertinoPageTransitionsBuilder(),
          TargetPlatform.macOS: CupertinoPageTransitionsBuilder(),
          TargetPlatform.windows: CupertinoPageTransitionsBuilder(),
        },
      ),
      extensions: [
        KuroColors(
          isLight: isLight,
          background: background,
          surface: surface,
          card: cardSurface,
          pill: isLight ? linenPillSurface : midnightPillSurface,
          glassFill: isLight ? linenGlassFill : midnightGlassFill,
          glassRim: isLight ? linenGlassRim : midnightGlassRim,
          ink: effectiveTextPrimary,
          inkSecondary: effectiveTextSecondary,
          inkMuted: effectiveTextMuted,
          divider: effectiveDivider,
          accent: effectivePrimary,
          onAccent: onAccent,
          danger: isLight ? const Color(0xFFC9372C) : const Color(0xFFFF6B6B),
          sheetFill: isLight
              ? const Color(0xEBFFFFFF)
              : const Color(0xE6101114),
        ),
      ],
      brightness: isLight ? Brightness.light : Brightness.dark,
      scaffoldBackgroundColor: background,
      primaryColor: effectivePrimary,
      dividerColor: effectiveDivider,
      textTheme: styledTextTheme,
      colorScheme: isLight
          ? ColorScheme.light(
              primary: effectivePrimary,
              secondary: effectivePrimaryLight,
              surface: surface,
              onSurface: effectiveTextPrimary,
            )
          : ColorScheme.dark(
              primary: effectivePrimary,
              secondary: effectivePrimaryLight,
              surface: surface,
              onSurface: effectiveTextPrimary,
            ),
      appBarTheme: AppBarTheme(
        backgroundColor: Colors.transparent,
        elevation: 0,
        centerTitle: false,
        systemOverlayStyle: overlayStyleFor(isLight: isLight, surface: surface),
        titleTextStyle: f(
          TextStyle(
            color: effectiveTextPrimary,
            fontSize: 22,
            fontWeight: FontWeight.w800,
            letterSpacing: -0.5,
          ),
        ),
        iconTheme: IconThemeData(color: effectiveTextPrimary),
      ),
      bottomNavigationBarTheme: BottomNavigationBarThemeData(
        backgroundColor: surface,
        selectedItemColor: effectivePrimary,
        unselectedItemColor: effectiveTextMuted,
        type: BottomNavigationBarType.fixed,
        elevation: 0,
        showUnselectedLabels: true,
      ),
      cardTheme: CardThemeData(
        color: cardSurface,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: isLight
              ? BorderSide(color: Colors.black.withOpacity(0.06), width: 0.5)
              : BorderSide(color: Colors.white.withOpacity(0.08), width: 0.5),
        ),
      ),
      sliderTheme: SliderThemeData(
        activeTrackColor: effectivePrimary,
        inactiveTrackColor: isLight
            ? Colors.black.withOpacity(0.10)
            : Colors.white.withOpacity(0.15),
        thumbColor: isLight ? const Color(0xFF1A1918) : Colors.white,
        thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
        overlayColor: effectivePrimary.withOpacity(0.2),
        overlayShape: const RoundSliderOverlayShape(overlayRadius: 14),
        trackHeight: 3.5,
      ),
      // Material controls are dressed as glass here, once, so every page gets
      // the same buttons, dialogs, sheets, menus, chips and fields.
      filledButtonTheme: FilledButtonThemeData(
        style: _filledStyle(
          effectivePrimary,
          onAccent,
          f(const TextStyle(fontWeight: FontWeight.w800, letterSpacing: -0.1)),
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: _filledStyle(
          effectivePrimary,
          onAccent,
          f(const TextStyle(fontWeight: FontWeight.w800, letterSpacing: -0.1)),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: effectiveTextPrimary,
          backgroundColor: glassFill,
          side: BorderSide(color: rim),
          shape: const StadiumBorder(),
          minimumSize: const Size(48, 48),
          padding: const EdgeInsets.symmetric(horizontal: 22),
          textStyle: f(
            TextStyle(fontWeight: FontWeight.w700, letterSpacing: -0.1),
          ),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: effectivePrimary,
          shape: const StadiumBorder(),
          minimumSize: const Size(48, 48),
          textStyle: f(TextStyle(fontWeight: FontWeight.w700)),
        ),
      ),
      iconButtonTheme: IconButtonThemeData(
        style: IconButton.styleFrom(
          foregroundColor: effectiveTextPrimary,
          minimumSize: const Size(48, 48),
        ),
      ),
      iconTheme: IconThemeData(color: effectiveTextPrimary),
      dialogTheme: DialogThemeData(
        backgroundColor: sheet,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(28),
          side: BorderSide(color: rim),
        ),
        titleTextStyle: f(
          TextStyle(
            color: effectiveTextPrimary,
            fontSize: 19,
            fontWeight: FontWeight.w800,
            letterSpacing: -0.3,
          ),
        ),
        contentTextStyle: f(
          TextStyle(
            color: effectiveTextSecondary,
            fontSize: 14.5,
            height: 1.35,
          ),
        ),
      ),
      bottomSheetTheme: const BottomSheetThemeData(
        backgroundColor: Colors.transparent,
        modalBackgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: sheet,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: BorderSide(color: rim),
        ),
        textStyle: f(
          TextStyle(
            color: effectiveTextPrimary,
            fontSize: 14.5,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: glassFill,
        selectedColor: effectivePrimary.withOpacity(isLight ? 0.18 : 0.24),
        side: BorderSide(color: rim),
        shape: const StadiumBorder(),
        labelStyle: f(
          TextStyle(
            color: effectiveTextPrimary,
            fontWeight: FontWeight.w600,
            fontSize: 13,
          ),
        ),
        checkmarkColor: effectivePrimary,
        showCheckmark: false,
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected)
              ? onAccent
              : effectiveTextSecondary,
        ),
        trackColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected)
              ? effectivePrimary
              : effectiveTextPrimary.withOpacity(0.12),
        ),
        trackOutlineColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected) ? Colors.transparent : rim,
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: effectiveTextPrimary.withOpacity(isLight ? 0.05 : 0.07),
        hintStyle: f(TextStyle(color: effectiveTextMuted)),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 18,
          vertical: 14,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(24),
          borderSide: BorderSide.none,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(24),
          borderSide: BorderSide.none,
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(24),
          borderSide: BorderSide(color: effectivePrimary.withOpacity(0.6)),
        ),
      ),
      textSelectionTheme: TextSelectionThemeData(
        cursorColor: effectivePrimary,
        selectionHandleColor: effectivePrimary,
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: sheet,
        contentTextStyle: f(
          TextStyle(color: effectiveTextPrimary, fontWeight: FontWeight.w600),
        ),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: BorderSide(color: rim),
        ),
        elevation: 0,
      ),
      dividerTheme: DividerThemeData(
        color: effectiveDivider,
        thickness: 0.5,
        space: 1,
      ),
      listTileTheme: ListTileThemeData(
        iconColor: effectiveTextSecondary,
        textColor: effectiveTextPrimary,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: SegmentedButton.styleFrom(
          foregroundColor: effectiveTextSecondary,
          selectedForegroundColor: effectiveTextPrimary,
          selectedBackgroundColor: effectivePrimary.withOpacity(
            isLight ? 0.18 : 0.24,
          ),
          backgroundColor: glassFill,
          side: BorderSide(color: rim),
        ),
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(
        color: effectivePrimary,
      ),
    );
  }

  static ButtonStyle _filledStyle(
    Color accent,
    Color onAccent,
    TextStyle label,
  ) => FilledButton.styleFrom(
    backgroundColor: accent,
    foregroundColor: onAccent,
    elevation: 0,
    shape: const StadiumBorder(),
    minimumSize: const Size(48, 48),
    padding: const EdgeInsets.symmetric(horizontal: 24),
    textStyle: label,
  );

  /// A component's own text style in the font the listener chose. Component themes
  /// replace the text theme's style rather than merging with it, so without this
  /// their labels (buttons, app bar titles, dialogs, menus) would ignore the choice.
  static TextStyle _fontStyle(String font, TextStyle style) {
    try {
      switch (font) {
        case 'Inter':
          return GoogleFonts.inter(textStyle: style);
        case 'Outfit':
          return GoogleFonts.outfit(textStyle: style);
        case 'Plus Jakarta Sans':
          return GoogleFonts.plusJakartaSans(textStyle: style);
        case 'Space Grotesk':
          return GoogleFonts.spaceGrotesk(textStyle: style);
        default:
          return style;
      }
    } catch (_) {
      return style;
    }
  }

  static TextTheme _applyFont(TextTheme base, String font) {
    try {
      switch (font) {
        case 'Inter':
          return GoogleFonts.interTextTheme(base);
        case 'Outfit':
          return GoogleFonts.outfitTextTheme(base);
        case 'Plus Jakarta Sans':
          return GoogleFonts.plusJakartaSansTextTheme(base);
        case 'Space Grotesk':
          return GoogleFonts.spaceGroteskTextTheme(base);
        default:
          return base;
      }
    } catch (_) {
      return base;
    }
  }
}
