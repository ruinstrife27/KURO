import 'kuro_loader.dart';
import 'dart:async';
import 'dart:ui';
import 'package:flutter/material.dart';
import '../../theme/kuro_colors.dart';
import '../glass/liquid_mode.dart';
import '../glass/liquid_surface.dart';
import 'album_art_hero.dart';

/// A floating Liquid Glass HUD toast notification that displays dynamic feedback
/// (e.g., download progress, queue updates, favorites) with frosted refraction,
/// specular rim highlights, and ambient glow.
class LiquidGlassToast {
  static OverlayEntry? _currentEntry;
  static OverlayState? _currentOverlay;
  static _ToastWidgetState? _currentState;

  static void hide() {
    _currentEntry?.remove();
    _currentEntry = null;
    _currentOverlay = null;
    _currentState = null;
  }

  static void show(
    BuildContext context, {
    required String message,
    String? subtitle,
    String? iconUrl,
    IconData? icon,
    Color? accentColor,
    bool isLoading = false,
    Duration? duration = const Duration(seconds: 3),
    String? actionLabel,
    VoidCallback? onAction,

    /// For callers that sit above the navigator, where [context] has no
    /// overlay of its own.
    OverlayState? overlay,
  }) {
    overlay ??= Overlay.maybeOf(context);

    final effectiveColor = accentColor ?? context.kuro.accent;

    if (_currentState != null &&
        _currentState!.mounted &&
        (_currentOverlay == overlay || overlay == null)) {
      _currentState!.update(
        message: message,
        subtitle: subtitle,
        iconUrl: iconUrl,
        icon: icon,
        accentColor: effectiveColor,
        isLoading: isLoading,
        actionLabel: actionLabel,
        onAction: onAction,
        duration: duration,
      );
      return;
    }

    if (overlay == null) return;

    _currentEntry?.remove();
    _currentEntry = null;
    _currentOverlay = overlay;

    late OverlayEntry entry;
    entry = OverlayEntry(
      builder: (ctx) => _ToastWidget(
        message: message,
        subtitle: subtitle,
        iconUrl: iconUrl,
        icon: icon,
        accentColor: effectiveColor,
        isLoading: isLoading,
        actionLabel: onAction == null ? null : actionLabel,
        onAction: onAction,
        onDismissed: () {
          if (_currentEntry == entry) {
            entry.remove();
            _currentEntry = null;
            _currentOverlay = null;
            _currentState = null;
          }
        },
        duration: duration,
      ),
    );

    _currentEntry = entry;
    overlay.insert(entry);
  }
}

class _ToastWidget extends StatefulWidget {
  final String message;
  final String? subtitle;
  final String? iconUrl;
  final IconData? icon;
  final Color accentColor;
  final bool isLoading;
  final String? actionLabel;
  final VoidCallback? onAction;
  final VoidCallback onDismissed;
  final Duration? duration;

  const _ToastWidget({
    required this.message,
    this.subtitle,
    this.iconUrl,
    this.icon,
    required this.accentColor,
    required this.isLoading,
    this.actionLabel,
    this.onAction,
    required this.onDismissed,
    this.duration,
  });

  @override
  State<_ToastWidget> createState() => _ToastWidgetState();
}

