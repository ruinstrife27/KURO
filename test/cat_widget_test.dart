// The cat on screen: swipes, taps and presses reach the brain, the haptics fire,
// every pose paints in both looks, and reduce-motion keeps the cat still.
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kuro_music/theme/app_theme.dart';
import 'package:kuro_music/ui/brand/cat_brain.dart';
import 'package:kuro_music/ui/brand/kuro_cat.dart';
import 'package:kuro_music/utils/haptics.dart';

void main() {
  tearDown(() => KuroHaptics.spy = null);

  Future<void> pumpCat(
    WidgetTester tester,
    CatBrain brain, {
    bool light = false,
    bool still = false,
    bool listening = false,
    ValueNotifier<Offset?>? pointer,
  }) async {
    tester.view.physicalSize = const Size(390, 400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: light ? AppTheme.lightTheme : AppTheme.darkTheme,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(disableAnimations: still),
          child: child!,
        ),
        home: Scaffold(
          body: Center(
            child: KuroCat(
              brain: brain,
              listening: listening,
              pointer: pointer,
            ),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 100));
  }

  testWidgets('a sideways swipe rolls the cat over, another rolls it back', (
    tester,
  ) async {
    final kinds = <HapticKind>[];
    KuroHaptics.spy = kinds.add;
    final brain = CatBrain();
    await pumpCat(tester, brain);

    await tester.drag(find.byType(KuroCat), const Offset(90, 0));
    await tester.pump(const Duration(milliseconds: 450));
    expect(brain.action, CatAction.rollOver);
    expect(kinds, [HapticKind.light]);

    await tester.pump(const Duration(milliseconds: 700));
    expect(brain.action, CatAction.belly);

    await tester.drag(find.byType(KuroCat), const Offset(-90, 0));
    await tester.pump(const Duration(milliseconds: 300));
    expect(brain.action, CatAction.rollBack);
    await tester.pump(const Duration(seconds: 1));
    expect(brain.action, CatAction.sit);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a short drag is not a swipe', (tester) async {
    final brain = CatBrain();
    await pumpCat(tester, brain);
    await tester.drag(find.byType(KuroCat), const Offset(12, 0));
    await tester.pump(const Duration(milliseconds: 300));
    expect(brain.action, isNot(CatAction.rollOver));
    expect(brain.onItsBack, isFalse);
  });

  testWidgets('rubbing the belly ticks, and four rubs make it swat', (
    tester,
  ) async {
    final kinds = <HapticKind>[];
    final brain = CatBrain();
    await pumpCat(tester, brain);
    await tester.drag(find.byType(KuroCat), const Offset(90, 0));
    await tester.pump(const Duration(seconds: 1));
    expect(brain.action, CatAction.belly);

    KuroHaptics.spy = kinds.add;
    await tester.tap(find.byType(KuroCat));
    await tester.pump(const Duration(milliseconds: 200));
    expect(brain.action, CatAction.kick);
    expect(kinds, [HapticKind.tick]);

    for (var i = 0; i < 3; i++) {
      await tester.tap(find.byType(KuroCat));
      await tester.pump(const Duration(milliseconds: 200));
    }
    expect(brain.action, CatAction.swat);
    expect(kinds.last, HapticKind.medium);
    await tester.pump(const Duration(seconds: 3));
    expect(brain.action, CatAction.sit);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a long press puts the cat to sleep, a tap wakes it', (
    tester,
  ) async {
    final brain = CatBrain();
    await pumpCat(tester, brain);
    await tester.longPress(find.byType(KuroCat));
    await tester.pump(const Duration(milliseconds: 1200));
    expect(brain.action, CatAction.sleep);

    await tester.pump(const Duration(seconds: 3)); // Zzz bubbles drift
    await tester.tap(find.byType(KuroCat));
    await tester.pump(const Duration(milliseconds: 200));
    expect(brain.action, CatAction.startle);
    await tester.pump(const Duration(seconds: 1));
    expect(brain.action, CatAction.sit);
    expect(tester.takeException(), isNull);
  });

  testWidgets('with music playing the cat sends up notes', (tester) async {
    final brain = CatBrain();
    await pumpCat(tester, brain, listening: true);
    var notes = 0;
    for (var i = 0; i < 40; i++) {
      await tester.pump(const Duration(milliseconds: 100));
      notes += brain
          .bubblesAt(Duration(milliseconds: 100 + 100 * (i + 1)))
          .where((b) => b.kind == CatBubbleKind.note)
          .length;
    }
    expect(brain.listening, isTrue);
    expect(notes, greaterThan(0));
    expect(tester.takeException(), isNull);
  });

  for (final light in [false, true]) {
    testWidgets(
      '${light ? 'Linen' : 'Midnight'}: every pose and bubble paints',
      (tester) async {
        final brain = CatBrain();
        await pumpCat(tester, brain, light: light);
        for (final action in CatAction.values) {
          brain.debugEnter(action, const Duration(milliseconds: 100));
          for (final kind in CatBubbleKind.values) {
            brain.debugBubble(kind, const Duration(milliseconds: 100));
          }
          for (var i = 0; i < 6; i++) {
            await tester.pump(const Duration(milliseconds: 150));
          }
          expect(tester.takeException(), isNull, reason: '$action');
          brain.tick(const Duration(milliseconds: 100));
        }
        for (final mood in [CatMood.grumpy, CatMood.curious, CatMood.playful]) {
          brain.debugEnter(CatAction.sit, Duration.zero);
          brain.debugMood(mood, const Duration(hours: 1));
          await tester.pump(const Duration(milliseconds: 200));
          expect(tester.takeException(), isNull, reason: '$mood');
        }
      },
    );
  }

  testWidgets('with reduce-motion a pet shows a bubble and nothing loops', (
    tester,
  ) async {
    final kinds = <HapticKind>[];
    KuroHaptics.spy = kinds.add;
    final brain = CatBrain();
    await pumpCat(tester, brain, still: true);
    // Nothing is scheduled while the cat just sits there.
    await tester.pumpAndSettle();

    await tester.tap(find.byType(KuroCat));
    await tester.pump(const Duration(milliseconds: 300));
    expect(kinds, [HapticKind.light]);
    expect(brain.action, CatAction.sit);
    expect(brain.bubblesAt(const Duration(milliseconds: 400)), isNotEmpty);

    await tester.drag(find.byType(KuroCat), const Offset(90, 0));
    await tester.longPress(find.byType(KuroCat));
    await tester.pump(const Duration(milliseconds: 300));
    expect(brain.action, CatAction.sit, reason: 'the cat never changes pose');

    // The bubbles fade and then the frames stop.
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets("screen readers get the cat's tricks as actions", (tester) async {
    final handle = tester.ensureSemantics();
    final brain = CatBrain();
    await pumpCat(tester, brain);
    final node = tester.getSemantics(find.byType(KuroCat));
    final ids = node.getSemanticsData().customSemanticsActionIds!;
    final labels = {
      for (final id in ids) CustomSemanticsAction.getAction(id)!.label,
    };
    expect(labels, {
      'Boop its nose',
      'Scratch its chin',
      'Give a treat',
      'Play with the feather',
      'Roll over',
      'Put to sleep',
    });

    // Each one reaches the brain.
    final owner = tester.binding.pipelineOwner.semanticsOwner!;
    int idOf(String label) => ids.firstWhere(
      (i) => CustomSemanticsAction.getAction(i)!.label == label,
    );
    owner.performAction(
      node.id,
      SemanticsAction.customAction,
      idOf('Roll over'),
    );
    await tester.pump(const Duration(milliseconds: 100));
    expect(brain.action, CatAction.rollOver);
    await tester.pump(const Duration(seconds: 8));
    await tester.pump(const Duration(seconds: 1));
    expect(brain.action, CatAction.sit);

    owner.performAction(
      node.id,
      SemanticsAction.customAction,
      idOf('Give a treat'),
    );
    await tester.pump(const Duration(milliseconds: 100));
    expect(brain.action, CatAction.eat);
    handle.dispose();
  });

  /// A point on the sitting cat (design units) on the screen.
  Offset onCat(WidgetTester tester, Offset design) {
    final box = tester.getRect(find.byType(KuroCat));
    final s = box.height / 144;
    return Offset(
      box.center.dx + (design.dx - 80) * s,
      box.top + (design.dy + 24) * s,
    );
  }

  testWidgets('a tap on the nose is a boop', (tester) async {
    final kinds = <HapticKind>[];
    KuroHaptics.spy = kinds.add;
    final brain = CatBrain();
    await pumpCat(tester, brain);
    await tester.tapAt(onCat(tester, const Offset(80, 62.5)));
    await tester.pump(const Duration(milliseconds: 100));
    expect(brain.action, anyOf(CatAction.sneeze, CatAction.tongue));
    expect(kinds, [HapticKind.tick]);
    await tester.pump(const Duration(seconds: 2));
    expect(tester.takeException(), isNull);
  });

  testWidgets('rubbing under the chin is a scratch, not a roll', (
    tester,
  ) async {
    final brain = CatBrain();
    await pumpCat(tester, brain);
    final g = await tester.startGesture(onCat(tester, const Offset(80, 74)));
    for (var i = 0; i < 12; i++) {
      await g.moveBy(Offset(i.isEven ? 24 : -24, 0));
      await tester.pump(const Duration(milliseconds: 60));
    }
    expect(brain.action, CatAction.chinScratch);
    await g.up();
    await tester.pump(const Duration(seconds: 1));
    expect(brain.action, CatAction.purr);
    expect(brain.onItsBack, isFalse);
  });

  testWidgets('dragged up the cat dangles, and lands when let go', (
    tester,
  ) async {
    final brain = CatBrain();
    await pumpCat(tester, brain);
    final g = await tester.startGesture(onCat(tester, const Offset(80, 100)));
    for (var i = 0; i < 8; i++) {
      await g.moveBy(const Offset(0, -6));
      await tester.pump(const Duration(milliseconds: 80));
    }
    expect(brain.action, CatAction.held);
    expect(brain.holdLift, greaterThan(10));
    await tester.pump(const Duration(milliseconds: 300));
    await g.up();
    await tester.pump(const Duration(milliseconds: 50));
    expect(brain.action, CatAction.land);
    await tester.pump(const Duration(seconds: 1));
    expect(brain.action, CatAction.sit);
    expect(tester.takeException(), isNull);
  });

  testWidgets('flicked up the cat jumps', (tester) async {
    final brain = CatBrain();
    await pumpCat(tester, brain);
    await tester.flingFrom(
      onCat(tester, const Offset(80, 100)),
      const Offset(0, -60),
      1500,
    );
    await tester.pump(const Duration(milliseconds: 50));
    expect(brain.action, CatAction.jump);
    await tester.pump(const Duration(seconds: 2));
    expect(brain.action, CatAction.sit);
  });

  testWidgets('a finger beside the cat: it walks over and turns to it', (
    tester,
  ) async {
    final pointer = ValueNotifier<Offset?>(null);
    addTearDown(pointer.dispose);
    final brain = CatBrain();
    await pumpCat(tester, brain, pointer: pointer);
    final box = tester.getRect(find.byType(KuroCat));
    pointer.value = Offset(box.left + 8, box.bottom - 10);
    for (var i = 0; i < 30; i++) {
      await tester.pump(const Duration(milliseconds: 50));
      pointer.value = Offset(
        box.left + 8 + (i.isEven ? 0 : 20),
        box.bottom - 10,
      );
    }
    expect(brain.x, lessThan(-20));
    expect(brain.facing, -1);
    pointer.value = null;
    await tester.pump(const Duration(seconds: 2));
    expect(tester.takeException(), isNull);
  });

  testWidgets('a touch that starts on the cat is not chased', (tester) async {
    final pointer = ValueNotifier<Offset?>(null);
    addTearDown(pointer.dispose);
    final brain = CatBrain();
    await pumpCat(tester, brain, pointer: pointer);
    final box = tester.getRect(find.byType(KuroCat));
    pointer.value = box.center;
    await tester.pump(const Duration(milliseconds: 50));
    pointer.value = Offset(box.left + 8, box.center.dy);
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(brain.x, 0);
    pointer.value = null;
    await tester.pump();
  });

  for (final light in [false, true]) {
    testWidgets(
      '${light ? 'Linen' : 'Midnight'}: the toys, the box and a walk paint',
      (tester) async {
        final pointer = ValueNotifier<Offset?>(null);
        addTearDown(pointer.dispose);
        final brain = CatBrain();
        await pumpCat(tester, brain, light: light, pointer: pointer);
        final box = tester.getRect(find.byType(KuroCat));
        for (final toy in CatToy.values) {
          brain.toy = toy;
          pointer.value = Offset(box.left + 20, box.top + 40);
          for (var i = 0; i < 8; i++) {
            await tester.pump(const Duration(milliseconds: 100));
          }
          pointer.value = null;
          await tester.pump(const Duration(milliseconds: 100));
          expect(tester.takeException(), isNull, reason: '$toy');
        }
        final state = tester.state<KuroCatState>(find.byType(KuroCat));
        state.toggleBox();
        state.giveTreat();
        state.rollYarn();
        for (var i = 0; i < 40; i++) {
          await tester.pump(const Duration(milliseconds: 150));
        }
        expect(tester.takeException(), isNull);
      },
    );
  }
}
