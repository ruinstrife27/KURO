// The colour field of the player page asks again when a cover could not be read,
// so one slow song does not keep the last song's colours on the page.

import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kuro_music/theme/app_theme.dart';
import 'package:kuro_music/theme/artwork_mesh.dart';
import 'package:kuro_music/ui/player/player_backdrop.dart';

import 'player_look_test.dart' show cover;

Future<MeshTexture> _texture(WidgetTester tester, int red) async {
  late ui.Image image;
  await tester.runAsync(() async {
    final done = Completer<ui.Image>();
    ui.decodeImageFromPixels(
      ArtworkMesh.build(cover(30, 30, (x, y) => [red, 60, 60]), 30, 30, 2),
      ArtworkMesh.texture,
      ArtworkMesh.texture,
      ui.PixelFormat.rgba8888,
      done.complete,
    );
    image = await done.future;
  });
  return MeshTexture(image);
}

Set<MeshTexture> _painted(WidgetTester tester) => {
  for (final c in tester.widgetList<CustomPaint>(find.byType(CustomPaint)))
    if (c.painter.runtimeType.toString() == '_MeshPainter')
      (c.painter as dynamic).texture as MeshTexture,
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('a cover that could not be read is read again later', (
    tester,
  ) async {
    ArtworkMeshService.reset();
    ArtworkMeshService.attempts = 1;
    final seam = ValueNotifier<double>(100);
    Widget page(String url) => MaterialApp(
      theme: AppTheme.darkTheme,
      home: Scaffold(
        body: PlayerBackdrop(
          look: PlayerLook.cover,
          url: url,
          seam: seam,
          gradient: const [Color(0xFF223344), Color(0xFF0A0A10)],
        ),
      ),
    );

    final first = await _texture(tester, 200);
    final second = await _texture(tester, 30);
    ArtworkMeshService.remember('https://x.invalid/a', first);

    await tester.pumpWidget(page('https://x.invalid/a'));
    await tester.pump(const Duration(seconds: 1));
    expect(_painted(tester), {first});

    // The next song's cover cannot be read at first ...
    var asked = 0;
    ArtworkMeshService.readOverride = (url) async {
      asked++;
      return asked == 1 ? null : second;
    };
    await tester.pumpWidget(page('https://x.invalid/b'));
    await tester.pump(const Duration(seconds: 1));
    expect(asked, 1);
    expect(_painted(tester), {first}, reason: 'the old colours stay for now');

    // ... and is read again a moment later.
    await tester.pump(const Duration(seconds: 3));
    await tester.pump(const Duration(seconds: 2));
    expect(asked, 2);
    expect(_painted(tester), {
      second,
    }, reason: 'the colours follow the new cover');

    ArtworkMeshService.reset();
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('reading a cover finishes, so the page hears about it', (
    tester,
  ) async {
    ArtworkMeshService.reset();
    final texture = await _texture(tester, 90);
    ArtworkMeshService.readOverride = (url) async => texture;
    final loaded = await tester.runAsync(
      () => ArtworkMeshService.load(
        'https://x.invalid/c',
      ).timeout(const Duration(seconds: 2)),
    );
    expect(loaded, texture);
    // Asking again while nothing is cached reads again rather than hanging.
    ArtworkMeshService.reset();
    ArtworkMeshService.readOverride = (url) async => texture;
    final again = await tester.runAsync(
      () => ArtworkMeshService.load(
        'https://x.invalid/c',
      ).timeout(const Duration(seconds: 2)),
    );
    expect(again, texture);
    ArtworkMeshService.reset();
  });
}
