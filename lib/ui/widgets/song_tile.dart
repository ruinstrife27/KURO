import '../glass/glass_kit.dart';
import '../../theme/kuro_colors.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../models/song_model.dart';
import '../../providers/player_provider.dart';
import '../../providers/library_provider.dart';
import '../../services/artist_key.dart';
import '../../utils/formatters.dart';
import 'album_art_hero.dart';
import 'block_actions.dart';
import '../screens/artist_screen.dart';
import 'liquid_glass_toast.dart';
import 'download_badge.dart';
import 'song_download_button.dart';
import '../library/playlist_pick_scope.dart';
import '../player/download_all.dart';
import '../player/queue_guard.dart';
import '../library/song_selection.dart';
import '../../utils/haptics.dart';
import '../../theme/kuro_motion.dart';

class SongTile extends StatelessWidget {
  final SongModel song;
  final List<SongModel>? queueContext;

  /// Name of the list [queueContext] came from, shown in the queue.
  final String? queueLabel;
  final VoidCallback? onTap;

  /// A short note after the artist, such as when the song was played.
  final String? note;

  /// Shows the round "+" that adds the song to the playlist used last. Meant
  /// for lists you pick from, such as liked songs and history.
  final bool showAdd;

  /// A download button beside the add button, for lists of songs to browse.
  final bool showDownload;

  /// Adds "Remove from this playlist" to the menu, for a list that is one.
  final VoidCallback? onRemove;

  const SongTile({
    super.key,
    required this.song,
    this.queueContext,
    this.queueLabel,
    this.onTap,
    this.note,
    this.showAdd = false,
    this.showDownload = false,
    this.onRemove,
  });

