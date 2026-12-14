import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart' show DragStartBehavior;
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/semantics.dart';

import '../../theme/kuro_colors.dart';
import '../../utils/haptics.dart';
import 'cat_brain.dart';
import 'cat_figure.dart';
import 'cat_palette.dart';

export 'cat_figure.dart' show CatPose;

/// What the About sheet's Treat button carries when it is dragged onto the
/// cat.
class CatTreat {
  const CatTreat();
}

/// A black cat with green eyes that lives on a ledge. It breathes, blinks,
/// walks about, looks at the finger and goes after it. It has moods, and a
/// thought bubble that depends on the mood:
///
/// * tap: it purrs (heart when content, ♪ when music is playing, Zzz when
///   sleepy, ? when curious, ! when grumpy, a sparkle when playful); a double
///   tap makes it hop or give a high five;
/// * tap its nose: a sneeze or a blep; tap its tail: it looks back, and a
///   second tap soon after makes it hiss;
/// * rub under its chin: it closes its eyes, and kept up it kneads;
/// * swipe across it: it rolls onto its back and shows its belly; rub the belly
///   and it kicks, rub it too much and it swats;
/// * drag it up: it dangles from the finger; let go and it lands, flick up and
///   it jumps;
/// * press and hold: it curls up and sleeps; a tap wakes it with a start;
/// * a finger anywhere else on the sheet is a toy: it walks, trots or runs
///   after it, crouches when the finger stays still, wiggles and pounces;
/// * five quick taps: it chases a ball of yarn;
/// * left alone it yawns, stretches, grooms, looks around, chases its tail,
///   wanders about, slips off the edge and peeks back in, and falls asleep
///   after a while.
///
/// It is drawn natively (no asset). With reduce-motion on it never changes
/// pose or place: touches only bring up a thought bubble.
class KuroCat extends StatefulWidget {
  const KuroCat({
    super.key,
    this.height = 150,
    this.pointer,
    this.listening = false,
    this.songId,
    this.toy,
    this.random,
    this.brain,
  });

  /// Height of the drawing; the width is the room given, and the cat walks
  /// across all of it.
  final double height;

  /// Where the finger is on the screen (global position), or null when it is
  /// not touching. The cat looks that way and goes after it.
  final ValueListenable<Offset?>? pointer;

  /// Music is playing: the cat bobs its head and sends up notes.
  final bool listening;

  /// The song playing now: a new one makes the ears flick.
  final String? songId;

  /// What the finger is: a laser dot, a feather, a toy mouse, or a finger.
  final CatToy? toy;

  /// Tests pass a seeded one to get the same idle moves every time.
  @visibleForTesting
  final math.Random? random;

  /// Tests pass their own brain to put the cat in a pose.
  @visibleForTesting
  final CatBrain? brain;

  @override
  State<KuroCat> createState() => KuroCatState();
}

/// A repaint signal the ticker pokes every frame.
class _Frame extends ChangeNotifier {
  void poke() => notifyListeners();
}

enum _Drag { none, roll, scratch, upOrDown, lift, stroke }

/// The cat's state. The About sheet's toy buttons call [rollYarn],
/// [toggleBox] and [giveTreat] through a key.
class KuroCatState extends State<KuroCat> with SingleTickerProviderStateMixin {
  late final CatBrain _brain = widget.brain ?? CatBrain(random: widget.random);
  late final Ticker _ticker = createTicker(_onTick);
  final _Frame _frame = _Frame();

  /// The cat's clock: time already spent before the ticker last started, plus
  /// the ticker's own time. Continuous across stops (reduce-motion stops it
  /// while nothing is happening).
  Duration _offset = Duration.zero;
  Duration _now = Duration.zero;
  Duration _lastNow = Duration.zero;

  Offset _look = Offset.zero;
  bool _still = false;

  /// Which way the drawing faces, -1..1. It passes through 0 when the cat
  /// turns, so the turn is a quick squeeze rather than a jump.
  double _flip = 1;

  /// The pose last drawn, and the one a change of action blends from.
  CatFigure? _shown;
  CatAction? _shownAction;
  CatFigure? _from;
  Duration _fromAt = Duration.zero;
  static const Duration _blend = Duration(milliseconds: 180);

  _Drag _drag = _Drag.none;
  double _dragDx = 0;
  double _dragDy = 0;

  /// The finger from the page: down on the cat, or away from it (a toy).
  bool _down = false;
  bool _strokeOnCat = false;
  final List<(Duration, double)> _trail = [];

  /// A swipe this long, sideways, rolls the cat.
  static const double _rollDistance = 36;

  /// The touch box around the cat, in design units either side of its middle.
  static const double _hitHalf = 75;

  double get _scale => widget.height / _CatPainter.sheetHeight;

  /// The cat's mind (tests look at what it is doing).
  @visibleForTesting
  CatBrain get debugBrain => _brain;

  @override
  void initState() {
    super.initState();
    _brain
      ..setListening(widget.listening, Duration.zero)
      ..setSong(widget.songId, Duration.zero)
      ..toy = widget.toy;
    _flip = _brain.facing.toDouble();
    widget.pointer?.addListener(_onPointer);
  }

