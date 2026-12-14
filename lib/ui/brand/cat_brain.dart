import 'dart:math' as math;

import 'package:flutter/foundation.dart' show visibleForTesting;

/// How the cat feels. It decides which thought bubble a touch brings up, and
/// what the cat does when left alone.
enum CatMood { content, playful, sleepy, grumpy, curious, musical }

/// What the cat is doing.
enum CatAction {
  sit,
  purr,
  rollOver,
  belly,
  kick,
  swat,
  rollBack,
  yawn,
  stretch,
  groom,
  lookAround,
  chaseTail,
  slowBlink,
  curlUp,
  sleep,
  startle,
  chaseYarn,

  // Getting about.
  move,
  crouch,
  pounce,
  skid,
  away,
  peek,

  // Touches.
  sneeze,
  tongue,
  chinScratch,
  knead,
  lookBack,
  hiss,
  hop,
  highFive,
  jump,
  held,
  land,

  // Toys.
  intoBox,
  inBox,
  outBox,
  eat,
  swatAir,
  leap,
}

/// How fast the cat goes: picked by how far it has to go.
enum CatGait { walk, trot, run }

/// The part of the cat a finger touched.
enum CatPart { head, nose, chin, body, tail }

/// What the finger is on the About page: a laser dot on the floor, a feather
/// on a wand, or a toy mouse to flick. Null is just a finger.
enum CatToy { laser, feather, mouse }

/// What a thought bubble shows.
enum CatBubbleKind { heart, note, zzz, exclaim, question, sparkle }

/// The small buzz a touch should give the hand.
enum CatFeedback { none, tick, light, medium }

/// A thought bubble that appeared at [start].
class CatBubble {
  const CatBubble(this.kind, this.start, this.slot);

  final CatBubbleKind kind;
  final Duration start;

  /// 0..2: which place beside the head it floats from, so two at once do not
  /// sit on top of each other.
  final int slot;
}

/// The cat's mind: touches go in, an action, a mood and a place on the floor
/// come out. Pure and driven by a clock the caller passes in, so every rule
/// can be tested without drawing anything.
///
/// Places are in the drawing's units (the cat is 160 wide), counted from the
/// middle of its floor: [x] 0 is the middle, negative is left.
class CatBrain {
  CatBrain({math.Random? random, this.reduceMotion = false})
    : _random = random ?? math.Random() {
    _scheduleIdle(Duration.zero);
  }

  /// With reduce-motion on the cat never changes pose or place: touches only
  /// bring up bubbles, and nothing happens by itself.
  bool reduceMotion;

  final math.Random _random;

  /// How long each action lasts. Belly, sleep, walking, being held and the
  /// chin scratch go on until something ends them, so they are not listed.
  static const Map<CatAction, Duration> lengths = {
    CatAction.purr: Duration(milliseconds: 1100),
    CatAction.rollOver: Duration(milliseconds: 900),
    CatAction.kick: Duration(milliseconds: 700),
    CatAction.swat: Duration(milliseconds: 650),
    CatAction.rollBack: Duration(milliseconds: 800),
    CatAction.yawn: Duration(milliseconds: 1800),
    CatAction.stretch: Duration(milliseconds: 2400),
    CatAction.groom: Duration(milliseconds: 2600),
    CatAction.lookAround: Duration(milliseconds: 2600),
    CatAction.chaseTail: Duration(milliseconds: 2200),
    CatAction.slowBlink: Duration(milliseconds: 1400),
    CatAction.curlUp: Duration(milliseconds: 1000),
    CatAction.startle: Duration(milliseconds: 700),
    CatAction.chaseYarn: Duration(milliseconds: 4200),
    CatAction.crouch: Duration(milliseconds: 1000),
    CatAction.pounce: Duration(milliseconds: 520),
    CatAction.skid: Duration(milliseconds: 420),
    CatAction.peek: Duration(milliseconds: 1600),
    CatAction.sneeze: Duration(milliseconds: 900),
    CatAction.tongue: Duration(milliseconds: 1000),
    CatAction.lookBack: Duration(milliseconds: 800),
    CatAction.hiss: Duration(milliseconds: 900),
    CatAction.hop: Duration(milliseconds: 560),
    CatAction.highFive: Duration(milliseconds: 1100),
    CatAction.jump: Duration(milliseconds: 700),
    CatAction.land: Duration(milliseconds: 420),
    CatAction.intoBox: Duration(milliseconds: 650),
    CatAction.inBox: Duration(seconds: 8),
    CatAction.outBox: Duration(milliseconds: 600),
    CatAction.eat: Duration(milliseconds: 2200),
    CatAction.swatAir: Duration(milliseconds: 600),
    CatAction.leap: Duration(milliseconds: 700),
  };

  /// A quiet cat does something by itself this often (plus a little jitter).
  static const Duration idleEvery = Duration(seconds: 8);
  static const int idleJitterMs = 4000;

  /// With no touch for this long the cat curls up and sleeps.
  static const Duration sleepAfter = Duration(seconds: 30);

  /// With no touch for this long it looks sleepy.
  static const Duration sleepyAfter = Duration(seconds: 18);

  /// A cat on its back goes back on its feet after this long.
  static const Duration bellyHold = Duration(seconds: 7);

  static const Duration bubbleLife = Duration(milliseconds: 1900);

  /// This many belly rubs within [rubWindow] and the cat swats.
  static const int rubsToSwat = 4;
  static const Duration rubWindow = Duration(seconds: 4);

  /// This many pets within [tapWindow] start the yarn chase.
  static const int tapsForChase = 5;
  static const Duration tapWindow = Duration(seconds: 2);

