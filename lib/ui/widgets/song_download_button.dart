import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../models/song_model.dart';
import '../../providers/library_provider.dart';
import '../../services/download_queue.dart';
import '../../theme/kuro_colors.dart';
import '../player/download_all.dart';
import 'liquid_glass_toast.dart';

/// A download button for one song in a list. It shows where the song stands:
/// the download arrow, a ring while it waits or is fetched, a tick once it is
/// on the phone, and a retry mark if it failed.
///
/// A tap downloads the song, cancels a download in progress, retries a failed
/// one, and on a saved song only says it is saved (removing a download is in
/// the song's menu, so a stray tap cannot delete it).
class SongDownloadButton extends StatelessWidget {
  const SongDownloadButton({
    super.key,
    required this.song,
    this.idleColor,
    this.doneColor,
    this.queue,
  });

  final SongModel song;

  /// For pages with their own palette (artist, album): the colours before and
  /// after the song is saved. The app's own colours otherwise.
  final Color? idleColor;
  final Color? doneColor;

  /// For tests; the app's shared queue by default.
  final DownloadQueue? queue;

  @override
  Widget build(BuildContext context) {
    final kuro = context.kuro;
    final q = queue ?? DownloadQueue.shared;
    final saved = context.select<LibraryProvider, bool>(
      (l) => l.downloadedSongIds.contains(song.id),
    );
    final idle = idleColor ?? kuro.inkMuted;
    final done = doneColor ?? kuro.accent;

    return ListenableBuilder(
      listenable: q,
      builder: (context, _) {
        final status = saved ? null : q.statusOf(song.id);
        final waiting =
            status == DownloadStatus.queued ||
            status == DownloadStatus.downloading;
        final failed = status == DownloadStatus.failed;

        final Widget icon = saved
            ? Icon(Icons.download_done_rounded, color: done)
            : waiting
            ? SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(strokeWidth: 2, color: done),
              )
            : failed
            ? Icon(Icons.refresh_rounded, color: kuro.danger)
            : Icon(Icons.download_for_offline_outlined, color: idle);

        return IconButton(
          tooltip: saved
              ? 'Downloaded'
              : waiting
              ? 'Cancel download'
              : failed
              ? 'Download failed, tap to retry'
              : 'Download',
          visualDensity: VisualDensity.compact,
          icon: icon,
          onPressed: () {
            final library = context.read<LibraryProvider>();
            if (saved) {
              LiquidGlassToast.show(
                context,
                message: 'Already downloaded',
                subtitle: song.title,
                icon: Icons.download_done_rounded,
              );
            } else if (waiting) {
              q.cancel(song.id);
            } else if (failed) {
              q.retry(song.id);
            } else {
              queueSongDownload(context, song, library, queue: q);
            }
          },
        );
      },
    );
  }
}
