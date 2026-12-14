import '../widgets/kuro_loader.dart';
import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../models/song_model.dart';
import '../../providers/library_provider.dart';
import '../../providers/player_provider.dart';
import '../../providers/settings_provider.dart';
import '../../theme/kuro_colors.dart';
import '../../theme/kuro_motion.dart';
import '../../utils/haptics.dart';
import '../player/player_launch.dart';
import '../widgets/mini_swipe.dart';
import '../glass/liquid_mode.dart';
import '../glass/liquid_surface.dart';
import '../widgets/bouncing_widget.dart';
import '../widgets/named_button.dart';
import '../widgets/kuro_glass_surface.dart';
import 'dock_geometry.dart';

/// One tab of the dock.
class DockTab {
  const DockTab({
    required this.icon,
    required this.outline,
    required this.label,
  });

  final IconData icon;
  final IconData outline;
  final String label;
}

/// The bottom navigation: a mini player capsule above a tab capsule. As [fold]
/// goes from 0 to 1 the tab capsule shrinks to a circle at the left (showing the
/// current tab) and the mini player slides over and drops into the same row.
/// Tapping the circle calls [onUnfold].
///
/// Both capsules share one blur, drawn behind them through the union of their
/// shapes; the capsules themselves are flat frosted fills.
class KuroDock extends StatelessWidget {
  const KuroDock({
    super.key,
    required this.currentIndex,
    required this.onTabSelected,
    required this.fold,
    required this.onUnfold,
    this.tabs = defaultTabs,
  });

  final int currentIndex;
  final ValueChanged<int> onTabSelected;

  /// 0 open, 1 folded.
  final Animation<double> fold;
  final VoidCallback onUnfold;
  final List<DockTab> tabs;

