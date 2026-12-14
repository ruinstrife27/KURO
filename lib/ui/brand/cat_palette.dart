import 'package:flutter/material.dart';

/// The colours of the About-sheet cat: a black cat with green eyes.
///
/// This is a deliberate exception to "no hard-coded colours": the cat is a
/// small piece of art that paints its own body, like a theme preview card, and
/// it has to stay a black cat in both looks. On Midnight (a black page) a thin
/// pale rim keeps its outline visible; on Linen the body is simply black.
@immutable
class CatPalette {
  const CatPalette({
    required this.fur,
    required this.furLift,
    required this.rim,
    required this.rimWidth,
    required this.whisker,
    required this.iris,
    required this.pupil,
    required this.nose,
    required this.mouthInside,
    required this.heart,
    required this.laser,
    required this.feather,
    required this.toyMouse,
    required this.box,
    required this.boxShade,
    required this.fish,
  });

  /// The body.
  final Color fur;

  /// A lighter grey of the same fur: belly, inner ears, mouth lines.
  final Color furLift;

  /// The outline. Pale on Midnight so a black cat shows on a black page, the
  /// same as the fur on Linen.
  final Color rim;
  final double rimWidth;

  /// Whiskers reach over the page, so they take the rim's tone.
  final Color whisker;

  /// The green of the eyes, and the slit in them.
  final Color iris;
  final Color pupil;

  final Color nose;
  final Color mouthInside;

  /// Hearts and cheeks.
  final Color heart;

  /// The toys: a red laser dot, a feather, a grey toy mouse, a cardboard box
  /// and a fish treat. Art too, the same in spirit in both looks.
  final Color laser;
  final Color feather;
  final Color toyMouse;
  final Color box;
  final Color boxShade;
  final Color fish;

  static const Color _black = Color(0xFF0A0A0B);
  static const Color _green = Color(0xFF53D26A);

  static const CatPalette linen = CatPalette(
    fur: _black,
    furLift: Color(0xFF47474D),
    rim: _black,
    rimWidth: 1.2,
    whisker: Color(0xFF3B3B40),
    iris: _green,
    pupil: Color(0xFF020202),
    nose: Color(0xFF8E6C77),
    mouthInside: Color(0xFFB4546A),
    heart: Color(0xFFE5547A),
    laser: Color(0xFFE53935),
    feather: Color(0xFF8C7BB8),
    toyMouse: Color(0xFF8A8A93),
    box: Color(0xFFC9A46E),
    boxShade: Color(0xFFA9844F),
    fish: Color(0xFF6F8FA8),
  );

  static const CatPalette midnight = CatPalette(
    fur: _black,
    furLift: Color(0xFF3A3A40),
    rim: Color(0xFFC9CAD2),
    rimWidth: 1.5,
    whisker: Color(0xFFB4B5BD),
    iris: _green,
    pupil: Color(0xFF020202),
    nose: Color(0xFF9A7883),
    mouthInside: Color(0xFFB4546A),
    heart: Color(0xFFFF6F91),
    laser: Color(0xFFFF3B30),
    feather: Color(0xFFB3A3E0),
    toyMouse: Color(0xFF9C9CA6),
    box: Color(0xFFB58F5A),
    boxShade: Color(0xFF8F6E40),
    fish: Color(0xFF8FB0C9),
  );

  static CatPalette forLook({required bool isLight}) =>
      isLight ? linen : midnight;
}