  /// Two taps this close together are a double tap: a hop or a high five.
  static const Duration doubleTapWindow = Duration(milliseconds: 280);

  /// A second tap on the tail within this long makes the cat hiss.
  static const Duration tailTemper = Duration(milliseconds: 1500);

  static const Duration grumpyFor = Duration(seconds: 12);
  static const Duration playfulFor = Duration(seconds: 8);
  static const Duration curiousFor = Duration(seconds: 8);

  // ---- getting about ----

  /// Speeds in drawing units a second.
  static const double walkSpeed = 55;
  static const double trotSpeed = 110;
  static const double runSpeed = 210;

  /// It walks to anything nearer than this, trots up to [runFrom], runs past.
  static const double trotFrom = 50;
  static const double runFrom = 140;

  static CatGait gaitFor(double distance) => distance < trotFrom
      ? CatGait.walk
      : distance < runFrom
      ? CatGait.trot
      : CatGait.run;

  static double speedOf(CatGait gait) => switch (gait) {
    CatGait.walk => walkSpeed,
    CatGait.trot => trotSpeed,
    CatGait.run => runSpeed,
  };

  /// Strides a second, so the paws keep pace with the floor.
  static double strideRate(CatGait gait) => switch (gait) {
    CatGait.walk => 1.7,
    CatGait.trot => 2.6,
    CatGait.run => 3.3,
  };

  /// The head is this far in front of the middle of a walking cat.
  static const double headReach = 42;

  /// Chasing, the cat stops this far short of the finger, then crouches...
  static const double standOff = 70;

  /// ...when the finger has stayed still this long, and pounces to here.
  static const Duration crouchAfter = Duration(milliseconds: 450);
  static const double pounceStop = 40;

  /// After a pounce it sits this long before it goes after the finger again.
  static const Duration pounceRest = Duration(milliseconds: 1200);

  /// A pounce that lands with the head this close to the finger is a catch.
  static const double catchRadius = 26;

  /// A finger this close to the middle of the cat is on it, not to be chased.
  static const double onTheCat = 36;

  /// Chased this long without a catch, it sulks for [sulkFor].
  static const Duration chaseTiresAfter = Duration(seconds: 12);
  static const Duration sulkFor = Duration(seconds: 6);

  /// The chin scratch stops this long after the finger does; kept up this
  /// long the cat kneads.
  static const Duration scratchLetGo = Duration(milliseconds: 700);
  static const Duration kneadAfter = Duration(milliseconds: 2500);

  /// The feather is played with from closer than a dot is stalked.
  static const double featherReach = 46;

  /// The feather can be swatted this often.
  static const Duration swatEvery = Duration(milliseconds: 900);

  /// A feather higher than this (in the drawing, the floor is 117) is above
  /// the head: the cat leaps for it.
  static const double featherHigh = 50;

  /// A flicked mouse slows by this much a second, every second.
  static const double mouseFriction = 380;

  /// Wandering off the edge: this far past the floor, and back after a while.
  static const double offstage = 110;

  static const Duration _zzzEvery = Duration(milliseconds: 1700);
  static const Duration _noteEvery = Duration(milliseconds: 2600);
  static const Duration _heartEvery = Duration(milliseconds: 1600);

  CatAction _action = CatAction.sit;
  Duration _start = Duration.zero;
  Duration _lastTouch = Duration.zero;
  Duration _nextIdle = Duration.zero;
  Duration _nextBubble = Duration.zero;
  Duration _grumpyUntil = Duration.zero;
  Duration _playfulUntil = Duration.zero;
  Duration _curiousUntil = Duration.zero;
  bool _listening = false;
  int _slot = 0;

  final List<Duration> _taps = [];
  final List<Duration> _rubs = [];
  final List<CatBubble> _bubbles = [];
  final List<CatFeedback> _events = [];

  Duration _lastTap = const Duration(days: -1);
  Duration _lastTailTap = const Duration(days: -1);

  // Place and movement.
  double _x = 0;
  int _facing = 1;
  double _floor = 0;
  double _target = 0;
  CatGait _gait = CatGait.walk;
  double _speed = 0;
  double _stride = 0;
  bool _moved = false;
  CatAction _after = CatAction.sit;
  Duration? _lastTick;
  Duration _returnAt = Duration.zero;
  double _pounceFrom = 0;
  double _pounceTo = 0;
  double _skidSpeed = 0;

  // The finger and the toys.
  CatToy? _toy;
  double? _finger;
  double _fingerY = 117;
  Duration _fingerMoved = Duration.zero;
  double _crouchFinger = 0;
  Duration? _chaseSince;
  Duration _ignoreUntil = Duration.zero;
  Duration _nextSwat = Duration.zero;
  double? _mouseX;
  double _mouseV = 0;
  Duration? _mouseCaught;
  double? _boxX;
  bool _boxGoing = false;
  double? _treatX;

  // Chin scratch.
  Duration _scratchFrom = Duration.zero;
  Duration _lastScratch = Duration.zero;

  // Music.
  String? _song;
  Duration _earAt = const Duration(days: -1);

  // ---- what the painter reads ----

  CatAction get action => _action;
  bool get listening => _listening;

  /// Where the middle of the cat is, and which way it faces (1 right, -1 left).
  double get x => _x;
  int get facing => _facing;

  /// How far either side of the middle the cat may go and still be seen.
  double get floor => _floor;

  /// The gait while the cat is on the move this moment, or null.
  CatGait? get gait => _moved ? _gait : null;

  /// The last gait, kept while it stands still mid-chase.
  CatGait get gaitNow => _gait;

