import 'dart:math' as math;
import 'dart:ui' show Offset, lerpDouble;

import 'package:flutter/animation.dart' show Curves;

import 'cat_brain.dart';

/// Where every part of the cat is at one moment, in design units (the cat is
/// drawn on a 160 x 120 sheet, floor at y 117). Pure numbers: the painter only
/// draws them, and tests can look at them without drawing anything.
class CatFigure {
  CatFigure({
    required this.body,
    required this.bodyW,
    required this.bodyH,
    required this.bodyRot,
    required this.head,
    required this.headRot,
    required this.fl0,
    required this.fl1,
    required this.fr0,
    required this.fr1,
    required this.bl0,
    required this.bl1,
    required this.br0,
    required this.br1,
    required this.limbW,
    required this.tail0,
    required this.tail1,
    required this.tail2,
    required this.tail3,
    required this.tailW,
    required this.tailFront,
    this.belly = 0,
    this.eyeOpen = 1,
    this.eyeHappy = 0,
    this.pupil = 0.35,
    this.mouth = 0,
    this.earBack = 0,
    this.earFlick = 0,
    this.blush = 0,
    this.gaze = Offset.zero,
    this.lift = 0,
    this.tilt = 0,
    this.tongue = 0,
    this.sink = 0,
  });

  Offset body;
  double bodyW, bodyH, bodyRot;
  Offset head;
  double headRot;

  /// Front left/right and back left/right legs: where each starts (in the
  /// body) and where the paw ends.
  Offset fl0, fl1, fr0, fr1, bl0, bl1, br0, br1;
  double limbW;

  /// A cubic curve: start, two controls, tip.
  Offset tail0, tail1, tail2, tail3;
  double tailW;

  /// Draw the tail over the body (curled up to sleep).
  bool tailFront;

  /// 0..1: the light belly fur shows.
  double belly;

  /// 1 open; 0 shut. A bit over 1 is wide.
  double eyeOpen;

  /// 0..1: the eyes are happy arcs.
  double eyeHappy;

  /// 0..1: the slit of the pupil, thin to wide.
  double pupil;

  /// 0..1: mouth open (a yawn).
  double mouth;

  /// 0..1: ears laid back.
  double earBack;
  double earFlick;

  /// 0..1: pink cheeks.
  double blush;

  /// Where the cat looks, -1..1 each way.
  Offset gaze;

  /// The whole cat moves up (negative) from the floor, and leans.
  double lift;
  double tilt;

  /// 0..1: the tip of the tongue pokes out (a blep).
  double tongue;

  /// 0..1: how far down into a box the cat has sunk (1 is only the head
  /// showing over the rim).
  double sink;

  /// How far down the cat goes at [sink] 1, in design units.
  static const double sinkDepth = 28;

  CatFigure clone() => CatFigure(
    body: body,
    bodyW: bodyW,
    bodyH: bodyH,
    bodyRot: bodyRot,
    head: head,
    headRot: headRot,
    fl0: fl0,
    fl1: fl1,
    fr0: fr0,
    fr1: fr1,
    bl0: bl0,
    bl1: bl1,
    br0: br0,
    br1: br1,
    limbW: limbW,
    tail0: tail0,
    tail1: tail1,
    tail2: tail2,
    tail3: tail3,
    tailW: tailW,
    tailFront: tailFront,
    belly: belly,
    eyeOpen: eyeOpen,
    eyeHappy: eyeHappy,
    pupil: pupil,
    mouth: mouth,
    earBack: earBack,
    earFlick: earFlick,
    blush: blush,
    gaze: gaze,
    lift: lift,
    tilt: tilt,
    tongue: tongue,
    sink: sink,
  );

  /// The shape between two poses.
  static CatFigure lerp(CatFigure a, CatFigure b, double t) {
    Offset o(Offset x, Offset y) => Offset.lerp(x, y, t)!;
    double d(double x, double y) => lerpDouble(x, y, t)!;
    return CatFigure(
      body: o(a.body, b.body),
      bodyW: d(a.bodyW, b.bodyW),
      bodyH: d(a.bodyH, b.bodyH),
      bodyRot: d(a.bodyRot, b.bodyRot),
      head: o(a.head, b.head),
      headRot: d(a.headRot, b.headRot),
      fl0: o(a.fl0, b.fl0),
      fl1: o(a.fl1, b.fl1),
      fr0: o(a.fr0, b.fr0),
      fr1: o(a.fr1, b.fr1),
      bl0: o(a.bl0, b.bl0),
      bl1: o(a.bl1, b.bl1),
      br0: o(a.br0, b.br0),
      br1: o(a.br1, b.br1),
      limbW: d(a.limbW, b.limbW),
      tail0: o(a.tail0, b.tail0),
      tail1: o(a.tail1, b.tail1),
      tail2: o(a.tail2, b.tail2),
      tail3: o(a.tail3, b.tail3),
      tailW: d(a.tailW, b.tailW),
      tailFront: t < 0.5 ? a.tailFront : b.tailFront,
      belly: d(a.belly, b.belly),
      eyeOpen: d(a.eyeOpen, b.eyeOpen),
      eyeHappy: d(a.eyeHappy, b.eyeHappy),
      pupil: d(a.pupil, b.pupil),
      mouth: d(a.mouth, b.mouth),
      earBack: d(a.earBack, b.earBack),
      earFlick: d(a.earFlick, b.earFlick),
      blush: d(a.blush, b.blush),
      gaze: o(a.gaze, b.gaze),
      lift: d(a.lift, b.lift),
      tilt: d(a.tilt, b.tilt),
      tongue: d(a.tongue, b.tongue),
      sink: d(a.sink, b.sink),
    );
  }

