import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../models/year_wrapped.dart';
import '../../providers/library_provider.dart';
import '../../services/wrapped_artist_resolver.dart';
import '../../theme/app_theme.dart';
import '../../theme/kuro_colors.dart';
import '../../utils/haptics.dart';
import '../profile/wrapped_stage.dart';
import '../profile/wrapped_story_screen.dart';
import '../widgets/bouncing_widget.dart';

/// Full-bleed contour-arc hero container rendered in the middle of Home during
/// the active Wrapped drop window (Dec 1 – Jan 7). Automatically hides once the
/// season ends while remaining available on Profile.
class WrappedBanner extends StatefulWidget {
  const WrappedBanner({
    super.key,
    this.resolver,
    this.clock,
    this.animate = true,
  });

  final WrappedArtistResolver? resolver;
  final DateTime Function()? clock;
  final bool animate;

  @override
  State<WrappedBanner> createState() => _WrappedBannerState();
}

class _WrappedBannerState extends State<WrappedBanner>
    with SingleTickerProviderStateMixin {
  late final AnimationController _motion = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 12),
  )..value = 0.25;

  final GlobalKey _cardKey = GlobalKey();
  bool _visible = false;

  @override
  void initState() {
    super.initState();
    unawaited(WrappedShaderStage.warmUp());
  }

  void _syncMotion(bool isVisible) {
    _visible = isVisible;
    if (!mounted) return;
    final disable =
        !widget.animate ||
        (MediaQuery.maybeDisableAnimationsOf(context) ?? false);
    if (isVisible && !disable) {
      if (!_motion.isAnimating) _motion.repeat();
    } else if (_motion.isAnimating) {
      _motion.stop();
    }
  }

  @override
  void didUpdateWidget(WrappedBanner oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.animate != widget.animate) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _syncMotion(_visible);
      });
    }
  }

  @override
  void dispose() {
    _motion.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final library = context.watch<LibraryProvider>();
    final now = (widget.clock ?? DateTime.now)();
    final targetYear = WrappedSchedule.targetYear(now);
    final wrapped = library.wrappedForYear(targetYear);
    final isVisible = WrappedSchedule.isHomeVisible(now: now, summary: wrapped);
    final isRouteCurrent = ModalRoute.of(context)?.isCurrent ?? true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _syncMotion(isVisible && isRouteCurrent);
    });
    if (!isVisible) {
      return const SizedBox.shrink();
    }

    final kuro = context.kuro;
    final title = wrapped.isRolling
        ? 'Your Year Wrapped'
        : 'Your ${wrapped.year} Wrapped';

    return Padding(
      key: const ValueKey('home_wrapped_banner'),
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 28),
      child: Theme(
        data: AppTheme.darkTheme.copyWith(
          colorScheme: AppTheme.darkTheme.colorScheme.copyWith(
            primary: kuro.accent,
          ),
        ),
        child: BouncingWidget(
          onTap: () {
            KuroHaptics.tick();
            Navigator.of(context).push(
              WrappedStoryScreen.route(
                initialYear: wrapped.year,
                resolver: widget.resolver,
                sourceRect: WrappedStoryScreen.rectForContext(
                  _cardKey.currentContext,
                ),
              ),
            );
          },
          scaleFactor: 0.985,
          child: AnimatedBuilder(
            animation: _motion,
            builder: (context, inner) {
              final pulse =
                  0.5 + 0.5 * math.sin(_motion.value * math.pi * 2);
              return DecoratedBox(
                key: const ValueKey('home_wrapped_banner_glow'),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(18),
                  boxShadow: [
                    BoxShadow(
                      color: const Color(0xFF34D399).withOpacity(
                        0.22 + 0.14 * pulse,
                      ),
                      blurRadius: 24 + 8 * pulse,
                      spreadRadius: -2,
                      offset: const Offset(-4, -2),
                    ),
                    BoxShadow(
                      color: const Color(0xFF6366F1).withOpacity(
                        0.24 + 0.14 * (1 - pulse),
                      ),
                      blurRadius: 30 + 6 * pulse,
                      spreadRadius: -2,
                      offset: const Offset(4, 8),
                    ),
                    BoxShadow(
                      color: const Color(0xFF38BDF8).withOpacity(
                        0.16 + 0.10 * pulse,
                      ),
                      blurRadius: 36,
                      spreadRadius: 0,
                    ),
                  ],
                ),
                child: inner,
              );
            },
            child: ClipRRect(
              key: _cardKey,
              borderRadius: BorderRadius.circular(18),
              child: Stack(
                children: [
                  Positioned.fill(
                    child: WrappedShaderStage(
                      palette: WrappedChapterPalette.homeHero,
                      phaseIndex: 0,
                      motion: _motion,
                    ),
                  ),
                  Positioned.fill(
                    child: AnimatedBuilder(
                      animation: _motion,
                      builder: (context, _) => CustomPaint(
                        painter: WrappedHomeContourPainter(
                          colorA: WrappedChapterPalette.homeHero.colorA,
                          colorB: WrappedChapterPalette.homeHero.colorB,
                          colorC: WrappedChapterPalette.homeHero.colorC,
                          phase: _motion.value,
                        ),
                      ),
                    ),
                  ),
                  Positioned.fill(
                    child: IgnorePointer(
                      child: AnimatedBuilder(
                        animation: _motion,
                        builder: (context, _) => CustomPaint(
                          painter: WrappedGlowBorderPainter(
                            phase: _motion.value,
                            radius: 18,
                            strokeWidth: 1.6,
                            colors: const [
                              Color(0xFF34D399),
                              Color(0xFF38BDF8),
                              Color(0xFF6366F1),
                              Color(0xFFA3E635),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                  SizedBox(
                    width: double.infinity,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 24,
                        vertical: 32,
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            title,
                            textAlign: TextAlign.center,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: Color(0xFFC4D1FF),
                              fontSize: 25,
                              height: 1.08,
                              fontWeight: FontWeight.w900,
                              letterSpacing: -0.9,
                            ),
                          ),
                          const SizedBox(height: 8),
                          const Text(
                            'Dive into your year in listening.',
                            textAlign: TextAlign.center,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: Colors.white70,
                              fontSize: 14.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 22),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 26,
                              vertical: 11,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: const Text(
                              'Let\'s go',
                              style: TextStyle(
                                color: Color(0xFF0A0B0E),
                                fontSize: 14.5,
                                fontWeight: FontWeight.w900,
                                letterSpacing: -0.2,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
