import 'package:flutter/material.dart';
import '../widgets/text_fit.dart';
import 'package:provider/provider.dart';

import '../../models/artist_suggestion.dart';
import '../../providers/artists_for_you_provider.dart';
import '../screens/artist_screen.dart';
import '../screens/artists_for_you_screen.dart';
import '../widgets/artist_avatar.dart';
import '../widgets/bouncing_widget.dart';
import 'home_palette.dart';
import 'home_skeletons.dart';
import 'home_section_title.dart';

/// "Artists you might like": round portraits of artists close to the ones the
/// listener plays, each with the reason. Hidden until there are suggestions.
class ArtistsForYouSection extends StatelessWidget {
  const ArtistsForYouSection({super.key});

  /// Most portraits on the home row; the rest are on "See all".
  static const homeLimit = 12;

  @override
  Widget build(BuildContext context) {
    final suggestions = context
        .select<ArtistsForYouProvider, List<ArtistSuggestion>>(
          (p) => p.suggestions,
        );
    if (suggestions.isEmpty) {
      final loading = context.select<ArtistsForYouProvider, bool>(
        (p) => p.showsPlaceholder,
      );
      return loading ? const ArtistRowSkeleton() : const SizedBox.shrink();
    }

    final shown = suggestions.take(homeLimit).toList();
    return Padding(
      padding: const EdgeInsets.only(bottom: 32),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          HomeSectionTitle(
            'Artists you might like',
            onSeeAll: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => const ArtistsForYouScreen(),
              ),
            ),
          ),
          const SizedBox(height: 12),
          SizedBox(
            height: scaledRowHeight(context, 204, text: 40),
            child: ListView.separated(
              padding: const EdgeInsets.symmetric(horizontal: 22),
              scrollDirection: Axis.horizontal,
              physics: const BouncingScrollPhysics(),
              itemCount: shown.length,
              separatorBuilder: (_, _) => const SizedBox(width: 16),
              itemBuilder: (context, i) => _ArtistCard(suggestion: shown[i]),
            ),
          ),
        ],
      ),
    );
  }
}

class _ArtistCard extends StatelessWidget {
  const _ArtistCard({required this.suggestion});

  final ArtistSuggestion suggestion;

  @override
  Widget build(BuildContext context) {
    final palette = HomePalette.of(context);
    return BouncingWidget(
      onTap: () => openArtist(
        context,
        browseId: suggestion.browseId,
        name: suggestion.name,
        imageUrl: suggestion.thumbnailUrl,
      ),
      scaleFactor: 0.95,
      child: SizedBox(
        width: 116,
        child: Column(
          children: [
            ArtistAvatar(
              name: suggestion.name,
              size: 112,
              imageUrl: suggestion.thumbnailUrl,
            ),
            const SizedBox(height: 10),
            Text(
              suggestion.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: palette.textPrimary,
                fontSize: 15,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              suggestion.reason,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: palette.textMuted,
                fontSize: 12.5,
                height: 1.25,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