  /// What the finger holds: a laser dot, a feather, a toy mouse, or nothing.
  CatToy? get toy => _toy;
  set toy(CatToy? value) {
    if (_toy == value) return;
    _toy = value;
    if (value != CatToy.mouse) {
      _mouseX = null;
      _mouseV = 0;
      _mouseCaught = null;
    }
  }

  /// How far through its strides the cat is, in radians.
  double get stride => _stride;

  /// Where the finger is (laser dot, feather), or null.
  double? get fingerX => _finger;
  double get fingerY => _fingerY;

  double? get mouseX => _mouseX;
  int get mouseFacing => _mouseV < 0 ? -1 : 1;
  double? get boxX => _boxX;
  double? get treatX => _treatX;

  /// How much of the treat is left, 1..0.
  double treatLeft(Duration now) =>
      _action == CatAction.eat ? 1 - progress(now) : 1;

  /// Where the ball of yarn is while it is chased.
  double? yarnAt(Duration now) {
    if (_action != CatAction.chaseYarn) return null;
    return _yarnWorld(progress(now));
  }

  double _yarnWorld(double p) {
    final t = math.sin(p * math.pi * 2 * 1.5);
    final fade = math.sin(p * math.pi).clamp(0.0, 1.0);
    return t * fade * (_floor + 30);
  }

  /// How high the held cat is lifted, in drawing units.
  double holdLift = 0;

  /// An ear flick after a song change, 0..1.
  double earFlickAt(Duration now) {
    final d = (now - _earAt).inMilliseconds;
    if (d < 0 || d > 450) return 0;
    return math.sin(d / 450 * math.pi);
  }

  /// The bubbles still on screen at [now].
  List<CatBubble> bubblesAt(Duration now) => [
    for (final b in _bubbles)
      if (now - b.start < bubbleLife) b,
  ];

  /// The buzzes the cat gave by itself since the last call (a catch).
  List<CatFeedback> takeFeedback() {
    final out = List.of(_events);
    _events.clear();
    return out;
  }

  /// Seconds into the current action.
  double secondsIn(Duration now) => (now - _start).inMicroseconds / 1e6;

  /// How far through a timed action the cat is, 0..1 (0 for the endless ones).
  double progress(Duration now) {
    final length = lengths[_action];
    if (length == null) return 0;
    return ((now - _start).inMicroseconds / length.inMicroseconds).clamp(
      0.0,
      1.0,
    );
  }

  /// Actions that a touch cannot interrupt.
  bool get busy => switch (_action) {
    CatAction.rollOver ||
    CatAction.rollBack ||
    CatAction.swat ||
    CatAction.startle ||
    CatAction.curlUp ||
    CatAction.chaseYarn ||
    CatAction.pounce ||
    CatAction.skid ||
    CatAction.hiss ||
    CatAction.jump ||
    CatAction.land ||
    CatAction.held ||
    CatAction.intoBox ||
    CatAction.outBox ||
    CatAction.eat ||
    CatAction.leap ||
    CatAction.away => true,
    _ => false,
  };

  bool get onItsBack =>
      _action == CatAction.belly ||
      _action == CatAction.kick ||
      _action == CatAction.swat;

  /// Things the cat drops at once to go after a finger.
  bool get _canChase => switch (_action) {
    CatAction.sit ||
    CatAction.move ||
    CatAction.crouch ||
    CatAction.purr ||
    CatAction.lookAround ||
    CatAction.groom ||
    CatAction.yawn ||
    CatAction.stretch ||
    CatAction.slowBlink ||
    CatAction.chaseTail ||
    CatAction.swatAir ||
    CatAction.hop ||
    CatAction.highFive ||
    CatAction.lookBack ||
    CatAction.sneeze ||
    CatAction.tongue => true,
    _ => false,
  };

  CatMood moodAt(Duration now) {
    if (_action == CatAction.sleep || _action == CatAction.curlUp) {
      return CatMood.sleepy;
    }
    if (now < _grumpyUntil) return CatMood.grumpy;
    if (now < _playfulUntil) return CatMood.playful;
    if (now < _curiousUntil) return CatMood.curious;
    if (_listening) return CatMood.musical;
    if (now - _lastTouch >= sleepyAfter) return CatMood.sleepy;
    return CatMood.content;
  }

  /// The bubble a friendly touch brings up for this mood.
  static CatBubbleKind bubbleForMood(CatMood mood) => switch (mood) {
    CatMood.content => CatBubbleKind.heart,
    CatMood.playful => CatBubbleKind.sparkle,
    CatMood.sleepy => CatBubbleKind.zzz,
    CatMood.grumpy => CatBubbleKind.exclaim,
    CatMood.curious => CatBubbleKind.question,
    CatMood.musical => CatBubbleKind.note,
  };

  void setListening(bool value, Duration now) {
    if (_listening == value) return;
    _listening = value;
    if (value) _nextBubble = now + const Duration(milliseconds: 800);
  }

  /// The song playing now. A new one (a skip, or the next song starting)
  /// makes an ear flick and a note.
  void setSong(String? id, Duration now) {
    final before = _song;
    _song = id;
    if (before == null || id == null || before == id) return;
    _earAt = now;
    _bubble(CatBubbleKind.note, now);
  }

  /// The width the cat has, as the half from the middle to either edge of the
  /// drawing. It can go out to this less a little, so it is always seen.
  void setFloor(double half) {
    _floor = math.max(0, half);
    // A narrower floor (the phone turned) keeps a sitting cat in sight.
    final wandering =
        _action == CatAction.away ||
        _action == CatAction.peek ||
        _action == CatAction.move;
    if (!wandering) _x = _clampFloor(_x);
  }