class _ToastWidgetState extends State<_ToastWidget>
    with SingleTickerProviderStateMixin {
  late AnimationController _controller;
  late Animation<double> _scaleAnimation;
  late Animation<double> _opacityAnimation;
  Timer? _dismissTimer;

  late String _message;
  String? _subtitle;
  String? _iconUrl;
  IconData? _icon;
  late Color _accentColor;
  late bool _isLoading;
  String? _actionLabel;
  VoidCallback? _onAction;

  /// How long the toast stays when nobody touches it (null: until closed).
  Duration? _stay;

  /// Where a finger has dragged the toast to. A swipe up or to either side
  /// closes it; a short drag springs back.
  Offset _drag = Offset.zero;
  bool _dragging = false;

  @override
  void initState() {
    super.initState();
    LiquidGlassToast._currentState = this;
    _message = widget.message;
    _subtitle = widget.subtitle;
    _iconUrl = widget.iconUrl;
    _icon = widget.icon;
    _accentColor = widget.accentColor;
    _isLoading = widget.isLoading;
    _actionLabel = widget.actionLabel;
    _onAction = widget.onAction;
    _stay = widget.duration;

    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 320),
    );

    _scaleAnimation = Tween<double>(
      begin: 0.88,
      end: 1.0,
    ).animate(CurvedAnimation(parent: _controller, curve: Curves.easeOutBack));

    _opacityAnimation = Tween<double>(
      begin: 0.0,
      end: 1.0,
    ).animate(CurvedAnimation(parent: _controller, curve: Curves.easeOut));

    _controller.forward();

    if (widget.duration != null) {
      _dismissTimer = Timer(widget.duration!, _dismiss);
    }
  }

  void update({
    required String message,
    String? subtitle,
    String? iconUrl,
    IconData? icon,
    required Color accentColor,
    required bool isLoading,
    String? actionLabel,
    VoidCallback? onAction,
    Duration? duration,
  }) {
    setState(() {
      _message = message;
      _subtitle = subtitle;
      _iconUrl = iconUrl;
      _icon = icon;
      _accentColor = accentColor;
      _isLoading = isLoading;
      _actionLabel = actionLabel;
      _onAction = onAction;
    });
    // A toast that is already fading out comes back with its new words.
    if (_controller.status == AnimationStatus.reverse) _controller.forward();
    _dismissTimer?.cancel();
    _stay = duration;
    if (duration != null) {
      _dismissTimer = Timer(duration, _dismiss);
    } else {
      _dismissTimer = null;
    }
  }

  /// Distance, in logical pixels, past which a drag closes the toast.
  static const double _closeDistance = 36;

  /// Speed, in logical pixels a second, past which a flick closes it.
  static const double _closeSpeed = 500;

  void _dragStart() {
    // The toast waits while a finger is on it.
    _dismissTimer?.cancel();
    setState(() => _dragging = true);
  }

  void _dragUpdate(DragUpdateDetails d) {
    // It follows the finger freely sideways and upward; pulled down it resists.
    final dy = _drag.dy + d.delta.dy;
    setState(() {
      _drag = Offset(_drag.dx + d.delta.dx, dy > 0 ? dy * 0.25 : dy);
    });
  }

  void _dragEnd(DragEndDetails d) {
    final v = d.velocity.pixelsPerSecond;
    final away =
        _drag.dy < -_closeDistance ||
        _drag.dx.abs() > _closeDistance * 2 ||
        v.dy < -_closeSpeed ||
        v.dx.abs() > _closeSpeed * 1.4;
    setState(() => _dragging = false);
    if (away) {
      _dismiss();
      return;
    }
    setState(() => _drag = Offset.zero);
    final stay = _stay;
    if (stay != null) {
      _dismissTimer?.cancel();
      _dismissTimer = Timer(stay, _dismiss);
    }
  }

  void _dismiss() {
    _dismissTimer?.cancel();
    if (mounted) {
      _controller.reverse().then((_) {
        widget.onDismissed();
      });
    }
  }

  @override
  void dispose() {
    if (LiquidGlassToast._currentState == this) {
      LiquidGlassToast._currentState = null;
    }
    _dismissTimer?.cancel();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final kuro = context.kuro;
    final row = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (_isLoading)
          KuroLoader(size: 24, color: _accentColor)
        else if (_iconUrl != null && _iconUrl!.isNotEmpty)
          AlbumArtHero(imageUrl: _iconUrl!, size: 36, borderRadius: 10)
        else if (_icon != null)
          Icon(_icon, color: _accentColor, size: 24),

        const SizedBox(width: 12),
        Flexible(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                _message,
                style: TextStyle(
                  color: kuro.ink,
                  fontSize: 14,
                  fontWeight: FontWeight.w800,
                ),
              ),
              if (_subtitle != null) ...[
                const SizedBox(height: 2),
                Text(
                  _subtitle!,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: kuro.inkSecondary, fontSize: 11),
                ),
              ],
            ],
          ),
        ),
        if (_actionLabel != null) ...[
          const SizedBox(width: 8),
          TextButton(
            onPressed: () {
              _onAction?.call();
              _dismiss();
            },
            style: TextButton.styleFrom(
              foregroundColor: _accentColor,
              minimumSize: const Size(48, 48),
              padding: const EdgeInsets.symmetric(horizontal: 10),
            ),
            child: Text(
              _actionLabel!,
              style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800),
            ),
          ),
        ],
      ],
    );
    return Positioned(
      top: 60,
      left: 20,
      right: 20,
      child: Material(
        color: Colors.transparent,
        child: AnimatedBuilder(
          animation: _controller,
          builder: (context, child) {
            return Opacity(
              opacity: _opacityAnimation.value,
              child: Transform.scale(
                scale: _scaleAnimation.value,
                child: child,
              ),
            );
          },
          child: GestureDetector(
            behavior: HitTestBehavior.deferToChild,
            onPanStart: (_) => _dragStart(),
            onPanUpdate: _dragUpdate,
            onPanEnd: _dragEnd,
            onPanCancel: () {
              if (_dragging) _dragEnd(DragEndDetails());
            },
            child: Semantics(
              // A screen reader reads the message out when it appears.
              liveRegion: true,
              onDismiss: _dismiss,
              child: AnimatedContainer(
                duration: _dragging
                    ? Duration.zero
                    : const Duration(milliseconds: 220),
                curve: Curves.easeOutCubic,
                transform: Matrix4.translationValues(_drag.dx, _drag.dy, 0),
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 400),
                    child: LiquidGlassMode.of(context)
                        ? LiquidSurface(
                            borderRadius: 29,
                            thickness: 18,
                            tint: kuro.sheetFill.withOpacity(0.6),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 20,
                              vertical: 12,
                            ),
                            child: row,
                          )
                        : _flatToast(kuro, row),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// The flat frosted toast: a soft rim, a blur and a shadow.
  Widget _flatToast(KuroColors kuro, Widget row) {
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(30),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          stops: const [0.0, 0.45, 1.0],
          colors: [
            kuro.tint(kuro.isLight ? 0.18 : 0.34),
            kuro.tint(0.08),
            kuro.tint(0.03),
          ],
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(kuro.isLight ? 0.14 : 0.45),
            blurRadius: 24,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      padding: const EdgeInsets.all(1.0),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(29),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 28, sigmaY: 28),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
            decoration: BoxDecoration(
              color: kuro.sheetFill,
              borderRadius: BorderRadius.circular(29),
            ),
            child: row,
          ),
        ),
      ),
    );
  }
}
