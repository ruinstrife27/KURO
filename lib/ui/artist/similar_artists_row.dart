import 'package:flutter/material.dart';
import '../widgets/text_fit.dart';

import '../../models/artist_profile.dart';
import '../home/home_palette.dart';
import '../home/home_section_title.dart';
import '../screens/artist_screen.dart';
import '../widgets/artist_avatar.dart';
import '../widgets/bouncing_widget.dart';

/// "Fans might also like": opens the other artist's page on top of this one,
/// so back returns here.
class SimilarArtistsRow extends StatelessWidget {
  const SimilarArtistsRow({super.key, required this.artists});

  final List<SimilarArtist> artists;

  @override
  Widget build(BuildContext context) {
    if (artists.isEmpty) return const SizedBox.shrink();
    final palette = HomePalette.of(context);

    return Padding(
      padding: const EdgeInsets.only(bottom: 28),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const HomeSectionTitle('Fans might also like'),
          const SizedBox(height: 14),
          SizedBox(
            height: scaledRowHeight(context, 156, text: 25),
            child: ListView.separated(
              padding: const EdgeInsets.symmetric(horizontal: 22),
              scrollDirection: Axis.horizontal,
              physics: const BouncingScrollPhysics(),
              itemCount: artists.length,
              separatorBuilder: (_, _) => const SizedBox(width: 16),
              itemBuilder: (context, i) {
                final artist = artists[i];
                return BouncingWidget(
                  onTap: () => openArtist(
                    context,
                    browseId: artist.browseId,
                    name: artist.name,
                    imageUrl: artist.thumbnailUrl,
                  ),
                  scaleFactor: 0.95,
                  child: SizedBox(
                    width: 100,
                    child: Column(
                      children: [
                        ArtistAvatar(
                          name: artist.name,
                          size: 96,
                          imageUrl: artist.thumbnailUrl,
                        ),
                        const SizedBox(height: 9),
                        Text(
                          artist.name,
                          maxLines: 2,
                          textAlign: TextAlign.center,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: palette.textPrimary,
                            fontSize: 12.5,
                            height: 1.2,
                            fontWeight: FontWeight.w700,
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
