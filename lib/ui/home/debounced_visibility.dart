import 'dart:async';

import 'package:flutter/material.dart';

/// Collapses [child] away when [visible] turns false and brings it back after
/// [showDelay] when it turns true again.
///
/// Coming back takes [duration] and happens in two beats: the room opens first,
/// then the card rises into it, fading in and settling from a slight shrink.
/// Leaving is the same run backwards but quicker ([hideDuration], by default 60%
/// of [duration]): the card fades down and the room closes after it.
///
/// The delay keeps the card from flickering back during the short pauses that
/// happen between tracks. A widget that starts visible appears at once.
class DebouncedVisibility extends StatefulWidget {
  const DebouncedVisibility({
    super.key,
    required this.visible,
    required this.child,
    this.showDelay = const Duration(milliseconds: 1000),
    this.duration = const Duration(milliseconds: 900),
    this.hideDuration,
    this.rise = 28,
  });

  final bool visible;
  final Widget child;
  final Duration showDelay;
  final Duration duration;

  /// How long leaving takes; 60% of [duration] when null.
  final Duration? hideDuration;

  /// How far the card travels up into place as it appears, in logical pixels.
  final double rise;

  @override
  State<DebouncedVisibility> createState() => _DebouncedVisibilityState();
}

class _DebouncedVisibilityState extends State<DebouncedVisibility> with SingleTickerProviderStateMixin {
  late bool _shown = widget.visible;
  Timer? _timer;

  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: widget.duration,
    reverseDuration: widget.hideDuration ?? widget.duration * 0.6,
    value: widget.visible ? 1 : 0,
  );

  // The room opens during the first 65%, the card shows during the last 70%.
  static const _room = Interval(0.0, 0.65, curve: Curves.easeOutCubic);
  static const _card = Interval(0.3, 1.0, curve: Curves.easeOutCubic);
  static const _settle = Interval(0.3, 1.0, curve: Cubic(0.2, 0.9, 0.25, 1.0));

  @override
  void didUpdateWidget(DebouncedVisibility old) {
    super.didUpdateWidget(old);
    _controller
      ..duration = widget.duration
      ..reverseDuration = widget.hideDuration ?? widget.duration * 0.6;
    if (widget.visible == old.visible) return;

    _timer?.cancel();
    _timer = null;
    if (!widget.visible) {
      _shown = false;
      _controller.reverse();
    } else if (!_shown) {
      _timer = Timer(widget.showDelay, () {
        _timer = null;
        if (!mounted) return;
        _shown = true;
        _controller.forward();
      });
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      child: widget.child,
      builder: (context, child) {
        final v = _controller.value;
        if (v == 0 && !_shown) return const SizedBox.shrink();
        final room = _room.transform(v);
        final card = _card.transform(v);
        final settle = _settle.transform(v);
        return ClipRect(
          child: Align(
            alignment: Alignment.topCenter,
            heightFactor: room,
            child: Opacity(
              opacity: card,
              child: Transform.translate(
                offset: Offset(0, (1 - settle) * widget.rise),
                child: Transform.scale(scale: 0.95 + 0.05 * settle, child: child),
              ),
            ),
          ),
        );
      },
    );
  }
}
