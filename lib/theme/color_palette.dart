import 'dart:io';

import 'package:flutter/material.dart';
import 'package:palette_generator/palette_generator.dart';

class DynamicPalette {
  static final Map<String, PaletteGenerator> _cache = {};

  static Future<PaletteColor?> getDominantColor(String imageUrl) async {
    if (imageUrl.isEmpty) return null;

    if (_cache.containsKey(imageUrl)) {
      return _cache[imageUrl]?.dominantColor ?? _cache[imageUrl]?.vibrantColor;
    }

    try {
      final palette = await PaletteGenerator.fromImageProvider(
        ResizeImage(NetworkImage(imageUrl), width: 96),
        maximumColorCount: 16,
      ).timeout(const Duration(seconds: 4));

      _cache[imageUrl] = palette;
      return palette.dominantColor ??
          palette.vibrantColor ??
          palette.mutedColor;
    } catch (_) {
      return null;
    }
  }

  /// The colour that tints a page from a picture kept on the phone, shaped like
  /// the first of [getGradientColors]; null when it cannot be read.
  static Future<Color?> tintOfFile(String path, {bool isLight = false}) async {
    try {
      final palette = await PaletteGenerator.fromImageProvider(
        ResizeImage(FileImage(File(path)), width: 96),
        maximumColorCount: 16,
      ).timeout(const Duration(seconds: 4));
      final base =
          (palette.dominantColor ?? palette.vibrantColor ?? palette.mutedColor)
              ?.color;
      if (base == null) return null;
      final hsl = HSLColor.fromColor(base);
      return isLight
          ? hsl.withLightness(0.92).withSaturation(0.18).toColor()
          : hsl.withLightness(0.18).withSaturation(0.4).toColor();
    } catch (_) {
      return null;
    }
  }

  static Future<List<Color>> getGradientColors(
    String imageUrl, {
    bool isLight = false,
  }) async {
    final defaultColors = isLight
        ? [const Color(0xFFECECEE), const Color(0xFFF5F5F6)]
        : [const Color(0xFF1E1E2C), const Color(0xFF0F0F14)];

    if (imageUrl.isEmpty) return defaultColors;

    try {
      final paletteColor = await getDominantColor(imageUrl);
      if (paletteColor != null) {
        final base = paletteColor.color;
        if (isLight) {
          final lightTint = HSLColor.fromColor(
            base,
          ).withLightness(0.92).withSaturation(0.18).toColor();
          final lightBg = const Color(0xFFF5F5F6);
          return [lightTint, lightBg];
        } else {
          final darkTint = HSLColor.fromColor(
            base,
          ).withLightness(0.18).withSaturation(0.4).toColor();
          final deepBackground = const Color(0xFF0D0D12);
          return [darkTint, deepBackground];
        }
      }
    } catch (_) {}

    return defaultColors;
  }
}
