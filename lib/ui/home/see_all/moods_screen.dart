import 'package:flutter/material.dart';

import '../../../services/genre_catalog.dart';
import '../../screens/mood_genre_detail_screen.dart';
import '../../widgets/bouncing_widget.dart';
import '../../../theme/kuro_colors.dart';
import '../mood_grid.dart';
import 'see_all_scaffold.dart';

/// Most mood tiles; more than the catalog holds, so every one is listed.
const int moodsPageLimit = 100;

/// "See all" of Moods & Moments: every mood tile the app can build for this
/// listener, then every genre.
class MoodsScreen extends StatelessWidget {
  const MoodsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final kuro = context.kuro;
    return SeeAllScaffold(
      title: 'Moods & Moments',
      subtitle: 'Pick a feeling or a genre and press play',
      slivers: [
        const SliverToBoxAdapter(child: MoodGrid(limit: moodsPageLimit)),
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(22, 28, 22, 12),
            child: Text(
              'Genres',
              key: const ValueKey('moods_genres_title'),
              style: TextStyle(
                color: kuro.ink,
                fontSize: 22,
                fontWeight: FontWeight.w800,
                letterSpacing: -0.7,
              ),
            ),
          ),
        ),
        SliverPadding(
          padding: const EdgeInsets.symmetric(horizontal: 22),
          sliver: SliverGrid(
            delegate: SliverChildBuilderDelegate(
              (context, i) => _GenreTile(genre: GenreCatalog.items[i]),
              childCount: GenreCatalog.items.length,
            ),
            gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
              maxCrossAxisExtent: 230,
              crossAxisSpacing: 10,
              mainAxisSpacing: 10,
              childAspectRatio: 1.5,
            ),
          ),
        ),
      ],
    );
  }
}

class _GenreTile extends StatelessWidget {
  const _GenreTile({required this.genre});

  final GenreOption genre;

  @override
  Widget build(BuildContext context) {
    return BouncingWidget(
      key: ValueKey('genre_${genre.name}'),
      onTap: () => Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => MoodGenreDetailScreen(
            title: genre.name,
            query: genre.query,
            gradient: [genre.color, genre.color.withValues(alpha: 0.8)],
            moodId: 'genre:${genre.name}',
          ),
        ),
      ),
      scaleFactor: 0.96,
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(10),
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              Color.lerp(genre.color, Colors.black, 0.10)!,
              Color.lerp(genre.color, Colors.black, 0.62)!,
            ],
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.end,
          children: [
            Text(
              genre.name,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 17,
                height: 1.15,
                fontWeight: FontWeight.w900,
                letterSpacing: -0.3,
              ),
            ),
            const SizedBox(height: 3),
            Text(
              genre.blurb,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: Colors.white70, fontSize: 12),
            ),
          ],
        ),
      ),
    );
  }
}
