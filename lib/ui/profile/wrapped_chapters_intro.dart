import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../models/listening_stats.dart';
import '../../models/song_model.dart';
import '../../models/year_wrapped.dart';
import '../../utils/haptics.dart';
import '../brand/kuro_logo.dart';
import '../widgets/kuro_image.dart';
import 'profile_habits.dart';
import 'profile_parts.dart';
import 'recap_screen.dart';
import 'wrapped_stage.dart';

/// Chapter 1: Quick-load KURO opener with minimalist hairline loadbar and
/// vertically centered unboxed play counter (zero borders, zero header clash).
class WrappedOpenerChapter extends StatefulWidget {
  const WrappedOpenerChapter({
    super.key,
    required this.summary,
    required this.accent,
    required this.instantReveal,
    this.showIdlePrompt = false,
    this.entranceDelay = Duration.zero,
  });

  final YearWrappedSummary summary;
  final Color accent;
  final bool instantReveal;
  final bool showIdlePrompt;
  final Duration entranceDelay;

  @override
  State<WrappedOpenerChapter> createState() => _WrappedOpenerChapterState();
}

class _WrappedOpenerChapterState extends State<WrappedOpenerChapter>
    with TickerProviderStateMixin {
  late final AnimationController _loadBar = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1150),
  );
  late final AnimationController _idlePulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1900),
  );
  Timer? _entryTimer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final reduce =
          widget.instantReveal ||
          (MediaQuery.maybeDisableAnimationsOf(context) ?? false);
      if (reduce) {
        _loadBar.value = 1.0;
      } else if (widget.entranceDelay > Duration.zero) {
        _entryTimer = Timer(widget.entranceDelay, () {
          if (mounted) _loadBar.forward(from: 0);
        });
      } else {
        _loadBar.forward(from: 0);
      }
      _syncIdlePulse();
    });
  }

  @override
  void didUpdateWidget(WrappedOpenerChapter oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.showIdlePrompt != widget.showIdlePrompt ||
        oldWidget.instantReveal != widget.instantReveal) {
      _syncIdlePulse();
    }
  }

  void _syncIdlePulse() {
    if (!mounted) return;
    final disable =
        widget.instantReveal ||
        (MediaQuery.maybeDisableAnimationsOf(context) ?? false);
    if (widget.showIdlePrompt && !disable) {
      if (!_idlePulse.isAnimating) _idlePulse.repeat();
    } else {
      _idlePulse.stop();
      _idlePulse.value = 0.25;
    }
  }

  @override
  void dispose() {
    _entryTimer?.cancel();
    _loadBar.dispose();
    _idlePulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.summary;
    final name = s.listenerName?.trim();
    final reduce =
        widget.instantReveal || MediaQuery.disableAnimationsOf(context);
    final greeting = name != null && name.isNotEmpty ? 'Hey $name.' : 'Hey.';
    final wrappedLabel = s.isRolling ? 'Year in Sound' : '${s.year} Wrapped';
    final extraDelayMs = reduce ? 0 : widget.entranceDelay.inMilliseconds;

    return WrappedCadenceStage(
      instantReveal: reduce,
      delay: Duration(milliseconds: 1220 + extraDelayMs),
      teaser: (context) => _OpenerQuickLoadTeaser(
        greeting: greeting,
        wrappedLabel: wrappedLabel,
        accent: widget.accent,
        progress: _loadBar,
        instant: reduce,
        baseDelayMs: extraDelayMs,
      ),
      reveal: (context) => _OpenerStatementReveal(
        summary: s,
        greeting: greeting,
        accent: widget.accent,
        reduce: reduce,
        showIdlePrompt: widget.showIdlePrompt,
        idlePulse: _idlePulse,
      ),
    );
  }
}

class _OpenerQuickLoadTeaser extends StatelessWidget {
  const _OpenerQuickLoadTeaser({
    required this.greeting,
    required this.wrappedLabel,
    required this.accent,
    required this.progress,
    this.instant = false,
    this.baseDelayMs = 0,
  });

