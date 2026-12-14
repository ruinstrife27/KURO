import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import 'player_sheet_physics.dart';

/// Whether the player page has taken the cover from the mini player. While it
/// has, the mini player hides its own cover so there is only one on screen.
abstract final class PlayerCoverOwner {
  static final ValueNotifier<bool> held = ValueNotifier<bool>(false);
  static int _holds = 0;

  /// Takes the cover, after the current frame. Pair every call with [releaseLater].
  static void holdLater() => _later(() {
    _holds++;
    held.value = true;
  });

  /// Gives the cover back, after the current frame.
  static void releaseLater() => _later(() {
    _holds--;
    held.value = _holds > 0;
  });

  static void _later(VoidCallback fn) {
    final binding = SchedulerBinding.instance;
    binding.addPostFrameCallback((_) => fn());
    binding.scheduleFrame();
  }
}

/// What the player page needs from whatever is moving it: a route, or the
/// overlay that carries it while a finger pulls it up from the mini player.
abstract class PlayerSheetHandle {
  /// How far open the page is: 0 closed, 1 open.
  Animation<double> get open;

  /// Where the mini player's cover is on screen, and its corner radius. The
  /// cover of the page flies from there.
  Rect? get miniRect;
  double get miniRadius;

  /// How far the page travels between closed and open, in pixels.
  double get travel;

  /// A finger came down on the page.
  void beginDrag();

  /// The finger moved: positive when it moved up, which opens the page further.
  void dragBy(double upwardPixels);

  /// The finger lifted at [velocity] pixels a second (positive going down).
  void release(double velocity);

  /// Close it on the spring.
  void close();
}

/// Hands the page its [PlayerSheetHandle]. A page shown on its own has none and
/// simply sits open.
class PlayerSheetScope extends InheritedWidget {
  const PlayerSheetScope({
    super.key,
    required this.handle,
    required super.child,
  });

  final PlayerSheetHandle handle;

  static PlayerSheetHandle? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<PlayerSheetScope>()?.handle;

  @override
  bool updateShouldNotify(PlayerSheetScope oldWidget) =>
      handle != oldWidget.handle;
}

/// Moves one animation between closed and open: follows a finger, then settles
/// on the spring. It does not know what carries the page; [onClosed] says what
/// to do once it has settled shut, and [onOpened] (if given) once it has settled open.
class PlayerSheetMotion {
  PlayerSheetMotion({
    required this.controller,
    required this.travel,
    required this.alive,
    required this.onClosed,
    this.onOpened,
  });

  final AnimationController controller;
  final double travel;

  /// False once whatever carries the page is gone; nothing moves then.
  final bool Function() alive;
  final VoidCallback onClosed;
  final VoidCallback? onOpened;

  /// A finger came down: stop whatever was moving the page.
  void beginDrag() {
    if (alive()) controller.stop();
  }

  /// Moves the page with the finger ([upwardPixels] is positive going up).
  void dragBy(double upwardPixels) {
    if (!alive() || travel <= 0) return;
    controller.value = (controller.value + upwardPixels / travel).clamp(
      0.0,
      1.0,
    );
  }

  /// The finger lifted at [velocity] pixels a second (positive going down). The
  /// page springs open or closed, by the flick or by how far it had been dragged.
  void release(double velocity) {
    if (!alive()) return;
    settle(
      PlayerSheetPhysics.shouldOpen(
        progress: controller.value,
        velocity: velocity,
      ),
      velocity,
    );
  }

  void close() => settle(false, 0);

  /// Turns a page that is closing back around.
  void reopen() => settle(true, 0);

  /// Springs from where it is to open or closed, carrying [velocity].
  void settle(bool open, double velocity) {
    if (!alive()) return;
    controller
        .animateWith(
          PlayerSheetPhysics.settle(
            from: controller.value,
            open: open,
            travel: travel,
            velocity: velocity,
          ),
        )
        .then<void>((_) {
          if (!alive()) return;
          // The spring stops a hair short; land exactly.
          controller.value = open ? 1.0 : 0.0;
          if (open) {
            onOpened?.call();
          } else {
            onClosed();
          }
        });
  }
}

/// The route of the player page.
///
/// It draws nothing of its own: the page reads [open] (0 closed, 1 open) and
/// moves itself, the sheet and the cover from that one value. The value comes
/// from a spring, or straight from a finger while it drags, so a drag and the
/// settling that follows are the same motion.
class PlayerRoute extends PageRoute<void> implements PlayerSheetHandle {
  PlayerRoute({
    required this.builder,
    required this.travel,
    this.miniRect,
    this.miniRadius = 12,
    this.startOpen = false,
  });

  final WidgetBuilder builder;

  @override
  final double travel;

  @override
  final Rect? miniRect;

  @override
  final double miniRadius;

  /// Appears already open, with no motion: the page takes over from the overlay
  /// that carried it while a finger pulled it up.
  final bool startOpen;

  /// The route that is on screen, so a second tap does not open a second page.
  static PlayerRoute? active;

  bool _holding = false;
  bool _disposed = false;

  late final PlayerSheetMotion motion = PlayerSheetMotion(
    controller: controller!,
    travel: travel,
    alive: () => !_disposed && isActive,
    onClosed: () => navigator?.pop(),
  );

  @override
  Animation<double> get open => animation!;

  @override
  Color? get barrierColor => null;

  @override
  bool get barrierDismissible => false;

  @override
  String? get barrierLabel => null;

  @override
  bool get opaque => false;

  @override
  bool get maintainState => true;

  @override
  Duration get transitionDuration => const Duration(milliseconds: 450);

  @override
  Duration get reverseTransitionDuration => const Duration(milliseconds: 360);

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) => PlayerSheetScope(handle: this, child: builder(context));

  // The page moves itself from [open]; the route adds nothing around it.
  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) => child;

  @override
  void install() {
    super.install();
    active = this;
  }

  @override
  TickerFuture didPush() {
    super.didPush();
    _holding = true;
    PlayerCoverOwner.holdLater();
    final c = controller!;
    c.stop();
    if (startOpen) {
      c.value = 1.0;
      return TickerFuture.complete();
    }
    return c.animateWith(
      PlayerSheetPhysics.settle(from: 0, open: true, travel: travel),
    );
  }

  @override
  void dispose() {
    _disposed = true;
    if (identical(active, this)) active = null;
    if (_holding) {
      _holding = false;
      PlayerCoverOwner.releaseLater();
    }
    super.dispose();
  }

  @override
  void beginDrag() => motion.beginDrag();

  @override
  void dragBy(double upwardPixels) => motion.dragBy(upwardPixels);

  @override
  void release(double velocity) => motion.release(velocity);

  @override
  void close() => motion.close();

  /// Turns a page that is closing back around.
  void reopen() => motion.reopen();
}
