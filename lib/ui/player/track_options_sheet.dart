import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../models/song_model.dart';
import '../../providers/library_provider.dart';
import '../../providers/player_provider.dart';
import '../../services/artist_key.dart';
import '../../theme/kuro_colors.dart';
import '../../utils/haptics.dart';
import '../glass/glass_kit.dart';
import '../screens/artist_screen.dart';
import '../settings/settings_widgets.dart';
import '../widgets/block_actions.dart';
import '../widgets/bouncing_widget.dart';
import '../widgets/custom_equalizer_sheet.dart';
import '../widgets/kuro_image.dart';
import '../widgets/liquid_glass_toast.dart';
import 'lyrics_sheet.dart';
import 'song_info_sheet.dart';
import 'track_actions.dart';

/// The link that opens [song] online.
String songLink(SongModel song) =>
    'https://music.youtube.com/watch?v=${song.id}';

/// The menu of the playing song: who it is (with its heart), a quiet row of the
/// things done most, and the rest as inset rows with a line saying what each does.
Future<void> showTrackOptions(
  BuildContext context, {
  required VoidCallback onOpenQueue,
}) {
  return showGlassSheet<void>(
    context,
    builder: (_) => _OptionsBody(host: context, onOpenQueue: onOpenQueue),
  );
}

class _OptionsBody extends StatelessWidget {
  const _OptionsBody({required this.host, required this.onOpenQueue});

  /// The screen that opened the sheet; actions run against it after the sheet closes.
  final BuildContext host;
  final VoidCallback onOpenQueue;

  @override
  Widget build(BuildContext context) {
    final player = context.watch<PlayerProvider>();
    final library = context.watch<LibraryProvider>();
    final song = player.currentSong;
    if (song == null) return const SizedBox(height: 80);

    final liked = library.isFavorite(song.id);
    final saved = library.downloadedSongIds.contains(song.id);
    final timer = player.sleepTimerRemaining;

    /// Closes the sheet, then runs [action] against the screen below.
    VoidCallback then(VoidCallback action) => () {
      Navigator.pop(context);
      if (host.mounted) action();
    };

    return ListView(
      shrinkWrap: true,
      padding: const EdgeInsets.only(bottom: 8),
      children: [
        _Header(
          song: song,
          liked: liked,
          onLike: () => library.toggleFavorite(song),
        ),
        const SizedBox(height: 16),
        Row(
          children: [
            Expanded(
              child: _QuickAction(
                icon: saved
                    ? Icons.offline_pin_rounded
                    : Icons.download_rounded,
                label: saved ? 'Saved' : 'Download',
                active: saved,
                onTap: then(() => toggleDownload(host, song, library)),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: _QuickAction(
                icon: Icons.playlist_add_rounded,
                label: 'Playlist',
                onTap: then(() => showAddToPlaylistSheet(host, song, library)),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: _QuickAction(
                icon: timer == null && !player.stopAtEndOfSong
                    ? Icons.timer_outlined
                    : Icons.timer_rounded,
                label: player.stopAtEndOfSong
                    ? 'Song end'
                    : (timer == null ? 'Sleep' : '${timer.inMinutes + 1} min'),
                active: timer != null || player.stopAtEndOfSong,
                onTap: then(() => showSleepTimerSheet(host, player)),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: _QuickAction(
                icon: Icons.link_rounded,
                label: 'Copy link',
                onTap: then(() async {
                  await Clipboard.setData(ClipboardData(text: songLink(song)));
                  if (host.mounted) {
                    LiquidGlassToast.show(host, message: 'Link copied');
                  }
                }),
              ),
            ),
          ],
        ),
        SettingsCard(
          children: [
            SettingsRow(
              icon: Icons.person_rounded,
              title: 'Go to artist',
              detail: song.artist,
              onTap: then(() => openArtistForSong(host, song)),
            ),
            SettingsRow(
              icon: Icons.lyrics_rounded,
              title: 'Lyrics',
              detail: player.isLoadingLyrics
                  ? 'Looking for lyrics'
                  : (player.lyricsSourceLabel ??
                        'Not found. Search for the right ones'),
              onTap: then(() => showLyricsSheet(host)),
            ),
            SettingsRow(
              icon: Icons.info_outline_rounded,
              title: 'Song info',
              detail: 'Album, year and your plays',
              onTap: then(() => showSongInfo(host, song)),
            ),
            SettingsRow(
              icon: Icons.queue_music_rounded,
              title: 'Up next',
              detail: player.upNextCount == 1
                  ? '1 song after this'
                  : '${player.upNextCount} songs after this',
              onTap: then(onOpenQueue),
            ),
            SettingsRow(
              icon: Icons.tune_rounded,
              title: 'Equalizer',
              detail: !player.equalizerSupported
                  ? 'Not available on this device'
                  : player.isEqualizerEnabled
                  ? 'On, ${player.equalizerPreset}'
                  : 'Off, tune five bands',
              onTap: then(() => CustomEqualizerSheet.show(host)),
            ),
          ],
        ),
        SettingsCard(
          children: [
            SettingsRow(
              icon: Icons.block_rounded,
              title: "Don't play this song",
              detail: 'Skip now and hide from radio',
              onTap: then(() => unawaited(blockSongWithUndo(host, song))),
            ),
            if (primaryArtistName(song.artist).isNotEmpty)
              SettingsRow(
                icon: Icons.person_off_outlined,
                title: "Don't play this artist",
                detail: primaryArtistName(song.artist),
                onTap: then(
                  () => unawaited(
                    blockArtistWithUndo(
                      host,
                      name: primaryArtistName(song.artist),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ],
    );
  }
}

/// The song: its cover, title and artist, and the heart at the right.
class _Header extends StatelessWidget {
  const _Header({
    required this.song,
    required this.liked,
    required this.onLike,
  });

  final SongModel song;
  final bool liked;
  final VoidCallback onLike;

  @override
  Widget build(BuildContext context) {
    final kuro = context.kuro;
    return Row(
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(10),
          child: SizedBox(
            width: 60,
            height: 60,
            child: KuroImage(song.thumbnailUrl),
          ),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                song.title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: kuro.ink,
                  fontSize: 18,
                  height: 1.15,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.4,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                song.artist,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: kuro.inkSecondary, fontSize: 14),
              ),
            ],
          ),
        ),
        GlassIconButton(
          icon: liked ? Icons.favorite_rounded : Icons.favorite_border_rounded,
          label: liked ? 'Liked' : 'Like',
          selected: liked,
          onTap: onLike,
          size: 48,
        ),
      ],
    );
  }
}

/// One of the things done most: an icon over a short word on a faint tint, lit
/// in the accent when it is on.
class _QuickAction extends StatelessWidget {
  const _QuickAction({
    required this.icon,
    required this.label,
    required this.onTap,
    this.active = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool active;

  @override
  Widget build(BuildContext context) {
    final kuro = context.kuro;
    final color = active ? kuro.accent : kuro.ink;
    return Semantics(
      button: true,
      label: label,
      child: ExcludeSemantics(
        child: BouncingWidget(
          onTap: () {
            KuroHaptics.tick();
            onTap();
          },
          scaleFactor: 0.95,
          child: Container(
            height: 76,
            decoration: BoxDecoration(
              color: kuro.tint(kuro.isLight ? 0.06 : 0.08),
              borderRadius: BorderRadius.circular(16),
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(icon, color: color, size: 24),
                const SizedBox(height: 6),
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: color,
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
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