  // ---- touches ----

  /// A tap on the cat (on the head, the usual pet).
  CatFeedback tap(Duration now) {
    final doubleTap = now - _lastTap < doubleTapWindow;
    _lastTap = now;
    if (reduceMotion) {
      final mood = moodAt(now);
      _touch(now);
      _bubble(bubbleForMood(mood), now);
      return CatFeedback.light;
    }
    switch (_action) {
      case CatAction.sleep:
        _touch(now);
        _curiousUntil = now + curiousFor;
        _enter(CatAction.startle, now);
        _bubble(CatBubbleKind.exclaim, now);
        return CatFeedback.light;
      case CatAction.belly || CatAction.kick:
        return _rub(now);
      case CatAction.inBox:
        _touch(now);
        _enter(CatAction.outBox, now);
        return CatFeedback.light;
      case CatAction.chinScratch || CatAction.knead:
        _touch(now);
        return CatFeedback.none;
      default:
        if (busy) return CatFeedback.none;
    }
    // The mood is read before the touch: a sleepy cat answers sleepily.
    final mood = moodAt(now);
    _touch(now);
    _taps
      ..removeWhere((t) => now - t > tapWindow)
      ..add(now);
    if (_taps.length >= tapsForChase) {
      _taps.clear();
      _enter(CatAction.chaseYarn, now);
      return CatFeedback.medium;
    }
    if (doubleTap && mood != CatMood.grumpy) {
      _enter(_random.nextBool() ? CatAction.hop : CatAction.highFive, now);
      _bubble(CatBubbleKind.sparkle, now);
      return CatFeedback.light;
    }
    _enter(mood == CatMood.grumpy ? CatAction.slowBlink : CatAction.purr, now);
    _bubble(bubbleForMood(mood), now);
    return CatFeedback.light;
  }

  /// A tap on one part of the cat. The head and body are a pet; the nose is a
  /// boop; the tail makes it look back, and hiss if it is tapped again soon.
  CatFeedback touch(CatPart part, Duration now) {
    if (part == CatPart.head || part == CatPart.body || part == CatPart.chin) {
      return tap(now);
    }
    final normal = !busy && !onItsBack && _action != CatAction.sleep;
    if (part == CatPart.nose) {
      // A quick second tap is still a double tap, and asleep it is a wake-up.
      if (!normal || now - _lastTap < doubleTapWindow) return tap(now);
      _lastTap = now;
      _touch(now);
      if (reduceMotion) {
        _bubble(CatBubbleKind.sparkle, now);
        return CatFeedback.tick;
      }
      _enter(_random.nextBool() ? CatAction.sneeze : CatAction.tongue, now);
      return CatFeedback.tick;
    }
    // The tail.
    if (!normal) return tap(now);
    _touch(now);
    final again = now - _lastTailTap < tailTemper;
    _lastTailTap = now;
    if (reduceMotion) {
      _bubble(again ? CatBubbleKind.exclaim : CatBubbleKind.question, now);
      return CatFeedback.tick;
    }
    if (again) {
      _lastTailTap = const Duration(days: -1);
      _grumpyUntil = now + grumpyFor;
      _enter(CatAction.hiss, now);
      _bubble(CatBubbleKind.exclaim, now);
      return CatFeedback.medium;
    }
    _enter(CatAction.lookBack, now);
    _bubble(CatBubbleKind.question, now);
    return CatFeedback.tick;
  }

  /// A finger rubbing under the chin. Called as it moves.
  CatFeedback scratch(Duration now) {
    _touch(now);
    if (reduceMotion) {
      if (now >= _nextBubble) {
        _bubble(CatBubbleKind.heart, now);
        _nextBubble = now + _heartEvery;
      }
      return CatFeedback.none;
    }
    _lastScratch = now;
    if (_action == CatAction.chinScratch || _action == CatAction.knead) {
      return CatFeedback.none;
    }
    if (busy || onItsBack || _action == CatAction.sleep) {
      return _action == CatAction.sleep ? tap(now) : CatFeedback.none;
    }
    _scratchFrom = now;
    _enter(CatAction.chinScratch, now);
    _bubble(CatBubbleKind.heart, now);
    _nextBubble = now + _heartEvery;
    return CatFeedback.tick;
  }

  /// A sideways swipe across the cat: roll over, or back on its feet.
  CatFeedback roll(Duration now) {
    if (reduceMotion) {
      _touch(now);
      _bubble(CatBubbleKind.sparkle, now);
      return CatFeedback.light;
    }
    switch (_action) {
      case CatAction.belly || CatAction.kick:
        _touch(now);
        _enter(CatAction.rollBack, now);
        return CatFeedback.light;
      case CatAction.sleep:
        return tap(now);
      default:
        if (busy) return CatFeedback.none;
        _touch(now);
        _rubs.clear();
        _enter(CatAction.rollOver, now);
        return CatFeedback.light;
    }
  }

  /// A long press: the cat lies down and sleeps.
  CatFeedback lieDown(Duration now) {
    if (reduceMotion) {
      _touch(now);
      _bubble(CatBubbleKind.zzz, now);
      return CatFeedback.light;
    }
    if (busy || onItsBack || _action == CatAction.sleep) {
      return CatFeedback.none;
    }
    _touch(now);
    _enter(CatAction.curlUp, now);
    return CatFeedback.light;
  }

