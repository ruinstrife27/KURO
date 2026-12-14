import 'package:flutter/material.dart';
import '../widgets/text_fit.dart';

import '../../models/artist_profile.dart';
import '../home/home_palette.dart';
import '../home/home_section_title.dart';
import '../widgets/album_art_hero.dart';
import '../widgets/bouncing_widget.dart';

/// A row of album, single or EP covers under a heading.
class ReleaseCarousel extends StatelessWidget {
  const ReleaseCarousel({
    super.key,
    required this.title,
    required this.releases,
    required this.onOpen,
  });

  final String title;
  final List<AlbumSummary> releases;
  final void Function(AlbumSummary release) onOpen;

  @override
  Widget build(BuildContext context) {
    if (releases.isEmpty) return const SizedBox.shrink();
    final palette = HomePalette.of(context);

    return Padding(
      padding: const EdgeInsets.only(bottom: 28),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          HomeSectionTitle(title),
          const SizedBox(height: 14),
          SizedBox(
            height: scaledRowHeight(context, 214, text: 25.5),
            child: ListView.separated(
              padding: const EdgeInsets.symmetric(horizontal: 22),
              scrollDirection: Axis.horizontal,
              physics: const BouncingScrollPhysics(),
              itemCount: releases.length,
              separatorBuilder: (_, _) => const SizedBox(width: 14),
              itemBuilder: (context, i) {
                final release = releases[i];
                return BouncingWidget(
                  onTap: () => onOpen(release),
                  scaleFactor: 0.95,
                  child: SizedBox(
                    width: 148,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        AlbumArtHero(
                          imageUrl: release.thumbnailUrl,
                          size: 148,
                          borderRadius: 14,
                        ),
                        const SizedBox(height: 9),
                        Text(
                          release.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: palette.textPrimary,
                            fontSize: 13.5,
                            fontWeight: FontWeight.w700,
                            letterSpacing: -0.2,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          release.label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: palette.textMuted,
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
