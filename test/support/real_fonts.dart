import 'dart:io';

import 'package:flutter/services.dart';

/// Loads the fonts the app really draws with (Roboto and the Material icons,
/// both shipped with the Flutter SDK) so widget tests measure text the way a
/// phone does. Without this the test font is much wider and reports overflows
/// that never happen on a device.
///
/// Returns false when the SDK fonts cannot be found; callers then fall back to
/// the test font.
Future<bool> loadRealFonts() async {
  final root = Platform.environment['FLUTTER_ROOT'] ?? _guessRoot();
  if (root == null) return false;
  final dir = Directory('$root/bin/cache/artifacts/material_fonts');
  if (!dir.existsSync()) return false;

  Future<void> load(String family, List<String> files) async {
    final loader = FontLoader(family);
    for (final name in files) {
      final file = File('${dir.path}/$name');
      if (file.existsSync()) {
        loader.addFont(Future.value(ByteData.sublistView(file.readAsBytesSync())));
      }
    }
    await loader.load();
  }

  await load('Roboto', [
    'roboto-regular.ttf',
    'roboto-medium.ttf',
    'roboto-bold.ttf',
    'roboto-black.ttf',
    'roboto-light.ttf',
    'roboto-thin.ttf',
  ]);
  await load('MaterialIcons', ['materialicons-regular.otf']);
  return true;
}

String? _guessRoot() {
  // flutter_tester lives in <root>/bin/cache/artifacts/engine/<platform>/.
  var dir = File(Platform.resolvedExecutable).parent;
  for (var i = 0; i < 8; i++) {
    if (Directory('${dir.path}/bin/cache').existsSync()) return dir.path;
    dir = dir.parent;
  }
  return null;
}
