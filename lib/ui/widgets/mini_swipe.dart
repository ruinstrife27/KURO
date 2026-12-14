import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:provider/provider.dart';

import '../../providers/player_provider.dart';
import '../../utils/haptics.dart';
import 'liquid_glass_toast.dart';

/// When a swipe on the mini player counts. Pure, so it can be tested.
abstract final class MiniSwipeRules {
  /// A swipe this far sideways skips...
  static const double skipDistance = 64;

  /// ...or a flick this fast.
  static const double skipVelocity = 700;

  /// A pull down this far (or a flick down) stops the music.
  static const double stopDistance = 36;
  static const double stopVelocity = 600;

  /// How far the capsule follows the finger; beyond it the pull is damped.
  static const double travel = 90;

  /// 1 for the next song (swiped left), -1 for the one before (swiped right),
  /// 0 for neither.
  static int side(double dx, double velocity) {
    if (dx <= -skipDistance || velocity <= -skipVelocity) return 1;
    if (dx >= skipDistance || velocity >= skipVelocity) return -1;
    return 0;
  }

  static bool stops(double dy, double velocity) =>
      dy >= stopDistance || velocity >= stopVelocity;

  /// Where the capsule sits for a finger [dx] away: one to one at first,
  /// then slower, never past [travel].
  static double follow(double dx) {
    final a = dx.abs();
    final eased = a <= 40 ? a : 40 + (a - 40) * 0.4;
    return (eased > travel ? travel : eased) * dx.sign;
  }
}

/// Lets the mini player be swiped sideways: left for the next song, right
/// for the one before. The capsule follows the finger a little and springs
/// back. Screen readers get both as actions.
class MiniSwipe extends StatefulWidget {
  const MiniSwipe({
    super.key,
    required this.child,
    required this.onNext,
    required this.onPrevious,
    this.onStop,
  });

  final Widget child;
  final VoidCallback onNext;
  final VoidCallback onPrevious;

  /// Given to screen readers as "Stop and close"; the gesture for it (a pull
  /// down) lives with the pull up, in PlayerPullUp.
  final VoidCallback? onStop;

  @override
  State<MiniSwipe> createState() => _MiniSwipeState();
}

class _MiniSwipeState extends State<MiniSwipe>
    with SingleTickerProviderStateMixin {
  late final AnimationController _back;

  double _drag = 0;
  double _dx = 0;
  double _from = 0;

  @override
  void initState() {
    super.initState();
    _back = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 260),
    )..addListener(() => setState(() => _dx = _from * (1 - _back.value)));
  }

  @override
  void dispose() {
    _back.dispose();
    super.dispose();
  }

  void _update(DragUpdateDetails d) {
    _back.stop();
    _drag += d.delta.dx;
    setState(() => _dx = MiniSwipeRules.follow(_drag));
  }

  void _end(double velocity) {
    final side = MiniSwipeRules.side(_drag, velocity);
    _drag = 0;
    _from = _dx;
    _back.forward(from: 0);
    if (side == 0) return;
    KuroHaptics.tick();
    side > 0 ? widget.onNext() : widget.onPrevious();
  }

  @override
  Widget build(BuildContext context) {
    final reduce = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    return Semantics(
      customSemanticsActions: {
        const CustomSemanticsAction(label: 'Previous song'): widget.onPrevious,
        if (widget.onStop != null)
          const CustomSemanticsAction(label: 'Stop and close'): widget.onStop!,
      },
      child: GestureDetector(
        behavior: HitTestBehavior.translucent,
        onHorizontalDragStart: (_) => _drag = 0,
        onHorizontalDragUpdate: _update,
        onHorizontalDragEnd: (d) => _end(d.primaryVelocity ?? 0),
        onHorizontalDragCancel: () => _end(0),
        child: Transform.translate(
          offset: Offset(reduce ? 0 : _dx, 0),
          child: widget.child,
        ),
      ),
    );
  }
}

/// What a pull down on the mini player does: the music stops and the mini
/// player goes away, with Undo to bring the song and its queue back.
Future<void> stopFromMiniPlayer(BuildContext context) async {
  final player = context.read<PlayerProvider>();
  final song = player.currentSong;
  if (song == null) return;
  final queue = List.of(player.queue);
  final label = player.queueLabel;
  final overlay = Overlay.maybeOf(context, rootOverlay: true);
  await player.stop();
  await player.clearQueue();
  if (overlay == null || !overlay.mounted) return;
  LiquidGlassToast.show(
    overlay.context,
    overlay: overlay,
    message: 'Stopped',
    subtitle: song.title,
    icon: Icons.stop_rounded,
    actionLabel: 'Undo',
    onAction: () => player.playSong(
      song,
      newQueue: queue.isEmpty ? [song] : queue,
      label: label,
    ),
  );
}