  static const defaultTabs = <DockTab>[
    DockTab(
      icon: Icons.home_rounded,
      outline: Icons.home_outlined,
      label: 'Home',
    ),
    DockTab(
      icon: Icons.search_rounded,
      outline: Icons.search_outlined,
      label: 'Search',
    ),
    DockTab(
      icon: Icons.library_music_rounded,
      outline: Icons.library_music_outlined,
      label: 'Library',
    ),
    DockTab(
      icon: Icons.tune_rounded,
      outline: Icons.tune_outlined,
      label: 'Settings',
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final settings = Provider.of<SettingsProvider?>(context);
    final tabHeight = settings?.dockSize == 'compact'
        ? 58.0
        : settings?.dockSize == 'spacious'
        ? 76.0
        : 66.0;
    final miniHeight = settings?.miniPlayerSize == 'compact' ? 56.0 : 60.0;
    final song = context.select<PlayerProvider, SongModel?>(
      (p) => p.currentSong,
    );
    final width = MediaQuery.sizeOf(context).width;
    // Real liquid glass bends and blurs what is behind it by itself, so the one
    // shared blur is dropped: the dock is see-through, not frosted.
    final liquid = LiquidGlassMode.of(context);

    return RepaintBoundary(
      child: AnimatedBuilder(
        animation: fold,
        builder: (context, _) {
          final p = fold.value;
          final layout = DockGeometry.compute(
            width: width,
            fold: p,
            tabHeight: tabHeight,
            miniHeight: miniHeight,
            hasMini: song != null,
          );
          return SizedBox(
            width: width,
            height: layout.height,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                // The one shared blur, only where a capsule is.
                if (!liquid)
                  Positioned.fill(
                    child: ClipPath(
                      clipper: _CapsuleUnionClipper(layout),
                      child: BackdropFilter(
                        filter: ImageFilter.blur(sigmaX: 22, sigmaY: 22),
                        child: const SizedBox.expand(),
                      ),
                    ),
                  ),
                if (layout.mini != null)
                  Positioned.fromRect(
                    rect: layout.mini!,
                    child: _MiniPlayerCapsule(rect: layout.mini!),
                  ),
                Positioned.fromRect(
                  rect: layout.tab,
                  child: _TabCapsule(
                    rect: layout.tab,
                    fold: p,
                    tabs: tabs,
                    currentIndex: currentIndex,
                    onTabSelected: onTabSelected,
                    onUnfold: onUnfold,
                    openWidth: DockGeometry.tabWidth(width),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

/// The union of both capsules' shapes, so a single blur covers exactly them.
class _CapsuleUnionClipper extends CustomClipper<Path> {
  _CapsuleUnionClipper(this.layout);

  final DockLayout layout;

  @override
  Path getClip(Size size) {
    var path = Path()
      ..addRRect(
        RRect.fromRectAndRadius(
          layout.tab,
          Radius.circular(layout.tab.shortestSide / 2),
        ),
      );
    final mini = layout.mini;
    if (mini != null) {
      final capsule = RRect.fromRectAndRadius(
        mini,
        Radius.circular(_miniRadius(mini)),
      );
      path = Path.combine(PathOperation.union, path, Path()..addRRect(capsule));
    }
    return path;
  }

  @override
  bool shouldReclip(_CapsuleUnionClipper oldClipper) =>
      oldClipper.layout.tab != layout.tab ||
      oldClipper.layout.mini != layout.mini;
}

/// How much the page is blurred behind the dock's capsules with liquid glass
/// on: just a little, so the page still shows through clearly.
const double _dockBlur = 3;

/// The glass colour of the dock's capsules with liquid glass on: the look's own
/// glass fill at a fraction of its strength, so the page shows through them.
Color _seeThrough(KuroColors kuro) => kuro.glassFill.withOpacity(
  kuro.glassFill.opacity * (kuro.isLight ? 0.3 : 0.25),
);

/// Corner radius of the mini player: a capsule, never rounder than 24.
double _miniRadius(Rect r) => r.height / 2 < 24 ? r.height / 2 : 24;

// ---------------------------------------------------------------------------
// Tab capsule
// ---------------------------------------------------------------------------

class _TabCapsule extends StatelessWidget {
  const _TabCapsule({
    required this.rect,
    required this.fold,
    required this.tabs,
    required this.currentIndex,
    required this.onTabSelected,
    required this.onUnfold,
    required this.openWidth,
  });

  final Rect rect;
  final double fold;
  final List<DockTab> tabs;
  final int currentIndex;
  final ValueChanged<int> onTabSelected;
  final VoidCallback onUnfold;
  final double openWidth;

  @override
  Widget build(BuildContext context) {
    final kuro = context.kuro;
    final folded = fold > 0.5;
    final openOpacity = (1 - fold * 2.4).clamp(0.0, 1.0);
    final circleOpacity = ((fold - 0.45) * 2.2).clamp(0.0, 1.0);
    final current = tabs[currentIndex.clamp(0, tabs.length - 1)];
    final itemWidth = openWidth / tabs.length;

    final liquid = LiquidGlassMode.of(context);
    return KuroGlassSurface(
      blurSigma: 0,
      borderRadius: rect.shortestSide / 2,
      liquidTint: _seeThrough(kuro),
      liquidBlur: _dockBlur,
      child: Stack(
        alignment: Alignment.center,
        children: [
          // Open: four tabs with a puck that slides to the chosen one.
          if (openOpacity > 0)
            Opacity(
              opacity: openOpacity,
              child: IgnorePointer(
                ignoring: folded,
                child: OverflowBox(
                  alignment: Alignment.centerLeft,
                  minWidth: openWidth,
                  maxWidth: openWidth,
                  child: SizedBox(
                    width: openWidth,
                    height: rect.height,
                    child: Stack(
                      children: [
                        if (liquid)
                          _LiquidPuck(
                            index: currentIndex,
                            itemWidth: itemWidth,
                            height: rect.height,
                          )
                        else
                          AnimatedPositioned(
                            duration: KuroMotion.slow,
                            curve: KuroMotion.settle,
                            left: currentIndex * itemWidth + 5,
                            top: 5,
                            width: itemWidth - 10,
                            height: rect.height - 10,
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                gradient: LinearGradient(
                                  begin: Alignment.topCenter,
                                  end: Alignment.bottomCenter,
                                  colors: [
                                    kuro.accent.withOpacity(
                                      kuro.isLight ? 0.24 : 0.30,
                                    ),
                                    kuro.accent.withOpacity(
                                      kuro.isLight ? 0.12 : 0.14,
                                    ),
                                  ],
                                ),
                                borderRadius: BorderRadius.circular(
                                  (rect.height - 10) / 2,
                                ),
                                border: Border.all(
                                  color: kuro.accent.withOpacity(0.35),
                                  width: 0.8,
                                ),
                              ),
                            ),
                          ),
                        Row(
                          children: [
                            for (var i = 0; i < tabs.length; i++)
                              SizedBox(
                                width: itemWidth,
                                child: _TabItem(
                                  tab: tabs[i],
                                  selected: i == currentIndex,
                                  onTap: () {
                                    if (i != currentIndex) KuroHaptics.tick();
                                    onTabSelected(i);
                                  },
                                ),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          // Folded: the current tab as a circle; a tap opens the dock again.
          if (circleOpacity > 0)
            Opacity(
              opacity: circleOpacity,
              child: Semantics(
                button: true,
                label: 'Open navigation, now on ${current.label}',
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: folded ? onUnfold : null,
                  child: SizedBox.expand(
                    child: Center(
                      child: Icon(current.icon, size: 28, color: kuro.accent),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// The chosen-tab marker with liquid glass on: a drop of glass that flows to
/// the new tab. Its front edge runs ahead and its back edge follows, so it
/// stretches as it travels and then settles back into a pill.
class _LiquidPuck extends StatefulWidget {
  const _LiquidPuck({
    required this.index,
    required this.itemWidth,
    required this.height,
  });

  final int index;
  final double itemWidth;
  final double height;

  @override
  State<_LiquidPuck> createState() => _LiquidPuckState();
}

class _LiquidPuckState extends State<_LiquidPuck>
    with SingleTickerProviderStateMixin {
  static const _inset = 5.0;

  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 560),
    value: 1,
  );

  late double _fromLeft = _leftOf(widget.index);
  late double _fromRight = _rightOf(widget.index);
  bool _toTheRight = true;

  double _leftOf(int i) => i * widget.itemWidth + _inset;
  double _rightOf(int i) => (i + 1) * widget.itemWidth - _inset;

  @override
  void didUpdateWidget(_LiquidPuck old) {
    super.didUpdateWidget(old);
    if (old.index == widget.index) return;
    // Start from where the drop is now, so a quick second tap flows on.
    final now = _edges(old.index);
    _fromLeft = now.$1;
    _fromRight = now.$2;
    _toTheRight = widget.index > old.index;
    if (MediaQuery.disableAnimationsOf(context)) {
      _controller.value = 1;
    } else {
      _controller.forward(from: 0);
    }
  }

  /// Left and right edge of the drop at the controller's current time.
  (double, double) _edges(int target) {
    final t = _controller.value;
    final lead = Curves.easeOutCubic.transform(
      const Interval(0, 0.78).transform(t),
    );
    final trail = Curves.easeInOutCubic.transform(
      const Interval(0.18, 1).transform(t),
    );
    final toLeft = _leftOf(target);
    final toRight = _rightOf(target);
    final left =
        _fromLeft + (toLeft - _fromLeft) * (_toTheRight ? trail : lead);
    final right =
        _fromRight + (toRight - _fromRight) * (_toTheRight ? lead : trail);
    return (left, right);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final kuro = context.kuro;
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) {
        final (left, right) = _edges(widget.index);
        // A touch thinner while it travels, as a drop is when it stretches.
        final squeeze = 2.2 * (1 - (2 * _controller.value - 1).abs());
        final top = _inset + squeeze;
        final height = widget.height - 2 * top;
        return Positioned(
          left: left,
          top: top,
          width: right - left,
          height: height,
          child: LiquidSurface(
            borderRadius: height / 2,
            tint: kuro.accent.withOpacity(kuro.isLight ? 0.2 : 0.16),
            thickness: 16,
            blur: 0,
            child: const SizedBox.expand(),
          ),
        );
      },
    );
  }
}

class _TabItem extends StatelessWidget {
  const _TabItem({
    required this.tab,
    required this.selected,
    required this.onTap,
  });

  final DockTab tab;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final kuro = context.kuro;
    final color = selected ? kuro.accent : kuro.inkSecondary;
    return Semantics(
      button: true,
      selected: selected,
      label: tab.label,
      child: ExcludeSemantics(
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              // The chosen tab's icon swells with a little spring when it is picked.
              TweenAnimationBuilder<double>(
                key: ValueKey(selected),
                tween: Tween<double>(
                  begin: selected ? 0.82 : 1.0,
                  end: selected ? 1.08 : 1.0,
                ),
                duration: KuroMotion.slow,
                curve: KuroMotion.spring,
                builder: (context, scale, child) =>
                    Transform.scale(scale: scale, child: child),
                child: Icon(
                  selected ? tab.icon : tab.outline,
                  size: 28,
                  color: color,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                tab.label,
                maxLines: 1,
                overflow: TextOverflow.clip,
                style: TextStyle(
                  color: color,
                  fontSize: 11,
                  fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
                  letterSpacing: -0.1,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Mini player capsule
// ---------------------------------------------------------------------------

class _MiniPlayerCapsule extends StatefulWidget {
  const _MiniPlayerCapsule({required this.rect});

  final Rect rect;

  @override
  State<_MiniPlayerCapsule> createState() => _MiniPlayerCapsuleState();
}

class _MiniPlayerCapsuleState extends State<_MiniPlayerCapsule> {
  /// Lets the player page find where this capsule's cover is, to fly it up.
  final GlobalKey _coverKey = GlobalKey();

  static const _coverRadius = 12.0;

  @override
  Widget build(BuildContext context) {
    final rect = widget.rect;
    final song = context.select<PlayerProvider, SongModel?>(
      (p) => p.currentSong,
    );
    if (song == null) return const SizedBox.shrink();

    final art = (rect.height - 18).clamp(32.0, 42.0);
    final roomy = rect.width >= 300;

    final player = context.read<PlayerProvider>();
    return PlayerPullUp(
      coverKey: _coverKey,
      radius: _coverRadius,
      onPullDown: () => stopFromMiniPlayer(context),
      child: MiniSwipe(
        onNext: player.playNext,
        onPrevious: player.playPrevious,
        onStop: () => stopFromMiniPlayer(context),
        child: KuroGlassSurface(
          blurSigma: 0,
          borderRadius: _miniRadius(rect),
          liquidTint: _seeThrough(context.kuro),
          liquidBlur: _dockBlur,
          onTap: () => PlayerOpener.open(
            context,
            coverKey: _coverKey,
            coverRadius: _coverRadius,
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 9),
            child: Row(
              children: [
                MiniCover(
                  coverKey: _coverKey,
                  imageUrl: song.thumbnailUrl,
                  size: art,
                  radius: _coverRadius,
                ),
                const SizedBox(width: 11),
                Expanded(
                  child: _TitleBlock(song: song, showArtist: rect.height >= 54),
                ),
                if (roomy) _FavouriteButton(song: song),
                const _PlayPauseButton(),
                const _NextButton(),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _TitleBlock extends StatelessWidget {
  const _TitleBlock({required this.song, required this.showArtist});

  final SongModel song;
  final bool showArtist;

  @override
  Widget build(BuildContext context) {
    final kuro = context.kuro;
    final playing = context.select<PlayerProvider, bool>((p) => p.isPlaying);
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          song.title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: kuro.ink,
            fontWeight: FontWeight.w800,
            fontSize: 13.5,
            letterSpacing: -0.2,
          ),
        ),
        if (showArtist) ...[
          const SizedBox(height: 2),
          Row(
            children: [
              if (playing) ...[
                _DancingBars(color: kuro.accent),
                const SizedBox(width: 6),
              ],
              Expanded(
                child: Text(
                  song.artist,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: kuro.inkSecondary,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
            ],
          ),
        ],
      ],
    );
  }
}

class _FavouriteButton extends StatelessWidget {
  const _FavouriteButton({required this.song});

  final SongModel song;

  @override
  Widget build(BuildContext context) {
    final kuro = context.kuro;
    final library = context.read<LibraryProvider>();
    final isFav = context.select<LibraryProvider, bool>(
      (l) => l.isFavorite(song.id),
    );
    void toggle() {
      KuroHaptics.tick();
      library.toggleFavorite(song);
    }

    return NamedButton(
      label: isFav ? 'Remove from liked' : 'Like',
      onTap: toggle,
      child: BouncingWidget(
        onTap: toggle,
        scaleFactor: 0.85,
        child: Padding(
          padding: const EdgeInsets.all(6),
          child: Icon(
            isFav ? Icons.favorite_rounded : Icons.favorite_outline_rounded,
            color: isFav ? kuro.accent : kuro.inkSecondary,
            size: 21,
          ),
        ),
      ),
    );
  }
}

class _PlayPauseButton extends StatelessWidget {
  const _PlayPauseButton();

  @override
  Widget build(BuildContext context) {
    final kuro = context.kuro;
    final player = context.read<PlayerProvider>();
    final state = context.select<PlayerProvider, (bool, bool)>(
      (p) => (p.isPlaying, p.isLoading),
    );
    void toggle() {
      KuroHaptics.medium();
      player.togglePlayPause();
    }

    return NamedButton(
      label: state.$1 ? 'Pause' : 'Play',
      onTap: toggle,
      child: BouncingWidget(
        onTap: toggle,
        scaleFactor: 0.88,
        child: Container(
          width: 36,
          height: 36,
          decoration: BoxDecoration(shape: BoxShape.circle, color: kuro.ink),
          child: Center(
            child: state.$2
                ? SizedBox(
                    width: 18,
                    height: 18,
                    child: KuroLoader(
                      size: 18,
                      color: kuro.background,
                      semanticLabel: null,
                    ),
                  )
                : Icon(
                    state.$1 ? Icons.pause_rounded : Icons.play_arrow_rounded,
                    color: kuro.background,
                    size: 22,
                  ),
          ),
        ),
      ),
    );
  }
}

class _NextButton extends StatelessWidget {
  const _NextButton();

  @override
  Widget build(BuildContext context) {
    final kuro = context.kuro;
    final player = context.read<PlayerProvider>();
    void next() {
      KuroHaptics.light();
      player.playNext();
    }

    return NamedButton(
      label: 'Next',
      onTap: next,
      child: BouncingWidget(
        onTap: next,
        scaleFactor: 0.88,
        child: Padding(
          padding: const EdgeInsets.all(6),
          child: Icon(
            Icons.skip_next_rounded,
            color: kuro.inkSecondary,
            size: 23,
          ),
        ),
      ),
    );
  }
}

/// Tiny equaliser bars shown while a song plays.
class _DancingBars extends StatefulWidget {
  const _DancingBars({required this.color});

  final Color color;

  @override
  State<_DancingBars> createState() => _DancingBarsState();
}

class _DancingBarsState extends State<_DancingBars>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 650),
  )..repeat(reverse: true);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, child) {
        final v = _controller.value;
        return Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            _bar(4 + v * 8),
            const SizedBox(width: 2),
            _bar(12 - v * 7),
            const SizedBox(width: 2),
            _bar(6 + v * 6),
          ],
        );
      },
    );
  }

  Widget _bar(double h) => Container(
    width: 2.2,
    height: h.clamp(3.0, 13.0),
    decoration: BoxDecoration(
      color: widget.color,
      borderRadius: BorderRadius.circular(1.5),
    ),
  );
}
