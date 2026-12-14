import 'dart:math' as math;

import 'package:flutter/material.dart';

/// A few sound waves in white, different for each [seed]: art for tiles that
/// have no picture of their own.
class WaveArt extends StatelessWidget {
  const WaveArt({super.key, required this.seed, this.lines = 4});

  final int seed;
  final int lines;

  @override
  Widget build(BuildContext context) => CustomPaint(painter: WavePainter(seed: seed, lines: lines));
}

class WavePainter extends CustomPainter {
  const WavePainter({required this.seed, this.lines = 4});

  final int seed;
  final int lines;

  @override
  void paint(Canvas canvas, Size size) {
    final random = math.Random(seed);
    for (var line = 0; line < lines; line++) {
      final amplitude = 6 + random.nextDouble() * 12;
      final frequency = 1.2 + random.nextDouble() * 2.2;
      final phase = random.nextDouble() * math.pi * 2;
      final y0 = size.height * (0.2 + line * (0.6 / math.max(1, lines - 1)));
      final path = Path();
      for (var x = 0.0; x <= size.width; x += 2) {
        final fade = math.sin(math.pi * x / size.width);
        final y = y0 + math.sin(x / size.width * math.pi * 2 * frequency + phase) * amplitude * fade;
        x == 0 ? path.moveTo(x, y) : path.lineTo(x, y);
      }
      canvas.drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.6
          ..strokeCap = StrokeCap.round
          ..color = Colors.white.withOpacity(0.10 + line * 0.06),
      );
    }
  }

  @override
  bool shouldRepaint(WavePainter old) => old.seed != seed || old.lines != lines;
}