  /// Standing side on, facing right, the face turned to us. The legs behind
  /// the body ([bl], [br]) are the far back and far front legs; the ones in
  /// front ([fl], [fr]) are the near back and near front legs.
  static CatFigure side() => CatFigure(
    body: const Offset(78, 93),
    bodyW: 84,
    bodyH: 36,
    bodyRot: 0,
    head: const Offset(120, 68),
    headRot: 0.04,
    fl0: const Offset(50, 101),
    fl1: const Offset(50, 114),
    fr0: const Offset(94, 101),
    fr1: const Offset(94, 114),
    bl0: const Offset(57, 99),
    bl1: const Offset(58, 113),
    br0: const Offset(101, 99),
    br1: const Offset(102, 113),
    limbW: 10,
    tail0: const Offset(40, 90),
    tail1: const Offset(20, 86),
    tail2: const Offset(12, 62),
    tail3: const Offset(22, 46),
    tailW: 5.2,
    tailFront: false,
  );

  // ---- the resting poses ----

  /// Sitting up, facing us.
  static CatFigure sit() => CatFigure(
    body: const Offset(80, 92.5),
    bodyW: 68,
    bodyH: 49,
    bodyRot: 0,
    head: const Offset(80, 52),
    headRot: 0,
    fl0: const Offset(67, 102),
    fl1: const Offset(67, 112),
    fr0: const Offset(93, 102),
    fr1: const Offset(93, 112),
    bl0: const Offset(54, 108),
    bl1: const Offset(44, 114),
    br0: const Offset(106, 108),
    br1: const Offset(116, 114),
    limbW: 11,
    tail0: const Offset(110, 110),
    tail1: const Offset(136, 114),
    tail2: const Offset(152, 98),
    tail3: const Offset(146, 74),
    tailW: 5.2,
    tailFront: false,
  );

  /// On its back with the belly up and the paws in the air.
  static CatFigure onBack() => CatFigure(
    body: const Offset(90, 101),
    bodyW: 86,
    bodyH: 32,
    bodyRot: 0,
    head: const Offset(38, 90),
    headRot: -1.35,
    fl0: const Offset(72, 92),
    fl1: const Offset(66, 70),
    fr0: const Offset(88, 90),
    fr1: const Offset(94, 66),
    bl0: const Offset(110, 92),
    bl1: const Offset(118, 68),
    br0: const Offset(124, 96),
    br1: const Offset(140, 76),
    limbW: 10,
    tail0: const Offset(130, 108),
    tail1: const Offset(148, 112),
    tail2: const Offset(158, 104),
    tail3: const Offset(152, 92),
    tailW: 5.2,
    tailFront: false,
    belly: 1,
    eyeHappy: 0.8,
    blush: 0.5,
  );

  /// Curled up asleep.
  static CatFigure curled() => CatFigure(
    body: const Offset(84, 103),
    bodyW: 96,
    bodyH: 28,
    bodyRot: 0,
    head: const Offset(52, 98),
    headRot: -0.3,
    fl0: const Offset(60, 108),
    fl1: const Offset(76, 112),
    fr0: const Offset(72, 109),
    fr1: const Offset(90, 113),
    bl0: const Offset(112, 108),
    bl1: const Offset(124, 113),
    br0: const Offset(102, 112),
    br1: const Offset(114, 115),
    limbW: 9,
    tail0: const Offset(128, 104),
    tail1: const Offset(148, 118),
    tail2: const Offset(104, 124),
    tail3: const Offset(70, 115),
    tailW: 5,
    tailFront: true,
    eyeOpen: 0,
  );

