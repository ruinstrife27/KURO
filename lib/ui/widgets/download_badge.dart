import 'package:flutter/material.dart';

import '../../services/download_queue.dart';
import '../../theme/kuro_colors.dart';

/// A small mark beside a song for where it stands in the download queue: a
/// clock while it waits, a ring while it is fetched, a red dot when it failed.
/// Nothing at all for a song that is not in the queue.
class DownloadBadge extends StatelessWidget {
  const DownloadBadge({super.key, required this.songId, this.queue});

  final String songId;

  /// For tests; the app's shared queue by default.
  final DownloadQueue? queue;

  @override
  Widget build(BuildContext context) {
    final q = queue ?? DownloadQueue.shared;
    final kuro = context.kuro;
    return ListenableBuilder(
      listenable: q,
      builder: (context, _) {
        final status = q.statusOf(songId);
        final Widget? mark = switch (status) {
          DownloadStatus.queued => Icon(
            Icons.schedule_rounded,
            size: 14,
            color: kuro.inkMuted,
          ),
          DownloadStatus.downloading => SizedBox(
            width: 13,
            height: 13,
            child: CircularProgressIndicator(
              strokeWidth: 2,
              color: kuro.accent,
            ),
          ),
          DownloadStatus.failed => Icon(
            Icons.error_outline_rounded,
            size: 14,
            color: kuro.danger,
          ),
          _ => null,
        };
        if (mark == null) return const SizedBox.shrink();
        return Padding(
          padding: const EdgeInsets.only(right: 4),
          child: Semantics(
            label: switch (status) {
              DownloadStatus.queued => 'Waiting to download',
              DownloadStatus.downloading => 'Downloading',
              _ => 'Download failed',
            },
            child: mark,
          ),
        );
      },
    );
  }
}
