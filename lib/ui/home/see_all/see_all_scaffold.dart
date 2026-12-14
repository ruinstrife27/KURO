import 'package:flutter/material.dart';

import '../../../theme/kuro_colors.dart';
import '../../glass/glass_kit.dart';
import '../../widgets/adaptive_columns.dart';
import '../../widgets/kuro_loader.dart';
import '../../widgets/kuro_refresh_control.dart';
import '../../brand/kuro_cat.dart';
import '../../widgets/mini_player.dart';

/// The frame of every "See all" page opened from Home: a glass back button, a
/// big title with a line under it, an optional Play / Shuffle row, then the
/// page's own [slivers]. The mini player floats on top and the list leaves
/// room for it. With [onRefresh] the page can be pulled down to load again.
class SeeAllScaffold extends StatelessWidget {
  const SeeAllScaffold({
    super.key,
    required this.title,
    required this.slivers,
    this.subtitle,
    this.onPlay,
    this.onShuffle,
    this.onRefresh,
    this.extra,
  });

  final String title;

  /// The line under the title, such as "24 songs".
  final String? subtitle;

  /// Shows the Play button when given.
  final VoidCallback? onPlay;

  /// Shows the shuffle button when given.
  final VoidCallback? onShuffle;

  /// Turns on pull to refresh when given.
  final Future<void> Function()? onRefresh;

  /// Anything else for the header, under the Play row (a button, chips).
  final Widget? extra;

  final List<Widget> slivers;

  /// Room left under the last row, so the mini player never covers it.
  static const bottomSpace = 160.0;

  @override
  Widget build(BuildContext context) {
    final kuro = context.kuro;
    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      body: Stack(
        children: [
          CustomScrollView(
            physics: const AlwaysScrollableScrollPhysics(
              parent: BouncingScrollPhysics(),
            ),
            slivers: [
              if (onRefresh != null) KuroRefreshControl(onRefresh: onRefresh!),
              SliverAppBar(
                backgroundColor: Colors.transparent,
                elevation: 0,
                pinned: true,
                leading: const Padding(
                  padding: EdgeInsets.only(left: 12),
                  child: Center(child: GlassBackButton()),
                ),
              ),
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(22, 4, 22, 16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        key: const ValueKey('see_all_title'),
                        style: TextStyle(
                          color: kuro.ink,
                          fontSize: 30,
                          fontWeight: FontWeight.w900,
                          letterSpacing: -0.9,
                          height: 1.1,
                        ),
                      ),
                      if (subtitle != null) ...[
                        const SizedBox(height: 6),
                        Text(
                          subtitle!,
                          key: const ValueKey('see_all_subtitle'),
                          style: TextStyle(
                            color: kuro.inkMuted,
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                      if (onPlay != null || onShuffle != null) ...[
                        const SizedBox(height: 18),
                        Row(
                          children: [
                            if (onPlay != null)
                              GlassButton(
                                label: 'Play',
                                icon: Icons.play_arrow_rounded,
                                primary: true,
                                onTap: onPlay,
                              ),
                            if (onPlay != null && onShuffle != null)
                              const SizedBox(width: 14),
                            if (onShuffle != null)
                              GlassIconButton(
                                icon: Icons.shuffle_rounded,
                                label: 'Shuffle',
                                onTap: onShuffle,
                              ),
                          ],
                        ),
                      ],
                      if (extra != null) ...[
                        const SizedBox(height: 16),
                        extra!,
                      ],
                    ],
                  ),
                ),
              ),
              ...slivers,
              const SliverToBoxAdapter(child: SizedBox(height: bottomSpace)),
            ],
          ),
          const PageMiniPlayer(),
        ],
      ),
    );
  }
}

/// A sliver that fills the rest of the page with a loader.
class SeeAllLoading extends StatelessWidget {
  const SeeAllLoading({super.key});

  @override
  Widget build(BuildContext context) {
    return const SliverFillRemaining(
      hasScrollBody: false,
      child: Center(child: KuroLoader(size: 34)),
    );
  }
}

/// A sliver that tells the page has nothing to show.
class SeeAllEmpty extends StatelessWidget {
  const SeeAllEmpty({
    super.key,
    required this.message,
    this.icon = Icons.queue_music_rounded,
  });

  final String message;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    // The sleeping cat says there is nothing here yet; [icon] is kept for
    // the callers that pass one.
    return SliverFillRemaining(
      hasScrollBody: false,
      child: Center(child: CatEmpty(title: message)),
    );
  }
}

/// A sliver that says the page could not load, with a button to try again.
class SeeAllError extends StatelessWidget {
  const SeeAllError({
    super.key,
    required this.onRetry,
    this.message = 'Could not load this page',
  });

  final VoidCallback onRetry;
  final String message;

  @override
  Widget build(BuildContext context) {
    final kuro = context.kuro;
    return SliverFillRemaining(
      hasScrollBody: false,
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.cloud_off_rounded, size: 40, color: kuro.inkMuted),
            const SizedBox(height: 10),
            Text(
              message,
              style: TextStyle(color: kuro.ink, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 14),
            FlatTextButton(label: 'Try again', onTap: onRetry),
          ],
        ),
      ),
    );
  }
}

/// A two-across grid of covers with text under each, for the pages of
/// playlists, mixes and the like. [textHeight] is the height of the text under
/// a cover at normal size; it grows with the reader's text size, so a large
/// font never overflows a tile.
class SeeAllGrid extends StatelessWidget {
  const SeeAllGrid({
    super.key,
    required this.itemCount,
    required this.itemBuilder,
    this.textHeight = 52,
    this.columns = 2,
  });

  final int itemCount;
  final IndexedWidgetBuilder itemBuilder;
  final double textHeight;
  final int columns;

  static const edge = 22.0;
  static const gap = 16.0;

  @override
  Widget build(BuildContext context) {
    final scaler = MediaQuery.textScalerOf(context);
    return SliverLayoutBuilder(
      builder: (context, constraints) {
        final room = constraints.crossAxisExtent - edge * 2;
        // A phone keeps [columns]; a tablet or an unfolded foldable gets more
        // tiles of about the same size.
        final count = adaptiveColumns(
          room,
          base: columns,
          target: 360 / columns,
        );
        final tile = (room - gap * (count - 1)) / count;
        return SliverPadding(
          padding: const EdgeInsets.symmetric(horizontal: edge),
          sliver: SliverGrid(
            delegate: SliverChildBuilderDelegate(
              itemBuilder,
              childCount: itemCount,
            ),
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: count,
              crossAxisSpacing: gap,
              mainAxisSpacing: 18,
              mainAxisExtent: tile + 8 + scaler.scale(textHeight),
            ),
          ),
        );
      },
    );
  }
}