  /// The cat is lifted by a finger dragging it up. It dangles until [drop].
  CatFeedback pickUp(Duration now) {
    _touch(now);
    if (reduceMotion) {
      _bubble(CatBubbleKind.question, now);
      return CatFeedback.light;
    }
    if (onItsBack || _action == CatAction.held) return CatFeedback.none;
    if (busy && _action != CatAction.away) return CatFeedback.none;
    holdLift = 0;
    _enter(CatAction.held, now);
    return CatFeedback.light;
  }

  /// How high the finger holds the cat (drawing units above the floor).
  void hold(double lift) {
    holdLift = lift.clamp(0.0, 20.0);
  }

  /// Let go: it lands on its feet.
  CatFeedback drop(Duration now) {
    if (_action != CatAction.held) return CatFeedback.none;
    _enter(CatAction.land, now);
    return CatFeedback.tick;
  }

  /// A quick swipe up: it jumps (also out of a hold).
  CatFeedback jump(Duration now) {
    _touch(now);
    if (reduceMotion) {
      _bubble(CatBubbleKind.sparkle, now);
      return CatFeedback.light;
    }
    if (_action != CatAction.held && (busy || onItsBack)) {
      return CatFeedback.none;
    }
    if (_action == CatAction.sleep) return tap(now);
    _enter(CatAction.jump, now);
    return CatFeedback.light;
  }

  // ---- the finger and the toys ----

  /// Where the finger is on the floor ([x]) and how high ([y], the drawing's
  /// units, floor at 117), or null when it lifts. The cat goes after it.
  void finger(double? x, Duration now, {double y = 117}) {
    final before = _finger;
    if (x == null) {
      _finger = null;
      if (_action == CatAction.crouch) _enter(CatAction.sit, now);
      return;
    }
    if (before == null || (x - before).abs() > 4) _fingerMoved = now;
    _finger = x;
    _fingerY = y.clamp(0.0, 117.0);
    if (toy == CatToy.mouse) {
      _mouseX = x;
      _mouseV = 0;
      _mouseCaught = null;
    }
    if (reduceMotion) return;
    if (before == null) {
      _touch(now);
      if (_action == CatAction.sleep) {
        _curiousUntil = now + curiousFor;
        _enter(CatAction.startle, now);
        _bubble(CatBubbleKind.exclaim, now);
      }
    }
  }

  /// The toy mouse, let go with a flick at [vx] units a second.
  void flick(double x, double vx, Duration now) {
    if (_toy != CatToy.mouse) return;
    _mouseX = x;
    _mouseV = vx.clamp(-600.0, 600.0);
    _mouseCaught = null;
  }

  /// The yarn toy: a ball rolls across and the cat runs after it.
  CatFeedback rollYarn(Duration now) {
    _touch(now);
    if (reduceMotion) {
      _bubble(CatBubbleKind.sparkle, now);
      return CatFeedback.light;
    }
    if (busy || onItsBack) return CatFeedback.none;
    if (_action == CatAction.sleep) return tap(now);
    _enter(CatAction.chaseYarn, now);
    return CatFeedback.light;
  }

  /// The box toy: put a box down and the cat jumps in; again to take it away.
  CatFeedback toggleBox(Duration now) {
    _touch(now);
    if (reduceMotion) {
      _bubble(CatBubbleKind.question, now);
      return CatFeedback.light;
    }
    if (_boxX != null) {
      if (_action == CatAction.inBox) {
        _boxGoing = true;
        _enter(CatAction.outBox, now);
      } else if (_action != CatAction.intoBox && _action != CatAction.outBox) {
        _boxX = null;
        if (_action == CatAction.move && _after == CatAction.intoBox) {
          _after = CatAction.sit;
        }
      } else {
        _boxGoing = true;
      }
      return CatFeedback.light;
    }
    // Beside the cat, on the side with more room.
    final side = _x > 0 ? -1 : 1;
    _boxX = (_x + side * 80).clamp(-_floor, _floor).toDouble();
    if (!busy && !onItsBack && _action != CatAction.sleep) {
      _goTo(_boxX!, now, then: CatAction.intoBox);
    }
    return CatFeedback.light;
  }

  /// A fish treat: dropped at [at] (or in front of the cat), it goes and eats.
  CatFeedback feed(Duration now, {double? at}) {
    _touch(now);
    if (reduceMotion) {
      _bubble(CatBubbleKind.heart, now);
      return CatFeedback.light;
    }
    if (busy || onItsBack || _action == CatAction.held) {
      return CatFeedback.none;
    }
    if (_action == CatAction.sleep) {
      _treatX = _x + _facing * headReach;
      _curiousUntil = now + curiousFor;
      _enter(CatAction.startle, now);
      return CatFeedback.light;
    }
    if (at == null) {
      // Put down just in front of its nose.
      _treatX = _x + _facing * headReach;
      _enter(CatAction.eat, now);
      return CatFeedback.light;
    }
    final spot = _clampFloor(at);
    _treatX = spot;
    // It stands with its head, not its middle, over the treat.
    final dir = (spot - _x).abs() < 1 ? _facing : (spot > _x ? 1 : -1);
    final stand = spot - dir * headReach;
    if ((stand - _x).abs() < 8) {
      _facing = dir;
      _enter(CatAction.eat, now);
    } else {
      _goTo(stand, now, then: CatAction.eat);
    }
    return CatFeedback.light;
  }

  /// Feather play without a finger (a screen reader's action): a few swats
  /// and a leap.
  CatFeedback featherPlay(Duration now) {
    _touch(now);
    if (reduceMotion) {
      _bubble(CatBubbleKind.sparkle, now);
      return CatFeedback.light;
    }
    if (busy || onItsBack || _action == CatAction.sleep) {
      return _action == CatAction.sleep ? tap(now) : CatFeedback.none;
    }
    _enter(CatAction.leap, now);
    _bubble(CatBubbleKind.sparkle, now);
    return CatFeedback.light;
  }

