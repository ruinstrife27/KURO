// The crop page for the profile picture and banner: Save returns the framed
// picture, Close returns nothing, and a picture that cannot be opened says so.

import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kuro_music/theme/app_theme.dart';
import 'package:kuro_music/ui/profile/image_crop_screen.dart';

import 'support/test_png.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory dir;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('kuro_crop_test');
    addTearDown(() => dir.deleteSync(recursive: true));
  });

  Future<String> writePng(WidgetTester tester, int w, int h) async {
    final file = File('${dir.path}${Platform.pathSeparator}pick.png');
    await tester.runAsync(() async {
      await file.writeAsBytes(await makeTestPng(w, h));
    });
    return file.path;
  }

  /// Opens the crop page from a button and returns what it was closed with.
  Future<Future<Uint8List?>> open(
    WidgetTester tester,
    String path, {
    required double aspect,
    bool circle = false,
  }) async {
    late NavigatorState navigator;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.darkTheme,
        home: Builder(
          builder: (context) {
            navigator = Navigator.of(context);
            return const Scaffold(body: Text('home'));
          },
        ),
      ),
    );
    final result = cropPhoto(
      navigator,
      path,
      aspectRatio: aspect,
      circle: circle,
      title: 'Crop banner',
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    return result;
  }

  /// Waits for the picture to be read and shown, which takes real time.
  Future<void> untilReady(WidgetTester tester) async {
    for (var i = 0; i < 60; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump(const Duration(milliseconds: 50));
      final save = tester.widget<TextButton>(
        find.widgetWithText(TextButton, 'Save'),
      );
      if (save.onPressed != null) return;
    }
    fail('the crop page never became ready');
  }

  /// Taps Save and waits for the page to close with the picture. Cropping
  /// runs off the main thread, so this needs real time and frames both.
  Future<Uint8List?> saveAndWait(
    WidgetTester tester,
    Future<Uint8List?> result,
  ) async {
    Uint8List? bytes;
    var done = false;
    result.then((value) {
      bytes = value;
      done = true;
    });
    await tester.tap(find.widgetWithText(TextButton, 'Save'));
    for (var i = 0; i < 100 && !done; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(done, isTrue, reason: 'the page closed with a result');
    return bytes;
  }

  testWidgets(
    'shows its title and a disabled Save until the picture is shown',
    (tester) async {
      final path = await writePng(tester, 200, 100);
      final result = await open(tester, path, aspect: 2);
      expect(find.text('Crop banner'), findsOneWidget);
      expect(
        tester
            .widget<TextButton>(find.widgetWithText(TextButton, 'Save'))
            .onPressed,
        isNull,
      );
      await untilReady(tester);
      await tester.tap(find.byTooltip('Cancel'));
      await tester.pumpAndSettle();
      expect(await result, isNull);
    },
  );

  testWidgets('Save returns a picture with the shape of the frame', (
    tester,
  ) async {
    final path = await writePng(tester, 400, 400);
    final result = await open(tester, path, aspect: 2);
    await untilReady(tester);

    final bytes = await saveAndWait(tester, result);

    expect(bytes, isNotNull);
    expect(bytes, isNotEmpty);
    late ui.Image decoded;
    await tester.runAsync(() async {
      final codec = await ui.instantiateImageCodec(bytes!);
      decoded = (await codec.getNextFrame()).image;
    });
    expect(decoded.width / decoded.height, closeTo(2, 0.05));
    expect(decoded.width, lessThanOrEqualTo(400));
  });

  testWidgets('a round frame still keeps the square around it', (tester) async {
    final path = await writePng(tester, 300, 200);
    final result = await open(tester, path, aspect: 1, circle: true);
    await untilReady(tester);

    final bytes = await saveAndWait(tester, result);

    late ui.Image decoded;
    await tester.runAsync(() async {
      final codec = await ui.instantiateImageCodec(bytes!);
      decoded = (await codec.getNextFrame()).image;
    });
    expect(decoded.width, decoded.height);
  });

  testWidgets('a picture that cannot be opened says so and can be closed', (
    tester,
  ) async {
    final result = await open(
      tester,
      '${dir.path}${Platform.pathSeparator}missing.jpg',
      aspect: 1,
    );
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 100)),
    );
    await tester.pump();
    expect(find.text('This photo could not be opened'), findsOneWidget);
    expect(
      tester
          .widget<TextButton>(find.widgetWithText(TextButton, 'Save'))
          .onPressed,
      isNull,
    );
    await tester.tap(find.byTooltip('Cancel'));
    await tester.pumpAndSettle();
    expect(await result, isNull);
  });
}
