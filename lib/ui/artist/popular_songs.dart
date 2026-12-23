import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../models/artist_profile.dart';
import '../../models/song_model.dart';
import '../../providers/library_provider.dart';
import '../../providers/player_provider.dart';
import '../home/home_palette.dart';
import '../widgets/album_art_hero.dart';
import '../widgets/block_actions.dart';
import '../widgets/song_quick_actions.dart';
import '../widgets/song_download_button.dart';
import '../library/playlist_pick_scope.dart';

/// The artist's most played songs as a numbered list with play counts.
class PopularSongs extends StatelessWidget {
  const PopularSongs({
    super.key,
    required this.profile,
    this.queueOverride,
    this.onPlaySong,
  });

  final ArtistProfile profile;
  final List<SongModel>? queueOverride;
  final void Function(SongModel song)? onPlaySong;

  @override
  Widget build(BuildContext context) {
    final songs = profile.topSongs;
    if (songs.isEmpty) return const SizedBox.shrink();
    final palette = HomePalette.of(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(22, 0, 22, 6),
          child: Text(
            'Popular',
            style: TextStyle(color: palette.textPrimary, fontSize: 21, fontWeight: FontWeight.w800, letterSpacing: -0.4),
          ),
        ),
        for (var i = 0; i < songs.length; i++)
          PopularRow(
            rank: i + 1,
            song: songs[i],
            plays: profile.plays[songs[i].id],
            onTap: () {
              if (onPlaySong != null) {
                onPlaySong!(songs[i]);
              } else {
                context.read<PlayerProvider>().playSong(
                  songs[i],
                  newQueue: queueOverride ?? songs,
                  label: profile.name,
                );
              }
            },
          ),
        const SizedBox(height: 28),
      ],
    );
  }
}

/// One numbered song row: the rank (an equaliser while it plays), cover,
/// title, a line under it, and the download, add and menu keys.
class PopularRow extends StatelessWidget {
  const PopularRow({super.key, required this.rank, required this.song, required this.plays, required this.onTap});

  final int rank;
  final SongModel song;
  final String? plays;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = HomePalette.of(context);
    final state = context.select<PlayerProvider, ({bool current, bool playing})>(
      (p) => (current: p.currentSong?.id == song.id, playing: p.isPlaying),
    );
    final blocked = context.select<LibraryProvider?, bool>(
      (l) => l?.isSongBlocked(song) ?? false,
    );
    final color = state.current ? palette.primary : palette.textPrimary;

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
                      if (plays != null || blocked) ...[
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
                            if (plays != null)
                              Expanded(
                                child: Text(
                                  plays!,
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
                onPressed: () => showSongQuickActions(context, song, showGoToArtist: false),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