  /// Front paws out wide and the head low: the cat's morning stretch.
  static CatFigure stretched() => CatFigure(
    body: const Offset(80, 100),
    bodyW: 74,
    bodyH: 34,
    bodyRot: 0,
    head: const Offset(80, 76),
    headRot: 0,
    fl0: const Offset(60, 100),
    fl1: const Offset(32, 114),
    fr0: const Offset(100, 100),
    fr1: const Offset(128, 114),
    bl0: const Offset(54, 108),
    bl1: const Offset(44, 114),
    br0: const Offset(106, 108),
    br1: const Offset(116, 114),
    limbW: 10,
    tail0: const Offset(112, 106),
    tail1: const Offset(140, 100),
    tail2: const Offset(142, 66),
    tail3: const Offset(130, 44),
    tailW: 5.2,
    tailFront: false,
    eyeHappy: 0.7,
  );
}

/// The pure motion rules: which pose each action is in, and how it moves.
class CatMotion {
  const CatMotion._();

  /// 0 at the ends, 1 in the middle, holding for a while.
  static double bump(double p, {double rise = 0.25, double fall = 0.25}) {
    final up = (p / rise).clamp(0.0, 1.0);
    final down = ((1 - p) / fall).clamp(0.0, 1.0);
    return Curves.easeInOut.transform(math.min(up, down));
  }

  static double _ease(double x) =>
      Curves.easeInOut.transform(x.clamp(0.0, 1.0));

  /// Where the yarn is across the width (0..1) while it is chased.
  static double yarnX(double p) {
    final sway = math.sin(p * math.pi * 2 * 1.5);
    final fade = math.sin(p * math.pi).clamp(0.0, 1.0);
    return 0.5 + 0.42 * sway * fade;
  }