  @override
  void didUpdateWidget(KuroCat oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.pointer != widget.pointer) {
      oldWidget.pointer?.removeListener(_onPointer);
      widget.pointer?.addListener(_onPointer);
    }
    if (oldWidget.listening != widget.listening) {
      _brain.setListening(widget.listening, _now);
      _run();
    }
    if (oldWidget.songId != widget.songId) {
      _brain.setSong(widget.songId, _now);
      _run();
    }
    if (oldWidget.toy != widget.toy) {
      _brain.toy = widget.toy;
      _frame.poke();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _still = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    _brain.reduceMotion = _still;
    if (_still) {
      if (_brain.bubblesAt(_now).isEmpty) _halt();
      _frame.poke();
    } else {
      _run();
    }
  }

  @override
  void dispose() {
    widget.pointer?.removeListener(_onPointer);
    _ticker.dispose();
    _frame.dispose();
    super.dispose();
  }

  void _run() {
    if (!_ticker.isActive) _ticker.start();
  }

  void _halt() {
    if (!_ticker.isActive) return;
    _offset = _now;
    _ticker.stop();
  }

  void _onTick(Duration elapsed) {
    _now = _offset + elapsed;
    final dt = (_now - _lastNow).inMicroseconds / 1e6;
    _lastNow = _now;
    _brain.tick(_now);
    for (final e in _brain.takeFeedback()) {
      _feel(e);
    }
    final want = _brain.facing.toDouble();
    if (_still) {
      _flip = want;
    } else if (_flip != want) {
      final step = dt.clamp(0.0, 0.1) / 0.16 * 2;
      _flip = want > _flip
          ? math.min(want, _flip + step)
          : math.max(want, _flip - step);
    }
    if (_still && _brain.bubblesAt(_now).isEmpty) _halt();
    _frame.poke();
  }

  // ---- the finger on the page ----

  void _onPointer() {
    final at = widget.pointer?.value;
    final box = context.findRenderObject();
    if (box is! RenderBox || !box.hasSize) return;
    if (at == null) {
      if (_down && !_strokeOnCat) _letGo();
      _down = false;
      _strokeOnCat = false;
      if (_look != Offset.zero) setState(() => _look = Offset.zero);
      return;
    }
    final s = _scale;
    final local = box.globalToLocal(at);
    final catX = box.size.width / 2 + _brain.x * s;
    if (!_down) {
      _down = true;
      _trail.clear();
      _strokeOnCat =
          (local.dx - catX).abs() <= _hitHalf * s &&
          local.dy >= 0 &&
          local.dy <= box.size.height;
    }
    final d = local - Offset(catX, box.size.height / 2);
    final next = Offset(
      (d.dx / 160).clamp(-1.0, 1.0),
      (d.dy / 160).clamp(-1.0, 1.0),
    );
    if (next != _look) setState(() => _look = next);
    if (_strokeOnCat) return;

    // Anywhere else it is a toy to go after.
    final wx = (local.dx - box.size.width / 2) / s;
    final wy = local.dy / s - _CatPainter.headroom;
    _brain.finger(wx, _now, y: wy);
    _trail
      ..add((_now, wx))
      ..removeWhere((e) => _now - e.$1 > const Duration(milliseconds: 120));
    _run();
    _frame.poke();
  }

  /// The finger lifts: a toy mouse slides on at the finger's speed.
  void _letGo() {
    var vx = 0.0;
    if (_trail.length >= 2) {
      final a = _trail.first, b = _trail.last;
      final dt = (b.$1 - a.$1).inMicroseconds / 1e6;
      if (dt > 0.01) vx = (b.$2 - a.$2) / dt;
    }
    final last = _trail.isEmpty ? null : _trail.last.$2;
    _brain.finger(null, _now);
    if (last != null) _brain.flick(last, vx, _now);
  }

  // ---- touches on the cat ----

  void _feel(CatFeedback feedback) {
    switch (feedback) {
      case CatFeedback.none:
        return;
      case CatFeedback.tick:
        KuroHaptics.tick();
      case CatFeedback.light:
        KuroHaptics.light();
      case CatFeedback.medium:
        KuroHaptics.medium();
    }
    if (_still) _run();
    _frame.poke();
  }

  /// The part of the cat under a point in the touch box.
  CatPart _partAt(Offset local) {
    final figure = _shown;
    if (figure == null) return CatPart.head;
    final s = _scale;
    final dir = _flip < 0 ? -1.0 : 1.0;
    final x = local.dx / s + 80 - _hitHalf;
    final y =
        local.dy / s - _CatPainter.headroom - figure.sink * CatFigure.sinkDepth;
    return CatHit.partAt(figure, Offset(80 + (x - 80) * dir, y));
  }

  void _tapAt(Offset local) => _feel(_brain.touch(_partAt(local), _now));
  void _pet() => _feel(_brain.tap(_now));
  void _roll() => _feel(_brain.roll(_now));
  void _lieDown() => _feel(_brain.lieDown(_now));
  void _boop() => _feel(_brain.touch(CatPart.nose, _now));
  void _scratch() => _feel(_brain.scratch(_now));
  void _feather() => _feel(_brain.featherPlay(_now));

  /// Rolls a ball of yarn across; the cat runs after it.
  void rollYarn() => _feel(_brain.rollYarn(_now));

  /// Puts a box down beside the cat, or takes it away.
  void toggleBox() => _feel(_brain.toggleBox(_now));

