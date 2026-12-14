// The cat's look: a black cat with green eyes in both looks, the pose of every
// action stays sane, and poses join up without a jump.
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kuro_music/theme/app_theme.dart';
import 'package:kuro_music/theme/kuro_colors.dart';
import 'package:kuro_music/ui/brand/cat_brain.dart';
import 'package:kuro_music/ui/brand/cat_figure.dart';
import 'package:kuro_music/ui/brand/cat_palette.dart';

double contrast(Color a, Color b) {
  final la = a.computeLuminance(), lb = b.computeLuminance();
  final hi = math.max(la, lb), lo = math.min(la, lb);
  return (hi + 0.05) / (lo + 0.05);
}

CatFigure at(CatAction a, double p, {CatMood mood = CatMood.content}) =>
    CatMotion.resolve(a, p: p, seconds: p * 3, t: p, mood: mood);

void main() {
  final midnight = AppTheme.darkTheme.extension<KuroColors>()!;
  final linen = AppTheme.lightTheme.extension<KuroColors>()!;

  group('a black cat with green eyes', () {
    for (final light in [false, true]) {
      final look = light ? 'Linen' : 'Midnight';
      final pal = CatPalette.forLook(isLight: light);
      final page = light ? linen : midnight;

      test('$look: the fur is black and the eyes are green', () {
        expect(pal.fur.computeLuminance(), lessThan(0.01));
        // Green clearly beats red and blue.
        expect(pal.iris.g, greaterThan(pal.iris.r + 0.2));
        expect(pal.iris.g, greaterThan(pal.iris.b + 0.2));
        expect(contrast(pal.iris, pal.fur), greaterThan(3));
      });

      test('$look: the cat shows against the page', () {
        // On Midnight the black body needs its pale rim; on Linen the body is
        // itself the dark shape.
        final edge = light ? pal.fur : pal.rim;
        expect(contrast(edge, page.background), greaterThan(3));
        expect(contrast(edge, page.surface), greaterThan(3));
      });
    }

    test('Midnight has a pale rim, Linen does not need one', () {
      expect(CatPalette.midnight.rim, isNot(CatPalette.midnight.fur));
      expect(CatPalette.linen.rim, CatPalette.linen.fur);
    });
  });

  group('poses', () {
    test('every action stays finite and in bounds at every moment', () {
      for (final mood in CatMood.values) {
        for (final a in CatAction.values) {
          for (var i = 0; i <= 20; i++) {
            final f = at(a, i / 20, mood: mood);
            for (final v in [
              f.body.dx,
              f.body.dy,
              f.bodyW,
              f.bodyH,
              f.head.dx,
              f.head.dy,
              f.fl1.dx,
              f.fl1.dy,
              f.fr1.dx,
              f.fr1.dy,
              f.bl1.dx,
              f.br1.dy,
              f.tail3.dx,
              f.tail3.dy,
              f.eyeOpen,
              f.lift,
              f.tilt,
              f.mouth,
            ]) {
              expect(v.isFinite, isTrue, reason: '$a $mood at ${i / 20}');
            }
            expect(f.bodyW, greaterThan(0));
            expect(f.bodyH, greaterThan(0));
            expect(f.eyeOpen, inInclusiveRange(0, 1.2));
            expect(f.head.dx, inInclusiveRange(0, 160), reason: '$a');
            expect(f.lift, inInclusiveRange(-20, 4), reason: '$a');
          }
        }
      }
    });

    test('rolling over ends where lying on its back begins', () {
      final end = at(CatAction.rollOver, 1);
      final belly = at(CatAction.belly, 0);
      expect((end.head - belly.head).distance, lessThan(1));
      expect((end.body - belly.body).distance, lessThan(1));
      expect(end.belly, closeTo(1, 0.01));
      expect(end.lift.abs(), lessThan(0.5));
    });

    test('rolling back starts on its back and ends sitting', () {
      final start = at(CatAction.rollBack, 0);
      expect((start.head - at(CatAction.belly, 0).head).distance, lessThan(1));
      final end = at(CatAction.rollBack, 1);
      expect(end.belly, closeTo(0, 0.01));
      expect(end.head.dy, closeTo(at(CatAction.sit, 0).head.dy, 1));
    });

    test('the belly shows only on its back', () {
      expect(at(CatAction.sit, 0.3).belly, 0);
      expect(at(CatAction.belly, 0.5).belly, 1);
      expect(at(CatAction.sleep, 0.5).belly, 0);
    });

    test('asleep the eyes are shut; startled they are wide', () {
      expect(at(CatAction.sleep, 0.5).eyeOpen, lessThan(0.18));
      final shock = at(CatAction.startle, 0.3);
      expect(shock.eyeOpen, greaterThan(1));
      expect(shock.pupil, 1);
      expect(shock.lift, lessThan(-5));
    });

    test('a yawn opens the mouth, and a grumpy cat lays its ears back', () {
      expect(at(CatAction.yawn, 0.5).mouth, greaterThan(0.8));
      expect(at(CatAction.yawn, 0).mouth, 0);
      expect(
        at(CatAction.sit, 0.2, mood: CatMood.grumpy).earBack,
        greaterThan(0.5),
      );
      expect(at(CatAction.sit, 0.2).earBack, 0);
    });

    test('a swat reaches a paw toward the viewer', () {
      final rest = at(CatAction.swat, 0).fr1;
      final hit = at(CatAction.swat, 0.5).fr1;
      expect((hit - rest).distance, greaterThan(20));
    });

    test("the finger wins over the cat's own gaze", () {
      final own = CatMotion.resolve(
        CatAction.lookAround,
        p: 0.25,
        seconds: 0.5,
        t: 0,
        mood: CatMood.content,
      );
      expect(own.gaze.dx.abs(), greaterThan(0.3));
      final pointed = CatMotion.resolve(
        CatAction.lookAround,
        p: 0.25,
        seconds: 0.5,
        t: 0,
        mood: CatMood.content,
        look: const Offset(-0.5, 0.2),
      );
      expect(pointed.gaze, const Offset(-0.5, 0.2));
    });

    test('with reduce-motion the resting cat does not move at all', () {
      CatFigure rest(double t) => CatMotion.resolve(
        CatAction.sit,
        p: 0,
        seconds: 0,
        t: t,
        mood: CatMood.content,
        still: true,
      );
      expect(rest(0.1).head, rest(0.6).head);
      expect(rest(0.1).tail3, rest(0.6).tail3);
      expect(rest(0.31).eyeOpen, 1);
    });

    test('with music the head bobs', () {
      final heads = {
        for (var i = 0; i < 16; i++)
          CatMotion.resolve(
            CatAction.sit,
            p: 0,
            seconds: 0,
            t: i / 64,
            mood: CatMood.musical,
            listening: true,
          ).head.dy.toStringAsFixed(2),
      };
      expect(heads.length, greaterThan(4));
    });

    test('the yarn crosses the width and rests at the ends', () {
      expect(CatMotion.yarnX(0), closeTo(0.5, 0.001));
      expect(CatMotion.yarnX(1), closeTo(0.5, 0.001));
      var lo = 1.0, hi = 0.0;
      for (var i = 0; i <= 100; i++) {
        final x = CatMotion.yarnX(i / 100);
        lo = math.min(lo, x);
        hi = math.max(hi, x);
      }
      expect(lo, lessThan(0.3));
      expect(hi, greaterThan(0.7));
    });
  });

  group('new poses', () {
    CatFigure walk(CatGait gait, double stride) => CatMotion.resolve(
      CatAction.move,
      p: 0,
      seconds: 0,
      t: 0.2,
      mood: CatMood.content,
      gait: gait,
      stride: stride,
    );

    test('every gait stays in bounds through a whole stride', () {
      for (final gait in CatGait.values) {
        for (var i = 0; i <= 32; i++) {
          final f = walk(gait, i / 32 * math.pi * 2);
          for (final v in [f.fl1.dy, f.fr1.dy, f.bl1.dy, f.br1.dy, f.lift]) {
            expect(v.isFinite, isTrue);
          }
          expect(f.lift, inInclusiveRange(-20, 4));
          expect(f.head.dx, inInclusiveRange(0, 160));
        }
      }
    });

    test('walking, the paws take turns off the floor', () {
      final lifted = <String>{};
      for (var i = 0; i < 16; i++) {
        final f = walk(CatGait.walk, i / 16 * math.pi * 2);
        final rest = CatFigure.side();
        if (f.fl1.dy < rest.fl1.dy - 1) lifted.add('near back');
        if (f.fr1.dy < rest.fr1.dy - 1) lifted.add('near front');
        if (f.bl1.dy < rest.bl1.dy - 1) lifted.add('far back');
        if (f.br1.dy < rest.br1.dy - 1) lifted.add('far front');
      }
      expect(lifted, hasLength(4));
    });

    test('side on, the head is in front of the body', () {
      final f = walk(CatGait.trot, 1);
      expect(f.head.dx, greaterThan(f.body.dx + 30));
    });

    test('crouching it goes low; pouncing it leaves the floor', () {
      expect(
        at(CatAction.crouch, 0.8).head.dy,
        greaterThan(CatFigure.side().head.dy + 6),
      );
      expect(at(CatAction.pounce, 0.5).lift, lessThan(-10));
      expect(at(CatAction.pounce, 0).lift.abs(), lessThan(0.5));
    });

    test('held, it is lifted as high as the finger takes it', () {
      CatFigure held(double h) => CatMotion.resolve(
        CatAction.held,
        p: 0,
        seconds: 1,
        t: 0,
        mood: CatMood.content,
        hold: h,
      );
      expect(held(20).lift, lessThan(held(0).lift));
      expect(held(20).lift, -20);
      expect(held(0).bodyH, greaterThan(at(CatAction.sit, 0).bodyH));
    });

    test('into the box it sinks, out of it it rises', () {
      expect(at(CatAction.intoBox, 0).sink, 0);
      expect(at(CatAction.intoBox, 1).sink, closeTo(1, 0.01));
      expect(at(CatAction.inBox, 0).sink, greaterThan(0.6));
      expect(at(CatAction.outBox, 0).sink, closeTo(1, 0.01));
      expect(at(CatAction.outBox, 1).sink, 0);
    });

    test('a blep shows the tongue; a hiss opens the mouth, ears flat', () {
      expect(at(CatAction.tongue, 0.5).tongue, greaterThan(0.8));
      expect(at(CatAction.sit, 0.5).tongue, 0);
      final hiss = at(CatAction.hiss, 0.5);
      expect(hiss.mouth, greaterThan(0.5));
      expect(hiss.earBack, greaterThan(0.9));
    });

    test('a high five raises a paw above the shoulder', () {
      expect(at(CatAction.highFive, 0.5).fr1.dy, lessThan(60));
    });

    test('eating, the head goes down to the floor', () {
      expect(at(CatAction.eat, 0.5).head.dy, greaterThan(85));
    });
  });

  group('round eyes', () {
    test('the pupil grows from grumpy to playful', () {
      final order = [
        CatMood.grumpy,
        CatMood.sleepy,
        CatMood.content,
        CatMood.musical,
        CatMood.curious,
        CatMood.playful,
      ];
      for (var i = 1; i < order.length; i++) {
        expect(
          CatMotion.pupilFor(order[i]),
          greaterThan(CatMotion.pupilFor(order[i - 1])),
        );
      }
      for (final mood in CatMood.values) {
        expect(
          at(CatAction.sit, 0.1, mood: mood).pupil,
          CatMotion.pupilFor(mood),
        );
      }
    });

    test('a fright still opens the pupil all the way', () {
      expect(at(CatAction.startle, 0.3, mood: CatMood.grumpy).pupil, 1);
    });
  });

  group('which part a touch is on', () {
    final sit = CatFigure.sit();

    test('head, nose, chin, tail and body', () {
      expect(CatHit.partAt(sit, sit.head), CatPart.head);
      expect(
        CatHit.partAt(sit, sit.head + const Offset(0, 10.5)),
        CatPart.nose,
      );
      expect(CatHit.partAt(sit, sit.head + const Offset(0, 22)), CatPart.chin);
      expect(CatHit.partAt(sit, sit.tail3), CatPart.tail);
      expect(CatHit.partAt(sit, const Offset(80, 100)), CatPart.body);
    });

    test('a lifted cat is touched where it is drawn', () {
      final hop = at(CatAction.hop, 0.5);
      expect(hop.lift, lessThan(-10));
      expect(CatHit.partAt(hop, hop.head + Offset(0, hop.lift)), CatPart.head);
    });
  });
}
