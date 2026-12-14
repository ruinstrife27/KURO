import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../models/song_model.dart';
import '../../providers/player_provider.dart';
import '../widgets/album_art_hero.dart';
import '../widgets/bouncing_widget.dart';
import '../widgets/text_fit.dart';
import 'home_palette.dart';
import '../widgets/song_quick_actions.dart';

/// A horizontal row of square song cards. Tapping a card plays the whole row
/// as the queue, labelled [queueLabel].
class HomeTrackCarousel extends StatelessWidget {
  const HomeTrackCarousel({
    super.key,
    required this.songs,
    required this.queueLabel,
  });

  final List<SongModel> songs;
  final String queueLabel;

  @override
  Widget build(BuildContext context) {
    if (songs.isEmpty) return const SizedBox.shrink();
    final palette = HomePalette.of(context);

    return SizedBox(
      height: scaledRowHeight(context, 214, text: 29),
      child: ListView.separated(
        padding: const EdgeInsets.symmetric(horizontal: 22),
        scrollDirection: Axis.horizontal,
        physics: const BouncingScrollPhysics(),
        itemCount: songs.length,
        separatorBuilder: (_, _) => const SizedBox(width: 14),
        itemBuilder: (context, index) {
          final song = songs[index];
          return BouncingWidget(
            onTap: () => context.read<PlayerProvider>().playSong(
              song,
              newQueue: songs,
              label: queueLabel,
            ),
            onLongPress: () => showSongQuickActions(context, song),
            scaleFactor: 0.95,
            child: SizedBox(
              width: 150,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // A plain cover with a fine edge, no shadow.
                  Stack(
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(8),
                        child: AlbumArtHero(
                          imageUrl: song.thumbnailUrl,
                          size: 150,
                          borderRadius: 8,
                          showShadow: false,
                        ),
                      ),
                      Positioned(
                        right: 8,
                        bottom: 8,
                        child: _PlayingBadge(songId: song.id),
                      ),
                    ],
                  ),
                  const SizedBox(height: 9),
                  Text(
                    song.title,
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
                    song.artist,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: palette.textMuted, fontSize: 14),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

/// The small speaker icon on the card that is playing. It listens only to
/// "is this song playing", so position updates do not rebuild the row.
class _PlayingBadge extends StatelessWidget {
  const _PlayingBadge({required this.songId});

  final String songId;

  @override
  Widget build(BuildContext context) {
    final playing = context.select<PlayerProvider, bool>(
      (p) => p.currentSong?.id == songId && p.isPlaying,
    );
    if (!playing) return const SizedBox.shrink();
    // Bare, with a soft shadow so it reads on any cover.
    return const Icon(
      Icons.volume_up_rounded,
      color: Colors.white,
      size: 22,
      shadows: [Shadow(color: Color(0x99000000), blurRadius: 6)],
    );
  }
}