  /// A fish treat: in front of the cat, or where it was dropped ([global]).
  void giveTreat({Offset? global}) {
    double? at;
    final box = context.findRenderObject();
    if (global != null && box is RenderBox && box.hasSize) {
      at = (box.globalToLocal(global).dx - box.size.width / 2) / _scale;
    }
    _feel(_brain.feed(_now, at: at));
  }

  void _startDrag(Offset local, {required bool vertical}) {
    _dragDx = 0;
    _dragDy = 0;
    _drag = _partAt(local) == CatPart.chin
        ? _Drag.scratch
        : vertical
        ? _Drag.upOrDown
        : _Drag.roll;
  }

  void _onDragUpdate(DragUpdateDetails d) {
    _dragDx += d.delta.dx;
    _dragDy += d.delta.dy;
    switch (_drag) {
      case _Drag.scratch:
        _scratch();
      case _Drag.roll:
        if (_dragDx.abs() >= _rollDistance) {
          _drag = _Drag.none;
          _roll();
        }
      case _Drag.upOrDown:
        if (_dragDy <= -10) {
          _drag = _Drag.lift;
          _feel(_brain.pickUp(_now));
        } else if (_dragDy >= 20) {
          // Stroked down its back: a pet.
          _drag = _Drag.stroke;
          _pet();
        }
      case _Drag.lift:
        _brain.hold(-_dragDy / _scale);
        _frame.poke();
      case _Drag.none || _Drag.stroke:
        break;
    }
  }

  void _onDragEnd(DragEndDetails d) {
    if (_drag == _Drag.lift) {
      // A quick flick up throws it into a jump; otherwise it is put down.
      final fast = d.velocity.pixelsPerSecond.dy < -900;
      _feel(fast ? _brain.jump(_now) : _brain.drop(_now));
    }
    _drag = _Drag.none;
  }

  void _onDragCancel() {
    if (_drag == _Drag.lift) _feel(_brain.drop(_now));
    _drag = _Drag.none;
  }

  /// The pose for this frame, blended for a moment from the last one when
  /// the action changes so no change is a jump.
  CatFigure _figureAt(Duration now, Offset look) {
    final action = _brain.action;
    final dir = _flip < 0 ? -1.0 : 1.0;
    final target = CatMotion.resolve(
      action,
      p: _brain.progress(now),
      seconds: _brain.secondsIn(now),
      t: (now.inMicroseconds % 8000000) / 8000000,
      mood: _brain.moodAt(now),
      listening: _brain.listening,
      look: Offset(look.dx * dir, look.dy),
      still: _still,
      gait: _brain.gaitNow,
      stride: _brain.stride,
      hold: _brain.holdLift,
    );
    if (action != _shownAction) {
      _from = _shownAction == null || _still ? null : _shown;
      _fromAt = now;
      _shownAction = action;
    }
    var figure = target;
    final from = _from;
    if (from != null) {
      final q = (now - _fromAt).inMicroseconds / _blend.inMicroseconds;
      if (q < 1) {
        figure = CatFigure.lerp(from, target, Curves.easeOut.transform(q));
      } else {
        _from = null;
      }
    }
    return _shown = figure;
  }

