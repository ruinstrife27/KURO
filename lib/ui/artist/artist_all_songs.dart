import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../models/song_model.dart';
import '../../providers/library_provider.dart';
import '../../providers/player_provider.dart';
import '../../utils/formatters.dart';
import '../home/home_palette.dart';
import '../widgets/album_art_hero.dart';
import '../widgets/block_actions.dart';
import '../widgets/kuro_loader.dart';
import '../widgets/song_quick_actions.dart';
import '../widgets/song_download_button.dart';
import '../library/playlist_pick_scope.dart';

/// The artist's songs in a scrollable container with lazy-loading and no visible lines.
class ArtistAllSongs extends StatelessWidget {
  const ArtistAllSongs({
    super.key,
    required this.songs,
    required this.hasMore,
    required this.isLoadingMore,
    required this.onPlaySong,
    this.scrollController,
    this.onLoadMore,
  });

  final List<SongModel> songs;
  final bool hasMore;
  final bool isLoadingMore;
  final void Function(SongModel song) onPlaySong;
  final ScrollController? scrollController;
  final VoidCallback? onLoadMore;

  @override
  Widget build(BuildContext context) {
    if (songs.isEmpty && !isLoadingMore) return const SizedBox.shrink();
    final palette = HomePalette.of(context);

    // Height clamped to show ~5 items (330px max), or shrinks if fewer items.
    final containerHeight = (songs.length >= 5 || isLoadingMore)
        ? 330.0
        : (songs.length * 64.0).clamp(64.0, 330.0);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(22, 0, 22, 6),
          child: Text(
            'All Songs',
            style: TextStyle(
              color: palette.textPrimary,
              fontSize: 21,
              fontWeight: FontWeight.w800,
              letterSpacing: -0.4,
            ),
          ),
        ),
        // 1 scrollable container with no visible lines or borders
        Container(
          height: containerHeight,
          decoration: const BoxDecoration(
            color: Colors.transparent,
          ),
          child: ListView.builder(
            controller: scrollController,
            physics: const BouncingScrollPhysics(),
            padding: EdgeInsets.zero,
            itemCount: songs.length + (isLoadingMore ? 1 : 0),
            itemBuilder: (context, i) {
              if (i >= songs.length) {
                return const Padding(
                  padding: EdgeInsets.symmetric(vertical: 16),
                  child: Center(child: KuroLoader(size: 24)),
                );
              }
              // Lazy-load trigger when approaching the end of current songs
              if (i >= songs.length - 2 && hasMore && !isLoadingMore) {
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  onLoadMore?.call();
                });
              }
              return _AllSongsRow(
                rank: i + 1,
                song: songs[i],
                onTap: () => onPlaySong(songs[i]),
              );
            },
          ),
        ),
        const SizedBox(height: 16),
      ],
    );
  }
}

class _AllSongsRow extends StatelessWidget {
  const _AllSongsRow({
    required this.rank,
    required this.song,
    required this.onTap,
  });

  final int rank;
  final SongModel song;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = HomePalette.of(context);
    final state = context
        .select<PlayerProvider, ({bool current, bool playing})>(
          (p) => (current: p.currentSong?.id == song.id, playing: p.isPlaying),
        );
    final blocked = context.select<LibraryProvider?, bool>(
      (l) => l?.isSongBlocked(song) ?? false,
    );
    final color = state.current ? palette.primary : palette.textPrimary;

    final durationStr = song.duration > Duration.zero
        ? Formatters.formatDuration(song.duration)
        : null;
    final subtitle = [
      if (song.album.isNotEmpty) song.album,
      ?durationStr,
    ].join(' · ');

    return InkWell(
      onTap: songTapOrPick(
        context,
        song,
        guardBlockedSongTap(context, song, onTap),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 64),
        child: Padding(
          padding: const EdgeInsets.only(left: 22, right: 6, top: 6, bottom: 6),
          child: Row(
            children: [
              Opacity(
                opacity: blocked ? 0.45 : 1.0,
                child: SizedBox(
                  width: 26,
                  child: state.current
                      ? Icon(
                          state.playing
                              ? Icons.equalizer_rounded
                              : Icons.pause_rounded,
                          color: palette.primary,
                          size: 20,
                        )
                      : Text(
                          '$rank',
                          style: TextStyle(
                            color: palette.textMuted,
                            fontSize: 15,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                ),
              ),
              const SizedBox(width: 10),
              Opacity(
                opacity: blocked ? 0.45 : 1.0,
                child: AlbumArtHero(
                  imageUrl: song.thumbnailUrl,
                  size: 48,
                  borderRadius: 8,
                  showShadow: false,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Opacity(
                  opacity: blocked ? 0.45 : 1.0,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        song.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: color,
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          letterSpacing: -0.2,
                        ),
                      ),
                      if (subtitle.isNotEmpty || blocked) ...[
                        const SizedBox(height: 2),
                        Row(
                          children: [
                            if (blocked) ...[
                              Icon(
                                Icons.block_rounded,
                                size: 12.5,
                                color: palette.textMuted,
                              ),
                              const SizedBox(width: 4),
                            ],
                            if (subtitle.isNotEmpty)
                              Expanded(
                                child: Text(
                                  subtitle,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: palette.textMuted,
                                    fontSize: 12.5,
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              // Every track can be saved for offline and added to a playlist
              // from its row. While songs are being picked for a playlist the
              // download button steps aside.
              if (PlaylistPickScope.maybeOf(context) == null)
                SongDownloadButton(
                  song: song,
                  idleColor: palette.textMuted,
                  doneColor: palette.primary,
                ),
              AddToPlaylistButton(
                song: song,
                idleColor: palette.textMuted,
                doneColor: palette.primary,
              ),
              IconButton(
                tooltip: 'More',
                icon: Icon(Icons.more_vert_rounded, color: palette.textMuted),
                onPressed: () => showSongQuickActions(
                  context,
                  song,
                  showGoToArtist: false,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
