import 'dart:async';
import 'package:flutter/material.dart';

import '../../models/playlist_model.dart';
import '../../models/song_model.dart';
import '../../providers/library_provider.dart';
import '../../providers/player_provider.dart';
import '../../services/sleep_timer_rules.dart';
import '../../theme/kuro_colors.dart';
import '../../utils/haptics.dart';
import '../glass/glass_kit.dart';
import '../library/new_playlist_dialog.dart';
import '../widgets/liquid_glass_toast.dart';
import 'download_all.dart';

/// The actions the player offers on the song that is playing. Each takes the
/// screen's [context] to show its confirmation on; none keeps it past an await
/// without checking it is still mounted.

/// Downloads [song] for offline listening, or removes the download. The
/// download goes into the shared queue; its progress shows in the notification
/// and on the Downloads page.
Future<void> toggleDownload(
  BuildContext context,
  SongModel song,
  LibraryProvider library,
) async {
  if (library.downloadedSongIds.contains(song.id)) {
    await library.deleteDownload(song.id);
    if (!context.mounted) return;
    LiquidGlassToast.show(
      context,
      message: 'Removed from Downloads',
      subtitle: song.title,
      icon: Icons.delete_outline_rounded,
    );
    return;
  }
  // On mobile data this waits for Wi-Fi or asks first, depending on Settings.
  await queueSongDownload(context, song, library);
}

/// Starts the sleep timer for [minutes] (with the fade-out the listener chose
/// in Settings) and says so.
void startSleepTimer(
  BuildContext context,
  PlayerProvider player,
  int minutes,
) {
  player.setSleepTimer(
    Duration(minutes: minutes),
    fadeOut: player.sleepFadeOut,
  );
  LiquidGlassToast.show(
    context,
    message: 'Sleep timer set for ${SleepTimerRules.label(minutes)}',
    icon: Icons.timer_outlined,
    accentColor: context.kuro.accent,
  );
}

/// Asks for any length from 5 minutes to 8 hours.
Future<void> showCustomSleepTimerSheet(
  BuildContext context,
  PlayerProvider player,
) {
  var minutes = player.sleepDefaultMinutes == SleepTimerRules.endOfSong
      ? SleepTimerRules.defaultMinutes
      : SleepTimerRules.clampMinutes(player.sleepDefaultMinutes);
  return showGlassSheet<void>(
    context,
    title: 'Custom time',
    scrollControlled: false,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setState) {
        final kuro = ctx.kuro;
        void change(int value) =>
            setState(() => minutes = SleepTimerRules.clampMinutes(value));
        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                GlassIconButton(
                  icon: Icons.remove_rounded,
                  label: 'Shorter',
                  onTap: () => change(minutes - SleepTimerRules.stepMinutes),
                ),
                Expanded(
                  child: Text(
                    SleepTimerRules.label(minutes),
                    key: const ValueKey('sleep_custom_value'),
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: kuro.ink,
                      fontSize: 34,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.6,
                    ),
                  ),
                ),
                GlassIconButton(
                  icon: Icons.add_rounded,
                  label: 'Longer',
                  onTap: () => change(minutes + SleepTimerRules.stepMinutes),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Slider(
              value: minutes.toDouble(),
              min: SleepTimerRules.minMinutes.toDouble(),
              max: SleepTimerRules.maxMinutes.toDouble(),
              divisions:
                  (SleepTimerRules.maxMinutes - SleepTimerRules.minMinutes) ~/
                  SleepTimerRules.stepMinutes,
              onChanged: (v) => change(
                (v / SleepTimerRules.stepMinutes).round() *
                    SleepTimerRules.stepMinutes,
              ),
            ),
            const SizedBox(height: 8),
            GlassButton(
              label: 'Start timer',
              icon: Icons.timer_outlined,
              primary: true,
              expand: true,
              onTap: () {
                Navigator.pop(ctx);
                if (context.mounted) startSleepTimer(context, player, minutes);
              },
            ),
            const SizedBox(height: 8),
          ],
        );
      },
    ),
  );
}