  /// The pose for [action].
  ///
  /// [p] is how far through a timed action it is (0..1), [seconds] how long
  /// since it started (for endless ones), [t] the position in the eight-second
  /// loop that breathing, blinking and the tail follow. [look] is where a
  /// finger is, if one is: it wins over the cat's own gaze. [gait] and
  /// [stride] move the legs of a walking cat; [hold] is how high a held cat
  /// is lifted (0..20).
  static CatFigure resolve(
    CatAction action, {
    required double p,
    required double seconds,
    required double t,
    required CatMood mood,
    bool listening = false,
    Offset look = Offset.zero,
    bool still = false,
    CatGait gait = CatGait.walk,
    double stride = 0,
    double hold = 0,
  }) {
    final f = CatFigure.sit();

    // Rest: breathing, blinking, tail, ear.
    final breath = still ? 0.0 : CatPose.breath(t);
    final swing = still ? 0.0 : CatPose.tail(t);
    f
      ..bodyH = 49 + breath
      ..body = Offset(80, 68 - breath + (49 + breath) / 2)
      ..head = Offset(80, 52 - breath * 0.3)
      ..eyeOpen = still ? 1 : CatPose.eyes(t)
      ..earFlick = still ? 0 : CatPose.ear(t);
    _tail(f, swing);

    _mood(f, mood, t, still);
    if (listening && action == CatAction.sit && !still) {
      final beat = math.sin(t * math.pi * 2 * 8);
      f
        ..head = f.head + Offset(0, beat.abs() * -1.6)
        ..headRot = beat * 0.05;
      _tail(f, swing * 1.6);
    }

    CatFigure result = f;
    var gaze = Offset.zero;

    switch (action) {
      case CatAction.sit:
        break;

      case CatAction.purr:
        final m = bump(p, rise: 0.12, fall: 0.2);
        f
          ..eyeHappy = m
          ..blush = math.sin(p * math.pi)
          ..head = f.head + Offset(math.sin(p * 70) * 0.35 * m, 0);

      case CatAction.rollOver:
        result = CatFigure.lerp(f, CatFigure.onBack(), _ease(p));
        result
          ..lift = -math.sin(p * math.pi) * 9
          ..tilt = -math.sin(p * math.pi) * 0.3
          ..eyeHappy = 0
          ..eyeOpen = 1
          ..pupil = 0.8;

      case CatAction.belly:
        result = CatFigure.onBack();
        final w = math.sin(seconds * 5);
        final v = math.sin(seconds * 5 + 1.7);
        result
          ..fl1 = result.fl1 + Offset(w * 3, v * 2)
          ..fr1 = result.fr1 + Offset(v * 3, w * 2)
          ..bl1 = result.bl1 + Offset(-w * 2, v * 2)
          ..br1 = result.br1 + Offset(v * 2, -w * 2);
        _tail(result, math.sin(seconds * 2) * 0.6, onFloor: true);

      case CatAction.kick:
        result = CatFigure.onBack();
        final k = math.sin(p * math.pi * 7);
        result
          ..fl1 = result.fl1 + Offset(k * 4, -k.abs() * 3)
          ..fr1 = result.fr1 + Offset(-k * 4, -k.abs() * 3)
          ..bl1 = result.bl1 + Offset(-k * 6, k * 4)
          ..br1 = result.br1 + Offset(k * 6, -k * 4)
          ..eyeHappy = 1
          ..blush = 1
          ..head = result.head + Offset(0, k * 0.8);
        _tail(result, math.sin(p * math.pi * 6) * 0.9, onFloor: true);

      case CatAction.swat:
        result = CatFigure.onBack();
        final s = bump(p, rise: 0.3, fall: 0.35);
        result
          ..fr0 = const Offset(86, 90)
          ..fr1 = Offset.lerp(result.fr1, const Offset(40, 58), s)!
          ..limbW = 10 + 3 * s
          ..eyeHappy = 0
          ..eyeOpen = 0.8
          ..pupil = 0
          ..earBack = 0.85
          ..blush = 0
          ..tilt = -0.05 * s;

      case CatAction.rollBack:
        result = CatFigure.lerp(CatFigure.onBack(), f, _ease(p));
        result
          ..lift = -math.sin(p * math.pi) * 9
          ..tilt = math.sin(p * math.pi) * 0.3
          ..eyeHappy = 0
          ..eyeOpen = 1;

      case CatAction.yawn:
        final m = bump(p, rise: 0.3, fall: 0.3);
        f
          ..mouth = m
          ..eyeHappy = m
          ..head = f.head + Offset(0, -2.5 * m)
          ..headRot = -0.05 * m;

      case CatAction.stretch:
        final m = bump(p, rise: 0.28, fall: 0.28);
        result = CatFigure.lerp(f, CatFigure.stretched(), m);
        result
          ..eyeOpen = f.eyeOpen
          ..mouth = m > 0.85 ? 0.35 : 0;

      case CatAction.groom:
        final m = bump(p, rise: 0.2, fall: 0.2);
        final lick = math.sin(p * math.pi * 7) * 2.2;
        f
          ..fr1 = Offset.lerp(f.fr1, Offset(94 + lick, 65), m)!
          ..fr0 = Offset.lerp(f.fr0, const Offset(93, 98), m)!
          ..headRot = 0.1 * m
          ..eyeHappy = 0.85 * m;

      case CatAction.lookAround:
        final m = bump(p, rise: 0.15, fall: 0.15);
        gaze = Offset(math.sin(p * math.pi * 2) * 0.95 * m, -0.2 * m);

      case CatAction.chaseTail:
        final m = bump(p, rise: 0.12, fall: 0.12);
        gaze = Offset(0.9 * m, 0.4 * m);
        f
          ..headRot = 0.22 * m
          ..pupil = 0.85;
        _tail(f, math.sin(p * math.pi * 10) * 1.7 * m + swing * (1 - m));
        f.tilt = math.sin(p * math.pi * 6) * 0.05 * m;

      case CatAction.slowBlink:
        final m = bump(p, rise: 0.35, fall: 0.35);
        f.eyeOpen = 1 - 0.95 * m;

      case CatAction.curlUp:
        final e = _ease(p);
        result = CatFigure.lerp(f, CatFigure.curled(), e);
        result.eyeOpen = f.eyeOpen * (1 - e);

      case CatAction.sleep:
        result = CatFigure.curled();
        final b = math.sin(seconds * 1.7);
        result
          ..bodyH = 28 + b * 1.2
          ..body = Offset(84, 103 - b * 0.6)
          ..head = result.head + Offset(0, b * 0.4);

      case CatAction.startle:
        final j = math.sin(math.pi * math.min(1.0, p * 1.5));
        result = CatFigure.lerp(CatFigure.curled(), f, _ease(p * 3));
        result
          ..lift = -16 * j
          ..bodyH = result.bodyH + 5 * j
          ..eyeOpen = 1.12
          ..pupil = 1
          ..earBack = 0.35 * j
          ..tailW = 5.2 + 3.8 * j
          ..tilt = math.sin(p * math.pi * 3) * 0.04;

      case CatAction.chaseYarn:
        result = _side(f);
        _gait(result, CatGait.run, stride);
        result.pupil = 0.9;
        gaze = const Offset(0.6, 0.35);

      // ---- getting about ----

      case CatAction.move || CatAction.away:
        result = _side(f);
        _gait(result, gait, stride);
        gaze = const Offset(0.55, 0.05);

      case CatAction.crouch:
        result = _side(f);
        final m = _ease(p / 0.25);
        // The bottom wiggles before the leap.
        final w = p < 0.45 || still
            ? 0.0
            : math.sin(seconds * 26) * (p - 0.45) / 0.55;
        result
          ..body = result.body + Offset(-2 + w * 1.6, 7 * m)
          ..bodyH = 36 - 6 * m
          ..head = result.head + Offset(4 * m, 12 * m)
          ..fl0 = result.fl0 + Offset(w * 1.6, 6 * m)
          ..bl0 = result.bl0 + Offset(w * 1.6, 6 * m)
          ..fr0 = result.fr0 + Offset(0, 6 * m)
          ..br0 = result.br0 + Offset(0, 6 * m)
          ..pupil = 0.6 + 0.4 * m
          ..earBack = 0.15 * m
          ..eyeOpen = math.min(1.12, result.eyeOpen * 1.1)
          ..tail1 = Offset.lerp(result.tail1, const Offset(24, 98), m)!
          ..tail2 = Offset.lerp(result.tail2, const Offset(10, 104), m)!
          ..tail3 = Offset.lerp(result.tail3, Offset(2 + w * 4, 100), m)!;
        gaze = const Offset(0.7, 0.2);

      case CatAction.pounce:
        result = _side(f);
        final arc = math.sin(p * math.pi);
        final reach = bump(p, rise: 0.3, fall: 0.4);
        result
          ..lift = -16 * arc
          ..bodyW = 84 + 10 * reach
          ..bodyRot = -0.12 * math.cos(p * math.pi)
          ..head = result.head + Offset(6 * reach, 2 * reach)
          ..fr1 = Offset.lerp(result.fr1, const Offset(136, 102), reach)!
          ..br1 = Offset.lerp(result.br1, const Offset(132, 106), reach)!
          ..fl1 = Offset.lerp(result.fl1, const Offset(28, 110), reach)!
          ..bl1 = Offset.lerp(result.bl1, const Offset(34, 112), reach)!
          ..pupil = 1
          ..eyeOpen = 1.1
          ..earBack = 0.3 * reach
          ..tail2 = const Offset(14, 86)
          ..tail3 = const Offset(4, 82);
        gaze = const Offset(0.8, 0.3);

      case CatAction.skid:
        result = _side(f);
        final b = bump(p, rise: 0.15, fall: 0.4);
        result
          ..fr1 = result.fr1 + Offset(16 * b, 0)
          ..br1 = result.br1 + Offset(14 * b, 0)
          ..fl1 = result.fl1 + Offset(6 * b, 0)
          ..bl1 = result.bl1 + Offset(6 * b, 0)
          ..tilt = -0.1 * b
          ..head = result.head + Offset(-4 * b, -2 * b)
          ..eyeOpen = 1.12
          ..pupil = 1
          ..earBack = 0.5 * b;
        gaze = Offset(-0.4 * b, 0);

      case CatAction.peek:
        final m = bump(p, rise: 0.2, fall: 0.3);
        f
          ..tilt = 0.12 * m
          ..headRot = 0.18 * m
          ..eyeOpen = math.min(1.12, f.eyeOpen * 1.1)
          ..earFlick = f.earFlick + 1.5 * m;
        gaze = Offset(0.8 * m, 0);

      // ---- touches ----

      case CatAction.sneeze:
        final build = p < 0.55 ? _ease(p / 0.55) : 0.0;
        final snap = p >= 0.55
            ? bump((p - 0.55) / 0.45, rise: 0.1, fall: 0.6)
            : 0.0;
        f
          ..head = f.head + Offset(0, -3 * build + 6 * snap)
          ..headRot = -0.06 * build + 0.1 * snap
          ..eyeOpen = p < 0.55 ? 1 - 0.75 * build : (snap > 0.3 ? 0 : f.eyeOpen)
          ..mouth = 0.25 * build + 0.4 * snap
          ..earBack = 0.4 * snap
          ..lift = -2 * snap;

      case CatAction.tongue:
        final m = bump(p, rise: 0.2, fall: 0.25);
        f
          ..tongue = m
          ..eyeHappy = 0.7 * m
          ..headRot = 0.06 * m
          ..blush = 0.3 * m;

      case CatAction.lookBack:
        final m = bump(p, rise: 0.2, fall: 0.3);
        gaze = Offset(0.9 * m, 0.35 * m);
        f
          ..headRot = 0.2 * m
          ..earFlick = f.earFlick + 2 * m
          ..pupil = 0.6;
        _tail(f, math.sin(p * math.pi * 6) * 1.4 * m + swing * (1 - m));

      case CatAction.hiss:
        final m = bump(p, rise: 0.15, fall: 0.25);
        final shiver = still ? 0.0 : math.sin(p * math.pi * 14) * 0.015 * m;
        f
          ..earBack = math.max(m, f.earBack)
          ..mouth = 0.65 * m
          ..pupil = 0
          ..eyeOpen = 0.95
          ..blush = 0
          ..bodyH = f.bodyH + 7 * m
          ..body = f.body + Offset(0, -3.5 * m)
          ..head = f.head + Offset(0, -2 * m)
          ..tailW = 5.2 + 5 * m
          ..tail2 = Offset.lerp(f.tail2, const Offset(150, 70), m)!
          ..tail3 = Offset.lerp(f.tail3, const Offset(132, 40), m)!
          ..tilt = shiver;

      case CatAction.hop:
        final arc = math.sin(p * math.pi);
        f
          ..lift = -15 * arc
          ..eyeHappy = 0.8 * bump(p)
          ..bodyH = f.bodyH + 3 * arc
          ..fl1 = f.fl1 + Offset(0, -6 * arc)
          ..fr1 = f.fr1 + Offset(0, -6 * arc)
          ..bl1 = f.bl1 + Offset(4 * arc, -4 * arc)
          ..br1 = f.br1 + Offset(-4 * arc, -4 * arc);

      case CatAction.highFive:
        final m = bump(p, rise: 0.25, fall: 0.3);
        f
          ..fr0 = Offset.lerp(f.fr0, const Offset(95, 92), m)!
          ..fr1 = Offset.lerp(f.fr1, const Offset(116, 50), m)!
          ..eyeHappy = m
          ..blush = 0.7 * m
          ..headRot = -0.06 * m
          ..tilt = -0.04 * m;

      case CatAction.jump:
        final arc = math.sin(p * math.pi);
        f
          ..lift = -20 * arc
          ..bodyH = f.bodyH + 6 * arc
          ..body = f.body + Offset(0, -3 * arc)
          ..fl1 = f.fl1 + Offset(-2, 4 * arc)
          ..fr1 = f.fr1 + Offset(2, 4 * arc)
          ..bl1 = f.bl1 + Offset(4 * arc, 2 * arc)
          ..br1 = f.br1 + Offset(-4 * arc, 2 * arc)
          ..eyeOpen = 1.1
          ..pupil = 0.8
          ..earBack = 0.25 * arc;

      case CatAction.held:
        // Held up by the scruff: long, calm, legs and tail hanging.
        final sw = still ? 0.0 : math.sin(seconds * 2.6);
        f
          ..lift = -(6 + hold.clamp(0.0, 20.0) * 0.7)
          ..bodyW = 56
          ..bodyH = 58
          ..body = const Offset(80, 86)
          ..head = const Offset(80, 46)
          ..fl0 = const Offset(70, 104)
          ..fl1 = Offset(68 + sw * 4, 118)
          ..fr0 = const Offset(90, 104)
          ..fr1 = Offset(92 + sw * 4, 118)
          ..bl0 = const Offset(64, 110)
          ..bl1 = Offset(62 + sw * 3, 122)
          ..br0 = const Offset(96, 110)
          ..br1 = Offset(98 + sw * 3, 122)
          ..tail0 = const Offset(92, 112)
          ..tail1 = const Offset(102, 120)
          ..tail2 = const Offset(104, 124)
          ..tail3 = Offset(100 + sw * 6, 124)
          ..eyeOpen = math.min(1.08, f.eyeOpen * 1.08)
          ..pupil = 0.6;

      case CatAction.land:
        final squash = 1 - _ease(p);
        f
          ..bodyH = f.bodyH - 8 * squash
          ..bodyW = f.bodyW + 8 * squash
          ..body = f.body + Offset(0, 4 * squash)
          ..head = f.head + Offset(0, 6 * squash)
          ..eyeOpen = f.eyeOpen * (1 - 0.4 * squash);

      case CatAction.chinScratch:
        final m = _ease(seconds / 0.3);
        f
          ..head = f.head + Offset(0, -3 * m)
          ..headRot = (0.1 + (still ? 0 : 0.05 * math.sin(seconds * 2))) * m
          ..eyeHappy = m
          ..blush = 0.6 * m
          ..earBack = 0;
        gaze = Offset(0, -0.5 * m);

      case CatAction.knead:
        final a = still ? 0.0 : math.max(0.0, math.sin(seconds * 6));
        final b = still ? 0.0 : math.max(0.0, math.sin(seconds * 6 + math.pi));
        f
          ..eyeHappy = 1
          ..blush = 0.8
          ..head = f.head + Offset(still ? 0 : math.sin(seconds * 40) * 0.3, -2)
          ..fl1 = f.fl1 + Offset(0, -5 * a)
          ..fr1 = f.fr1 + Offset(0, -5 * b);

      // ---- toys ----

      case CatAction.intoBox:
        final up = p < 0.6 ? math.sin(p / 0.6 * math.pi) : 0.0;
        f
          ..lift = -16 * up
          ..sink = p < 0.45 ? 0 : _ease((p - 0.45) / 0.55)
          ..fl1 = f.fl1 + Offset(0, -5 * up)
          ..fr1 = f.fr1 + Offset(0, -5 * up)
          ..eyeOpen = math.min(1.1, f.eyeOpen * 1.08);

      case CatAction.inBox:
        // Ducked down, it rises now and then for a look over the rim.
        final look = still
            ? 0.0
            : math
                  .pow(math.max(0.0, math.sin(seconds * 2.4 - 1)), 2)
                  .toDouble();
        f
          ..sink = 1 - 0.35 * look
          ..eyeOpen = math.min(1.12, f.eyeOpen * 1.1)
          ..pupil = 0.75;
        gaze = Offset(math.sin(seconds * 1.3) * 0.6 * look, -0.1);

      case CatAction.outBox:
        final out = p > 0.35 ? math.sin((p - 0.35) / 0.65 * math.pi) : 0.0;
        f
          ..sink = p < 0.5 ? 1 - _ease(p / 0.5) : 0
          ..lift = -14 * out
          ..fl1 = f.fl1 + Offset(0, -4 * out)
          ..fr1 = f.fr1 + Offset(0, -4 * out);

      case CatAction.eat:
        result = _side(f);
        final m = bump(p, rise: 0.12, fall: 0.15);
        final chew = still ? 0.0 : math.sin(seconds * 15).abs();
        result
          ..head =
              Offset.lerp(result.head, const Offset(126, 92), m)! +
              Offset(0, chew * 1.5 * m)
          ..headRot = 0.25 * m
          ..body = result.body + Offset(0, 3 * m)
          ..fr0 = result.fr0 + Offset(0, 3 * m)
          ..br0 = result.br0 + Offset(0, 3 * m)
          ..eyeHappy = 0.9 * m
          ..mouth = m * (0.1 + 0.15 * chew);
        gaze = const Offset(0.4, 0.6);

      case CatAction.swatAir:
        final m = bump(p, rise: 0.3, fall: 0.35);
        f
          ..fr0 = Offset.lerp(f.fr0, const Offset(95, 94), m)!
          ..fr1 = Offset.lerp(f.fr1, Offset(124, 56 - 6 * m), m)!
          ..headRot = 0.08 * m
          ..pupil = 1
          ..eyeOpen = math.min(1.12, f.eyeOpen * 1.1)
          ..earBack = 0.15
          ..tilt = 0.05 * m;
        gaze = const Offset(0.7, -0.6);

      case CatAction.leap:
        final arc = math.sin(p * math.pi);
        f
          ..lift = -19 * arc
          ..bodyH = f.bodyH + 8 * arc
          ..body = f.body + Offset(0, -4 * arc)
          ..head = f.head + Offset(0, -4 * arc)
          ..fl0 = f.fl0 + Offset(0, -10 * arc)
          ..fr0 = f.fr0 + Offset(0, -10 * arc)
          ..fl1 = Offset.lerp(f.fl1, const Offset(58, 20), arc)!
          ..fr1 = Offset.lerp(f.fr1, const Offset(104, 16), arc)!
          ..bl1 = f.bl1 + Offset(6 * arc, 4 * arc)
          ..br1 = f.br1 + Offset(-6 * arc, 4 * arc)
          ..pupil = 1
          ..eyeOpen = 1.1;
        gaze = Offset(0.3, -0.9 * arc);
    }

    result.gaze = look != Offset.zero ? look : gaze;
    return result;
  }