  CatFeedback _rub(Duration now) {
    _touch(now);
    _rubs
      ..removeWhere((t) => now - t > rubWindow)
      ..add(now);
    if (_rubs.length >= rubsToSwat) {
      _rubs.clear();
      _grumpyUntil = now + grumpyFor;
      _enter(CatAction.swat, now);
      _bubble(CatBubbleKind.exclaim, now);
      return CatFeedback.medium;
    }
    _enter(CatAction.kick, now);
    _bubble(_listening ? CatBubbleKind.note : CatBubbleKind.heart, now);
    return CatFeedback.tick;
  }

  // ---- time ----

  /// Moves the cat on to [now]: finishes actions, starts idle ones, walks,
  /// chases, lets bubbles go.
  void tick(Duration now) {
    final dt = _lastTick == null
        ? 0.0
        : ((now - _lastTick!).inMicroseconds / 1e6).clamp(0.0, 0.25);
    _lastTick = now;
    _bubbles.removeWhere((b) => now - b.start >= bubbleLife);
    if (reduceMotion) {
      _moved = false;
      return;
    }

    // A long gap (the app was paused) may finish several actions in a row.
    for (var guard = 0; guard < 6; guard++) {
      if (!_advance(now)) break;
    }

    _mouse(now, dt);
    _chase(now);
    _step(now, dt);

    if (_action == CatAction.sleep && now >= _nextBubble) {
      _bubble(CatBubbleKind.zzz, now);
      _nextBubble = now + _zzzEvery;
    } else if (_action == CatAction.sit && _listening && now >= _nextBubble) {
      _bubble(CatBubbleKind.note, now);
      _nextBubble = now + _noteEvery;
    } else if ((_action == CatAction.chinScratch ||
            _action == CatAction.knead) &&
        now >= _nextBubble) {
      _bubble(CatBubbleKind.heart, now);
      _nextBubble = now + _heartEvery;
    }
  }

  /// One step of finishing or starting an action; true if one happened.
  bool _advance(Duration now) {
    final length = lengths[_action];
    final elapsed = now - _start;

    if (length != null && elapsed >= length) {
      final end = _start + length;
      switch (_action) {
        case CatAction.rollOver || CatAction.kick:
          _enter(CatAction.belly, end);
        case CatAction.swat:
          _enter(CatAction.rollBack, end);
        case CatAction.curlUp:
          _enter(CatAction.sleep, end);
          _nextBubble = end + const Duration(milliseconds: 600);
        case CatAction.chaseYarn:
          _playfulUntil = end + playfulFor;
          _enter(CatAction.sit, end);
          _bubble(CatBubbleKind.sparkle, end);
        case CatAction.crouch:
          final at = _finger ?? _mouseX;
          if (at == null) {
            _enter(CatAction.sit, end);
          } else {
            _pounceFrom = _x;
            _pounceTo = _clampFloor(at - _facing * pounceStop);
            _enter(CatAction.pounce, end);
          }
        case CatAction.pounce:
          _x = _pounceTo;
          _landPounce(end);
        case CatAction.skid:
          _facing = -_facing;
          _speed = 0;
          _enter(CatAction.move, end);
        case CatAction.peek:
          // Back in from the edge, to somewhere on the floor.
          _goTo(_randomSpot(), end, then: CatAction.sit);
        case CatAction.intoBox:
          _enter(CatAction.inBox, end);
        case CatAction.inBox:
          _enter(CatAction.outBox, end);
        case CatAction.outBox:
          if (_boxGoing) {
            _boxX = null;
            _boxGoing = false;
          }
          _enter(CatAction.sit, end);
        case CatAction.eat:
          _treatX = null;
          _enter(CatAction.purr, end);
          _bubble(CatBubbleKind.heart, end);
        case CatAction.leap:
          _enter(CatAction.land, end);
        case CatAction.jump:
          _enter(CatAction.land, end);
        default:
          _enter(CatAction.sit, end);
      }
      return true;
    }

    if (_action == CatAction.belly && elapsed >= bellyHold) {
      _rubs.clear();
      _enter(CatAction.rollBack, _start + bellyHold);
      return true;
    }

    if (_action == CatAction.chinScratch || _action == CatAction.knead) {
      if (now - _lastScratch >= scratchLetGo) {
        _enter(CatAction.purr, _lastScratch + scratchLetGo);
        return true;
      }
      if (_action == CatAction.chinScratch &&
          now - _scratchFrom >= kneadAfter) {
        _enter(CatAction.knead, _scratchFrom + kneadAfter);
        return true;
      }
    }

    if (_action == CatAction.away && now >= _returnAt) {
      final side = _x < 0 ? -1 : 1;
      _x = side * (_floor + 40);
      _facing = -side;
      _enter(CatAction.peek, _returnAt);
      return true;
    }

    if (_action == CatAction.sit && now >= _nextIdle && _finger == null) {
      if (now - _lastTouch >= sleepAfter) {
        // A nap, now and then in another spot.
        if (_floor > 0 && _random.nextBool()) {
          _goTo(_randomSpot(), _nextIdle, then: CatAction.curlUp);
        } else {
          _enter(CatAction.curlUp, _nextIdle);
        }
      } else if (_floor > 0 && _wanders(now)) {
        _wander(_nextIdle);
      } else {
        final pick = _pickIdle(now);
        _enter(pick, _nextIdle);
        final bubble = _idleBubble(pick, moodAt(now));
        if (bubble != null) _bubble(bubble, _nextIdle);
      }
      return true;
    }
    return false;
  }