  @override
  Widget build(BuildContext context) {
    // Actions only need the providers, not their changes. The player notifies
    // on every playback tick, so a tile listens to just the two facts it shows.
    final player = context.read<PlayerProvider>();
    final library = context.read<LibraryProvider>();
    final isCurrent = context.select<PlayerProvider, bool>(
      (p) => p.currentSong?.id == song.id,
    );
    final isPlaying = context.select<PlayerProvider, bool>(
      (p) => isCurrent && p.isPlaying,
    );
    final isFavorite = context.select<LibraryProvider, bool>(
      (l) => l.isFavorite(song.id),
    );
    final isDownloaded = context.select<LibraryProvider, bool>(
      (l) => l.downloadedSongIds.contains(song.id),
    );
    final isBlocked = context.select<LibraryProvider, bool>(
      (l) => l.isSongBlocked(song),
    );
    final isSongDirectlyBlocked = context.select<LibraryProvider, bool>(
      (l) => l.isSongIdBlocked(song.id),
    );
    final leadArtist = primaryArtistName(song.artist);
    final isLeadArtistBlocked = context.select<LibraryProvider, bool>(
      (l) => leadArtist.isNotEmpty && l.isArtistBlocked(name: leadArtist),
    );

    final theme = Theme.of(context);
    final primary = theme.colorScheme.primary;
    final textPrimary = context.kuro.ink;
    final textSecondary = context.kuro.inkSecondary;
    final textMuted = context.kuro.inkMuted;
    final cardSurface = context.kuro.card;

    final narrow = MediaQuery.sizeOf(context).width < 400;
    final side = narrow ? 36.0 : null;
    Widget slim(Widget button) =>
        side == null ? button : SizedBox(width: side, child: button);

    // A list that lets songs be chosen (long press) gives a selection; while
    // songs are picked for a playlist, a long press does nothing extra.
    final selection = PlaylistPickScope.maybeOf(context) == null
        ? SongSelectionScope.maybeOf(context)
        : null;
    final selecting = selection?.active ?? false;
    final chosen = selection?.contains(song.id) ?? false;

    final tile = InkWell(
      onTap: selecting
          ? () {
              KuroHaptics.tick();
              selection!.toggle(song.id);
            }
          : songTapOrPick(
              context,
              song,
              guardBlockedSongTap(
                context,
                song,
                onTap ??
                    (queueContext != null
                        ? () {
                            player.playSong(
                              song,
                              newQueue: queueContext,
                              label: queueLabel,
                            );
                            library.addToHistory(song);
                          }
                        : guardQueueReplacement(
                            context,
                            song,
                            replaceAction: () {
                              player.playFromSearch(song);
                              library.addToHistory(song);
                            },
                          )),
              ),
            ),
      onLongPress: selection == null
          ? null
          : () {
              KuroHaptics.medium();
              selection.toggle(song.id);
            },
      borderRadius: BorderRadius.circular(12),
      child: AnimatedContainer(
        duration: KuroMotion.fast,
        decoration: BoxDecoration(
          color: chosen ? context.kuro.tint(0.08) : null,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Padding(
        padding: EdgeInsets.symmetric(
          horizontal: narrow ? 12 : 16,
          vertical: 8,
        ),
        child: Row(
          children: [
            // Album art with current playing equalizer badge
            Opacity(
              opacity: isBlocked ? 0.45 : 1.0,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  AlbumArtHero(
                    imageUrl: song.thumbnailUrl,
                    size: 52,
                    borderRadius: 6,
                    showShadow: false,
                  ),
                  if (isCurrent)
                    Container(
                      width: 52,
                      height: 52,
                      decoration: BoxDecoration(
                        color: Colors.black.withOpacity(0.55),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Center(
                        child: Icon(
                          isPlaying ? Icons.equalizer : Icons.pause,
                          color: primary,
                          size: 24,
                        ),
                      ),
                    ),
                ],
              ),
            ),
            SizedBox(width: narrow ? 10 : 14),

            // Title & Artist
            Expanded(
              child: Opacity(
                opacity: isBlocked ? 0.45 : 1.0,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      song.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: isCurrent ? primary : textPrimary,
                        fontWeight: isCurrent
                            ? FontWeight.w700
                            : FontWeight.w600,
                        fontSize: 17,
                      ),
                    ),
                    const SizedBox(height: 4),
                    // What fits under the title depends on the room: the artist
                    // always, the download mark and the length only when there is
                    // space for them as well.
                    LayoutBuilder(
                      builder: (context, line) {
                        final room = line.maxWidth;
                        final showMark = room >= 72;
                        final showLength =
                            song.duration.inSeconds > 0 && room >= 128;
                        return Row(
                          children: [
                            if (isBlocked) ...[
                              Icon(
                                Icons.block_rounded,
                                size: 13,
                                color: textMuted,
                              ),
                              const SizedBox(width: 4),
                            ] else if (showMark)
                              if (isDownloaded) ...[
                                Icon(
                                  Icons.download_done,
                                  size: 14,
                                  color: primary,
                                ),
                                const SizedBox(width: 4),
                              ] else ...[
                                DownloadBadge(songId: song.id),
                              ],
                            Expanded(
                              child: Text(
                                note == null
                                    ? song.artist
                                    : '${song.artist} · $note',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: textSecondary,
                                  fontSize: 14,
                                ),
                              ),
                            ),
                            if (showLength)
                              Text(
                                Formatters.formatDuration(song.duration),
                                style: TextStyle(
                                  color: textMuted,
                                  fontSize: 13,
                                ),
                              ),
                          ],
                        );
                      },
                    ),
                  ],
                ),
              ),
            ),

            // While choosing, a round mark takes the place of the buttons.
            if (selecting)
              SizedBox(
                width: 48,
                height: 48,
                child: Center(
                  child: AnimatedSwitcher(
                    duration: KuroMotion.fast,
                    child: Icon(
                      chosen
                          ? Icons.check_circle_rounded
                          : Icons.radio_button_unchecked_rounded,
                      key: ValueKey(chosen),
                      color: chosen ? context.kuro.accent : textMuted,
                      size: 24,
                    ),
                  ),
                ),
              ),
            if (!selecting) ...[
            if (showDownload) slim(SongDownloadButton(song: song)),
            if (showAdd) slim(AddToPlaylistButton(song: song)),

            // Favorite Button
            slim(
              IconButton(
                padding: narrow ? EdgeInsets.zero : null,
                tooltip: isFavorite ? 'Remove from liked' : 'Like',
                icon: Icon(
                  isFavorite ? Icons.favorite : Icons.favorite_border,
                  color: isFavorite ? context.kuro.accent : textMuted,
                  size: 20,
                ),
                onPressed: () => library.toggleFavorite(song),
              ),
            ),

            // Options menu (Add to playlist, download, play next)
            SizedBox(
              width: side,
              child: PopupMenuButton<String>(
                padding: narrow ? EdgeInsets.zero : const EdgeInsets.all(8),
                icon: Icon(Icons.more_vert, color: textMuted, size: 20),
                color: cardSurface,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
                onSelected: (action) {
                  if (action == 'remove_from_playlist') {
                    onRemove?.call();
                    return;
                  }
                  _handleAction(context, action, song);
                },
                itemBuilder: (context) => [
                  const PopupMenuItem(
                    value: 'play_next',
                    child: Row(
                      children: [
                        Icon(Icons.queue_play_next, size: 18),
                        SizedBox(width: 12),
                        Text('Play next'),
                      ],
                    ),
                  ),
                  const PopupMenuItem(
                    value: 'go_to_artist',
                    child: Row(
                      children: [
                        Icon(Icons.person_outline_rounded, size: 18),
                        SizedBox(width: 12),
                        Text('Go to artist'),
                      ],
                    ),
                  ),
                  const PopupMenuItem(
                    value: 'add_to_playlist',
                    child: Row(
                      children: [
                        Icon(Icons.playlist_add, size: 18),
                        SizedBox(width: 12),
                        Text('Add to playlist'),
                      ],
                    ),
                  ),
                  if (onRemove != null)
                    PopupMenuItem(
                      value: 'remove_from_playlist',
                      child: Row(
                        children: [
                          Icon(
                            Icons.remove_circle_outline_rounded,
                            size: 18,
                            color: context.kuro.danger,
                          ),
                          const SizedBox(width: 12),
                          const Text('Remove from this playlist'),
                        ],
                      ),
                    ),
                  PopupMenuItem(
                    value: 'download',
                    child: Row(
                      children: [
                        Icon(
                          isDownloaded
                              ? Icons.delete_outline
                              : Icons.download_rounded,
                          size: 18,
                          color: isDownloaded ? context.kuro.danger : null,
                        ),
                        const SizedBox(width: 12),
                        Text(
                          isDownloaded
                              ? 'Remove download'
                              : 'Download for offline',
                        ),
                      ],
                    ),
                  ),
                  PopupMenuItem(
                    value: 'toggle_block_song',
                    child: Row(
                      children: [
                        Icon(
                          isSongDirectlyBlocked
                              ? Icons.check_circle_outline_rounded
                              : Icons.block_rounded,
                          size: 18,
                        ),
                        const SizedBox(width: 12),
                        Flexible(
                          child: Text(
                            isSongDirectlyBlocked
                                ? 'Unblock song'
                                : "Don't play this song",
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (leadArtist.isNotEmpty)
                    PopupMenuItem(
                      value: 'toggle_block_artist',
                      child: Row(
                        children: [
                          Icon(
                            isLeadArtistBlocked
                                ? Icons.person_add_alt_1_outlined
                                : Icons.person_off_outlined,
                            size: 18,
                          ),
                          const SizedBox(width: 12),
                          Flexible(
                            child: Text(
                              isLeadArtistBlocked
                                  ? 'Unblock $leadArtist'
                                  : "Don't play $leadArtist",
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
            ],
          ],
        ),
      ),
      ),
    );
    if (selection == null) return tile;
    return Semantics(
      selected: selecting ? chosen : null,
      onLongPressHint: selecting ? null : 'Choose songs',
      child: tile,
    );
  }

  void _handleAction(
    BuildContext context,
    String action,
    SongModel song,
  ) async {
    final player = context.read<PlayerProvider>();
    final library = context.read<LibraryProvider>();

    switch (action) {
      case 'play_next':
        player.queueNext(song);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Added "${song.title}" to play next'),
            duration: const Duration(seconds: 2),
          ),
        );
        break;

      case 'go_to_artist':
        openArtistForSong(context, song);
        break;

      case 'add_to_playlist':
        _showAddToPlaylistDialog(context, song, library);
        break;

      case 'download':
        final isDownloaded = library.downloadedSongIds.contains(song.id);
        if (isDownloaded) {
          await library.deleteDownload(song.id);
          if (!context.mounted) return;
          LiquidGlassToast.show(
            context,
            message: 'Removed from Downloads',
            subtitle: song.title,
            icon: Icons.delete_outline_rounded,
          );
        } else {
          await queueSongDownload(context, song, library);
        }
        break;

      case 'toggle_block_song':
        if (library.isSongIdBlocked(song.id)) {
          await unblockSongWithToast(context, song);
        } else {
          await blockSongWithUndo(context, song);
        }
        break;

      case 'toggle_block_artist':
        final lead = primaryArtistName(song.artist);
        if (lead.isEmpty) break;
        if (library.isArtistBlocked(name: lead)) {
          await unblockArtistWithToast(context, name: lead);
        } else {
          await blockArtistWithUndo(context, name: lead);
        }
        break;
    }
  }

  void _showAddToPlaylistDialog(
    BuildContext context,
    SongModel song,
    LibraryProvider library,
  ) {
    final theme = Theme.of(context);
    final textPrimary = context.kuro.ink;
    final textSecondary = context.kuro.inkSecondary;
    final primary = theme.colorScheme.primary;

    showGlassSheet<void>(
      context,
      title: 'Add to Playlist',
      builder: (ctx) {
        if (library.playlists.isEmpty) {
          return Padding(
            padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 4),
            child: Text(
              'No playlists yet. Create one in the Library tab!',
              style: TextStyle(color: textSecondary),
            ),
          );
        }
        return ListView(
          shrinkWrap: true,
          children: [
            for (final pl in library.playlists)
              ListTile(
                leading: Icon(Icons.music_note, color: primary),
                title: Text(
                  pl.title,
                  style: TextStyle(
                    color: textPrimary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                subtitle: Text(
                  '${pl.songs.length} songs',
                  style: TextStyle(color: textSecondary),
                ),
                onTap: () {
                  library.addSongToPlaylist(pl.id, song);
                  Navigator.pop(ctx);
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text('Added to ${pl.title}')),
                  );
                },
              ),
          ],
        );
      },
    );
  }
}
