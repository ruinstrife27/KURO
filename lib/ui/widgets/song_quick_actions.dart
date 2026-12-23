import '../../theme/kuro_colors.dart';
import 'dart:async';
import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../models/song_model.dart';
import '../../providers/library_provider.dart';
import '../../providers/player_provider.dart';
import '../../services/artist_key.dart';
import '../screens/artist_screen.dart';
import 'album_art_hero.dart';
import 'block_actions.dart';
import 'liquid_glass_toast.dart';

/// The press-and-hold sheet for a song on the home screen.
///
/// [showPlay] is false where "play now" would be surprising (the queue itself);
/// [showGoToArtist] is false on the artist's own page.
Future<void> showSongQuickActions(
  BuildContext context,
  SongModel song, {
  bool showPlay = true,
  bool showGoToArtist = true,
}) {
  return showModalBottomSheet<void>(
    context: context,
    backgroundColor: Colors.transparent,
    isScrollControlled: true,
    builder: (_) => _SongQuickActions(
      song: song,
      hostContext: context,
      showPlay: showPlay,
      showGoToArtist: showGoToArtist,
    ),
  );
}

class _SongQuickActions extends StatelessWidget {
  const _SongQuickActions({
    required this.song,
    required this.hostContext,
    required this.showPlay,
    required this.showGoToArtist,
  });

  final SongModel song;
  final bool showPlay;
  final bool showGoToArtist;

  /// The screen the sheet was opened from; toasts show there, not in the sheet.
  final BuildContext hostContext;

  @override
  Widget build(BuildContext context) {
    final textPrimary = context.kuro.ink;
    final textMuted = context.kuro.inkSecondary;
    final player = context.read<PlayerProvider>();
    final library = context.watch<LibraryProvider>();
    final liked = library.isFavorite(song.id);
    final songBlocked = library.isSongIdBlocked(song.id);
    final leadArtist = primaryArtistName(song.artist);
    final artistBlocked =
        leadArtist.isNotEmpty && library.isArtistBlocked(name: leadArtist);

    return ClipRRect(
      borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 28, sigmaY: 28),
        child: Container(
          color: context.kuro.sheetFill,
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
          child: SafeArea(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 38,
                  height: 4,
                  margin: const EdgeInsets.only(bottom: 14),
                  decoration: BoxDecoration(
                    color: context.kuro.tint(0.22),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
                Row(
                  children: [
                    AlbumArtHero(imageUrl: song.thumbnailUrl, size: 52, borderRadius: 10),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            song.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(color: textPrimary, fontWeight: FontWeight.w800, fontSize: 16),
                          ),
                          Text(
                            song.artist,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(color: textMuted, fontSize: 13),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Flexible(
                  child: SingleChildScrollView(
                    physics: const BouncingScrollPhysics(),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (showPlay)
                          _Action(
                            icon: Icons.play_arrow_rounded,
                            label: 'Play now',
                            color: textPrimary,
                            onTap: () {
                              Navigator.pop(context);
                              if (hostContext.mounted) {
                                guardBlockedSongTap(
                                  hostContext,
                                  song,
                                  () => player.playFromSearch(song),
                                )();
                              }
                            },
                          ),
                        _Action(
                          icon: Icons.queue_play_next_rounded,
                          label: 'Play next',
                          color: textPrimary,
                          onTap: () {
                            Navigator.pop(context);
                            player.queueNext(song);
                            if (hostContext.mounted) {
                              LiquidGlassToast.show(
                                hostContext,
                                message: 'Playing next',
                                subtitle: song.title,
                                iconUrl: song.thumbnailUrl,
                              );
                            }
                          },
                        ),
                        _Action(
                          icon: Icons.queue_music_rounded,
                          label: 'Add to queue',
                          color: textPrimary,
                          onTap: () {
                            Navigator.pop(context);
                            player.addToQueue(song);
                            if (hostContext.mounted) {
                              LiquidGlassToast.show(
                                hostContext,
                                message: 'Added to queue',
                                subtitle: song.title,
                                iconUrl: song.thumbnailUrl,
                              );
                            }
                          },
                        ),
                        if (showGoToArtist)
                          _Action(
                            icon: Icons.person_outline_rounded,
                            label: 'Go to artist',
                            color: textPrimary,
                            onTap: () {
                              Navigator.pop(context);
                              if (hostContext.mounted) {
                                openArtistForSong(hostContext, song);
                              }
                            },
                          ),
                        _Action(
                          icon: liked
                              ? Icons.favorite_rounded
                              : Icons.favorite_border_rounded,
                          label: liked
                              ? 'Remove from liked songs'
                              : 'Add to liked songs',
                          color: liked ? context.kuro.accent : textPrimary,
                          onTap: () {
                            Navigator.pop(context);
                            library.toggleFavorite(song);
                          },
                        ),
                        _Action(
                          icon: songBlocked
                              ? Icons.check_circle_outline_rounded
                              : Icons.block_rounded,
                          label: songBlocked
                              ? 'Unblock song'
                              : "Don't play this song",
                          color: songBlocked
                              ? context.kuro.accent
                              : textPrimary,
                          onTap: () {
                            Navigator.pop(context);
                            if (!hostContext.mounted) return;
                            if (songBlocked) {
                              unawaited(
                                unblockSongWithToast(hostContext, song),
                              );
                            } else {
                              unawaited(blockSongWithUndo(hostContext, song));
                            }
                          },
                        ),
                        if (leadArtist.isNotEmpty)
                          _Action(
                            icon: artistBlocked
                                ? Icons.person_add_alt_1_outlined
                                : Icons.person_off_outlined,
                            label: artistBlocked
                                ? 'Unblock $leadArtist'
                                : "Don't play $leadArtist",
                            color: artistBlocked
                                ? context.kuro.accent
                                : textPrimary,
                            onTap: () {
                              Navigator.pop(context);
                              if (!hostContext.mounted) return;
                              if (artistBlocked) {
                                unawaited(
                                  unblockArtistWithToast(
                                    hostContext,
                                    name: leadArtist,
                                  ),
                                );
                              } else {
                                unawaited(
                                  blockArtistWithUndo(
                                    hostContext,
                                    name: leadArtist,
                                  ),
                                );
                              }
                            },
                          ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Action extends StatelessWidget {
  const _Action({required this.icon, required this.label, required this.color, required this.onTap});

  final IconData icon;
  final String label;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      minTileHeight: 52,
      leading: Icon(icon, color: color),
      title: Text(label, style: TextStyle(color: color, fontWeight: FontWeight.w600)),
      onTap: onTap,
    );
  }
}