  /// The side-on pose carrying the eyes, ears and mood of [front].
  static CatFigure _side(CatFigure front) {
    final s = CatFigure.side();
    final breath = front.bodyH - 49;
    return s
      ..bodyH = s.bodyH + breath * 0.6
      ..head = s.head + Offset(0, -breath * 0.3)
      ..eyeOpen = front.eyeOpen
      ..earBack = front.earBack
      ..earFlick = front.earFlick
      ..pupil = front.pupil
      ..blush = front.blush
      ..headRot = s.headRot + front.headRot;
  }

  /// Moves the legs of a side-on cat through its stride. [phase] is in
  /// radians; one turn is one stride. Each paw swings forward lifted and goes
  /// back on the floor about as fast as the cat moves, so it does not slide.
  static void _gait(CatFigure f, CatGait gait, double phase) {
    final (amp, raise, bob) = switch (gait) {
      CatGait.walk => (8.0, 4.0, 0.8),
      CatGait.trot => (10.5, 5.5, 1.4),
      CatGait.run => (15.0, 7.0, 2.2),
    };
    // Near back, near front, far back, far front.
    final (nb, nf, fb, ff) = switch (gait) {
      CatGait.walk => (0.0, math.pi / 2, math.pi, math.pi * 1.5),
      CatGait.trot => (0.0, math.pi, math.pi, 0.0),
      CatGait.run => (0.0, math.pi, 0.35, math.pi + 0.35),
    };
    Offset paw(Offset rest, double offset) {
      final a = phase + offset;
      return rest +
          Offset(amp * math.sin(a), -raise * math.max(0, math.cos(a)));
    }

    final up = -bob * (0.5 + 0.5 * math.cos(phase * 2));
    f
      ..fl1 = paw(f.fl1, nb)
      ..fr1 = paw(f.fr1, nf)
      ..bl1 = paw(f.bl1, fb)
      ..br1 = paw(f.br1, ff)
      ..body = f.body + Offset(0, up)
      ..fl0 = f.fl0 + Offset(0, up)
      ..fr0 = f.fr0 + Offset(0, up)
      ..bl0 = f.bl0 + Offset(0, up)
      ..br0 = f.br0 + Offset(0, up)
      ..head = f.head + Offset(0, up * 0.5 + bob * 0.4 * math.sin(phase * 2));
    if (gait == CatGait.run) {
      // Bounding: the body stretches and gathers, the tail streams back.
      f
        ..bodyW = f.bodyW + 6 * math.sin(phase)
        ..bodyRot = 0.06 * math.sin(phase + math.pi / 2)
        ..lift = -4 * math.max(0, math.sin(phase))
        ..tail1 = const Offset(22, 88)
        ..tail2 = const Offset(10, 80)
        ..tail3 = Offset(4, 72 + 3 * math.sin(phase));
    } else {
      f.tail3 = f.tail3 + Offset(2 * math.sin(phase), 0);
    }
  }

