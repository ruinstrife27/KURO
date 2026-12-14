import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../services/download_queue.dart';
import '../../services/offline_playlist_sync.dart';
import '../../theme/kuro_colors.dart';
import '../player/download_all.dart';

/// A bar at the top of the Downloads list: how far the download queue is, with
/// a way into the Downloads page, and a warning when playlists kept offline
/// cannot be fetched for lack of room. Shows nothing when there is neither.
class DownloadsStrip extends StatelessWidget {
  const DownloadsStrip({super.key, this.queue, this.lowSpace});

  /// For tests; the app's shared queue by default.
  final DownloadQueue? queue;

  /// For tests; the app's shared notice by default.
  final ValueListenable<LowSpaceNotice?>? lowSpace;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        ValueListenableBuilder<LowSpaceNotice?>(
          valueListenable: lowSpace ?? OfflinePlaylistSync.lowSpace,
          builder: (context, notice, _) =>
              notice == null ? const SizedBox.shrink() : _LowSpace(notice),
        ),
        _Progress(queue: queue),
      ],
    );
  }
}

/// "Not enough space to keep N songs offline".
class _LowSpace extends StatelessWidget {
  const _LowSpace(this.notice);

  final LowSpaceNotice notice;

  @override
  Widget build(BuildContext context) {
    final kuro = context.kuro;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: kuro.card,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: kuro.danger.withValues(alpha: 0.5)),
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
          child: Row(
            children: [
              Icon(Icons.sd_storage_rounded, color: kuro.danger, size: 22),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      notice.message,
                      style: TextStyle(
                        color: kuro.ink,
                        fontSize: 14.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${notice.detail}. Free some space and they will be '
                      'fetched on Wi-Fi.',
                      style: TextStyle(color: kuro.inkMuted, fontSize: 13),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Progress extends StatelessWidget {
  const _Progress({this.queue});

  final DownloadQueue? queue;

  @override
  Widget build(BuildContext context) {
    final q = queue ?? DownloadQueue.shared;
    final kuro = context.kuro;
    return ListenableBuilder(
      listenable: q,
      builder: (context, _) {
        final failed = q.failedCount;
        if (!q.busy && failed == 0) return const SizedBox.shrink();
        final text = q.busy
            ? (q.paused
                  ? 'Paused · ${q.doneCount} of ${q.total} saved'
                  : 'Downloading ${q.doneCount} of ${q.total}')
            : failed == 1
            ? '1 song could not be downloaded'
            : '$failed songs could not be downloaded';
        return Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
          child: Material(
            color: kuro.card,
            borderRadius: BorderRadius.circular(16),
            child: InkWell(
              borderRadius: BorderRadius.circular(16),
              onTap: () => openDownloads(context),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(
                          q.busy
                              ? Icons.downloading_rounded
                              : Icons.error_outline_rounded,
                          color: q.busy ? kuro.accent : kuro.danger,
                          size: 22,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            text,
                            style: TextStyle(
                              color: kuro.ink,
                              fontSize: 14.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        Icon(
                          Icons.chevron_right_rounded,
                          color: kuro.inkMuted,
                        ),
                      ],
                    ),
                    if (q.busy) ...[
                      const SizedBox(height: 10),
                      Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: ListenableBuilder(
                          listenable: q.progressTick,
                          builder: (context, _) => ClipRRect(
                            borderRadius: BorderRadius.circular(3),
                            child: LinearProgressIndicator(
                              value: q.overallProgress,
                              minHeight: 4,
                              color: kuro.accent,
                              backgroundColor: kuro.tint(0.1),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