/// Asks how long to play before stopping.
Future<void> showSleepTimerSheet(BuildContext context, PlayerProvider player) {
  return showGlassSheet<void>(
    context,
    title: 'Sleep timer',
    scrollControlled: false,
    builder: (ctx) {
      final kuro = ctx.kuro;
      final remaining = player.sleepTimerRemaining;
      final stoppingAtSongEnd = player.stopAtEndOfSong;
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 0, 4, 16),
            child: Text(
              stoppingAtSongEnd
                  ? 'Stops when this song ends. Choose a time to change it.'
                  : remaining == null
                  ? 'Playback stops by itself after the time you choose.'
                  : 'Stops in ${remaining.inMinutes + 1} min. Choose another time to change it.',
              style: TextStyle(
                color: kuro.inkSecondary,
                fontSize: 13.5,
                height: 1.3,
              ),
            ),
          ),
          // Two rows of three. The length chosen in Settings is the filled one.
          for (
            var row = 0;
            row < SleepTimerRules.choices.length;
            row += 3
          ) ...[
            if (row > 0) const SizedBox(height: 8),
            Row(
              children: [
                for (var i = row; i < row + 3; i++) ...[
                  if (i > row) const SizedBox(width: 8),
                  Expanded(
                    child: GlassButton(
                      label: SleepTimerRules.shortLabel(
                        SleepTimerRules.choices[i],
                      ),
                      height: 52,
                      expand: true,
                      primary:
                          SleepTimerRules.choices[i] ==
                          player.sleepDefaultMinutes,
                      onTap: () {
                        Navigator.pop(ctx);
                        if (context.mounted) {
                          startSleepTimer(
                            context,
                            player,
                            SleepTimerRules.choices[i],
                          );
                        }
                      },
                    ),
                  ),
                ],
              ],
            ),
          ],
          const SizedBox(height: 8),
          GlassButton(
            label: 'Custom time',
            icon: Icons.tune_rounded,
            expand: true,
            onTap: () {
              Navigator.pop(ctx);
              if (context.mounted) showCustomSleepTimerSheet(context, player);
            },
          ),
          if (player.currentSong != null ||
              player.duration > player.position) ...[
            const SizedBox(height: 8),
            GlassButton(
              label: 'When this song ends',
              icon: Icons.music_note_rounded,
              primary:
                  stoppingAtSongEnd ||
                  (remaining == null &&
                      player.sleepDefaultMinutes == SleepTimerRules.endOfSong),
              expand: true,
              onTap: () {
                player.setStopAtEndOfSong(true);
                Navigator.pop(ctx);
                if (context.mounted) {
                  LiquidGlassToast.show(
                    context,
                    message: 'Stopping when this song ends',
                    icon: Icons.timer_outlined,
                    accentColor: kuro.accent,
                  );
                }
              },
            ),
          ],
          if (remaining != null || stoppingAtSongEnd) ...[
            const SizedBox(height: 12),
            GlassButton(
              label: 'Turn off timer',
              icon: Icons.timer_off_rounded,
              danger: true,
              expand: true,
              onTap: () {
                player.setSleepTimer(null);
                Navigator.pop(ctx);
                if (context.mounted) {
                  LiquidGlassToast.show(
                    context,
                    message: 'Sleep timer cancelled',
                    icon: Icons.timer_off_rounded,
                  );
                }
              },
            ),
          ],
          const SizedBox(height: 8),
        ],
      );
    },
  );
}

/// Lists the listener's playlists to put [song] in. Tapping a playlist adds the
/// song (tap again to take it out) and the sheet stays open, so a song can go
/// into several playlists in one go. The playlist used last is on top.
Future<void> showAddToPlaylistSheet(
  BuildContext context,
  SongModel song,
  LibraryProvider library,
) {
  return showGlassSheet<void>(
    context,
    title: 'Add to playlist',
    builder: (ctx) => _AddToPlaylistBody(song: song, library: library),
  );
}

class _AddToPlaylistBody extends StatefulWidget {
  const _AddToPlaylistBody({required this.song, required this.library});

  final SongModel song;
  final LibraryProvider library;

