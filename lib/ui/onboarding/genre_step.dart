import 'package:flutter/material.dart';

import '../../services/genre_catalog.dart';
import '../../services/onboarding_rules.dart';
import '../../theme/kuro_colors.dart';
import '../../theme/kuro_motion.dart';
import 'onboarding_chrome.dart';

/// Second step: every genre as a pill in a flowing cloud, each as wide as its
/// name, so they sit two or three to a row. A picked pill fills solid with the main text colour.
class GenreStep extends StatelessWidget {
  const GenreStep({super.key, required this.selected, required this.onToggle});

  final Set<String> selected;
  final void Function(GenreOption genre) onToggle;

  @override
  Widget build(BuildContext context) {
    return CustomScrollView(
      physics: const BouncingScrollPhysics(),
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(24, 8, 24, 22),
          sliver: SliverToBoxAdapter(
            child: OnboardingHeader(
              kicker: '02 · SOUNDS',
              title: 'What do you\nlive on?',
              subtitle:
                  'Pick at least ${OnboardingRules.minGenres}. They decide what your first home is made of.',
            ),
          ),
        ),
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
          sliver: SliverToBoxAdapter(
            child: Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                for (final genre in GenreCatalog.items)
                  GenreCard(
                    genre: genre,
                    selected: selected.contains(genre.name),
                    onTap: () => onToggle(genre),
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class GenreCard extends StatelessWidget {
  const GenreCard({
    super.key,
    required this.genre,
    required this.selected,
    required this.onTap,
  });

  final GenreOption genre;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final kuro = context.kuro;
    final width = MediaQuery.sizeOf(context).width;
    return Semantics(
      button: true,
      selected: selected,
      label: genre.name,
      child: ExcludeSemantics(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: width - 40, minHeight: 52),
          child: AnimatedContainer(
            duration: KuroMotion.base,
            curve: KuroMotion.standard,
            decoration: BoxDecoration(
              color: selected
                  ? kuro.ink
                  : kuro.tint(kuro.isLight ? 0.06 : 0.09),
              borderRadius: BorderRadius.circular(28),
            ),
            child: Material(
              type: MaterialType.transparency,
              child: InkWell(
                borderRadius: BorderRadius.circular(28),
                onTap: onTap,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 22,
                    vertical: 14,
                  ),
                  // Built on the page's text style, so the chosen app font applies;
                  // the colour follows the fill, so a pill never shows dark text on a dark fill part-way.
                  child: AnimatedDefaultTextStyle(
                    duration: KuroMotion.base,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: DefaultTextStyle.of(context).style.merge(
                      TextStyle(
                        color: selected ? kuro.background : kuro.ink,
                        fontSize: 16.5,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -0.3,
                      ),
                    ),
                    child: Text(genre.name),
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