  // Tail from the swing, -1.7..1.7. On the floor it stays low.
  static void _tail(CatFigure f, double swing, {bool onFloor = false}) {
    if (onFloor) {
      f
        ..tail3 = Offset(152 + swing * 2, 92 - swing.abs() * 2)
        ..tail2 = Offset(158, 104);
      return;
    }
    f.tail3 = Offset(146 + 8 * swing, 74 - 2 * swing.abs());
  }

  /// How big the pupil is in each mood, 0 (a slit) to 1 (wide and round).
  static double pupilFor(CatMood mood) => switch (mood) {
    CatMood.grumpy => 0.05,
    CatMood.sleepy => 0.25,
    CatMood.content => 0.4,
    CatMood.musical => 0.5,
    CatMood.curious => 0.7,
    CatMood.playful => 0.85,
  };

  static void _mood(CatFigure f, CatMood mood, double t, bool still) {
    f.pupil = pupilFor(mood);
    switch (mood) {
      case CatMood.sleepy:
        f.eyeOpen *= 0.62;
      case CatMood.grumpy:
        f
          ..earBack = 0.7
          ..eyeOpen *= 0.72;
      case CatMood.curious:
        f
          ..eyeOpen *= 1.12
          ..headRot = still ? 0 : math.sin(t * math.pi * 2 * 2) * 0.05;
      case CatMood.playful || CatMood.musical || CatMood.content:
        break;
    }
  }
}