  final String greeting;
  final String wrappedLabel;
  final Color accent;
  final Animation<double> progress;
  final bool instant;
  final int baseDelayMs;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(26, 20, 26, 90),
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            WrappedKineticEntry(
              instant: instant,
              delayMs: baseDelayMs,
              offsetY: 14,
              durationMs: 260,
              child: KuroLogo(
                height: 30,
                color: Colors.white,
                dotColor: accent,
              ),
            ),
            const SizedBox(height: 12),
            WrappedKineticEntry(
              instant: instant,
              delayMs: baseDelayMs + 35,
              offsetY: 12,
              durationMs: 260,
              child: Text(
                wrappedLabel,
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: accent.withOpacity(0.92),
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.2,
                  shadows: WrappedChapterPalette.headerShadows,
                ),
              ),
            ),
            const SizedBox(height: 18),
            WrappedKineticEntry(
              instant: instant,
              delayMs: baseDelayMs + 70,
              offsetY: 14,
              durationMs: 280,
              child: Text(
                greeting,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 28,
                  fontWeight: FontWeight.w900,
                  letterSpacing: -0.9,
                ),
              ),
            ),
            const SizedBox(height: 20),
            // Minimalist hairline loadbar underneath KURO + Wrapped mark.
            WrappedKineticEntry(
              instant: instant,
              delayMs: baseDelayMs + 100,
              offsetY: 10,
              durationMs: 240,
              child: SizedBox(
                key: const ValueKey('wrapped_opener_loadbar'),
                width: 156,
                height: 3,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(2),
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      ColoredBox(color: Colors.white.withOpacity(0.16)),
                      AnimatedBuilder(
                        animation: progress,
                        builder: (context, _) {
                          final v = const Cubic(
                            0.22,
                            1.0,
                            0.36,
                            1.0,
                          ).transform(progress.value.clamp(0.0, 1.0));
                          return FractionallySizedBox(
                            alignment: Alignment.centerLeft,
                            widthFactor: math.max(0.06, v),
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                gradient: LinearGradient(
                                  colors: [accent, Colors.white],
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _OpenerStatementReveal extends StatelessWidget {
  const _OpenerStatementReveal({
    required this.summary,
    required this.greeting,
    required this.accent,
    required this.reduce,
    required this.showIdlePrompt,
    required this.idlePulse,
  });

  final YearWrappedSummary summary;
  final String greeting;
  final Color accent;
  final bool reduce;
  final bool showIdlePrompt;
  final Animation<double> idlePulse;

  @override
  Widget build(BuildContext context) {
    final headline = summary.isRolling ? 'Your Year' : '${summary.year}';
    return LayoutBuilder(
      builder: (context, constraints) => SingleChildScrollView(
        physics: const ClampingScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(24, 12, 24, 88),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            minHeight: math.max(0.0, constraints.maxHeight - 100),
          ),
          child: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                WrappedKineticEntry(
                  instant: reduce,
                  delayMs: 20,
                  offsetY: 20,
                  durationMs: 360,
                  child: Text(
                    greeting,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: accent,
                      fontSize: 19,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -0.3,
                      shadows: WrappedChapterPalette.headerShadows,
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                WrappedKineticEntry(
                  instant: reduce,
                  delayMs: 60,
                  offsetY: 24,
                  durationMs: 380,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.baseline,
                      textBaseline: TextBaseline.alphabetic,
                      children: [
                        Text(
                          headline,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 66,
                            height: 0.92,
                            fontWeight: FontWeight.w900,
                            letterSpacing: -2.8,
                            shadows: WrappedChapterPalette.headerShadows,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Text(
                          'Wrapped.',
                          style: TextStyle(
                            color: accent,
                            fontSize: 34,
                            height: 1.0,
                            fontWeight: FontWeight.w900,
                            letterSpacing: -1.3,
                            shadows: WrappedChapterPalette.headerShadows,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 30),
                WrappedKineticEntry(
                  instant: reduce,
                  delayMs: 110,
                  offsetY: 20,
                  durationMs: 380,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      TweenAnimationBuilder<int>(
                        tween: IntTween(
                          begin: reduce ? summary.plays : 0,
                          end: summary.plays,
                        ),
                        duration: reduce
                            ? Duration.zero
                            : const Duration(milliseconds: 680),
                        curve: const Cubic(0.45, 0.0, 0.2, 1.0),
                        builder: (_, v, _) => FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            formatWrappedCount(v),
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 56,
                              fontWeight: FontWeight.w900,
                              letterSpacing: -2.2,
                              height: 0.96,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'plays captured',
                        style: TextStyle(
                          color: accent.withOpacity(0.92),
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 24),
                WrappedKineticEntry(
                  instant: reduce,
                  delayMs: 160,
                  offsetY: 16,
                  durationMs: 360,
                  child: Text(
                    summary.since == null
                        ? 'A year of sessions pressed into sound.'
                        : 'Captured since ${recapMonth(summary.since!)}.',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: Colors.white.withOpacity(0.76),
                      fontSize: 14.5,
                      height: 1.45,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
                const SizedBox(height: 22),
                WrappedSwipeUpPrompt(
                  key: const ValueKey('wrapped_swipe_up_prompt'),
                  pulse: idlePulse,
                  visible: showIdlePrompt,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Chapter 2: Earliest song recorded in the calendar year.
class WrappedFirstSongChapter extends StatelessWidget {
  const WrappedFirstSongChapter({
    super.key,
    required this.firstSong,
    required this.year,
    required this.accent,
    required this.instantReveal,
    required this.onPlaySong,
  });

  final WrappedFirstSong firstSong;
  final int year;
  final Color accent;
  final bool instantReveal;
  final ValueChanged<SongModel> onPlaySong;

  @override
  Widget build(BuildContext context) {
    final reduce = instantReveal || MediaQuery.disableAnimationsOf(context);
    return WrappedCadenceStage(
      instantReveal: reduce,
      delay: const Duration(milliseconds: 1200),
      teaser: (context) => Padding(
        padding: const EdgeInsets.fromLTRB(26, 20, 26, 90),
        child: Center(
          child: WrappedKineticEntry(
            instant: reduce,
            delayMs: 30,
            offsetY: 22,
            durationMs: 480,
            child: Text(
              'Every year opens\nwith one track.',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: accent,
                fontSize: 32,
                height: 1.12,
                fontWeight: FontWeight.w900,
                letterSpacing: -1.2,
              ),
            ),
          ),
        ),
      ),
      reveal: (context) => _FirstSongReveal(
        firstSong: firstSong,
        year: year,
        accent: accent,
        reduce: reduce,
        onPlay: () => onPlaySong(firstSong.song),
      ),
    );
  }
}

class _FirstSongReveal extends StatelessWidget {
  const _FirstSongReveal({
    required this.firstSong,
    required this.year,
    required this.accent,
    required this.reduce,
    required this.onPlay,
  });

  final WrappedFirstSong firstSong;
  final int year;
  final Color accent;
  final bool reduce;
  final VoidCallback onPlay;

  @override
  Widget build(BuildContext context) {
    final dt = firstSong.playedAt;
    final m = HabitWords.months[dt.month - 1];
    final hh = dt.hour.toString().padLeft(2, '0');
    final mm = dt.minute.toString().padLeft(2, '0');
    final note = dt.hour < 5
        ? 'An early-hour opener. It set the tone.'
        : 'And you kept listening for the rest of $year.';

    return WrappedCenteredScroll(
      padding: const EdgeInsets.fromLTRB(24, 16, 24, 92),
      reservedVertical: 108,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          WrappedKineticEntry(
            instant: reduce,
            delayMs: 20,
            offsetY: 16,
            durationMs: 420,
            child: Text(
              'Your first song of $year',
              style: TextStyle(
                color: accent.withOpacity(0.88),
                fontSize: 14,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          const SizedBox(height: 6),
          WrappedKineticEntry(
            instant: reduce,
            delayMs: 70,
            offsetY: 18,
            durationMs: 460,
            child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                Text(
                  '$m ${dt.day}',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 30,
                    height: 1.05,
                    fontWeight: FontWeight.w900,
                    letterSpacing: -1.0,
                  ),
                ),
                const SizedBox(width: 10),
                WrappedOdometerText(
                  '$hh:$mm',
                  instant: reduce,
                  style: TextStyle(
                    color: accent,
                    fontSize: 26,
                    height: 1.1,
                    fontWeight: FontWeight.w900,
                    letterSpacing: -0.9,
                  ),
                ),
              ],
            ),
            ),
          ),
          const SizedBox(height: 22),
          Stack(
            alignment: Alignment.center,
            clipBehavior: Clip.none,
            children: [
              IgnorePointer(
                child: SizedBox(
                  width: 280,
                  height: 240,
                  child: CustomPaint(
                    painter: WrappedThermalAuraPainter(
                      accent: accent,
                      phase: 0.9,
                    ),
                  ),
                ),
              ),
              GestureDetector(
                onTap: onPlay,
                child: SizedBox(
                  width: 214,
                  height: 214,
                  child: KuroImage(
                    firstSong.song.thumbnailUrl,
                    width: 214,
                    height: 214,
                    fallback: WrappedCoverFallback(
                      title: firstSong.song.title,
                      accent: accent,
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 20),
          WrappedKineticEntry(
            delayMs: 120,
            child: Text(
              firstSong.song.title,
              textAlign: TextAlign.center,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 24,
                height: 1.12,
                fontWeight: FontWeight.w900,
                letterSpacing: -0.8,
              ),
            ),
          ),
          const SizedBox(height: 4),
          WrappedKineticEntry(
            delayMs: 180,
            child: Text(
              firstSong.song.artist,
              textAlign: TextAlign.center,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: accent,
                fontSize: 15.5,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          const SizedBox(height: 14),
          WrappedKineticEntry(
            delayMs: 260,
            child: Text(
              note,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: Colors.white.withOpacity(0.72),
                fontSize: 13.5,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Chapter 3: Tiered minutes odometer paired with a Jan–Dec contour skyline
/// and unboxed 2x2 fact columns.
class WrappedMinutesChapter extends StatelessWidget {
  const WrappedMinutesChapter({
    super.key,
    required this.summary,
    required this.accent,
    required this.instantReveal,
  });

  final YearWrappedSummary summary;
  final Color accent;
  final bool instantReveal;

  @override
  Widget build(BuildContext context) {
    final reduce = instantReveal || MediaQuery.disableAnimationsOf(context);
    return WrappedCadenceStage(
      instantReveal: reduce,
      delay: const Duration(milliseconds: 1200),
      teaser: (context) => Padding(
        padding: const EdgeInsets.fromLTRB(26, 20, 26, 90),
        child: Center(
          child: WrappedKineticEntry(
            instant: reduce,
            delayMs: 30,
            offsetY: 22,
            durationMs: 480,
            child: Text(
              'You kept the speakers warm.\nLet’s count.',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: accent,
                fontSize: 32,
                height: 1.12,
                fontWeight: FontWeight.w900,
                letterSpacing: -1.2,
              ),
            ),
          ),
        ),
      ),
      reveal: (context) => _MinutesReveal(
        summary: summary,
        accent: accent,
        reduce: reduce,
      ),
    );
  }
}

class _MinutesReveal extends StatelessWidget {
  const _MinutesReveal({
    required this.summary,
    required this.accent,
    required this.reduce,
  });

  final YearWrappedSummary summary;
  final Color accent;
  final bool reduce;

  @override
  Widget build(BuildContext context) {
    final busiestMonth = summary.busiestMonth;
    return WrappedCenteredScroll(
      padding: const EdgeInsets.fromLTRB(24, 14, 24, 92),
      reservedVertical: 106,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          TweenAnimationBuilder<int>(
            tween: IntTween(
              begin: reduce ? summary.minutes : 0,
              end: summary.minutes,
            ),
            duration:
                reduce ? Duration.zero : const Duration(milliseconds: 1500),
            curve: const Cubic(0.45, 0.0, 0.2, 1.0),
            builder: (context, value, _) {
              final tier = WrappedTier.forMinutes(value);
              return Column(
                children: [
                  AnimatedSwitcher(
                    duration: const Duration(milliseconds: 200),
                    child: Text(
                      tier.label,
                      key: ValueKey(tier),
                      style: TextStyle(
                        color: tier.color,
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      '${formatWrappedCount(value)} min',
                      key: const ValueKey('wrapped_total_minutes'),
                      style: TextStyle(
                        color: tier.color,
                        fontSize: 58,
                        height: 0.96,
                        fontWeight: FontWeight.w900,
                        letterSpacing: -2.4,
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
          const SizedBox(height: 8),
          WrappedKineticEntry(
            instant: reduce,
            delayMs: 120,
            offsetY: 20,
            durationMs: 500,
            child: Text(
              busiestMonth != null
                  ? '${HabitWords.months[busiestMonth.month.month - 1]} ran loudest at ${formatWrappedCount(busiestMonth.minutes)} min.'
                  : 'That is ${listenTimeText(summary.minutes * 60)} across the year.',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: Colors.white.withOpacity(0.84),
                fontSize: 14.5,
                height: 1.4,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
          const SizedBox(height: 22),
          WrappedKineticEntry(
            instant: reduce,
            delayMs: 180,
            offsetY: 22,
            durationMs: 520,
            child: _YearContourMap(months: summary.months, accent: accent),
          ),
          const SizedBox(height: 22),
          WrappedKineticEntry(
            instant: reduce,
            delayMs: 250,
            offsetY: 22,
            durationMs: 520,
            child: WrappedFactGrid(
              ink: accent,
              facts: [
                (label: 'Total time', value: listenTimeText(summary.minutes * 60)),
                (label: 'Active days', value: '${summary.activeDays} days'),
                (
                  label: 'Longest streak',
                  value: summary.longestStreak > 0
                      ? '${summary.longestStreak} days'
                      : '—',
                ),
                if (summary.busiestDay != null)
                  (
                    label: 'Loudest day',
                    value:
                        '${HabitWords.months[summary.busiestDay!.month - 1].substring(0, 3)} ${summary.busiestDay!.day} · ${HabitWords.minutes(summary.busiestDayMinutes)}',
                  )
                else
                  (label: 'Total plays', value: formatWrappedCount(summary.plays)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _YearContourMap extends StatelessWidget {
  const _YearContourMap({required this.months, required this.accent});

  final List<MonthMinutes> months;
  final Color accent;

  static const _letters = [
    'J', 'F', 'M', 'A', 'M', 'J', 'J', 'A', 'S', 'O', 'N', 'D', //
  ];

  @override
  Widget build(BuildContext context) {
    final peak = months.fold<int>(0, (a, m) => m.minutes > a ? m.minutes : a);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          height: 112,
          width: double.infinity,
          child: CustomPaint(
            painter: _StratifiedContourPainter(
              values: [for (final m in months) m.minutes.toDouble()],
              accent: accent,
            ),
          ),
        ),
        const SizedBox(height: 6),
        Row(
          children: [
            for (final m in months)
              Expanded(
                child: Text(
                  _letters[m.month.month - 1],
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: m.minutes == peak && peak > 0
                        ? FontWeight.w900
                        : FontWeight.w600,
                    color: m.minutes == peak && peak > 0
                        ? accent
                        : Colors.white54,
                  ),
                ),
              ),
          ],
        ),
      ],
    );
  }
}

/// Shared 4-stratum smoothed topographic contour painter used by both the
/// annual month skyline and the 24-hour thermal horizon.
class _StratifiedContourPainter extends CustomPainter {
  const _StratifiedContourPainter({
    required this.values,
    required this.accent,
    this.activeFraction,
    this.samples = 48,
  });

  final List<double> values;
  final Color accent;
  final double? activeFraction;
  final int samples;

  double _sampleNorm(double t, double peak) {
    if (values.isEmpty || peak <= 0) return 0.14;
    if (values.length == 1) return 0.6;
    final scaled = t.clamp(0.0, 1.0) * (values.length - 1);
    final i0 = scaled.floor().clamp(0, values.length - 1);
    final i1 = (i0 + 1).clamp(0, values.length - 1);
    final f = scaled - i0;
    final smoothF = f * f * (3 - 2 * f);
    final a = math.sqrt((values[i0] / peak).clamp(0.0, 1.0));
    final b = math.sqrt((values[i1] / peak).clamp(0.0, 1.0));
    return (0.12 + 0.88 * (a + (b - a) * smoothF)).clamp(0.10, 1.0);
  }

  @override
  void paint(Canvas canvas, Size size) {
    final peak = values.fold<double>(0.0, (a, v) => v > a ? v : a);
    const bands = [1.0, 0.78, 0.56, 0.34];
    final bandColors = [
      accent.withOpacity(0.14),
      accent.withOpacity(0.24),
      accent.withOpacity(0.42),
      accent.withOpacity(0.85),
    ];

    for (var b = 0; b < bands.length; b++) {
      final path = Path()..moveTo(0, size.height);
      for (var s = 0; s <= samples; s++) {
        final t = s / samples;
        final val = _sampleNorm(t, peak) * bands[b];
        final y = size.height - val * (size.height - 10);
        path.lineTo(t * size.width, y);
      }
      path
        ..lineTo(size.width, size.height)
        ..close();
      canvas.drawPath(path, Paint()..color = bandColors[b]);
    }

    if (activeFraction != null) {
      final t = activeFraction!.clamp(0.0, 1.0);
      final x = t * size.width;
      final crestY = size.height - _sampleNorm(t, peak) * (size.height - 10);
      canvas.drawLine(
        Offset(x, 0),
        Offset(x, size.height),
        Paint()
          ..color = Colors.white.withOpacity(0.62)
          ..strokeWidth = 0.9,
      );
      canvas.drawCircle(
        Offset(x, crestY),
        4.2,
        Paint()..color = Colors.white,
      );
      canvas.drawCircle(
        Offset(x, crestY),
        7.5,
        Paint()..color = accent.withOpacity(0.36),
      );
    }
  }

  @override
  bool shouldRepaint(_StratifiedContourPainter old) =>
      old.values != values ||
      old.accent != accent ||
      old.activeFraction != activeFraction;
}

/// Chapter 4: Your loudest months — unboxed interactive Jan–Dec bars
/// spotlighting each month's #1 track, loudest day, and longest streak.
class WrappedPeakTimelineChapter extends StatefulWidget {
  const WrappedPeakTimelineChapter({
    super.key,
    required this.summary,
    required this.accent,
    required this.instantReveal,
    required this.onPreviewSong,
    this.initialMonth,
    this.onSelectedMonthChanged,
  });

  final YearWrappedSummary summary;
  final Color accent;
  final bool instantReveal;
  final ValueChanged<SongModel> onPreviewSong;
  final int? initialMonth;
  final ValueChanged<int>? onSelectedMonthChanged;

  @override
  State<WrappedPeakTimelineChapter> createState() =>
      _WrappedPeakTimelineChapterState();
}

class _WrappedPeakTimelineChapterState
    extends State<WrappedPeakTimelineChapter> {
  late int _selectedMonth = _defaultMonth();

  static const _shortMonths = [
    'J', 'F', 'M', 'A', 'M', 'J', 'J', 'A', 'S', 'O', 'N', 'D', //
  ];

  int _defaultMonth() {
    final preferred = widget.initialMonth;
    if (preferred != null && _peakForMonth(preferred) != null) {
      return preferred;
    }
    if (widget.summary.peakMonths.isNotEmpty) {
      return widget.summary.peakMonths.first.month.month;
    }
    final busiest = widget.summary.busiestMonth;
    if (busiest != null) return busiest.month.month;
    return 1;
  }

  @override
  void didUpdateWidget(WrappedPeakTimelineChapter oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.summary.year != widget.summary.year ||
        oldWidget.initialMonth != widget.initialMonth) {
      _selectedMonth = _defaultMonth();
    }
  }

  MonthMinutes? _monthData(int month) {
    for (final m in widget.summary.months) {
      if (m.month.month == month) return m;
    }
    return null;
  }

  WrappedPeakMonth? _peakForMonth(int month) {
    for (final p in widget.summary.peakMonths) {
      if (p.month.month == month) return p;
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.summary;
    final maxMin = s.months.fold<int>(0, (a, m) => m.minutes > a ? m.minutes : a);
    final selectedPeak = _peakForMonth(_selectedMonth);
    final selectedMinutes =
        _monthData(_selectedMonth)?.minutes ?? selectedPeak?.minutes ?? 0;
    final monthName = HabitWords.months[_selectedMonth - 1];
    final peakMonth = s.busiestMonth;

    return WrappedCenteredScroll(
      key: const ValueKey('wrapped_peak_timeline'),
      padding: const EdgeInsets.fromLTRB(24, 14, 24, 92),
      reservedVertical: 106,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          WrappedKineticEntry(
            instant: widget.instantReveal,
            delayMs: 30,
            offsetY: 22,
            durationMs: 480,
            child: Text(
              'Your loudest months',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: Colors.white,
                fontSize: 30,
                height: 1.06,
                fontWeight: FontWeight.w900,
                letterSpacing: -1.1,
                shadows: WrappedChapterPalette.headerShadows,
              ),
            ),
          ),
          const SizedBox(height: 6),
          WrappedKineticEntry(
            instant: widget.instantReveal,
            delayMs: 85,
            offsetY: 18,
            durationMs: 460,
            child: Text(
              selectedMinutes > 0
                  ? '$monthName total · ${formatWrappedCount(selectedMinutes)} min'
                  : 'Tap any month below',
              style: TextStyle(
                color: widget.accent,
                fontSize: 14,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          const SizedBox(height: 18),
          WrappedKineticEntry(
            instant: widget.instantReveal,
            delayMs: 140,
            offsetY: 22,
            durationMs: 500,
            child: SizedBox(
              height: 114,
              child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                for (var mo = 1; mo <= 12; mo++)
                  () {
                    final mins =
                        _monthData(mo)?.minutes ??
                        _peakForMonth(mo)?.minutes ??
                        0;
                    final hasLeader = _peakForMonth(mo) != null;
                    final active = mo == _selectedMonth;
                    final frac = maxMin > 0
                        ? (mins / maxMin).clamp(0.10, 1.0)
                        : (hasLeader ? 0.55 : 0.12);
                    return Expanded(
                      child: Semantics(
                        button: true,
                        label: '${HabitWords.months[mo - 1]} $mins minutes',
                        child: GestureDetector(
                          key: ValueKey('wrapped_month_bar_$mo'),
                          behavior: HitTestBehavior.opaque,
                          onTap: () {
                            KuroHaptics.tick();
                            setState(() => _selectedMonth = mo);
                            final leader = _peakForMonth(mo);
                            if (leader != null) {
                              widget.onSelectedMonthChanged?.call(mo);
                              widget.onPreviewSong(leader.topSong);
                            }
                          },
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.end,
                            children: [
                              Expanded(
                                child: Align(
                                  alignment: Alignment.bottomCenter,
                                  child: AnimatedContainer(
                                    duration: widget.instantReveal
                                        ? Duration.zero
                                        : const Duration(milliseconds: 220),
                                    width: active ? 13 : 9,
                                    height: 82 * frac,
                                    color: active
                                        ? widget.accent
                                        : (mins > 0 || hasLeader
                                              ? widget.accent.withOpacity(0.36)
                                              : Colors.white12),
                                  ),
                                ),
                              ),
                              const SizedBox(height: 6),
                              FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Text(
                                  _shortMonths[mo - 1],
                                  style: TextStyle(
                                    color: active
                                        ? widget.accent
                                        : Colors.white54,
                                    fontSize: 10.5,
                                    fontWeight: active
                                        ? FontWeight.w900
                                        : FontWeight.w600,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    );
                  }(),
              ],
            ),
            ),
          ),
          const SizedBox(height: 18),
          WrappedHairlineRule(color: widget.accent.withOpacity(0.24)),
          const SizedBox(height: 14),
          WrappedKineticEntry(
            instant: widget.instantReveal,
            delayMs: 210,
            offsetY: 20,
            durationMs: 480,
            child: selectedPeak != null
                ? GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () {
                      KuroHaptics.tick();
                      widget.onPreviewSong(selectedPeak.topSong);
                    },
                    child: Row(
                      children: [
                        Stack(
                          alignment: Alignment.center,
                          clipBehavior: Clip.none,
                          children: [
                            IgnorePointer(
                              child: SizedBox(
                                width: 92,
                                height: 92,
                                child: CustomPaint(
                                  painter: WrappedThermalAuraPainter(
                                    accent: widget.accent,
                                    phase: _selectedMonth * 0.45,
                                  ),
                                ),
                              ),
                            ),
                            SizedBox(
                              width: 72,
                              height: 72,
                              child: KuroImage(
                                selectedPeak.topSong.thumbnailUrl,
                                width: 72,
                                height: 72,
                                fallback: WrappedCoverFallback(
                                  title: selectedPeak.topSong.title,
                                  accent: widget.accent,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '$monthName #1',
                                style: TextStyle(
                                  color: widget.accent.withOpacity(0.86),
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                selectedPeak.topSong.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 18,
                                  fontWeight: FontWeight.w900,
                                  letterSpacing: -0.4,
                                ),
                              ),
                              Text(
                                selectedPeak.songMinutes > 0
                                    ? '${selectedPeak.topSong.artist} · ${selectedPeak.plays} plays (~${formatWrappedCount(selectedPeak.songMinutes)} min)'
                                    : '${selectedPeak.topSong.artist} · ${selectedPeak.plays} plays',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: Colors.white.withOpacity(0.72),
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  )
                : Text(
                    selectedMinutes > 0
                        ? '${formatWrappedCount(selectedMinutes)} min listened in $monthName.'
                        : 'No tracks logged in $monthName — tap a highlighted bar.',
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      color: Colors.white70,
                      fontSize: 13.5,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
          ),
          const SizedBox(height: 16),
          WrappedHairlineRule(color: widget.accent.withOpacity(0.24)),
          const SizedBox(height: 12),
          WrappedKineticEntry(
            instant: widget.instantReveal,
            delayMs: 260,
            offsetY: 16,
            durationMs: 440,
            child: Text(
              peakMonth != null
                  ? 'Peak month: ${HabitWords.months[peakMonth.month.month - 1]} (${formatWrappedCount(peakMonth.minutes)} min) · Tap any bar to switch soundtracks'
                  : 'Tap any highlighted bar to preview that month’s #1 track.',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: Colors.white.withOpacity(0.68),
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Chapter 4: Topographic Day-to-Night Horizon — interactive 24-hour strata
/// showing when listening peaked across the day and weekday/weekend rhythm.
class WrappedRhythmChapter extends StatefulWidget {
  const WrappedRhythmChapter({
    super.key,
    required this.summary,
    required this.accent,
    required this.instantReveal,
  });

  final YearWrappedSummary summary;
  final Color accent;
  final bool instantReveal;

  @override
  State<WrappedRhythmChapter> createState() => _WrappedRhythmChapterState();
}

class _WrappedRhythmChapterState extends State<WrappedRhythmChapter> {
  static const _weekdays = [
    'Monday',
    'Tuesday',
    'Wednesday',
    'Thursday',
    'Friday',
    'Saturday',
    'Sunday',
  ];

  int? _scrubHour;

  int _peakHour() {
    if (widget.summary.busiestHour != null) return widget.summary.busiestHour!;
    final hm = widget.summary.hourMinutes;
    var best = 0;
    for (var i = 1; i < hm.length; i++) {
      if (hm[i] > hm[best]) best = i;
    }
    return best;
  }

  Color _thermalColorForHour(int hour) {
    if (hour < 5 || hour >= 21) {
      return Color.lerp(widget.accent, const Color(0xFF818CF8), 0.35)!;
    }
    if (hour < 11) {
      return Color.lerp(widget.accent, const Color(0xFFF59E0B), 0.45)!;
    }
    if (hour < 17) {
      return Color.lerp(widget.accent, const Color(0xFF38BDF8), 0.35)!;
    }
    return Color.lerp(widget.accent, const Color(0xFFF43F5E), 0.35)!;
  }

  String _windowSummary(YearWrappedSummary s) {
    final total = s.partMinutes.fold<int>(0, (a, b) => a + b);
    if (total <= 0) return s.dominantDayPartLabel;
    final domMinutes = switch (s.dominantDayPartIndex) {
      1 => s.partMinutes[1],
      2 => s.partMinutes[2],
      _ => s.partMinutes[0] + s.partMinutes[3],
    };
    final pct = ((domMinutes / total) * 100).round();
    return '${s.dominantDayPartLabel} · $pct%';
  }

  String _weeklyPaceSummary(YearWrappedSummary s) {
    final dayIdx = s.busiestWeekday;
    final boost = s.weekendBoostRatio;
    final dayWord = dayIdx != null ? '${_weekdays[dayIdx]}s loudest' : null;
    String? ratioWord;
    if (boost != null) {
      if (boost >= 1.15) {
        ratioWord = 'Weekends ${boost.toStringAsFixed(1)}× louder';
      } else if (boost <= 0.85) {
        final wkRatio = (1 / boost).toStringAsFixed(1);
        ratioWord = 'Weekdays $wkRatio× louder';
      } else {
        ratioWord = 'Balanced week';
      }
    }
    return [?dayWord, ?ratioWord].join(' · ');
  }

  void _updateScrub(double localX, double width) {
    if (width <= 0) return;
    final frac = (localX / width).clamp(0.0, 1.0);
    final hour = (frac * 23).round().clamp(0, 23);
    if (_scrubHour != hour) {
      KuroHaptics.tick();
      setState(() => _scrubHour = hour);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.summary;
    final hm = s.hourMinutes.length == 24
        ? s.hourMinutes
        : List<int>.filled(24, 0);
    final peakHour = _peakHour();
    final activeHour = _scrubHour ?? peakHour;
    final activeMins = hm[activeHour];
    final horizonInk = _thermalColorForHour(activeHour);
    final instant = widget.instantReveal;
    final weeklyPace = _weeklyPaceSummary(s);
    final ruleColor = widget.accent.withValues(alpha: 0.34);

    return WrappedCenteredScroll(
      key: const ValueKey('wrapped_rhythm_chapter'),
      padding: const EdgeInsets.fromLTRB(24, 14, 24, 92),
      reservedVertical: 106,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          WrappedKineticEntry(
            instant: instant,
            delayMs: 30,
            offsetY: 18,
            durationMs: 460,
            child: Text(
              'Your day in sound',
              textAlign: TextAlign.center,
              style: WrappedTypography.editorialTitle(
                widget.accent,
                fontSize: 22.5,
              ),
            ),
          ),
          const SizedBox(height: 14),
          WrappedKineticEntry(
            instant: instant,
            delayMs: 85,
            offsetY: 22,
            durationMs: 500,
            child: Column(
              children: [
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: WrappedOdometerText(
                    HabitWords.hour(activeHour),
                    key: const ValueKey('wrapped_rhythm_hour'),
                    instant: instant || _scrubHour != null,
                    style: WrappedTypography.heroStatement(
                      Colors.white,
                      fontSize: 54,
                    ),
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  _scrubHour != null
                      ? '$activeMins min logged at ${HabitWords.hour(activeHour)}'
                      : (activeMins > 0
                            ? 'Your peak hour · $activeMins min logged'
                            : 'Most active around ${HabitWords.hour(activeHour)}'),
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: horizonInk,
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 22),
          WrappedKineticEntry(
            instant: instant,
            delayMs: 145,
            offsetY: 20,
            durationMs: 500,
            child: LayoutBuilder(
              builder: (context, box) => GestureDetector(
                key: const ValueKey('wrapped_rhythm_horizon'),
                behavior: HitTestBehavior.opaque,
                onTapDown: (d) =>
                    _updateScrub(d.localPosition.dx, box.maxWidth),
                onHorizontalDragStart: (d) =>
                    _updateScrub(d.localPosition.dx, box.maxWidth),
                onHorizontalDragUpdate: (d) =>
                    _updateScrub(d.localPosition.dx, box.maxWidth),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SizedBox(
                      height: 118,
                      width: double.infinity,
                      child: CustomPaint(
                        painter: _StratifiedContourPainter(
                          values: [for (final m in hm) m.toDouble()],
                          accent: horizonInk,
                          activeFraction: activeHour / 23.0,
                          samples: 64,
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        for (final label in const [
                          '12a',
                          '6a',
                          '12p',
                          '6p',
                          '12a',
                        ])
                          Text(
                            label,
                            style: TextStyle(
                              color: Colors.white.withValues(alpha: 0.54),
                              fontSize: 10.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: 20),
          WrappedHairlineRule(color: ruleColor, thickness: 0.75),
          WrappedKineticEntry(
            instant: instant,
            delayMs: 210,
            offsetY: 16,
            durationMs: 440,
            child: _RhythmLedgerRow(
              label: 'PEAK WINDOW',
              value: _windowSummary(s),
              accent: widget.accent,
            ),
          ),
          if (weeklyPace.isNotEmpty) ...[
            WrappedHairlineRule(color: ruleColor, thickness: 0.75),
            WrappedKineticEntry(
              instant: instant,
              delayMs: 260,
              offsetY: 16,
              durationMs: 440,
              child: _RhythmLedgerRow(
                label: 'WEEKLY PACE',
                value: weeklyPace,
                accent: widget.accent,
              ),
            ),
          ],
          WrappedHairlineRule(color: ruleColor, thickness: 0.75),
        ],
      ),
    );
  }
}

class _RhythmLedgerRow extends StatelessWidget {
  const _RhythmLedgerRow({
    required this.label,
    required this.value,
    required this.accent,
  });

  final String label;
  final String value;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Row(
        children: [
          Text(
            label,
            style: WrappedTypography.display(
              TextStyle(
                color: accent.withValues(alpha: 0.90),
                fontSize: 11,
                fontWeight: FontWeight.w700,
                letterSpacing: 1.0,
              ),
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Text(
              value,
              textAlign: TextAlign.end,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: WrappedTypography.display(
                const TextStyle(
                  color: Colors.white,
                  fontSize: 14.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
