import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../providers/library_provider.dart';
import '../../providers/player_provider.dart';
import '../../services/home_extras_rules.dart';
import '../../theme/kuro_colors.dart';
import '../../utils/haptics.dart';
import '../home/skip_counts.dart';
import '../widgets/bouncing_widget.dart';
import '../widgets/kuro_image.dart';
import '../widgets/liquid_glass_toast.dart';

/// "Your Mixes" on the library page: a one-tap radio for each of the artists the
/// listener plays most, made from what they play and like, two to a row. There
/// is nothing here until there is a taste to build from; the mixes then follow
/// the library as it changes.
class LibraryMixes extends StatefulWidget {
  const LibraryMixes({super.key});

  @override
  State<LibraryMixes> createState() => _LibraryMixesState();
}

class _LibraryMixesState extends State<LibraryMixes> with SkipCountsState {
  @override
  Widget build(BuildContext context) {
    final library = context.watch<LibraryProvider>();
    watchSkips(library);
    final mixes = HomeExtrasRules.mixes(
      favorites: library.favorites,
      history: library.history,
      skips: skipCounts,
      limit: HomeExtrasRules.libraryMixLimit,
      blocklist: library.blocklist,
    );
    final kuro = context.kuro;

    return Padding(
      padding: const EdgeInsets.fromLTRB(22, 0, 22, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Your Mixes',
            style: TextStyle(
              fontSize: 22,
              fontWeight: FontWeight.w800,
              letterSpacing: -0.7,
              color: kuro.ink,
            ),
          ),
          const SizedBox(height: 14),
          if (mixes.isEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Text(
                'Play a few songs and the mixes made from them show up here.',
                style: TextStyle(
                  fontSize: 15,
                  height: 1.35,
                  color: kuro.inkMuted,
                ),
              ),
            )
          else
            for (var i = 0; i < mixes.length; i += 2)
              Padding(
                padding: const EdgeInsets.only(bottom: 20),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: MixCard(mix: mixes[i])),
                    const SizedBox(width: 16),
                    Expanded(
                      child: i + 1 < mixes.length
                          ? MixCard(mix: mixes[i + 1])
                          : const SizedBox.shrink(),
                    ),
                  ],
                ),
              ),
        ],
      ),
    );
  }
}

/// One mix: a square cover (a collage of four when the artist has that many
/// covers in the library), a play mark, the name and what it is made from.
class MixCard extends StatelessWidget {
  const MixCard({super.key, required this.mix});

  final ArtistMix mix;

  @override
  Widget build(BuildContext context) {
    final kuro = context.kuro;
    return BouncingWidget(
      onTap: () {
        KuroHaptics.light();
        context.read<PlayerProvider>().playFromSearch(mix.seed);
        LiquidGlassToast.show(
          context,
          message: '${mix.title} started',
          subtitle: 'Radio',
          icon: Icons.sensors_rounded,
        );
      },
      scaleFactor: 0.96,
      child: Semantics(
        button: true,
        label: 'Play ${mix.title}',
        child: ExcludeSemantics(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              AspectRatio(
                aspectRatio: 1,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      _Cover(mix: mix),
                      Positioned(
                        right: 10,
                        bottom: 10,
                        child: Container(
                          width: 36,
                          height: 36,
                          decoration: BoxDecoration(
                            color: kuro.accent,
                            shape: BoxShape.circle,
                          ),
                          child: Icon(
                            Icons.play_arrow_rounded,
                            size: 24,
                            color: kuro.onAccent,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 10),
              Text(
                mix.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: kuro.ink,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                mix.songCount > 0
                    ? 'Made from ${HomeExtrasRules.songCount(mix.songCount)}'
                    : 'And similar artists',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 14, color: kuro.inkMuted),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Cover extends StatelessWidget {
  const _Cover({required this.mix});

  final ArtistMix mix;

  @override
  Widget build(BuildContext context) {
    final covers = mix.covers;
    if (covers.length < 4) return KuroImage(mix.seed.thumbnailUrl);
    return Column(
      children: [
        for (var row = 0; row < 2; row++)
          Expanded(
            child: Row(
              children: [
                for (var col = 0; col < 2; col++)
                  Expanded(child: KuroImage(covers[row * 2 + col])),
              ],
            ),
          ),
      ],
    );
  }
}
