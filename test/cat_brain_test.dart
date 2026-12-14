// The cat's mind: touches in, an action, a mood and thought bubbles out. Pure,
// run on a clock the test sets, so no drawing is needed.
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:kuro_music/ui/brand/cat_brain.dart';

Duration ms(int v) => Duration(milliseconds: v);
Duration s(int v) => Duration(seconds: v);

CatBubbleKind? lastBubble(CatBrain b, Duration now) {
  final list = b.bubblesAt(now);
  return list.isEmpty ? null : list.last.kind;
}

void main() {
  late CatBrain brain;

  setUp(() => brain = CatBrain(random: math.Random(3)));

  group('thought bubbles follow the mood', () {
    test('every mood has its own bubble', () {
      final kinds = {for (final m in CatMood.values) CatBrain.bubbleForMood(m)};
      expect(kinds.length, CatMood.values.length);
      expect(CatBrain.bubbleForMood(CatMood.content), CatBubbleKind.heart);
      expect(CatBrain.bubbleForMood(CatMood.musical), CatBubbleKind.note);
      expect(CatBrain.bubbleForMood(CatMood.sleepy), CatBubbleKind.zzz);
      expect(CatBrain.bubbleForMood(CatMood.curious), CatBubbleKind.question);
      expect(CatBrain.bubbleForMood(CatMood.grumpy), CatBubbleKind.exclaim);
      expect(CatBrain.bubbleForMood(CatMood.playful), CatBubbleKind.sparkle);
    });

    test('a pet on a content cat purrs and shows a heart', () {
      expect(brain.moodAt(ms(500)), CatMood.content);
      expect(brain.tap(ms(500)), CatFeedback.light);
      expect(brain.action, CatAction.purr);
      expect(lastBubble(brain, ms(600)), CatBubbleKind.heart);
    });

    test('with music playing the bubble is a note', () {
      brain.setListening(true, Duration.zero);
      expect(brain.moodAt(ms(100)), CatMood.musical);
      brain.tap(ms(100));
      expect(lastBubble(brain, ms(200)), CatBubbleKind.note);
    });

    test('left alone for a while the cat is sleepy and the bubble is Zzz', () {
      expect(brain.moodAt(s(10)), CatMood.content);
      final at = CatBrain.sleepyAfter + ms(1);
      expect(brain.moodAt(at), CatMood.sleepy);
      brain.tap(at);
      expect(lastBubble(brain, at + ms(10)), CatBubbleKind.zzz);
    });

    test('a cat that was just woken is curious and shows a question', () {
      brain.lieDown(ms(100));
      brain.tick(ms(1200));
      expect(brain.action, CatAction.sleep);
      brain.tap(ms(1300)); // wakes with a start
      brain.tick(s(3));
      expect(brain.action, CatAction.sit);
      expect(brain.moodAt(s(3)), CatMood.curious);
      brain.tap(s(3));
      expect(lastBubble(brain, s(3) + ms(10)), CatBubbleKind.question);
    });

    test('a grumpy cat answers a pet with ! and a slow, unimpressed blink', () {
      brain.debugMood(CatMood.grumpy, s(30));
      brain.tap(s(1));
      expect(brain.action, CatAction.slowBlink);
      expect(lastBubble(brain, s(1) + ms(10)), CatBubbleKind.exclaim);
    });

    test('bubbles go after their life', () {
      brain.tap(ms(100));
      expect(
        brain.bubblesAt(ms(100) + CatBrain.bubbleLife - ms(1)),
        hasLength(1),
      );
      expect(brain.bubblesAt(ms(100) + CatBrain.bubbleLife), isEmpty);
    });

    test('music makes the cat send up notes by itself', () {
      brain.setListening(true, Duration.zero);
      var seen = 0;
      for (var t = 0; t < 6000; t += 100) {
        brain.tick(ms(t));
        seen += brain
            .bubblesAt(ms(t))
            .where((b) => b.kind == CatBubbleKind.note)
            .length;
      }
      expect(seen, greaterThan(0));
    });
  });

  group('petting and the yarn', () {
    test('five quick pets start the chase, which ends in a sparkle', () {
      var last = CatFeedback.none;
      for (var i = 0; i < 5; i++) {
        last = brain.tap(ms(100 + i * 200));
      }
      expect(brain.action, CatAction.chaseYarn);
      expect(last, CatFeedback.medium);

      // Touches are ignored while it chases.
      expect(brain.tap(ms(2000)), CatFeedback.none);

      final end = ms(900) + CatBrain.lengths[CatAction.chaseYarn]!;
      brain.tick(end + ms(10));
      expect(brain.action, CatAction.sit);
      expect(lastBubble(brain, end + ms(20)), CatBubbleKind.sparkle);
      expect(brain.moodAt(end + s(1)), CatMood.playful);
    });

    test('slow pets never start the chase', () {
      for (var i = 0; i < 8; i++) {
        brain.tap(s(i * 3));
        brain.tick(s(i * 3) + s(2));
      }
      expect(brain.action, isNot(CatAction.chaseYarn));
    });
  });

  group('rolling over and the belly', () {
    test(
      'a swipe rolls it over, it shows its belly, a swipe rolls it back',
      () {
        expect(brain.roll(s(1)), CatFeedback.light);
        expect(brain.action, CatAction.rollOver);
        expect(brain.progress(s(1) + ms(450)), closeTo(0.5, 0.01));

        brain.tick(s(1) + ms(950));
        expect(brain.action, CatAction.belly);
        expect(brain.onItsBack, isTrue);

        expect(brain.roll(s(3)), CatFeedback.light);
        expect(brain.action, CatAction.rollBack);
        brain.tick(s(3) + ms(900));
        expect(brain.action, CatAction.sit);
        expect(brain.onItsBack, isFalse);
      },
    );

    test('left on its back it gets up by itself', () {
      brain.roll(s(1));
      brain.tick(s(2));
      expect(brain.action, CatAction.belly);
      brain.tick(s(2) + CatBrain.bellyHold + ms(900));
      expect(brain.action, CatAction.sit);
    });

    test('a belly rub makes it kick with a heart, and settle again', () {
      brain.roll(s(1));
      brain.tick(s(2));
      expect(brain.tap(s(2)), CatFeedback.tick);
      expect(brain.action, CatAction.kick);
      expect(lastBubble(brain, s(2) + ms(10)), CatBubbleKind.heart);
      brain.tick(s(2) + ms(800));
      expect(brain.action, CatAction.belly);
    });

    test('too many rubs and it swats, gets grumpy, then rolls back', () {
      brain.roll(s(1));
      brain.tick(s(2));
      var last = CatFeedback.none;
      for (var i = 0; i < CatBrain.rubsToSwat; i++) {
        last = brain.tap(s(2) + ms(i * 400));
      }
      expect(brain.action, CatAction.swat);
      expect(last, CatFeedback.medium);
      expect(lastBubble(brain, s(2) + ms(1300)), CatBubbleKind.exclaim);

      final at = s(2) + ms(1200);
      expect(brain.moodAt(at), CatMood.grumpy);
      brain.tick(at + ms(700));
      expect(brain.action, CatAction.rollBack);
      brain.tick(at + ms(1600));
      expect(brain.action, CatAction.sit);
      expect(brain.moodAt(at + ms(1700)), CatMood.grumpy);
      expect(
        brain.moodAt(at + CatBrain.grumpyFor + s(1)),
        isNot(CatMood.grumpy),
      );
    });

    test('slow rubs do not make it swat', () {
      brain.roll(s(1));
      brain.tick(s(2));
      for (var i = 0; i < 6; i++) {
        brain.tap(s(2) + s(i * 5));
        brain.tick(s(2) + s(i * 5) + s(1));
      }
      expect(brain.action, isNot(CatAction.swat));
    });

    test('a touch mid-roll is ignored', () {
      brain.roll(s(1));
      expect(brain.tap(s(1) + ms(100)), CatFeedback.none);
      expect(brain.roll(s(1) + ms(100)), CatFeedback.none);
      expect(brain.action, CatAction.rollOver);
    });
  });

  group('sleep', () {
    test('a long press curls it up, then it sleeps and breathes Zzz', () {
      expect(brain.lieDown(s(1)), CatFeedback.light);
      expect(brain.action, CatAction.curlUp);
      brain.tick(s(2) + ms(100));
      expect(brain.action, CatAction.sleep);
      expect(brain.moodAt(s(3)), CatMood.sleepy);
      var zzz = 0;
      for (var t = 2200; t < 8000; t += 100) {
        brain.tick(ms(t));
        zzz += brain
            .bubblesAt(ms(t))
            .where((b) => b.kind == CatBubbleKind.zzz)
            .length;
      }
      expect(zzz, greaterThan(0));
    });

    test('a tap wakes it with a start and an exclamation', () {
      brain.lieDown(s(1));
      brain.tick(s(3));
      expect(brain.tap(s(4)), CatFeedback.light);
      expect(brain.action, CatAction.startle);
      expect(lastBubble(brain, s(4) + ms(10)), CatBubbleKind.exclaim);
      brain.tick(s(4) + ms(800));
      expect(brain.action, CatAction.sit);
    });

    test('with nobody touching it falls asleep by itself', () {
      for (var t = 0; t < 60000; t += 100) {
        brain.tick(ms(t));
        if (brain.action == CatAction.sleep ||
            brain.action == CatAction.curlUp) {
          expect(t, greaterThanOrEqualTo(CatBrain.sleepAfter.inMilliseconds));
          return;
        }
      }
      fail('the cat never went to sleep');
    });
  });

  group('on its own', () {
    test('a quiet cat does something every ten seconds or so', () {
      final seen = <CatAction>{};
      for (var t = 0; t < 28000; t += 50) {
        brain.tick(ms(t));
        seen.add(brain.action);
      }
      final idle = seen.difference({CatAction.sit});
      expect(idle, isNotEmpty);
      expect(idle.any(CatBrain.lengths.containsKey), isTrue);
    });

    test('nothing happens in the first eight seconds', () {
      for (var t = 0; t < 7900; t += 100) {
        brain.tick(ms(t));
        expect(brain.action, CatAction.sit);
      }
    });

    test('a touch keeps it awake', () {
      for (var t = 0; t < 120000; t += 5000) {
        brain.tick(ms(t));
        brain.tap(ms(t));
      }
      expect(brain.action, isNot(CatAction.sleep));
    });

    test('a long pause (app in the background) catches up without trouble', () {
      brain.roll(s(1));
      brain.tick(s(600));
      expect(CatAction.values, contains(brain.action));
    });
  });

  group('reduce motion', () {
    test('touches only bring up bubbles; the cat never moves', () {
      final calm = CatBrain(random: math.Random(1), reduceMotion: true);
      expect(calm.tap(s(1)), CatFeedback.light);
      expect(lastBubble(calm, s(1) + ms(10)), CatBubbleKind.heart);
      calm.roll(s(2));
      expect(lastBubble(calm, s(2) + ms(10)), CatBubbleKind.sparkle);
      calm.lieDown(s(3));
      expect(lastBubble(calm, s(3) + ms(10)), CatBubbleKind.zzz);
      for (var t = 0; t < 120000; t += 1000) {
        calm.tick(ms(t));
        expect(calm.action, CatAction.sit);
      }
      expect(calm.bubblesAt(s(200)), isEmpty);
    });
  });
}
