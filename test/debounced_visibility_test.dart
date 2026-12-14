import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kuro_music/ui/home/debounced_visibility.dart';

Widget _host(bool visible) => MaterialApp(
      home: Scaffold(
        body: DebouncedVisibility(
          visible: visible,
          showDelay: const Duration(milliseconds: 600),
          duration: const Duration(milliseconds: 300),
          child: const SizedBox(key: Key('card'), width: 100, height: 100),
        ),
      ),
    );

double _height(WidgetTester tester) => tester.getSize(find.byType(DebouncedVisibility)).height;

void main() {
  testWidgets('starts visible at once, without a delay', (tester) async {
    await tester.pumpWidget(_host(true));
    expect(find.byKey(const Key('card')), findsOneWidget);
    expect(_height(tester), 100);
  });

  testWidgets('starts hidden and builds nothing', (tester) async {
    await tester.pumpWidget(_host(false));
    expect(find.byKey(const Key('card')), findsNothing);
    expect(_height(tester), 0);
  });

  testWidgets('hides smoothly: shrinks over time instead of vanishing', (tester) async {
    await tester.pumpWidget(_host(true));
    await tester.pumpWidget(_host(false));

    await tester.pump(const Duration(milliseconds: 100));
    final mid = _height(tester);
    expect(mid, inExclusiveRange(0, 100));

    await tester.pump(const Duration(milliseconds: 400));
    expect(_height(tester), 0);
    expect(find.byKey(const Key('card')), findsNothing);
  });

  testWidgets('comes back only after the delay', (tester) async {
    await tester.pumpWidget(_host(true));
    await tester.pumpWidget(_host(false));
    await tester.pump(const Duration(milliseconds: 500));

    await tester.pumpWidget(_host(true));
    await tester.pump(const Duration(milliseconds: 500));
    expect(_height(tester), 0, reason: 'still inside the 600 ms delay');

    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump(const Duration(milliseconds: 400));
    expect(_height(tester), 100);
  });

  testWidgets('a short pause does not flicker the card back', (tester) async {
    await tester.pumpWidget(_host(true));
    await tester.pumpWidget(_host(false));
    await tester.pump(const Duration(milliseconds: 500));

    // Paused for 300 ms, then playing again: the pending return is cancelled.
    await tester.pumpWidget(_host(true));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpWidget(_host(false));
    await tester.pump(const Duration(seconds: 2));
    expect(_height(tester), 0);
    expect(find.byKey(const Key('card')), findsNothing);
  });

  testWidgets('comes in two beats: the room opens first, then the card rises into it', (tester) async {
    await tester.pumpWidget(_host(false));
    await tester.pumpWidget(_host(true));
    await tester.pump(const Duration(milliseconds: 600)); // the delay
    await tester.pump(const Duration(milliseconds: 1)); // the timer fires
    await tester.pump(const Duration(milliseconds: 60)); // 20% of 300 ms

    final early = _height(tester);
    expect(early, greaterThan(0), reason: 'the room has started to open');
    final opacity = tester.widget<Opacity>(find.descendant(of: find.byType(DebouncedVisibility), matching: find.byType(Opacity)));
    expect(opacity.opacity, lessThan(0.15), reason: 'the card has barely appeared');
    final offset = tester.getTopLeft(find.byKey(const Key('card'))).dy;
    expect(offset, greaterThan(0), reason: 'and sits lower than its place');

    await tester.pump(const Duration(milliseconds: 400));
    expect(_height(tester), 100);
    expect(tester.getTopLeft(find.byKey(const Key('card'))).dy, closeTo(0, 0.5));
  });

  testWidgets('leaving is quicker than arriving', (tester) async {
    await tester.pumpWidget(_host(true));
    await tester.pumpWidget(_host(false));
    await tester.pump(const Duration(milliseconds: 185)); // 60% of 300 ms and a frame
    expect(_height(tester), 0);
  });

  test('the defaults are slow enough to be seen', () {
    const v = DebouncedVisibility(visible: true, child: SizedBox());
    expect(v.duration, greaterThanOrEqualTo(const Duration(milliseconds: 800)));
    expect(v.showDelay, greaterThanOrEqualTo(const Duration(milliseconds: 800)));
  });
}