  void _landPounce(Duration end) {
    final head = _x + _facing * headReach;
    final at = _finger ?? _mouseX;
    if (at != null && (at - head).abs() <= catchRadius) {
      _chaseSince = null;
      _playfulUntil = end + playfulFor;
      _bubble(CatBubbleKind.sparkle, end);
      _events.add(CatFeedback.medium);
      if (_mouseX != null && _finger == null) _mouseCaught = end;
    } else {
      _bubble(CatBubbleKind.question, end);
    }
    // A breather before it goes again, so a still finger is not pounced on
    // over and over.
    final rest = end + pounceRest;
    if (rest > _ignoreUntil) _ignoreUntil = rest;
    _enter(CatAction.sit, end);
  }

  /// The flicked mouse slides, slows and bounces off the edges.
  void _mouse(Duration now, double dt) {
    final caught = _mouseCaught;
    if (caught != null && now - caught > const Duration(milliseconds: 900)) {
      _mouseX = null;
      _mouseCaught = null;
      _mouseV = 0;
      return;
    }
    final at = _mouseX;
    if (at == null || _finger != null || caught != null) return;
    var v = _mouseV;
    final slow = mouseFriction * dt;
    v = v.abs() <= slow ? 0 : v - v.sign * slow;
    var next = at + v * dt;
    final edge = _floor + 30;
    if (next.abs() > edge) {
      next = next.sign * edge;
      v = -v * 0.6;
    }
    _mouseX = next;
    _mouseV = v;
  }

  /// Going after the finger (or the loose mouse): walk or run up to it, wait,
  /// crouch, pounce.
  void _chase(Duration now) {
    final mouseLoose =
        _finger == null && _mouseX != null && _mouseCaught == null;
    final at = _finger ?? (mouseLoose ? _mouseX : null);
    if (at == null) {
      if (_chaseSince != null &&
          now - _chaseSince! > const Duration(seconds: 5)) {
        _chaseSince = null;
      }
      return;
    }
    if (now < _ignoreUntil) return;

    if (_action == CatAction.away) {
      _returnAt = now;
      return;
    }
    if (!_canChase) return;

    final side = (at - _x).abs() < 1 ? _facing : (at > _x ? 1 : -1);

    // A finger on the cat is a touch, not a toy.
    if ((at - _x).abs() < onTheCat && !mouseLoose) {
      if (_action == CatAction.move) _enter(CatAction.sit, now);
      return;
    }

    if (_chaseSince != null && now - _chaseSince! > chaseTiresAfter) {
      _chaseSince = null;
      _grumpyUntil = now + grumpyFor;
      _ignoreUntil = now + sulkFor;
      _enter(CatAction.sit, now);
      _bubble(CatBubbleKind.exclaim, now);
      return;
    }

    if (_action == CatAction.crouch) {
      if ((at - _crouchFinger).abs() > 18) _enter(CatAction.sit, now);
      return;
    }

    // Close enough is close enough: it never backs away from a near finger,
    // and stops at the edge of the floor when the finger is past it.
    final feather = _toy == CatToy.feather && _finger != null;
    final off = feather ? featherReach : standOff;
    final stand = _clampFloor(at - side * off);
    final far = (at - _x).abs() > off + 12;
    final ahead = (stand - _x) * side > 4;
    if ((far || _action == CatAction.move) && ahead) {
      _chaseSince ??= now;
      _goTo(stand, now, then: CatAction.sit);
      return;
    }

    if (_action == CatAction.move) _enter(CatAction.sit, now);
    _facing = side;
    if (feather) {
      if (now >= _nextSwat) {
        _nextSwat = now + swatEvery;
        final high = _fingerY < featherHigh;
        _enter(high ? CatAction.leap : CatAction.swatAir, now);
        _events.add(CatFeedback.tick);
        // Now and then a paw gets it.
        if (_random.nextInt(3) == 0) {
          _chaseSince = null;
          _bubble(CatBubbleKind.sparkle, now);
        }
      }
      return;
    }
    final still = mouseLoose
        ? _mouseV.abs() < 40
        : now - _fingerMoved >= crouchAfter;
    if (still && _action != CatAction.crouch) {
      _crouchFinger = at;
      _enter(CatAction.crouch, now);
    }
  }

  /// Moves the cat along the floor.
  void _step(Duration now, double dt) {
    _moved = false;
    switch (_action) {
      case CatAction.move:
        final gap = _target - _x;
        final dir = gap > 0 ? 1 : -1;
        if (gap.abs() <= 0.5) {
          _x = _target;
          _arrive(now);
          return;
        }
        if (dir != _facing &&
            _gait == CatGait.run &&
            _speed > runSpeed * 0.6 &&
            gap.abs() > 30) {
          // Too fast to turn: it skids past, then turns round.
          _skidSpeed = _speed;
          _enter(CatAction.skid, now);
          return;
        }
        _facing = dir;
        _gait = gaitFor(gap.abs());
        final want = speedOf(_gait);
        _speed = _speed < want
            ? math.min(want, _speed + 600 * dt)
            : math.max(want, _speed - 900 * dt);
        _x += dir * math.min(_speed * dt, gap.abs());
        _stride += dt * strideRate(_gait) * math.pi * 2;
        _moved = dt > 0;
      case CatAction.skid:
        final v = _skidSpeed * (1 - progress(now));
        _x = _clampWide(_x + _facing * v * dt);
        _moved = false;
      case CatAction.pounce:
        final p = progress(now);
        _x = _pounceFrom + (_pounceTo - _pounceFrom) * _smooth(p);
      case CatAction.chaseYarn:
        final yarn = _yarnWorld(progress(now));
        final side = yarn >= _x ? 1 : -1;
        final want = _clampFloor(yarn - side * 34);
        final gap = want - _x;
        if (gap.abs() > 2) {
          _facing = gap > 0 ? 1 : -1;
          _gait = CatGait.run;
          _x += _facing * math.min(runSpeed * dt, gap.abs());
          _stride += dt * strideRate(CatGait.run) * math.pi * 2;
          _moved = dt > 0;
        }
      default:
        _speed = 0;
    }
  }

