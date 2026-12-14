import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/painting.dart';

/// Turns a cover into the soft colour field behind the player page.
///
/// The cover is averaged into a small grid of colours. The grid is turned
/// upside down so its first row is the cover's bottom edge: the field then
/// continues from the cover's lower edge and fades away downward. The rows
/// below the first are shifted sideways by an amount taken from the song, so
/// the same song always looks the same but two songs seldom do. Every colour is
/// lifted a little, the grid is spread to a small texture with smooth
/// interpolation, and blurred. The page draws that texture scaled up.
///
/// Everything here is plain numbers (RGBA bytes in, RGBA bytes out), so it can
/// run off the UI thread and be tested without an image.
abstract final class ArtworkMesh {
  /// The grid of averaged colours is [grid] by [grid].
  static const int grid = 6;

  /// The texture that comes out is [texture] by [texture] pixels.
  static const int texture = 32;

  /// The width the cover is decoded to before averaging.
  static const int sampleSide = 120;

  /// Colours are made this much more vivid.
  static const double vibrance = 1.12;

  /// No colour is darker than this lightness, so the field never turns to a hole.
  static const double lightnessFloor = 0.045;

  /// Passes of the 3 by 3 blur over the texture.
  static const int blurPasses = 3;

  /// Shown until a cover has been read.
  static const Color fallback = Color(0xFF121212);

  /// A number taken from [text] that does not change between runs.
  static int seedFor(String text) {
    var hash = 0x811C9DC5;
    for (final unit in text.codeUnits) {
      hash = ((hash ^ unit) * 0x01000193) & 0x7FFFFFFF;
    }
    return hash;
  }

  /// The texture for a cover of [width] by [height] pixels given as RGBA bytes.
  /// Returns [texture] * [texture] * 4 bytes, fully opaque.
  static Uint8List build(Uint8List rgba, int width, int height, int seed) {
    assert(rgba.length >= width * height * 4);
    final cells = _average(rgba, width, height);
    final turned = _turn(cells, seed);
    for (final row in turned) {
      for (var c = 0; c < grid; c++) {
        row[c] = _lift(row[c]);
      }
    }
    final field = _spread(turned);
    for (var pass = 0; pass < blurPasses; pass++) {
      _blur(field);
    }
    final out = Uint8List(texture * texture * 4);
    for (var i = 0; i < texture * texture; i++) {
      out[i * 4] = field[i * 3].round().clamp(0, 255);
      out[i * 4 + 1] = field[i * 3 + 1].round().clamp(0, 255);
      out[i * 4 + 2] = field[i * 3 + 2].round().clamp(0, 255);
      out[i * 4 + 3] = 255;
    }
    return out;
  }

  /// The mean colour of each cell, row 0 at the top of the cover. Each colour is
  /// three numbers 0..255.
  static List<List<List<double>>> _average(
    Uint8List rgba,
    int width,
    int height,
  ) {
    final sums = List.generate(
      grid,
      (_) => List.generate(grid, (_) => <double>[0, 0, 0, 0]),
    );
    for (var y = 0; y < height; y++) {
      final row = math.min(grid - 1, y * grid ~/ height);
      for (var x = 0; x < width; x++) {
        final column = math.min(grid - 1, x * grid ~/ width);
        final i = (y * width + x) * 4;
        final cell = sums[row][column];
        cell[0] += rgba[i];
        cell[1] += rgba[i + 1];
        cell[2] += rgba[i + 2];
        cell[3] += 1;
      }
    }
    return [
      for (final row in sums)
        [
          for (final cell in row)
            cell[3] == 0
                ? <double>[18, 18, 18]
                : <double>[
                    cell[0] / cell[3],
                    cell[1] / cell[3],
                    cell[2] / cell[3],
                  ],
        ],
    ];
  }

  /// Upside down, then each row below the first shifted sideways (and perhaps
  /// mirrored) by amounts taken from [seed].
  static List<List<List<double>>> _turn(
    List<List<List<double>>> cells,
    int seed,
  ) {
    final flipped = cells.reversed.toList();
    final out = <List<List<double>>>[
      flipped.first.map((c) => [...c]).toList(),
    ];
    for (var r = 1; r < grid; r++) {
      final shift = ((seed >> (r * 4)) & 0xF) % grid;
      final mirror = ((seed >> (24 + r)) & 1) == 1;
      final source = mirror ? flipped[r].reversed.toList() : flipped[r];
      out.add([
        for (var c = 0; c < grid; c++) [...source[(c + shift) % grid]],
      ]);
    }
    return out;
  }

  static List<double> _lift(List<double> rgb) {
    final hsl = HSLColor.fromColor(
      Color.fromARGB(255, rgb[0].round(), rgb[1].round(), rgb[2].round()),
    );
    final lifted = hsl
        .withSaturation((hsl.saturation * vibrance).clamp(0.0, 1.0))
        .withLightness(math.max(hsl.lightness, lightnessFloor))
        .toColor();
    return [
      lifted.red.toDouble(),
      lifted.green.toDouble(),
      lifted.blue.toDouble(),
    ];
  }

  static double _smooth(double t) => t * t * (3 - 2 * t);

  /// Spreads the grid over the texture, blending neighbours with a smooth step.
  /// The result is [texture] * [texture] * 3 numbers.
  static List<double> _spread(List<List<List<double>>> colors) {
    final out = List<double>.filled(texture * texture * 3, 0);
    for (var y = 0; y < texture; y++) {
      final v = y / (texture - 1) * (grid - 1);
      final r0 = math.min(v.floor(), grid - 2);
      final fy = _smooth(v - r0);
      for (var x = 0; x < texture; x++) {
        final u = x / (texture - 1) * (grid - 1);
        final c0 = math.min(u.floor(), grid - 2);
        final fx = _smooth(u - c0);
        for (var k = 0; k < 3; k++) {
          final top = colors[r0][c0][k] * (1 - fx) + colors[r0][c0 + 1][k] * fx;
          final bottom =
              colors[r0 + 1][c0][k] * (1 - fx) + colors[r0 + 1][c0 + 1][k] * fx;
          out[(y * texture + x) * 3 + k] = top * (1 - fy) + bottom * fy;
        }
      }
    }
    return out;
  }

  /// One pass of a 3 by 3 box blur, in place; edges use the pixels that exist.
  static void _blur(List<double> field) {
    final copy = List<double>.of(field);
    for (var y = 0; y < texture; y++) {
      for (var x = 0; x < texture; x++) {
        for (var k = 0; k < 3; k++) {
          var sum = 0.0;
          var count = 0;
          for (var dy = -1; dy <= 1; dy++) {
            for (var dx = -1; dx <= 1; dx++) {
              final yy = y + dy;
              final xx = x + dx;
              if (yy < 0 || yy >= texture || xx < 0 || xx >= texture) continue;
              sum += copy[(yy * texture + xx) * 3 + k];
              count++;
            }
          }
          field[(y * texture + x) * 3 + k] = sum / count;
        }
      }
    }
  }
}
