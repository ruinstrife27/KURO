import 'package:flutter/material.dart';
import '../widgets/text_fit.dart';
import 'package:provider/provider.dart';

import '../../providers/library_provider.dart';
import '../../providers/player_provider.dart';
import '../../services/home_extras_rules.dart';
import '../widgets/album_art_hero.dart';
import '../widgets/bouncing_widget.dart';
import '../widgets/liquid_glass_toast.dart';
import 'home_palette.dart';
import 'home_section_title.dart';
import 'see_all/mixes_screen.dart';
import 'skip_counts.dart';

/// "Your mixes": a one-tap radio for each of the listener's top artists.
/// Hidden until the listener has a taste to build them from.
class YourMixesSection extends StatefulWidget {
  const YourMixesSection({super.key});

  @override
  State<YourMixesSection> createState() => _YourMixesSectionState();
}

class _YourMixesSectionState extends State<YourMixesSection>
    with SkipCountsState {
  @override
  Widget build(BuildContext context) {
    final library = context.watch<LibraryProvider>();
    watchSkips(library);
    final mixes = HomeExtrasRules.mixes(
      favorites: library.favorites,
      history: library.history,
      skips: skipCounts,
      blocklist: library.blocklist,
    );
    if (mixes.isEmpty) return const SizedBox.shrink();

    return Padding(
      padding: const EdgeInsets.only(bottom: 32),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          HomeSectionTitle(
            'Your mixes',
            onSeeAll: () => Navigator.of(context).push(
              MaterialPageRoute<void>(builder: (_) => const MixesScreen()),
            ),
          ),
          const SizedBox(height: 12),
          SizedBox(
            height: scaledRowHeight(context, 214, text: 29),
            child: ListView.separated(
              padding: const EdgeInsets.symmetric(horizontal: 22),
              scrollDirection: Axis.horizontal,
              physics: const BouncingScrollPhysics(),
              itemCount: mixes.length,
              separatorBuilder: (_, _) => const SizedBox(width: 14),
              itemBuilder: (context, i) => _MixCard(mix: mixes[i]),
            ),
          ),
        ],
      ),
    );
  }
}

class _MixCard extends StatelessWidget {
  const _MixCard({required this.mix});

  final ArtistMix mix;

  @override
  Widget build(BuildContext context) {
    final palette = HomePalette.of(context);
    return BouncingWidget(
      onTap: () {
        context.read<PlayerProvider>().playFromSearch(mix.seed);
        LiquidGlassToast.show(
          context,
          message: '${mix.title} started',
          subtitle: 'Radio',
          icon: Icons.sensors_rounded,
        );
      },
      scaleFactor: 0.95,
      child: SizedBox(
        width: 150,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Stack(
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: AlbumArtHero(
                    imageUrl: mix.seed.thumbnailUrl,
                    size: 150,
                    borderRadius: 8,
                    showShadow: false,
                  ),
                ),
                const Positioned(
                  right: 8,
                  bottom: 8,
                  child: Icon(
                    Icons.sensors_rounded,
                    size: 22,
                    color: Colors.white,
                    shadows: [Shadow(color: Color(0x99000000), blurRadius: 6)],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 9),
            Text(
              mix.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: palette.textPrimary,
                fontSize: 15,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 1),
            Text(
              'and similar artists',
              maxLines: 1,
              style: TextStyle(color: palette.textMuted, fontSize: 14),
            ),
          ],
        ),
      ),
    );
  }
}
