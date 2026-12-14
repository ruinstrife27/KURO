import 'kuro_loader.dart';
import '../../theme/kuro_colors.dart';
import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../providers/player_provider.dart';
import '../../providers/library_provider.dart';
import '../player/player_launch.dart';
import 'mini_swipe.dart';
import '../glass/liquid_mode.dart';
import 'bouncing_widget.dart';
import 'named_button.dart';
import 'kuro_glass_surface.dart';

class MiniPlayer extends StatefulWidget {
  const MiniPlayer({super.key});

  @override
  State<MiniPlayer> createState() => _MiniPlayerState();
}

class _MiniPlayerState extends State<MiniPlayer> {
  /// Lets the player page find where this cover is, to fly it up.
  final GlobalKey _coverKey = GlobalKey();

  static const _coverRadius = 23.0;

  @override
  Widget build(BuildContext context) {
    final player = context.watch<PlayerProvider>();
    final song = player.currentSong;

    if (song == null) {
      return const SizedBox.shrink();
    }

    final library = context.watch<LibraryProvider>();
    final isFavorite = library.isFavorite(song.id);
    final theme = Theme.of(context);
    final primary = theme.colorScheme.primary;
    final isLight = theme.brightness == Brightness.light;
    final playerBg = context.kuro.glassFill;
    final textPrimaryColor = context.kuro.ink;
    final textSecondaryColor = context.kuro.inkSecondary;

    final Widget rowPart = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10),
      child: Row(
        children: [
          // Hero Thumbnail
          MiniCover(
            coverKey: _coverKey,
            imageUrl: song.thumbnailUrl,
            size: 46,
            radius: _coverRadius,
          ),
          const SizedBox(width: 12),

          // Title & Artist
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  song.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: textPrimaryColor,
                    fontWeight: FontWeight.w800,
                    fontSize: 14,
                    letterSpacing: -0.2,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  song.artist,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: textSecondaryColor,
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),

          // Favorite Action
          NamedButton(
            label: isFavorite ? 'Remove from liked' : 'Like',
            onTap: () => library.toggleFavorite(song),
            child: BouncingWidget(
              onTap: () => library.toggleFavorite(song),
              scaleFactor: 0.85,
              child: Container(
                width: 36,
                height: 36,
                alignment: Alignment.center,
                child: Icon(
                  isFavorite
                      ? Icons.favorite_rounded
                      : Icons.favorite_outline_rounded,
                  color: isFavorite
                      ? context.kuro.accent
                      : context.kuro.inkSecondary,
                  size: 22,
                ),
              ),
            ),
          ),
          const SizedBox(width: 6),

          // Play/Pause Pill
          NamedButton(
            label: player.isPlaying ? 'Pause' : 'Play',
            onTap: player.togglePlayPause,
            child: BouncingWidget(
              onTap: player.togglePlayPause,
              scaleFactor: 0.88,
              child: Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: context.kuro.ink,
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withOpacity(0.25),
                      blurRadius: 6,
                      offset: const Offset(0, 2),
                    ),
                  ],
                ),
                child: Center(
                  child: player.isLoading
                      ? KuroLoader(
                          size: 18,
                          color: context.kuro.background,
                          semanticLabel: null,
                        )
                      : AnimatedSwitcher(
                          duration: const Duration(milliseconds: 220),
                          transitionBuilder: (child, anim) =>
                              ScaleTransition(scale: anim, child: child),
                          child: Icon(
                            player.isPlaying
                                ? Icons.pause_rounded
                                : Icons.play_arrow_rounded,
                            key: ValueKey<bool>(player.isPlaying),
                            color: context.kuro.background,
                            size: 24,
                          ),
                        ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 4),

          // Next Track Button
          NamedButton(
            label: 'Next',
            onTap: player.playNext,
            child: BouncingWidget(
              onTap: player.playNext,
              scaleFactor: 0.88,
              child: Container(
                width: 36,
                height: 36,
                alignment: Alignment.center,
                child: Icon(
                  Icons.skip_next_rounded,
                  color: context.kuro.inkSecondary,
                  size: 24,
                ),
              ),
            ),
          ),
        ],
      ),
    );

    final Widget barPart = Positioned(
      bottom: 0,
      left: 0,
      right: 0,
      // Only this bar listens to the position, so a tick redraws it and not the
      // whole mini player.
      child: ValueListenableBuilder<Duration>(
        valueListenable: player.positionListenable,
        builder: (context, position, _) {
          final durationMs = player.duration.inMilliseconds;
          final progress = durationMs > 0
              ? (position.inMilliseconds / durationMs).clamp(0.0, 1.0)
              : 0.0;
          return LinearProgressIndicator(
            value: progress,
            minHeight: 2.5,
            backgroundColor: Colors.transparent,
            valueColor: AlwaysStoppedAnimation<Color>(primary),
          );
        },
      ),
    );

    // Liquid glass on: the same real glass the dock's mini player uses.
    if (LiquidGlassMode.of(context)) {
      return Center(
        child: Container(
          constraints: const BoxConstraints(maxWidth: 420),
          margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
          child: PlayerPullUp(
            coverKey: _coverKey,
            radius: _coverRadius,
            onPullDown: () => stopFromMiniPlayer(context),
            child: MiniSwipe(
              onNext: player.playNext,
              onPrevious: player.playPrevious,
              onStop: () => stopFromMiniPlayer(context),
              child: KuroGlassSurface(
                height: 64,
                borderRadius: 32,
                blurSigma: 0,
                liquidTint: context.kuro.glassFill.withOpacity(
                  isLight ? 0.30 : 0.22,
                ),
                liquidBlur: 3,
                onTap: () => PlayerOpener.open(
                  context,
                  coverKey: _coverKey,
                  coverRadius: _coverRadius,
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(32),
                  child: Stack(children: [rowPart, barPart]),
                ),
              ),
            ),
          ),
        ),
      );
    }

    return Center(
      child: Container(
        constraints: const BoxConstraints(maxWidth: 420),
        margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
        child: PlayerPullUp(
          coverKey: _coverKey,
          radius: _coverRadius,
          onPullDown: () => stopFromMiniPlayer(context),
          child: MiniSwipe(
            onNext: player.playNext,
            onPrevious: player.playPrevious,
            onStop: () => stopFromMiniPlayer(context),
            child: BouncingWidget(
              onTap: () => PlayerOpener.open(
                context,
                coverKey: _coverKey,
                coverRadius: _coverRadius,
              ),
              scaleFactor: 0.98,
              child: Container(
                height: 64,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(32),
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    stops: const [0.0, 0.5, 1.0],
                    colors: [
                      context.kuro.tint(isLight ? 0.10 : 0.14),
                      context.kuro.tint(0.03),
                      Colors.transparent,
                    ],
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: isLight
                          ? Colors.black.withOpacity(0.07)
                          : Colors.black.withOpacity(0.40),
                      blurRadius: isLight ? 16 : 26,
                      offset: const Offset(0, 6),
                    ),
                  ],
                ),
                padding: const EdgeInsets.all(0.5),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(31.5),
                  child: BackdropFilter(
                    filter: ImageFilter.blur(sigmaX: 28, sigmaY: 28),
                    child: Container(
                      color: playerBg,
                      child: Stack(
                        children: [
                          // Top gloss sheen reflection
                          Positioned.fill(
                            child: IgnorePointer(
                              child: DecoratedBox(
                                decoration: BoxDecoration(
                                  gradient: LinearGradient(
                                    begin: Alignment.topCenter,
                                    end: Alignment.bottomCenter,
                                    stops: const [0.0, 0.55],
                                    colors: [
                                      isLight
                                          ? Colors.white.withOpacity(0.35)
                                          : Colors.white.withOpacity(0.10),
                                      Colors.transparent,
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),

                          rowPart,

                          barPart,
                        ],
                      ),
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

/// The mini player floating at the bottom of a page that was pushed on top of
/// the main screens (artist, album, playlist), where the dock is not shown.
/// Put it as a child of the page's Stack. Nothing shows while nothing plays.
class PageMiniPlayer extends StatelessWidget {
  const PageMiniPlayer({super.key});

  @override
  Widget build(BuildContext context) {
    final hasSong = context.select<PlayerProvider, bool>(
      (p) => p.currentSong != null,
    );
    if (!hasSong) return const SizedBox.shrink();
    return const Positioned(left: 0, right: 0, bottom: 12, child: MiniPlayer());
  }
}
