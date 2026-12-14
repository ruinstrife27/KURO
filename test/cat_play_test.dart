// The cat's new play, run on a clock the test sets: walking about, going
// after the finger, the touches on each part, being lifted, the toys, and
// wandering off and peeking back in.
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:kuro_music/ui/brand/cat_brain.dart';

Duration ms(int v) => Duration(milliseconds: v);

/// Ticks the brain every 20 ms from [from] to [to], calling [each] on the way.
void run(CatBrain b, int from, int to, {void Function(int t)? each}) {
  for (var t = from; t <= to; t += 20) {
    each?.call(t);
    b.tick(ms(t));
  }
}

List<CatBubbleKind> bubbles(CatBrain b, int at) => [
  for (final x in b.bubblesAt(ms(at))) x.kind,
];

void main() {
  late CatBrain brain;

  setUp(() {
    brain = CatBrain(random: math.Random(3))..setFloor(150);
  });

  group('getting about', () {
    test('it walks to near things, trots further and runs far', () {
      expect(CatBrain.gaitFor(20), CatGait.walk);
      expect(CatBrain.gaitFor(90), CatGait.trot);
      expect(CatBrain.gaitFor(200), CatGait.run);
      expect(
        CatBrain.speedOf(CatGait.run),
        greaterThan(CatBrain.speedOf(CatGait.trot)),
      );
    });

    test('with no floor the cat stays put, whatever happens', () {
      final fixed = CatBrain(random: math.Random(3));
      run(fixed, 0, 6000, each: (t) => fixed.finger(140, ms(t)));
      expect(fixed.x, 0);
      for (var t = 6000; t < 120000; t += 100) {
        fixed.tick(ms(t));
      }
      expect(fixed.x, 0);
    });

    test('a narrower floor keeps a sitting cat in sight', () {
      brain.debugPlace(140);
      brain.setFloor(60);
      expect(brain.x, 60);
    });
  });

  group('going after the finger', () {
    test('it heads for the finger, faces it and stops short of it', () {
      var moving = false;
      CatGait? gait;
      double? stopped;
      run(
        brain,
        0,
        3000,
        each: (t) {
          brain.finger(140, ms(t));
          if (brain.action == CatAction.move) moving = true;
          gait ??= brain.gait;
          if (moving && brain.action != CatAction.move) stopped ??= brain.x;
        },
      );
      expect(moving, isTrue);
      expect(gait, CatGait.trot);
      expect(brain.facing, 1);
      expect(stopped, closeTo(140 - CatBrain.standOff, 6));
    });

    test('a finger held still: it crouches, wiggles and pounces on it', () {
      brain.debugPlace(0);
      brain.finger(CatBrain.standOff + 2, ms(0));
      CatAction? first;
      run(
        brain,
        0,
        CatBrain.crouchAfter.inMilliseconds + 100,
        each: (t) {
          if (brain.action != CatAction.sit) first ??= brain.action;
        },
      );
      expect(first, CatAction.crouch);
      brain.takeFeedback();

      run(brain, 600, 2200);
      final buzz = brain.takeFeedback();
      expect(buzz, contains(CatFeedback.medium), reason: 'a catch');
      expect(
        (brain.x + CatBrain.headReach - (CatBrain.standOff + 2)).abs(),
        lessThanOrEqualTo(CatBrain.catchRadius),
      );
      expect(bubbles(brain, 2200), contains(CatBubbleKind.sparkle));
      expect(brain.moodAt(ms(2300)), CatMood.playful);
    });

    test('a pounce goes through the crouch and the leap', () {
      brain.finger(CatBrain.standOff, ms(0));
      final seen = <CatAction>[];
      run(
        brain,
        0,
        2500,
        each: (_) {
          if (seen.isEmpty || seen.last != brain.action) seen.add(brain.action);
        },
      );
      expect(
        seen,
        containsAllInOrder([CatAction.crouch, CatAction.pounce, CatAction.sit]),
      );
    });

    test('the finger moving on stops the crouch', () {
      brain.finger(CatBrain.standOff, ms(0));
      run(brain, 0, 700);
      expect(brain.action, CatAction.crouch);
      brain.finger(-120, ms(720));
      brain.tick(ms(740));
      expect(brain.action, isNot(CatAction.crouch));
      expect(brain.action, isNot(CatAction.pounce));
    });

    test('the finger lifting mid-crouch ends it', () {
      brain.finger(CatBrain.standOff, ms(0));
      run(brain, 0, 700);
      expect(brain.action, CatAction.crouch);
      brain.finger(null, ms(720));
      expect(brain.action, CatAction.sit);
    });

    test('a finger on the cat itself is not chased', () {
      brain.finger(10, ms(0));
      run(brain, 0, 2000, each: (t) => brain.finger(10, ms(t)));
      expect(brain.x, 0);
      expect(brain.action, isNot(CatAction.crouch));
    });

    test('running flat out, a sudden turn makes it skid', () {
      brain.setFloor(300);
      final seen = <CatAction>{};
      run(
        brain,
        0,
        900,
        each: (t) => brain.finger(t < 600 ? 300 : -300, ms(t)),
      );
      run(
        brain,
        920,
        1500,
        each: (t) {
          brain.finger(-300, ms(t));
          seen.add(brain.action);
        },
      );
      expect(seen, contains(CatAction.skid));
      run(brain, 1520, 3000, each: (t) => brain.finger(-300, ms(t)));
      expect(brain.facing, -1);
    });

    test(
      'chased too long without a catch, it sulks and ignores the finger',
      () {
        var grumpyAt = -1;
        run(
          brain,
          0,
          16000,
          each: (t) {
            // Never still, always out of reach.
            brain.finger((t ~/ 1500).isEven ? 150 : -150, ms(t));
            if (grumpyAt < 0 && brain.moodAt(ms(t)) == CatMood.grumpy) {
              grumpyAt = t;
            }
          },
        );
        expect(grumpyAt, greaterThan(CatBrain.chaseTiresAfter.inMilliseconds));
        final x = brain.x;
        // While it sulks it stays where it is.
        final sulk = grumpyAt + 200;
        run(brain, sulk, sulk + 2000, each: (t) => brain.finger(-x, ms(t)));
        expect(brain.x, closeTo(x, 1));
      },
    );

    test('a finger near a sleeping cat wakes it with a start', () {
      brain.lieDown(ms(0));
      run(brain, 0, 1500);
      expect(brain.action, CatAction.sleep);
      brain.finger(120, ms(1600));
      expect(brain.action, CatAction.startle);
    });

    test('with reduce-motion the finger only moves the eyes', () {
      final calm = CatBrain(random: math.Random(3), reduceMotion: true)
        ..setFloor(150);
      run(calm, 0, 3000, each: (t) => calm.finger(140, ms(t)));
      expect(calm.x, 0);
      expect(calm.action, CatAction.sit);
    });
  });

  group('touches on each part', () {
    test('a double tap makes it hop or give a high five', () {
      brain.tap(ms(100));
      expect(brain.tap(ms(300)), CatFeedback.light);
      expect(brain.action, anyOf(CatAction.hop, CatAction.highFive));
      expect(bubbles(brain, 310), contains(CatBubbleKind.sparkle));
    });

    test('two taps further apart are two pets', () {
      brain.tap(ms(100));
      brain.tap(ms(100) + CatBrain.doubleTapWindow + ms(50));
      expect(brain.action, CatAction.purr);
    });

    test('a boop on the nose: a sneeze or a blep', () {
      expect(brain.touch(CatPart.nose, ms(500)), CatFeedback.tick);
      expect(brain.action, anyOf(CatAction.sneeze, CatAction.tongue));
      run(brain, 500, 1600);
      expect(brain.action, CatAction.sit);
    });

    test(
      'a tap on the tail: it looks back; a second soon after, it hisses',
      () {
        expect(brain.touch(CatPart.tail, ms(500)), CatFeedback.tick);
        expect(brain.action, CatAction.lookBack);
        expect(bubbles(brain, 510), contains(CatBubbleKind.question));

        expect(brain.touch(CatPart.tail, ms(1200)), CatFeedback.medium);
        expect(brain.action, CatAction.hiss);
        expect(brain.moodAt(ms(1300)), CatMood.grumpy);
        expect(bubbles(brain, 1210), contains(CatBubbleKind.exclaim));
      },
    );

    test('tail taps far apart never make it hiss', () {
      for (var i = 0; i < 4; i++) {
        final at = 500 + i * 3000;
        brain.touch(CatPart.tail, ms(at));
        run(brain, at, at + 2900);
        expect(brain.action, isNot(CatAction.hiss));
      }
    });

    test('the head, body and chin are pets', () {
      for (final part in [CatPart.head, CatPart.body, CatPart.chin]) {
        final b = CatBrain(random: math.Random(3));
        expect(b.touch(part, ms(500)), CatFeedback.light);
        expect(b.action, CatAction.purr, reason: '$part');
      }
    });

    test(
      'a chin scratch closes its eyes; kept up it kneads; then it purrs',
      () {
        final seen = <CatAction>{};
        run(
          brain,
          0,
          3200,
          each: (t) {
            brain.scratch(ms(t));
            seen.add(brain.action);
          },
        );
        expect(seen, containsAll([CatAction.chinScratch, CatAction.knead]));
        expect(bubbles(brain, 3200), contains(CatBubbleKind.heart));
        run(brain, 3220, 3220 + CatBrain.scratchLetGo.inMilliseconds + 60);
        expect(brain.action, CatAction.purr);
      },
    );
  });

  group('lifting it', () {
    test('dragged up it dangles; let go, it lands on its feet', () {
      expect(brain.pickUp(ms(100)), CatFeedback.light);
      expect(brain.action, CatAction.held);
      brain.hold(15);
      expect(brain.holdLift, 15);
      brain.hold(90);
      expect(brain.holdLift, 20, reason: 'never out of the drawing');
      run(brain, 100, 3000);
      expect(brain.action, CatAction.held, reason: 'held until let go');
      expect(brain.drop(ms(3020)), CatFeedback.tick);
      expect(brain.action, CatAction.land);
      run(brain, 3040, 3600);
      expect(brain.action, CatAction.sit);
    });

    test('flicked up it jumps', () {
      brain.pickUp(ms(100));
      expect(brain.jump(ms(200)), CatFeedback.light);
      expect(brain.action, CatAction.jump);
      final seen = <CatAction>{};
      run(brain, 200, 1500, each: (_) => seen.add(brain.action));
      expect(seen, containsAll([CatAction.jump, CatAction.land]));
      expect(brain.action, CatAction.sit);
    });

    test('on its back it cannot be picked up', () {
      brain.roll(ms(0));
      run(brain, 0, 1000);
      expect(brain.pickUp(ms(1100)), CatFeedback.none);
      expect(brain.onItsBack, isTrue);
    });
  });

  group('toys', () {
    test('the yarn: it runs after the ball across the floor', () {
      brain.rollYarn(ms(0));
      expect(brain.action, CatAction.chaseYarn);
      var far = 0.0;
      run(brain, 0, 4000, each: (_) => far = math.max(far, brain.x.abs()));
      expect(far, greaterThan(40));
      expect(brain.yarnAt(ms(1000)), isNotNull);
    });

    test('a box: it goes over, hops in, peeks out, and comes out again', () {
      brain.toggleBox(ms(0));
      final box = brain.boxX!;
      expect(box.abs(), greaterThan(40));
      final seen = <CatAction>[];
      run(
        brain,
        0,
        14000,
        each: (_) {
          if (seen.isEmpty || seen.last != brain.action) seen.add(brain.action);
        },
      );
      expect(
        seen,
        containsAllInOrder([
          CatAction.move,
          CatAction.intoBox,
          CatAction.inBox,
          CatAction.outBox,
        ]),
      );
      expect(brain.x, closeTo(box, 1));
      expect(brain.boxX, box, reason: 'the box stays until taken away');
      brain.toggleBox(ms(14100));
      expect(brain.boxX, isNull);
    });

    test('taking the box away while it is inside: it climbs out first', () {
      brain.toggleBox(ms(0));
      run(brain, 0, 4000);
      expect(brain.action, CatAction.inBox);
      brain.toggleBox(ms(4100));
      expect(brain.action, CatAction.outBox);
      run(brain, 4100, 5000);
      expect(brain.boxX, isNull);
      expect(brain.action, CatAction.sit);
    });

    test('a treat in front of it: it eats, then purrs with a heart', () {
      expect(brain.feed(ms(100)), CatFeedback.light);
      expect(brain.action, CatAction.eat);
      expect(brain.treatX, closeTo(CatBrain.headReach, 0.01));
      expect(brain.treatLeft(ms(1200)), lessThan(1));
      final end = 100 + CatBrain.lengths[CatAction.eat]!.inMilliseconds;
      run(brain, 120, end + 40);
      expect(brain.action, CatAction.purr);
      expect(brain.treatX, isNull);
      expect(bubbles(brain, end + 40), contains(CatBubbleKind.heart));
    });

    test(
      'a treat dropped further off: it walks there, head over the treat',
      () {
        brain.feed(ms(0), at: -120);
        expect(brain.action, CatAction.move);
        CatAction? last;
        run(
          brain,
          0,
          4000,
          each: (_) {
            if (brain.action == CatAction.eat) last = CatAction.eat;
          },
        );
        expect(last, CatAction.eat);
        expect(brain.facing, -1);
        expect(
          (brain.x + brain.facing * CatBrain.headReach - (-120)).abs(),
          lessThan(10),
        );
      },
    );

    test('the feather: swats when it is low, leaps when it is high', () {
      brain.toy = CatToy.feather;
      final seen = <CatAction>{};
      run(
        brain,
        0,
        1600,
        each: (t) {
          brain.finger(CatBrain.featherReach, ms(t), y: 90);
          seen.add(brain.action);
        },
      );
      expect(seen, contains(CatAction.swatAir));
      seen.clear();
      run(
        brain,
        1620,
        4000,
        each: (t) {
          brain.finger(CatBrain.featherReach, ms(t), y: 20);
          seen.add(brain.action);
        },
      );
      expect(seen, contains(CatAction.leap));
      expect(brain.takeFeedback(), contains(CatFeedback.tick));
    });

    test('the mouse: flicked, it slides and slows; the cat catches it', () {
      brain.toy = CatToy.mouse;
      brain.finger(90, ms(0));
      expect(brain.mouseX, 90);
      brain.finger(null, ms(20));
      brain.flick(90, 300, ms(20));
      var furthest = 90.0;
      run(
        brain,
        40,
        900,
        each: (_) => furthest = math.max(furthest, brain.mouseX ?? 0),
      );
      expect(furthest, greaterThan(140), reason: 'it slid on');
      brain.takeFeedback();
      run(brain, 920, 8000);
      expect(brain.takeFeedback(), contains(CatFeedback.medium));
      expect(brain.mouseX, isNull, reason: 'caught and carried off');
    });

    test('changing toys takes the mouse away', () {
      brain.toy = CatToy.mouse;
      brain.finger(60, ms(0));
      brain.toy = CatToy.laser;
      expect(brain.mouseX, isNull);
    });
  });

  group('on its own', () {
    test('it wanders about when there is room', () {
      var moved = false;
      for (var seed = 0; seed < 10 && !moved; seed++) {
        final b = CatBrain(random: math.Random(seed))..setFloor(150);
        for (var t = 0; t < 30000; t += 50) {
          b.tick(ms(t));
          if (b.x.abs() > 20) moved = true;
        }
      }
      expect(moved, isTrue);
    });

    test('now and then it slips off the edge and peeks back in', () {
      var peeked = false;
      for (var seed = 0; seed < 40 && !peeked; seed++) {
        final b = CatBrain(random: math.Random(seed))..setFloor(150);
        var away = false;
        for (var t = 0; t < 30000; t += 50) {
          b.tick(ms(t));
          if (b.action == CatAction.away) {
            away = true;
            expect(b.x.abs(), greaterThan(150));
          }
          if (away && b.action == CatAction.peek) peeked = true;
        }
      }
      expect(peeked, isTrue);
    });

    test('a new song flicks an ear and sends up a note', () {
      brain.setSong('a', ms(0));
      expect(bubbles(brain, 10), isEmpty, reason: 'the first song is no news');
      brain.setSong('b', ms(1000));
      expect(bubbles(brain, 1010), contains(CatBubbleKind.note));
      expect(brain.earFlickAt(ms(1200)), greaterThan(0));
      expect(brain.earFlickAt(ms(2000)), 0);
    });
  });

  group('reduce motion', () {
    test('the new touches only bring up bubbles', () {
      final calm = CatBrain(random: math.Random(1), reduceMotion: true)
        ..setFloor(150);
      calm.touch(CatPart.nose, ms(100));
      calm.touch(CatPart.tail, ms(400));
      calm.scratch(ms(700));
      calm.pickUp(ms(1000));
      calm.rollYarn(ms(1300));
      calm.toggleBox(ms(1600));
      calm.feed(ms(1900));
      calm.tap(ms(2000));
      calm.tap(ms(2100));
      expect(calm.action, CatAction.sit);
      expect(calm.bubblesAt(ms(2100)), isNotEmpty);
      for (var t = 0; t < 20000; t += 500) {
        calm.tick(ms(t));
        expect(calm.action, CatAction.sit);
        expect(calm.x, 0);
      }
    });
  });
}