/// Which part of the cat a point is on. Pure, so a tap can be tested.
class CatHit {
  const CatHit._();

  /// [point] is in the figure's own units (facing right, before the lift).
  static CatPart partAt(CatFigure f, Offset point) {
    final p = point - Offset(0, f.lift);
    final d = p - f.head;
    if ((d - const Offset(0, 10.5)).distance <= 7.5) return CatPart.nose;
    if (d.dy >= 14 && d.dy <= 30 && d.dx.abs() <= 16) return CatPart.chin;
    final ex = d.dx / 34, ey = d.dy / 30;
    if (ex * ex + ey * ey <= 1) return CatPart.head;
    final reach = math.max(9.0, f.tailW);
    for (var i = 0; i <= 16; i++) {
      if ((_cubic(f, i / 16) - p).distance <= reach) return CatPart.tail;
    }
    return CatPart.body;
  }

  static Offset _cubic(CatFigure f, double t) {
    final u = 1 - t;
    return f.tail0 * (u * u * u) +
        f.tail1 * (3 * u * u * t) +
        f.tail2 * (3 * u * t * t) +
        f.tail3 * (t * t * t);
  }
}

/// Where the cat's moving parts are at one moment of its eight second loop.
/// Pure, so the motion can be tested without drawing anything.
class CatPose {
  const CatPose._();

  /// How open the eyes are: 1 open, 0 shut. Two blinks per loop, the second a
  /// quick double.
  static double eyes(double t) {
    double dip(double centre, double width) {
      final d = (t - centre).abs();
      return d >= width ? 0 : 1 - d / width;
    }

    final shut = math.max(
      dip(0.31, 0.018),
      math.max(dip(0.74, 0.016), dip(0.79, 0.016)),
    );
    return 1 - shut.clamp(0.0, 1.0);
  }

  /// The tail's swing, -1..1: three slow sways per loop.
  static double tail(double t) => math.sin(t * math.pi * 2 * 3);

  /// The chest's rise and fall in design units: a slow breath.
  static double breath(double t) => math.sin(t * math.pi * 2 * 4) * 0.7;

  /// A small flick of one ear, in design units, once per loop.
  static double ear(double t) {
    final d = (t - 0.58).abs();
    return d >= 0.03 ? 0 : (1 - d / 0.03) * 2.2;
  }
}
