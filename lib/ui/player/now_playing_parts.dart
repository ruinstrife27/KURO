import 'package:flutter/material.dart';

import '../../providers/player_provider.dart';
import '../../theme/kuro_colors.dart';
import '../../theme/kuro_motion.dart';
import '../../utils/formatters.dart';
import '../../utils/haptics.dart';
import '../widgets/bouncing_widget.dart';
import '../widgets/kuro_loader.dart';

const _tabular = [FontFeature.tabularFigures()];

/// The seek bar of the now-playing page: a plain bar with no knob that grows
/// thick under the finger. The times sit under it. Nothing is sought while
/// dragging; the song jumps when the finger lifts (or at once on a tap), so
/// scrubbing never stutters the audio.
class NowPlayingScrubber extends StatefulWidget {
  const NowPlayingScrubber({
    super.key,
    required this.position,
    required this.duration,
    required this.onSeek,
    this.badgeLabel,
    this.onBadgeTap,
  });

  final Duration position;
  final Duration duration;
  final ValueChanged<Duration> onSeek;

  /// Optional live signal-path pill (e.g. `"OPUS · 160 kbps"`) centered between
  /// the elapsed and remaining times.
  final String? badgeLabel;
  final VoidCallback? onBadgeTap;

  /// How far a screen reader's increase and decrease move the song.
  static const accessibleStep = Duration(seconds: 10);

  /// The height of the bar's touch area (the bar itself is thinner), and how
  /// far the times are lifted up into it.
  static const double touchHeight = 40;
  static const double labelLift = 9;

  /// The bar's thickness at rest and under a finger.
  static const double restThickness = 7;
  static const double dragThickness = 12;

  @override
  State<NowPlayingScrubber> createState() => _NowPlayingScrubberState();
}

class _NowPlayingScrubberState extends State<NowPlayingScrubber> {
  /// Where the finger is, as a fraction of the song; null when not dragging.
  double? _drag;

  bool get _canSeek => widget.duration > Duration.zero;

  double _fractionAt(double dx, double width) => (dx / width).clamp(0.0, 1.0);

  Duration _timeAt(double fraction) => Duration(
    milliseconds: (widget.duration.inMilliseconds * fraction).round(),
  );

  void _end(double fraction) {
    setState(() => _drag = null);
    widget.onSeek(_timeAt(fraction));
    KuroHaptics.tick();
  }

  Duration _clamped(Duration t) {
    if (t < Duration.zero) return Duration.zero;
    return t > widget.duration ? widget.duration : t;
  }

