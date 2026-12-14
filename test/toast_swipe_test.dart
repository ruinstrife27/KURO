// A toast closes when it is swiped away, and waits while a finger is on it.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kuro_music/ui/widgets/liquid_glass_toast.dart';

Future<void> _show(WidgetTester tester, {Duration? stay}) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () => LiquidGlassToast.show(
              context,
              message: 'Added to queue',
              duration: stay ?? const Duration(seconds: 3),
            ),
            child: const Text('show'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('show'));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 500));
}

void main() {
  testWidgets('swiping up closes it', (tester) async {
    await _show(tester);
    expect(find.text('Added to queue'), findsOneWidget);
    await tester.drag(find.text('Added to queue'), const Offset(0, -80));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('Added to queue'), findsNothing);
  });

  testWidgets('swiping sideways closes it', (tester) async {
    await _show(tester);
    await tester.drag(find.text('Added to queue'), const Offset(200, 0));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('Added to queue'), findsNothing);
  });

  testWidgets('a short drag springs back and it stays', (tester) async {
    await _show(tester);
    await tester.drag(find.text('Added to queue'), const Offset(0, -10));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('Added to queue'), findsOneWidget);
    // It still leaves by itself afterwards.
    await tester.pump(const Duration(seconds: 4));
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('Added to queue'), findsNothing);
  });

  testWidgets('it waits while a finger holds it', (tester) async {
    await _show(tester, stay: const Duration(seconds: 1));
    final gesture = await tester.startGesture(
      tester.getCenter(find.text('Added to queue')),
    );
    await gesture.moveBy(const Offset(0, -5));
    await tester.pump(const Duration(seconds: 3));
    expect(find.text('Added to queue'), findsOneWidget);
    await gesture.up();
    await tester.pump(const Duration(seconds: 2));
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('Added to queue'), findsNothing);
  });
}
