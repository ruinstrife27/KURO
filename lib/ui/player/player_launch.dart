import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../../utils/haptics.dart';
import '../screens/player_screen.dart';
import '../widgets/album_art_hero.dart';
import 'player_route.dart';
import '../widgets/mini_swipe.dart';

/// The one way the player page is opened, from any mini player.
abstract final class PlayerOpener {
  /// Opens the page with a tap: the page rises on its spring and the cover
  /// flies from [coverKey]'s widget. A page that is already closing turns around.
  static void open(
    BuildContext context, {
    GlobalKey? coverKey,
    double coverRadius = 12,
  }) {
    final current = PlayerRoute.active;
    if (current != null) {
      current.reopen();
      return;
    }
    if (PlayerPullSheet.active != null) return;
    Navigator.of(context).push(_route(context, coverKey, coverRadius));
  }

  /// Starts a pull: the page is carried by the overlay and follows the finger.
  /// (A route cannot carry it: the navigator cancels a finger as soon as a
  /// route is pushed.) Null when the page is already showing.
  static PlayerSheetHandle? beginPull(
    BuildContext context, {
    GlobalKey? coverKey,
    double coverRadius = 12,
  }) {
    if (PlayerRoute.active != null || PlayerPullSheet.active != null) {
      return null;
    }
    return PlayerPullSheet.start(
      context,
      miniRect: _rectOf(coverKey),
      miniRadius: coverRadius,
    );
  }

  static PlayerRoute _route(
    BuildContext context,
    GlobalKey? coverKey,
    double radius,
  ) => routeFor(
    travel: MediaQuery.sizeOf(context).height,
    miniRect: _rectOf(coverKey),
    miniRadius: radius,
  );

  /// A route for the page.
  static PlayerRoute routeFor({
    required double travel,
    Rect? miniRect,
    double miniRadius = 12,
    bool startOpen = false,
  }) => PlayerRoute(
    builder: (_) => const PlayerScreen(),
    travel: travel,
    miniRect: miniRect,
    miniRadius: miniRadius,
    startOpen: startOpen,
  );

  static Rect? _rectOf(GlobalKey? key) {
    final box = key?.currentContext?.findRenderObject();
    if (box is! RenderBox || !box.attached || !box.hasSize) return null;
    return box.localToGlobal(Offset.zero) & box.size;
  }
}

/// The page while a finger pulls it up from the mini player. It lives in the
/// navigator's overlay, so the finger is not lost; when the page has settled
/// open it hands over to a real route, which looks the same, and the overlay
/// goes. Settled shut, it just goes.
class PlayerPullSheet implements PlayerSheetHandle {
  PlayerPullSheet._(
    this._navigator,
    this._overlay,
    this.miniRect,
    this.miniRadius,
    this.travel,
  ) {
    controller = AnimationController(vsync: _overlay);
    motion = PlayerSheetMotion(
      controller: controller,
      travel: travel,
      alive: () => !_gone,
      onClosed: _remove,
      onOpened: _handOver,
    );
    entry = OverlayEntry(
      builder: (_) =>
          PlayerSheetScope(handle: this, child: const PlayerScreen()),
    );
    _overlay.insert(entry);
    PlayerCoverOwner.holdLater();
  }

  /// The pull that is under way, if any.
  static PlayerPullSheet? active;

  /// Puts the page into the overlay at the very bottom, closed, for a finger to pull.
  static PlayerPullSheet? start(
    BuildContext context, {
    Rect? miniRect,
    double miniRadius = 12,
  }) {
    final navigator = Navigator.of(context);
    final overlay = navigator.overlay;
    if (overlay == null) return null;
    return active = PlayerPullSheet._(
      navigator,
      overlay,
      miniRect,
      miniRadius,
      MediaQuery.sizeOf(context).height,
    );
  }

  final NavigatorState _navigator;
  final OverlayState _overlay;
  late final AnimationController controller;
  late final PlayerSheetMotion motion;
  late final OverlayEntry entry;
  bool _gone = false;

  @override
  final Rect? miniRect;

  @override
  final double miniRadius;

  @override
  final double travel;

  @override
  Animation<double> get open => controller;

  @override
  void beginDrag() => motion.beginDrag();

