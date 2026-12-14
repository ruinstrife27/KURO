import 'package:flutter/material.dart';

import '../../models/playlist_model.dart';
import '../../theme/kuro_colors.dart';
import '../widgets/album_art_hero.dart';
import '../widgets/kuro_image.dart';

/// Which pictures make a playlist's cover: its own picture when it has one,
/// else four different song covers in a square, else the first song's.
abstract final class PlaylistCollage {
  static List<String> covers(PlaylistModel playlist) {
    final own = playlist.thumbnailUrl;
    if (own != null && own.isNotEmpty) return [own];
    final seen = <String>{};
    final picks = <String>[];
    for (final s in playlist.songs) {
      final url = s.thumbnailUrl;
      if (url.isEmpty || !seen.add(url)) continue;
      picks.add(url);
      if (picks.length == 4) return picks;
    }
    return picks.isEmpty ? const [] : [picks.first];
  }
}

/// A playlist's cover: one picture, or four in a square.
class PlaylistCover extends StatelessWidget {
  const PlaylistCover({
    super.key,
    required this.playlist,
    this.size = 150,
    this.radius = 22,
  });

  final PlaylistModel playlist;
  final double size;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final covers = PlaylistCollage.covers(playlist);
    if (covers.length < 4) {
      return AlbumArtHero(
        imageUrl: covers.isEmpty ? '' : covers.first,
        size: size,
        borderRadius: radius,
      );
    }
    final half = size / 2;
    final kuro = context.kuro;
    return Semantics(
      image: true,
      label: '${playlist.title} cover',
      excludeSemantics: true,
      child: Container(
        key: const ValueKey('playlist_collage'),
        width: size,
        height: size,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(radius),
          color: kuro.tint(0.08),
          boxShadow: [
            BoxShadow(
              color: kuro.scrim.withValues(alpha: 0.25),
              blurRadius: 18,
              offset: const Offset(0, 8),
            ),
          ],
        ),
        clipBehavior: Clip.antiAlias,
        child: Wrap(
          children: [
            for (final url in covers) KuroImage(url, width: half, height: half),
          ],
        ),
      ),
    );
  }
}
