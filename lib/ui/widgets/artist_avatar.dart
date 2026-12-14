import 'kuro_image.dart';
import 'package:flutter/material.dart';

/// A round artist portrait. While the image loads, or if it cannot, a tinted
/// disc with the artist's initial stands in, so a row never shows holes.
class ArtistAvatar extends StatelessWidget {
  const ArtistAvatar({super.key, required this.name, required this.size, this.imageUrl});

  final String name;
  final double size;
  final String? imageUrl;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isLight = theme.brightness == Brightness.light;
    final fallback = _Initial(name: name, size: size, tint: theme.colorScheme.primary, isLight: isLight);
    final url = imageUrl;

    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(color: (isLight ? Colors.black : Colors.white).withOpacity(0.08), width: 0.5),
        boxShadow: [
          BoxShadow(color: Colors.black.withOpacity(isLight ? 0.08 : 0.35), blurRadius: 10, offset: const Offset(0, 4)),
        ],
      ),
      child: ClipOval(
        child: url == null || url.isEmpty
            ? fallback
            : KuroImage(
                url,
                width: size,
                height: size,
                fallback: fallback,
              ),
      ),
    );
  }
}

class _Initial extends StatelessWidget {
  const _Initial({required this.name, required this.size, required this.tint, required this.isLight});

  final String name;
  final double size;
  final Color tint;
  final bool isLight;

  static String _monogram(String raw) {
    final words = raw
        .trim()
        .split(RegExp(r'\s+'))
        .where((w) => w.isNotEmpty)
        .toList();
    if (words.isEmpty) return '?';
    final first = String.fromCharCode(words.first.runes.first).toUpperCase();
    if (words.length >= 2) {
      final second = String.fromCharCode(words[1].runes.first).toUpperCase();
      return '$first$second';
    }
    return first;
  }

  @override
  Widget build(BuildContext context) {
    final letters = _monogram(name);
    final seed = name.trim().toLowerCase().codeUnits.fold<int>(
      17,
      (acc, c) => (acc * 31 + c) & 0x7fffffff,
    );
    final hueA = (seed % 360).toDouble();
    final hueB = ((seed + 58) % 360).toDouble();
    final colorA = HSLColor.fromAHSL(1, hueA, 0.56, isLight ? 0.52 : 0.44).toColor();
    final colorB = HSLColor.fromAHSL(1, hueB, 0.64, isLight ? 0.40 : 0.28).toColor();

    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Color.lerp(tint, colorA, 0.65)!.withOpacity(isLight ? 0.50 : 0.72),
            colorB.withOpacity(isLight ? 0.35 : 0.85),
          ],
        ),
      ),
      child: Center(
        child: Container(
          width: size * 0.72,
          height: size * 0.72,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(
              color: (isLight ? Colors.black : Colors.white).withOpacity(0.18),
              width: 0.75,
            ),
          ),
          alignment: Alignment.center,
          child: Text(
            letters,
            maxLines: 1,
            style: TextStyle(
              fontSize: letters.length > 1 ? size * 0.32 : size * 0.38,
              fontWeight: FontWeight.w900,
              letterSpacing: -0.5,
              color: isLight ? Colors.black87 : Colors.white.withOpacity(0.92),
            ),
          ),
        ),
      ),
    );
  }
}