  @override
  Widget build(BuildContext context) {
    final kuro = context.kuro;
    final total = widget.duration;
    final playedFraction = _canSeek
        ? (widget.position.inMilliseconds / total.inMilliseconds).clamp(
            0.0,
            1.0,
          )
        : 0.0;
    final shown = _drag ?? playedFraction;
    final dragging = _drag != null;
    final shownTime = _canSeek ? _timeAt(shown) : widget.position;
    final remaining = _canSeek ? total - shownTime : Duration.zero;
    final labelStyle = TextStyle(
      color: kuro.ink.withOpacity(0.55),
      fontSize: 13,
      fontWeight: FontWeight.w600,
      fontFeatures: _tabular,
    );

    return Semantics(
      slider: true,
      label: 'Song position',
      value:
          '${Formatters.formatDuration(shownTime)} of ${Formatters.formatDuration(total)}',
      increasedValue: Formatters.formatDuration(
        _clamped(shownTime + NowPlayingScrubber.accessibleStep),
      ),
      decreasedValue: Formatters.formatDuration(
        _clamped(shownTime - NowPlayingScrubber.accessibleStep),
      ),
      onIncrease: _canSeek
          ? () => widget.onSeek(
              _clamped(widget.position + NowPlayingScrubber.accessibleStep),
            )
          : null,
      onDecrease: _canSeek
          ? () => widget.onSeek(
              _clamped(widget.position - NowPlayingScrubber.accessibleStep),
            )
          : null,
      child: ExcludeSemantics(
        child: Column(
          children: [
            LayoutBuilder(
              builder: (context, box) {
                final width = box.maxWidth;
                return GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTapUp: _canSeek
                      ? (d) => widget.onSeek(
                          _timeAt(_fractionAt(d.localPosition.dx, width)),
                        )
                      : null,
                  onHorizontalDragStart: _canSeek
                      ? (d) {
                          KuroHaptics.tick();
                          setState(
                            () =>
                                _drag = _fractionAt(d.localPosition.dx, width),
                          );
                        }
                      : null,
                  onHorizontalDragUpdate: _canSeek
                      ? (d) => setState(
                          () => _drag = _fractionAt(d.localPosition.dx, width),
                        )
                      : null,
                  onHorizontalDragEnd: _canSeek
                      ? (_) => _end(_drag ?? playedFraction)
                      : null,
                  onHorizontalDragCancel: () => setState(() => _drag = null),
                  child: SizedBox(
                    height: NowPlayingScrubber.touchHeight,
                    width: width,
                    // The bar grows on a slightly bouncy spring under a finger.
                    child: TweenAnimationBuilder<double>(
                      tween: Tween(begin: 0, end: dragging ? 1 : 0),
                      duration: const Duration(milliseconds: 420),
                      curve: const DampedSpringCurve(dampingRatio: 0.6),
                      builder: (context, grow, _) => CustomPaint(
                        size: Size(width, NowPlayingScrubber.touchHeight),
                        painter: _ScrubPainter(
                          fraction: shown,
                          grow: grow,
                          fill: kuro.ink.withOpacity(0.92),
                          track: kuro.ink.withOpacity(0.26),
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
            // The times sit a little up into the bar's touch area.
            Transform.translate(
              offset: const Offset(0, -NowPlayingScrubber.labelLift),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(Formatters.formatDuration(shownTime), style: labelStyle),
                  if (widget.badgeLabel != null &&
                      widget.badgeLabel!.isNotEmpty)
                    Flexible(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        child: Semantics(
                          button: widget.onBadgeTap != null,
                          label: 'Audio quality: ${widget.badgeLabel}',
                          child: ExcludeSemantics(
                            child: GestureDetector(
                              behavior: HitTestBehavior.opaque,
                              onTap: widget.onBadgeTap == null
                                  ? null
                                  : () {
                                      KuroHaptics.tick();
                                      widget.onBadgeTap!();
                                    },
                              child: Container(
                                key: const ValueKey('audio_signal_badge'),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 7,
                                  vertical: 1.5,
                                ),
                                decoration: BoxDecoration(
                                  color: kuro.ink.withOpacity(0.10),
                                  borderRadius: BorderRadius.circular(5),
                                  border: Border.all(
                                    color: kuro.ink.withOpacity(0.16),
                                    width: 0.6,
                                  ),
                                ),
                                child: Text(
                                  widget.badgeLabel!,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: kuro.ink.withOpacity(0.76),
                                    fontSize: 10,
                                    fontWeight: FontWeight.w800,
                                    letterSpacing: 0.4,
                                    fontFeatures: _tabular,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  Text(
                    _canSeek
                        ? '-${Formatters.formatDuration(remaining)}'
                        : '-:--',
                    style: labelStyle,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ScrubPainter extends CustomPainter {
  const _ScrubPainter({
    required this.fraction,
    required this.grow,
    required this.fill,
    required this.track,
  });

  final double fraction;

  /// 0 at rest, 1 under the finger (it may overshoot a little on the spring).
  final double grow;
  final Color fill;
  final Color track;

  @override
  void paint(Canvas canvas, Size size) {
    final thickness =
        NowPlayingScrubber.restThickness +
        (NowPlayingScrubber.dragThickness - NowPlayingScrubber.restThickness) *
            grow;
    final y = size.height / 2;
    final bar = RRect.fromLTRBR(
      0,
      y - thickness / 2,
      size.width,
      y + thickness / 2,
      Radius.circular(thickness / 2),
    );
    canvas.drawRRect(bar, Paint()..color = track);

    final x = size.width * fraction;
    if (x > 0) {
      canvas.save();
      canvas.clipRRect(bar);
      canvas.drawRect(
        Rect.fromLTRB(0, y - thickness / 2, x, y + thickness / 2),
        Paint()..color = fill,
      );
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(_ScrubPainter old) =>
      old.fraction != fraction ||
      old.grow != grow ||
      old.fill != fill ||
      old.track != track;
}

/// Previous, play and next: three bare icons, with no button shapes behind
/// them. Shuffle and repeat live on the row of small keys beneath.
class TransportControls extends StatelessWidget {
  const TransportControls({super.key, required this.player});

  final PlayerProvider player;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceAround,
      children: [
        _SkipKey(
          icon: Icons.skip_previous_rounded,
          label: 'Previous',
          onTap: player.playPrevious,
        ),
        _PlayKey(player: player),
        _SkipKey(
          icon: Icons.skip_next_rounded,
          label: 'Next',
          onTap: player.playNext,
        ),
      ],
    );
  }
}

/// The shuffle key of the small row: a bare icon, with a dot under it when on.
class ShuffleKey extends StatelessWidget {
  const ShuffleKey({super.key, required this.player});

  final PlayerProvider player;

  @override
  Widget build(BuildContext context) => _QuietToggle(
    icon: Icons.shuffle_rounded,
    label: 'Shuffle',
    on: player.isShuffle,
    onTap: player.toggleShuffle,
  );
}

/// The repeat key of the small row; it shows "one" when it repeats the song.
class RepeatKey extends StatelessWidget {
  const RepeatKey({super.key, required this.player});

  final PlayerProvider player;

  @override
  Widget build(BuildContext context) => _QuietToggle(
    icon: player.repeatMode == RepeatMode.one
        ? Icons.repeat_one_rounded
        : Icons.repeat_rounded,
    label: 'Repeat',
    on: player.repeatMode != RepeatMode.off,
    onTap: player.toggleRepeat,
  );
}

class _QuietToggle extends StatelessWidget {
  const _QuietToggle({
    required this.icon,
    required this.label,
    required this.on,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool on;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final kuro = context.kuro;
    return Semantics(
      button: true,
      toggled: on,
      label: label,
      child: ExcludeSemantics(
        child: BouncingWidget(
          onTap: onTap,
          child: SizedBox(
            width: 48,
            height: 48,
            child: Stack(
              alignment: Alignment.center,
              children: [
                Icon(icon, size: 24, color: on ? kuro.ink : kuro.inkMuted),
                // A small dot under the icon says it is on, besides its colour.
                Positioned(
                  bottom: 5,
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 200),
                    width: on ? 5 : 0,
                    height: on ? 5 : 0,
                    decoration: BoxDecoration(
                      color: kuro.ink,
                      shape: BoxShape.circle,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _SkipKey extends StatelessWidget {
  const _SkipKey({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: label,
      child: ExcludeSemantics(
        child: BouncingWidget(
          onTap: () {
            KuroHaptics.light();
            onTap();
          },
          scaleFactor: 0.86,
          child: SizedBox(
            width: 64,
            height: 64,
            child: Icon(icon, size: 53, color: context.kuro.ink),
          ),
        ),
      ),
    );
  }
}

class _PlayKey extends StatelessWidget {
  const _PlayKey({required this.player});

  final PlayerProvider player;

  /// The room the play mark takes; the mark itself is a bare icon.
  static const side = 92.0;

  @override
  Widget build(BuildContext context) {
    final kuro = context.kuro;
    final playing = player.isPlaying;
    return BouncingWidget(
      onTap: () {
        KuroHaptics.medium();
        player.togglePlayPause();
      },
      scaleFactor: 0.9,
      child: Semantics(
        button: true,
        label: playing ? 'Pause' : 'Play',
        child: SizedBox(
          width: side,
          height: side,
          child: Center(
            child: player.isLoading
                ? KuroLoader(size: 40, color: kuro.ink, semanticLabel: null)
                : AnimatedSwitcher(
                    duration: const Duration(milliseconds: 220),
                    transitionBuilder: (child, anim) => ScaleTransition(
                      scale: anim,
                      child: FadeTransition(opacity: anim, child: child),
                    ),
                    child: Icon(
                      playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
                      key: ValueKey<bool>(playing),
                      color: kuro.ink,
                      size: 74,
                    ),
                  ),
          ),
        ),
      ),
    );
  }
}

/// A small key of the bottom row: a bare icon, or the word for it when there is
/// one to say ("1.25x", or the minutes left on the sleep timer under the icon).
/// Nothing is drawn around it.
class ToolKey extends StatelessWidget {
  const ToolKey({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
    this.text,
    this.on = false,
    this.textOnly = false,
  });

  final IconData icon;

  /// Spoken label and tooltip.
  final String label;
  final VoidCallback onTap;

  /// Shown with the icon (under it), or alone when [textOnly].
  final String? text;

  /// A setting that is not at its default, or a mode that is showing.
  final bool on;

  /// Show only [text], without the icon.
  final bool textOnly;

  @override
  Widget build(BuildContext context) {
    final kuro = context.kuro;
    final color = on ? kuro.ink : kuro.inkMuted;
    return Semantics(
      button: true,
      selected: on,
      label: label,
      child: ExcludeSemantics(
        child: Tooltip(
          message: label,
          child: BouncingWidget(
            onTap: onTap,
            scaleFactor: 0.88,
            child: SizedBox(
              width: 48,
              height: 48,
              child: Center(
                child: textOnly && text != null
                    ? Text(
                        text!,
                        style: TextStyle(
                          color: color,
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                          fontFeatures: _tabular,
                        ),
                      )
                    : Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            icon,
                            size: text == null ? 24 : 22,
                            color: color,
                          ),
                          if (text != null)
                            Text(
                              text!,
                              style: TextStyle(
                                color: color,
                                fontSize: 11,
                                fontWeight: FontWeight.w800,
                                fontFeatures: _tabular,
                              ),
                            ),
                        ],
                      ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The lyrics key: a bare quote icon that is on while the lyrics are showing,
/// and brings the cover back when pressed again.
class ViewSwitch extends StatelessWidget {
  const ViewSwitch({super.key, required this.lyrics, required this.onChanged});

  /// True when the lyrics are showing, false for the cover.
  final bool lyrics;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) => ToolKey(
    icon: lyrics ? Icons.lyrics_rounded : Icons.lyrics_outlined,
    label: 'Lyrics',
    on: lyrics,
    onTap: () => onChanged(!lyrics),
  );
}

/// A round, quiet key beside the title (the heart, the menu): a soft disc
/// 34 dp across with a 19 dp glyph, inside a 48 dp touch target. The disc is
/// stronger while the key is on.
class CircleGlyph extends StatelessWidget {
  const CircleGlyph({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
    this.active = false,
  });

  final IconData icon;

  /// Spoken label and tooltip.
  final String label;
  final VoidCallback onTap;
  final bool active;

  @override
  Widget build(BuildContext context) {
    final kuro = context.kuro;
    return Semantics(
      button: true,
      selected: active,
      label: label,
      child: ExcludeSemantics(
        child: Tooltip(
          message: label,
          child: BouncingWidget(
            onTap: () {
              KuroHaptics.tick();
              onTap();
            },
            scaleFactor: 0.9,
            child: SizedBox(
              width: 48,
              height: 48,
              child: Center(
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 180),
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: kuro.tint(active ? 0.34 : 0.18),
                  ),
                  child: AnimatedSwitcher(
                    duration: const Duration(milliseconds: 180),
                    child: Icon(
                      icon,
                      key: ValueKey(icon),
                      size: 19,
                      color: active ? kuro.accent : kuro.ink,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// "1×", "1.25×" and so on.
String speedLabel(double speed) {
  final text = speed == speed.roundToDouble()
      ? speed.toStringAsFixed(0)
      : speed.toString();
  return '$text×';
}

/// "12m" for the time left on the sleep timer, rounded up to a whole minute.
String sleepLabel(Duration remaining) => '${remaining.inMinutes + 1}m';