  @override
  void dragBy(double upwardPixels) => motion.dragBy(upwardPixels);

  @override
  void release(double velocity) => motion.release(velocity);

  @override
  void close() => motion.close();

  /// Open and still: replace the overlay by a route showing the same page. The
  /// route is built under the overlay first, and the overlay goes after that
  /// frame, so nothing changes on screen.
  void _handOver() {
    if (_gone) return;
    _navigator.push(
      PlayerOpener.routeFor(
        travel: travel,
        miniRect: miniRect,
        miniRadius: miniRadius,
        startOpen: true,
      ),
    );
    _remove();
  }

  void _remove() {
    if (_gone) return;
    _gone = true;
    if (identical(active, this)) active = null;
    SchedulerBinding.instance.addPostFrameCallback((_) {
      entry.remove();
      entry.dispose();
      controller.dispose();
      PlayerCoverOwner.releaseLater();
    });
    SchedulerBinding.instance.scheduleFrame();
  }
}

/// The cover of a mini player. While the player page holds the cover (it is
/// flying, or open) this one hides, so the song's cover is only ever drawn once.
class MiniCover extends StatelessWidget {
  const MiniCover({
    super.key,
    required this.coverKey,
    required this.imageUrl,
    required this.size,
    required this.radius,
  });

  /// Lets the opener find where this cover is on screen.
  final GlobalKey coverKey;
  final String imageUrl;
  final double size;
  final double radius;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<bool>(
      valueListenable: PlayerCoverOwner.held,
      builder: (context, held, child) =>
          Opacity(opacity: held ? 0 : 1, child: child),
      child: KeyedSubtree(
        key: coverKey,
        child: AlbumArtHero(
          imageUrl: imageUrl,
          size: size,
          borderRadius: radius,
          showShadow: false,
        ),
      ),
    );
  }
}

/// Lets a mini player be pulled up into the page: the page follows the finger,
/// then a flick or the halfway mark decides whether it opens.
class PlayerPullUp extends StatefulWidget {
  const PlayerPullUp({
    super.key,
    required this.coverKey,
    required this.radius,
    required this.child,
    this.enabled = true,
    this.onPullDown,
  });

  final GlobalKey coverKey;
  final double radius;
  final bool enabled;
  final Widget child;

  /// A pull down (rather than up) far or fast enough calls this: the mini
  /// player's "stop". Null leaves downward pulls alone.
  final VoidCallback? onPullDown;

  @override
  State<PlayerPullUp> createState() => _PlayerPullUpState();
}

class _PlayerPullUpState extends State<PlayerPullUp> {
  PlayerSheetHandle? _sheet;

  /// Which way this drag went: null until it moves, then up (opening the
  /// page) or down (towards [PlayerPullUp.onPullDown]).
  bool? _up;
  double _down = 0;

  void _open() {
    _sheet = PlayerOpener.beginPull(
      context,
      coverKey: widget.coverKey,
      coverRadius: widget.radius,
    );
    _sheet?.beginDrag();
  }

  void _start(DragStartDetails _) {
    _down = 0;
    _up = widget.onPullDown == null ? true : null;
    if (_up == true) _open();
  }

  void _update(DragUpdateDetails d) {
    if (_up == null && d.delta.dy != 0) {
      _up = d.delta.dy < 0;
      if (_up!) _open();
    }
    if (_up == true) {
      _sheet?.dragBy(-d.delta.dy);
    } else if (_up == false) {
      _down += d.delta.dy;
    }
  }

  void _end(double velocity) {
    final up = _up;
    _up = null;
    if (up == false) {
      if (MiniSwipeRules.stops(_down, velocity)) {
        KuroHaptics.medium();
        widget.onPullDown?.call();
      }
      return;
    }
    final sheet = _sheet;
    _sheet = null;
    if (sheet == null) return;
    sheet.release(velocity);
    KuroHaptics.light();
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.enabled) return widget.child;
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onVerticalDragStart: _start,
      onVerticalDragUpdate: _update,
      onVerticalDragEnd: (d) => _end(d.primaryVelocity ?? 0),
      onVerticalDragCancel: () => _end(0),
      child: widget.child,
    );
  }
}
