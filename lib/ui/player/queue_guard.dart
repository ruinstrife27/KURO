import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../models/song_model.dart';
import '../../providers/player_provider.dart';
import '../../providers/settings_provider.dart';
import '../glass/glass_kit.dart';
import '../settings/settings_widgets.dart';
import '../widgets/liquid_glass_toast.dart';

/// Wraps a single-song tap that would wipe a non-empty upcoming queue. When the
/// listener enabled "Ask before replacing queue" in Settings and upcoming
/// tracks exist, asks whether to Play next, Add to end, or Replace the queue.
VoidCallback guardQueueReplacement(
  BuildContext context,
  SongModel song, {
  required VoidCallback replaceAction,
}) {
  return () {
    final confirm =
        context.read<SettingsProvider?>()?.confirmReplaceQueue ?? false;
    final player = context.read<PlayerProvider?>();
    if (!confirm ||
        player == null ||
        player.upNextCount <= 0 ||
        player.currentSong?.id == song.id) {
      replaceAction();
      return;
    }

    final upcoming = player.upNextCount;
    final countLabel = upcoming == 1 ? '1 song' : '$upcoming songs';
    showGlassSheet<void>(
      context,
      title: 'Queue is active',
      builder: (sheetCtx) => SettingsCard(
        children: [
          SettingsRow(
            icon: Icons.queue_play_next_rounded,
            title: 'Play next',
            detail: 'Keep $countLabel up next and play "${song.title}" next',
            onTap: () {
              Navigator.pop(sheetCtx);
              player.queueNext(song);
              if (context.mounted) {
                LiquidGlassToast.show(
                  context,
                  message: 'Playing next',
                  subtitle: song.title,
                  iconUrl: song.thumbnailUrl,
                );
              }
            },
          ),
          SettingsRow(
            icon: Icons.playlist_add_rounded,
            title: 'Add to end of queue',
            detail: 'Queue after $countLabel',
            onTap: () {
              Navigator.pop(sheetCtx);
              player.addToQueue(song);
              if (context.mounted) {
                LiquidGlassToast.show(
                  context,
                  message: 'Added to queue',
                  subtitle: song.title,
                  iconUrl: song.thumbnailUrl,
                );
              }
            },
          ),
          SettingsRow(
            icon: Icons.play_arrow_rounded,
            title: 'Replace queue & play now',
            detail: 'Start fresh from "${song.title}"',
            onTap: () {
              Navigator.pop(sheetCtx);
              if (context.mounted) replaceAction();
            },
          ),
        ],
      ),
    );
  };
}