  @override
  Widget build(BuildContext context) {
    final kuro = context.kuro;
    final pal = CatPalette.forLook(isLight: kuro.isLight);
    final s = _scale;
    return Semantics(
      button: true,
      label:
          'A black cat with green eyes. Tap to pet it, tap its nose, rub under '
          'its chin, swipe to roll it over, drag it up to lift it, press and '
          'hold to make it sleep. Move a finger beside it and it gives chase.',
      customSemanticsActions: {
        const CustomSemanticsAction(label: 'Boop its nose'): _boop,
        const CustomSemanticsAction(label: 'Scratch its chin'): _scratch,
        const CustomSemanticsAction(label: 'Give a treat'): giveTreat,
        const CustomSemanticsAction(label: 'Play with the feather'): _feather,
        const CustomSemanticsAction(label: 'Roll over'): _roll,
        const CustomSemanticsAction(label: 'Put to sleep'): _lieDown,
      },
      child: DragTarget<CatTreat>(
        onAcceptWithDetails: (d) =>
            giveTreat(global: d.offset + const Offset(22, 22)),
        builder: (context, candidates, rejected) => SizedBox(
          height: widget.height,
          width: double.infinity,
          child: LayoutBuilder(
            builder: (context, box) {
              final width = box.maxWidth;
              _brain.setFloor(width.isFinite ? width / s / 2 - 76 : 0);
              return Stack(
                children: [
                  Positioned.fill(
                    child: RepaintBoundary(
                      child: TweenAnimationBuilder<Offset>(
                        tween: Tween<Offset>(end: _look),
                        duration: const Duration(milliseconds: 220),
                        curve: Curves.easeOut,
                        builder: (context, look, _) => AnimatedBuilder(
                          animation: _frame,
                          builder: (context, _) =>
                              _paint(context, pal, kuro, look),
                        ),
                      ),
                    ),
                  ),
                  AnimatedBuilder(
                    animation: _frame,
                    builder: (context, child) => Positioned(
                      left: width / 2 + (_brain.x - _hitHalf) * s,
                      top: 0,
                      width: _hitHalf * 2 * s,
                      height: widget.height,
                      child: child!,
                    ),
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      // A drag is judged by where the finger first went
                      // down (the chin, or anywhere else).
                      dragStartBehavior: DragStartBehavior.down,
                      onTapUp: (d) => _tapAt(d.localPosition),
                      onLongPress: _lieDown,
                      onHorizontalDragStart: (d) =>
                          _startDrag(d.localPosition, vertical: false),
                      onHorizontalDragUpdate: _onDragUpdate,
                      onHorizontalDragEnd: _onDragEnd,
                      onHorizontalDragCancel: _onDragCancel,
                      onVerticalDragStart: (d) =>
                          _startDrag(d.localPosition, vertical: true),
                      onVerticalDragUpdate: _onDragUpdate,
                      onVerticalDragEnd: _onDragEnd,
                      onVerticalDragCancel: _onDragCancel,
                      child: const SizedBox.expand(),
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _paint(
    BuildContext context,
    CatPalette pal,
    KuroColors kuro,
    Offset look,
  ) {
    final now = _now;
    final b = _brain;
    final figure = _figureAt(now, look);
    final action = b.action;
    final toy = b.toy;
    final finger = b.fingerX;
    final inBox =
        (action == CatAction.intoBox && b.progress(now) > 0.4) ||
        action == CatAction.inBox ||
        (action == CatAction.outBox && b.progress(now) < 0.55);
    final yarn = b.yarnAt(now);
    return CustomPaint(
      painter: _CatPainter(
        figure: figure,
        palette: pal,
        kuro: kuro,
        catX: b.x,
        flip: _flip,
        bubbles: [
          for (final bubble in b.bubblesAt(now))
            _BubbleDraw(
              bubble.kind,
              (now - bubble.start).inMicroseconds /
                  CatBrain.bubbleLife.inMicroseconds,
              bubble.slot,
            ),
        ],
        yarn: yarn == null ? null : (yarn, b.progress(now)),
        laser: toy == CatToy.laser ? finger : null,
        feather: toy == CatToy.feather && finger != null
            ? Offset(finger, b.fingerY)
            : null,
        mouse: toy == CatToy.mouse && b.mouseX != null
            ? (b.mouseX!, b.mouseFacing)
            : null,
        boxX: b.boxX,
        catInBox: inBox,
        treat: b.treatX == null ? null : (b.treatX!, b.treatLeft(now)),
        seconds: now.inMicroseconds / 1e6,
      ),
    );
  }
}

class _BubbleDraw {
  const _BubbleDraw(this.kind, this.q, this.slot);

  final CatBubbleKind kind;

  /// 0..1 through its life.
  final double q;
  final int slot;
}

/// The cat curled up asleep, drawn once: no clock, no touches, no sound.
/// For quiet places with nothing to show yet (an empty list), where a live
/// cat would cost frames and pull the eye.
class CatStill extends StatelessWidget {
  const CatStill({super.key, this.height = 96});

  final double height;

  /// The pose: asleep, eyes shut, nothing moving.
  static CatFigure figure() => CatMotion.resolve(
    CatAction.sleep,
    p: 0.5,
    seconds: 0,
    t: 0,
    mood: CatMood.sleepy,
    still: true,
  );

  @override
  Widget build(BuildContext context) {
    final kuro = context.kuro;
    return ExcludeSemantics(
      child: SizedBox(
        height: height,
        width: height * 200 / _CatPainter.sheetHeight,
        child: RepaintBoundary(
          child: CustomPaint(
            painter: _CatPainter(
              figure: figure(),
              palette: CatPalette.forLook(isLight: kuro.isLight),
              kuro: kuro,
              catX: 0,
              flip: 1,
              bubbles: const [],
              seconds: 0,
              raise: 18,
            ),
          ),
        ),
      ),
    );
  }
}

/// An empty state with the sleeping cat over a title and a line of detail.
class CatEmpty extends StatelessWidget {
  const CatEmpty({super.key, required this.title, this.detail, this.action});

  final String title;
  final String? detail;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final kuro = context.kuro;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 32),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const CatStill(),
          const SizedBox(height: 8),
          Text(
            title,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: kuro.ink,
              fontSize: 17,
              fontWeight: FontWeight.w700,
            ),
          ),
          if (detail != null) ...[
            const SizedBox(height: 4),
            Text(
              detail!,
              textAlign: TextAlign.center,
              style: TextStyle(color: kuro.inkMuted, fontSize: 13.5),
            ),
          ],
          if (action != null) ...[const SizedBox(height: 18), action!],
        ],
      ),
    );
  }
}

class _CatPainter extends CustomPainter {
  const _CatPainter({
    required this.figure,
    required this.palette,
    required this.kuro,
    required this.catX,
    required this.flip,
    required this.bubbles,
    required this.seconds,
    this.yarn,
    this.laser,
    this.feather,
    this.mouse,
    this.boxX,
    this.catInBox = false,
    this.treat,
    this.raise = 0,
  });

  /// Draws everything this many design units higher, into the room kept for
  /// thought bubbles: a still cat has none, and its sleeping chin needs it.
  final double raise;

  /// The drawing sheet is 160 wide and this tall: the cat on the floor with
  /// room above for a thought bubble.
  static const double sheetHeight = 144;
  static const double headroom = 24;

  /// The floor line on the sheet (before the headroom).
  static const double _floorY = 117;

  final CatFigure figure;
  final CatPalette palette;
  final KuroColors kuro;
  final List<_BubbleDraw> bubbles;

  /// Where the cat is (design units from the middle) and which way it faces,
  /// -1..1.
  final double catX;
  final double flip;

  /// The clock, for the toys' own small movements.
  final double seconds;

  /// The ball of yarn (where, how far through the chase), or null.
  final (double, double)? yarn;

  /// The laser dot on the floor, the feather on its string, the toy mouse
  /// (where, which way it faces), the box, the fish treat (where, how much
  /// is left). All in design units from the middle.
  final double? laser;
  final Offset? feather;
  final (double, int)? mouse;
  final double? boxX;
  final bool catInBox;
  final (double, double)? treat;

  CatPalette get _p => palette;

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.height / sheetHeight;

    canvas.save();
    canvas.clipRect(Offset.zero & size);
    canvas.translate(size.width / 2 - 80 * s, 0);
    canvas.scale(s);
    canvas.translate(0, headroom - raise);
    // From here x 80 is the middle of the floor.

    final box = boxX;
    if (box != null) {
      _boxBack(canvas, 80 + box);
      if (!catInBox) _boxFront(canvas, 80 + box);
    }

    canvas.save();
    canvas.translate(catX, 0);
    final mirror = flip.abs() < 0.12 ? (flip < 0 ? -0.12 : 0.12) : flip;
    canvas.translate(80, 0);
    canvas.scale(mirror, 1);
    canvas.translate(-80, 0);
    canvas.translate(
      80,
      _floorY + figure.lift + figure.sink * CatFigure.sinkDepth,
    );
    canvas.rotate(figure.tilt);
    canvas.translate(-80, -_floorY);
    _figure(canvas);
    canvas.restore();

    if (box != null && catInBox) _boxFront(canvas, 80 + box);

    final fish = treat;
    if (fish != null) _fish(canvas, Offset(80 + fish.$1, 113), fish.$2);
    final toyMouse = mouse;
    if (toyMouse != null) {
      _mouse(canvas, Offset(80 + toyMouse.$1, 112), toyMouse.$2);
    }
    final dot = laser;
    if (dot != null) _laser(canvas, Offset(80 + dot, 115));
    final ball = yarn;
    if (ball != null) {
      final (x, p) = ball;
      final fade = math.sin(p * math.pi).clamp(0.0, 1.0);
      _yarn(
        canvas,
        Offset(
          80 + x,
          _floorY - 7 - math.sin(p * math.pi * 2 * 5).abs() * 9 * fade,
        ),
        p,
      );
    }
    final wand = feather;
    if (wand != null) {
      _feather(canvas, Offset(80 + wand.dx, wand.dy.clamp(8.0, 108.0)));
    }

    canvas.save();
    canvas.translate(catX, 0);
    for (final b in bubbles) {
      _bubble(canvas, b, flip < 0 ? -1 : 1);
    }
    canvas.restore();
    canvas.restore();
  }

  // ---- toys ----

  void _laser(Canvas canvas, Offset at) {
    final flicker = 1 + 0.12 * math.sin(seconds * 31);
    canvas.drawCircle(
      at,
      6.5 * flicker,
      Paint()..color = _p.laser.withOpacity(0.22),
    );
    canvas.drawCircle(at, 2.6, Paint()..color = _p.laser);
    canvas.drawCircle(at, 1, Paint()..color = const Color(0xE6FFFFFF));
  }

  void _feather(Canvas canvas, Offset at) {
    final sway = math.sin(seconds * 3.1) * 0.25;
    // The string comes down from above the drawing.
    canvas.drawLine(
      Offset(at.dx + 14, -headroom),
      at.translate(0, -12),
      Paint()
        ..strokeWidth = 1
        ..color = kuro.inkMuted,
    );
    canvas.save();
    canvas.translate(at.dx, at.dy);
    canvas.rotate(sway);
    canvas.drawOval(
      Rect.fromCenter(center: Offset.zero, width: 9, height: 26),
      Paint()..color = _p.feather,
    );
    canvas.drawLine(
      const Offset(0, -12),
      const Offset(0, 14),
      Paint()
        ..strokeWidth = 1
        ..color = _p.feather.withOpacity(0.5),
    );
    canvas.restore();
  }

  void _mouse(Canvas canvas, Offset at, int facing) {
    canvas.save();
    canvas.translate(at.dx, at.dy);
    canvas.scale(facing.toDouble(), 1);
    final body = Paint()..color = _p.toyMouse;
    canvas.drawPath(
      Path()
        ..moveTo(-7, 3)
        ..quadraticBezierTo(-14, 6, -18, 1),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2
        ..strokeCap = StrokeCap.round
        ..color = _p.toyMouse,
    );
    canvas.drawOval(
      Rect.fromCenter(center: Offset.zero, width: 16, height: 9),
      body,
    );
    canvas.drawCircle(const Offset(4, -4), 2.6, body);
    canvas.drawCircle(const Offset(8.2, 0.5), 1.1, Paint()..color = _p.heart);
    canvas.restore();
  }

  void _boxBack(Canvas canvas, double x) {
    // The inside of the box and its open flaps.
    final shade = Paint()..color = _p.boxShade;
    canvas.drawRect(Rect.fromLTRB(x - 44, 80, x + 44, 117), shade);
    for (final side in [-1.0, 1.0]) {
      canvas.drawPath(
        Path()
          ..moveTo(x + side * 44, 86)
          ..lineTo(x + side * 58, 74)
          ..lineTo(x + side * 40, 78)
          ..close(),
        shade,
      );
    }
  }

  void _boxFront(Canvas canvas, double x) {
    final rect = Rect.fromLTRB(x - 48, 86, x + 48, 121);
    canvas.drawRect(rect, Paint()..color = _p.box);
    canvas.drawRect(
      rect,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2
        ..color = _p.boxShade,
    );
    // Tape across the front.
    canvas.drawRect(
      Rect.fromLTRB(x - 7, 86, x + 7, 121),
      Paint()..color = _p.boxShade.withOpacity(0.35),
    );
  }

  void _fish(Canvas canvas, Offset at, double left) {
    if (left <= 0.02) return;
    canvas.save();
    canvas.translate(at.dx, at.dy);
    canvas.scale(0.35 + 0.65 * left);
    final paint = Paint()..color = _p.fish;
    canvas.drawOval(
      Rect.fromCenter(center: Offset.zero, width: 16, height: 8),
      paint,
    );
    canvas.drawPath(
      Path()
        ..moveTo(-7, 0)
        ..lineTo(-13, -5)
        ..lineTo(-13, 5)
        ..close(),
      paint,
    );
    canvas.drawCircle(const Offset(4.5, -1), 0.9, Paint()..color = _p.pupil);
    canvas.restore();
  }

  // ---- the cat ----

  Paint get _fur => Paint()..color = _p.fur;

  Paint get _outline => Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = _p.rimWidth
    ..strokeJoin = StrokeJoin.round
    ..strokeCap = StrokeCap.round
    ..color = _p.rim;

  void _shape(Canvas canvas, Path path) {
    canvas.drawPath(path, _fur);
    canvas.drawPath(path, _outline);
  }

  void _figure(Canvas canvas) {
    final f = figure;
    if (!f.tailFront) _tail(canvas);
    _limb(canvas, f.bl0, f.bl1);
    _limb(canvas, f.br0, f.br1);
    _body(canvas);
    _limb(canvas, f.fl0, f.fl1);
    _limb(canvas, f.fr0, f.fr1);
    if (f.tailFront) _tail(canvas);
    _head(canvas);
  }

  void _stroke(Canvas canvas, Path path, double width) {
    final base = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    canvas.drawPath(
      path,
      base
        ..strokeWidth = width + _p.rimWidth * 2
        ..color = _p.rim,
    );
    canvas.drawPath(
      path,
      base
        ..strokeWidth = width
        ..color = _p.fur,
    );
  }

  void _limb(Canvas canvas, Offset a, Offset b) {
    _stroke(
      canvas,
      Path()
        ..moveTo(a.dx, a.dy)
        ..lineTo(b.dx, b.dy),
      figure.limbW,
    );
  }

  void _tail(Canvas canvas) {
    final f = figure;
    _stroke(
      canvas,
      Path()
        ..moveTo(f.tail0.dx, f.tail0.dy)
        ..cubicTo(
          f.tail1.dx,
          f.tail1.dy,
          f.tail2.dx,
          f.tail2.dy,
          f.tail3.dx,
          f.tail3.dy,
        ),
      f.tailW,
    );
  }

  void _body(Canvas canvas) {
    final f = figure;
    canvas.save();
    canvas.translate(f.body.dx, f.body.dy);
    canvas.rotate(f.bodyRot);
    final rect = RRect.fromRectAndRadius(
      Rect.fromCenter(center: Offset.zero, width: f.bodyW, height: f.bodyH),
      Radius.circular(math.min(f.bodyW, f.bodyH) / 2),
    );
    _shape(canvas, Path()..addRRect(rect));
    if (f.belly > 0) {
      canvas.drawOval(
        Rect.fromCenter(
          center: const Offset(0, 1),
          width: f.bodyW * 0.7,
          height: f.bodyH * 0.5,
        ),
        Paint()..color = _p.furLift.withOpacity(0.7 * f.belly),
      );
    }
    canvas.restore();
  }

  void _head(Canvas canvas) {
    final f = figure;
    final gaze = f.gaze;
    canvas.save();
    canvas.translate(f.head.dx + gaze.dx * 3, f.head.dy + gaze.dy * 1.5);
    canvas.rotate(f.headRot + gaze.dx * 0.07);

    // Ears: laid back they spread and drop.
    for (final side in [-1.0, 1.0]) {
      final lift = side < 0 ? f.earFlick : 0.0;
      final back = f.earBack;
      final tip = Offset(side * (27 + 9 * back), -38 - lift + 15 * back);
      _shape(
        canvas,
        Path()
          ..moveTo(side * 26, -10)
          ..lineTo(tip.dx, tip.dy)
          ..lineTo(side * 8, -22)
          ..close(),
      );
      canvas.drawPath(
        Path()
          ..moveTo(side * 22, -14)
          ..lineTo(side * (23 + 7 * back), -30 - lift + 12 * back)
          ..lineTo(side * 12, -21)
          ..close(),
        Paint()..color = _p.furLift.withOpacity(0.85),
      );
    }
    _shape(
      canvas,
      Path()
        ..addOval(Rect.fromCenter(center: Offset.zero, width: 64, height: 52)),
    );

    if (f.blush > 0) {
      for (final side in [-1.0, 1.0]) {
        canvas.drawCircle(
          Offset(side * 21, 9),
          4.8,
          Paint()..color = _p.heart.withOpacity(0.38 * f.blush),
        );
      }
    }

    for (final side in [-1.0, 1.0]) {
      _eye(canvas, Offset(side * 12 + f.gaze.dx * 2.2, 2 + f.gaze.dy * 1.6));
    }

    // Nose, mouth, whiskers.
    canvas.drawPath(
      Path()
        ..moveTo(-3, 9)
        ..lineTo(3, 9)
        ..lineTo(0, 12.4)
        ..close(),
      Paint()..color = _p.nose,
    );
    if (f.tongue > 0.05) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(
            center: Offset(0, 16 + 2.2 * f.tongue),
            width: 5.4,
            height: 2 + 5 * f.tongue,
          ),
          const Radius.circular(2.7),
        ),
        Paint()..color = _p.mouthInside,
      );
    }
    final mouth = f.mouth;
    if (mouth > 0.05) {
      canvas.drawOval(
        Rect.fromCenter(
          center: Offset(0, 16.5 + 1.5 * mouth),
          width: 6 + 7 * mouth,
          height: 3 + 9 * mouth,
        ),
        Paint()..color = _p.mouthInside,
      );
    } else {
      final thin = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5
        ..strokeCap = StrokeCap.round
        ..color = _p.furLift;
      for (final x in [-2.8, 2.8]) {
        canvas.drawArc(
          Rect.fromCenter(center: Offset(x, 14.2), width: 5.6, height: 5),
          0,
          math.pi,
          false,
          thin,
        );
      }
    }
    final whisker = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2
      ..strokeCap = StrokeCap.round
      ..color = _p.whisker.withOpacity(0.8);
    for (final side in [-1.0, 1.0]) {
      for (var k = 0; k < 3; k++) {
        canvas.drawLine(
          Offset(side * 20, 6 + k * 3.4),
          Offset(side * 35, 2 + k * 6.2),
          whisker,
        );
      }
    }
    canvas.restore();
  }

  void _eye(Canvas canvas, Offset c) {
    final f = figure;
    final lid = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.2
      ..strokeCap = StrokeCap.round
      ..color = _p.iris;
    if (f.eyeHappy > 0.5) {
      // Content: a little arch.
      canvas.drawPath(
        Path()
          ..moveTo(c.dx - 4.8, c.dy + 1)
          ..quadraticBezierTo(c.dx, c.dy - 4, c.dx + 4.8, c.dy + 1),
        lid,
      );
      return;
    }
    if (f.eyeOpen < 0.18) {
      // Shut: a relaxed line, bowed down.
      canvas.drawPath(
        Path()
          ..moveTo(c.dx - 4.6, c.dy)
          ..quadraticBezierTo(c.dx, c.dy + 2.6, c.dx + 4.6, c.dy),
        lid,
      );
      return;
    }
    // A round eye: a blink squeezes it from top and bottom, a wide-eyed
    // moment makes it a little bigger all round.
    final w = _eyeSize * math.max(1.0, f.eyeOpen);
    final h = _eyeSize * f.eyeOpen;
    canvas.drawOval(
      Rect.fromCenter(center: c, width: w, height: h),
      Paint()..color = _p.iris,
    );
    // The pupil follows the mood: a narrow slit when grumpy, round and
    // growing as the cat gets curious, playful or startled.
    final pw = 2 + 5.6 * f.pupil;
    final ph = math.min(h * 0.86, math.max(pw, h * 0.75 * (1 - f.pupil)));
    canvas.drawOval(
      Rect.fromCenter(center: c, width: pw, height: math.max(1.6, ph)),
      Paint()..color = _p.pupil,
    );
    // Two catch-lights: a big one up-left, a small one down-right.
    final shine = Paint()..color = const Color(0xE6FFFFFF);
    canvas.drawCircle(c.translate(-w * 0.17, -h * 0.22), 1.7, shine);
    if (h > 6) canvas.drawCircle(c.translate(w * 0.18, h * 0.2), 0.8, shine);
  }

  /// The eyes are round, this wide when fully open.
  static const double _eyeSize = 11.6;

  // ---- thought bubbles ----

  /// [dir] -1 puts the bubble over a cat facing left, with its trail of
  /// little bubbles leading back to the head.
  void _bubble(Canvas canvas, _BubbleDraw b, int dir) {
    final q = b.q.clamp(0.0, 1.0);
    final pop = Curves.easeOutBack.transform((q / 0.2).clamp(0.0, 1.0));
    final fade = q < 0.72 ? 1.0 : (1 - (q - 0.72) / 0.28).clamp(0.0, 1.0);
    final centre = Offset(
      80 + (33 + (b.slot - 1) * 14.0) * dir,
      25 - 14 * Curves.easeOut.transform(q),
    );

    canvas.saveLayer(
      centre.translate(-30, -26) & const Size(60, 60),
      Paint()..color = Color.fromRGBO(0, 0, 0, fade),
    );
    canvas.translate(centre.dx, centre.dy);
    canvas.scale(pop);

    final fill = Paint()..color = kuro.card;
    final line = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2
      ..color = kuro.ink.withOpacity(0.28);
    final body = RRect.fromRectAndRadius(
      Rect.fromCenter(center: Offset.zero, width: 30, height: 24),
      const Radius.circular(12),
    );
    canvas.drawRRect(body, fill);
    canvas.drawRRect(body, line);
    // The little trail of bubbles down to the head.
    for (final (c, r) in [
      (Offset(-13.0 * dir, 16), 3.4),
      (Offset(-19.0 * dir, 23), 2.2),
    ]) {
      canvas.drawCircle(c, r, fill);
      canvas.drawCircle(c, r, line);
    }

    _symbol(canvas, b.kind);
    canvas.restore();
  }

  void _symbol(Canvas canvas, CatBubbleKind kind) {
    final stroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    switch (kind) {
      case CatBubbleKind.heart:
        _heart(canvas, const Offset(0, 0.5), 5.6, _p.heart);
      case CatBubbleKind.note:
        final ink = kuro.ink;
        canvas.save();
        canvas.translate(-3, 5.5);
        canvas.rotate(-0.4);
        canvas.drawOval(
          Rect.fromCenter(center: Offset.zero, width: 7.4, height: 5.4),
          Paint()..color = ink,
        );
        canvas.restore();
        canvas.drawPath(
          Path()
            ..moveTo(0.2, 4.6)
            ..lineTo(0.2, -7)
            ..quadraticBezierTo(2.5, -4, 5.4, -3),
          stroke
            ..strokeWidth = 1.9
            ..color = ink,
        );
      case CatBubbleKind.zzz:
        stroke
          ..strokeWidth = 1.7
          ..color = kuro.ink.withOpacity(0.85);
        for (final (o, r) in [
          (const Offset(-6.5, 5), 2.6),
          (const Offset(-1, 0), 3.4),
          (const Offset(5.5, -5.5), 4.2),
        ]) {
          canvas.drawPath(
            Path()
              ..moveTo(o.dx - r, o.dy - r)
              ..lineTo(o.dx + r, o.dy - r)
              ..lineTo(o.dx - r, o.dy + r)
              ..lineTo(o.dx + r, o.dy + r),
            stroke,
          );
        }
      case CatBubbleKind.exclaim:
        stroke
          ..strokeWidth = 3
          ..color = kuro.danger;
        canvas.drawLine(const Offset(0, -7), const Offset(0, 2), stroke);
        canvas.drawCircle(
          const Offset(0, 7),
          1.9,
          Paint()..color = kuro.danger,
        );
      case CatBubbleKind.question:
        stroke
          ..strokeWidth = 2.4
          ..color = kuro.ink;
        canvas.drawPath(
          Path()
            ..moveTo(-4, -4.5)
            ..arcTo(
              Rect.fromCircle(center: const Offset(0, -4.5), radius: 4),
              math.pi,
              math.pi * 1.4,
              false,
            )
            ..quadraticBezierTo(0.5, 1.2, 0, 2.2),
          stroke,
        );
        canvas.drawCircle(const Offset(0, 7), 1.7, Paint()..color = kuro.ink);
      case CatBubbleKind.sparkle:
        _star(canvas, const Offset(-1.5, 1), 7.6, kuro.accent);
        _star(canvas, const Offset(6, -6), 3.4, kuro.accent);
    }
  }

  void _star(Canvas canvas, Offset c, double r, Color color) {
    canvas.drawPath(
      Path()
        ..moveTo(c.dx, c.dy - r)
        ..quadraticBezierTo(c.dx, c.dy, c.dx + r, c.dy)
        ..quadraticBezierTo(c.dx, c.dy, c.dx, c.dy + r)
        ..quadraticBezierTo(c.dx, c.dy, c.dx - r, c.dy)
        ..quadraticBezierTo(c.dx, c.dy, c.dx, c.dy - r)
        ..close(),
      Paint()..color = color,
    );
  }

  void _heart(Canvas canvas, Offset c, double r, Color color) {
    canvas.drawPath(
      Path()
        ..moveTo(c.dx, c.dy + r * 0.9)
        ..cubicTo(
          c.dx - r * 1.7,
          c.dy + r * 0.1,
          c.dx - r * 0.9,
          c.dy - r * 1.2,
          c.dx,
          c.dy - r * 0.35,
        )
        ..cubicTo(
          c.dx + r * 0.9,
          c.dy - r * 1.2,
          c.dx + r * 1.7,
          c.dy + r * 0.1,
          c.dx,
          c.dy + r * 0.9,
        ),
      Paint()..color = color,
    );
  }

  void _yarn(Canvas canvas, Offset at, double progress) {
    const r = 7.0;
    canvas.drawCircle(at, r, Paint()..color = kuro.accent);
    final stroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5
      ..strokeCap = StrokeCap.round
      ..color = kuro.background.withOpacity(0.85);
    canvas.drawArc(
      Rect.fromCircle(center: at, radius: r * 0.62),
      progress * 12,
      3.4,
      false,
      stroke,
    );
    canvas.drawArc(
      Rect.fromCircle(center: at, radius: r * 0.3),
      -progress * 9,
      3.0,
      false,
      stroke,
    );
  }

  @override
  bool shouldRepaint(_CatPainter old) => true;
}