  void _arrive(Duration now) {
    _speed = 0;
    final next = _after;
    _after = CatAction.sit;
    switch (next) {
      case CatAction.away:
        _returnAt = now + Duration(milliseconds: 2000 + _random.nextInt(2000));
        _enter(CatAction.away, now);
      case CatAction.intoBox:
        if (_boxX == null) {
          _enter(CatAction.sit, now);
        } else {
          _enter(CatAction.intoBox, now);
        }
      case CatAction.eat:
        final treat = _treatX;
        if (treat == null) {
          _enter(CatAction.sit, now);
        } else {
          _facing = treat >= _x ? 1 : -1;
          _enter(CatAction.eat, now);
        }
      default:
        _enter(next, now);
    }
  }

  /// Sets off for [target], then does [then] there.
  void _goTo(double target, Duration now, {required CatAction then}) {
    _target = target;
    _after = then;
    if (_action != CatAction.move && _action != CatAction.skid) {
      _gait = gaitFor((target - _x).abs());
      _enter(CatAction.move, now);
    }
  }

  bool _wanders(Duration now) {
    final mood = moodAt(now);
    if (mood == CatMood.sleepy || mood == CatMood.grumpy) return false;
    return _random.nextInt(100) < 35;
  }

  void _wander(Duration at) {
    if (_random.nextInt(4) == 0) {
      // Off the edge for a moment; it peeks back in.
      final side = _random.nextBool() ? 1 : -1;
      _goTo(side * (_floor + offstage), at, then: CatAction.away);
    } else {
      _goTo(_randomSpot(), at, then: CatAction.sit);
    }
  }

  double _randomSpot() {
    if (_floor <= 0) return 0;
    for (var i = 0; i < 4; i++) {
      final spot = (_random.nextDouble() * 2 - 1) * _floor;
      if ((spot - _x).abs() > 30) return spot;
    }
    return -_x.sign * _floor * 0.5;
  }

  double _clampFloor(double v) => v.clamp(-_floor, _floor).toDouble();
  double _clampWide(double v) =>
      v.clamp(-_floor - offstage, _floor + offstage).toDouble();

  static double _smooth(double p) => p * p * (3 - 2 * p);

  CatAction _pickIdle(Duration now) {
    final choices = switch (moodAt(now)) {
      CatMood.sleepy => const [
        CatAction.yawn,
        CatAction.stretch,
        CatAction.slowBlink,
      ],
      CatMood.playful => const [CatAction.chaseTail, CatAction.lookAround],
      CatMood.curious => const [CatAction.lookAround, CatAction.groom],
      CatMood.musical => const [CatAction.slowBlink, CatAction.lookAround],
      CatMood.grumpy => const [CatAction.slowBlink, CatAction.groom],
      CatMood.content => const [
        CatAction.groom,
        CatAction.slowBlink,
        CatAction.stretch,
        CatAction.lookAround,
        CatAction.yawn,
      ],
    };
    return choices[_random.nextInt(choices.length)];
  }

  static CatBubbleKind? _idleBubble(CatAction action, CatMood mood) =>
      switch (action) {
        CatAction.lookAround => CatBubbleKind.question,
        CatAction.yawn => CatBubbleKind.zzz,
        CatAction.chaseTail => CatBubbleKind.sparkle,
        CatAction.slowBlink when mood == CatMood.content => CatBubbleKind.heart,
        _ => null,
      };

  // ---- helpers ----

  /// Puts the cat straight into [action] (tests and pose checks only).
  @visibleForTesting
  void debugEnter(CatAction action, Duration at) => _enter(action, at);

  /// Puts the cat at [x] facing [facing] (tests and pose checks only).
  @visibleForTesting
  void debugPlace(double x, {int facing = 1}) {
    _x = x;
    _facing = facing;
  }

  /// Brings up a bubble of any kind (tests and pose checks only).
  @visibleForTesting
  void debugBubble(CatBubbleKind kind, Duration at, {int slot = 1}) {
    _bubbles.add(CatBubble(kind, at, slot));
  }

  /// Sets the mood for a while (tests and pose checks only).
  @visibleForTesting
  void debugMood(CatMood mood, Duration until) {
    _grumpyUntil = mood == CatMood.grumpy ? until : Duration.zero;
    _playfulUntil = mood == CatMood.playful ? until : Duration.zero;
    _curiousUntil = mood == CatMood.curious ? until : Duration.zero;
  }

  void _touch(Duration now) {
    _lastTouch = now;
  }

  void _enter(CatAction action, Duration at) {
    _action = action;
    _start = at;
    if (action == CatAction.sit) _scheduleIdle(at);
  }

  void _scheduleIdle(Duration from) {
    _nextIdle =
        from +
        idleEvery +
        Duration(milliseconds: _random.nextInt(idleJitterMs));
  }

  void _bubble(CatBubbleKind kind, Duration at) {
    _bubbles.add(CatBubble(kind, at, _slot++ % 3));
    if (_bubbles.length > 6) _bubbles.removeAt(0);
  }
}