  @override
  State<_AddToPlaylistBody> createState() => _AddToPlaylistBodyState();
}

class _AddToPlaylistBodyState extends State<_AddToPlaylistBody> {
  /// Past this many playlists a filter field appears.
  static const _filterFrom = 6;

  String _filter = '';

  Future<void> _toggle(PlaylistModel pl, bool has) async {
    final library = widget.library;
    KuroHaptics.tick();
    if (has) {
      await library.removeSongsFromPlaylist(pl.id, {widget.song.id});
    } else {
      await library.addSongsToPlaylist(pl.id, [widget.song]);
      await library.rememberPlaylist(pl.id);
    }
  }

  Future<void> _create() async {
    final title = await showNewPlaylistDialog(context);
    if (title == null) return;
    final id = await widget.library.createPlaylist(title);
    await widget.library.addSongsToPlaylist(id, [widget.song]);
    await widget.library.rememberPlaylist(id);
  }

  @override
  Widget build(BuildContext context) {
    final kuro = context.kuro;
    return ListenableBuilder(
      listenable: widget.library,
      builder: (context, _) {
        final all = widget.library.playlists;
        final lastId = widget.library.lastUsedPlaylist?.id;
        final ordered = [
          ...all.where((p) => p.id == lastId),
          ...all.where((p) => p.id != lastId),
        ];
        final needle = _filter.trim().toLowerCase();
        final playlists = needle.isEmpty
            ? ordered
            : ordered
                  .where((p) => p.title.toLowerCase().contains(needle))
                  .toList();
        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            GlassButton(
              label: 'New playlist',
              icon: Icons.add_rounded,
              expand: true,
              primary: true,
              onTap: _create,
            ),
            if (all.length > _filterFrom) ...[
              const SizedBox(height: 10),
              TextField(
                onChanged: (v) => setState(() => _filter = v),
                style: TextStyle(color: kuro.ink, fontSize: 14),
                decoration: InputDecoration(
                  hintText: 'Find a playlist',
                  hintStyle: TextStyle(color: kuro.inkMuted, fontSize: 14),
                  prefixIcon: Icon(
                    Icons.search_rounded,
                    color: kuro.inkMuted,
                    size: 20,
                  ),
                  filled: true,
                  isDense: true,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: BorderSide.none,
                  ),
                ),
              ),
            ],
            const SizedBox(height: 10),
            if (all.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 22),
                child: Text(
                  'No playlists yet. Make the first one above.',
                  style: TextStyle(color: kuro.inkMuted, fontSize: 13.5),
                ),
              )
            else
              Flexible(
                child: ListView.builder(
                  shrinkWrap: true,
                  itemCount: playlists.length,
                  itemBuilder: (_, i) {
                    final pl = playlists[i];
                    final has = pl.songs.any((s) => s.id == widget.song.id);
                    return ListTile(
                      contentPadding: const EdgeInsets.symmetric(horizontal: 6),
                      minVerticalPadding: 10,
                      leading: Container(
                        width: 44,
                        height: 44,
                        decoration: BoxDecoration(
                          color: kuro.accent.withOpacity(0.16),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Icon(
                          Icons.music_note_rounded,
                          color: kuro.accent,
                          size: 22,
                        ),
                      ),
                      title: Text(
                        pl.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: kuro.ink,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      subtitle: Text(
                        pl.id == lastId
                            ? '${pl.songs.length} songs · used last'
                            : '${pl.songs.length} songs',
                        style: TextStyle(color: kuro.inkMuted, fontSize: 12.5),
                      ),
                      trailing: Icon(
                        has
                            ? Icons.check_circle_rounded
                            : Icons.add_circle_outline_rounded,
                        color: has ? kuro.accent : kuro.inkMuted,
                      ),
                      onTap: () => _toggle(pl, has),
                    );
                  },
                ),
              ),
            const SizedBox(height: 8),
            GlassButton(
              label: 'Done',
              expand: true,
              onTap: () => Navigator.of(context).pop(),
            ),
          ],
        );
      },
    );
  }
}
