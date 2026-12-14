import 'package:flutter/material.dart';

import '../../services/download_queue.dart';
import '../../services/storage_service.dart';
import '../../theme/kuro_colors.dart';
import '../../utils/formatters.dart';
import '../glass/glass_kit.dart';
import '../widgets/kuro_image.dart';
import '../brand/kuro_cat.dart';
import 'playlist_storage_screen.dart';

/// The route to the Downloads page, named so a second tap on a notification
/// does not stack another copy on top of it.
Route<void> downloadsRoute() => MaterialPageRoute<void>(
  settings: const RouteSettings(name: downloadsRouteName),
  builder: (_) => const DownloadsScreen(),
);

const downloadsRouteName = '/downloads';

/// The download queue: what is being fetched and how far, what waits, what
/// failed (with a way to retry), and a way to pause or give up.
class DownloadsScreen extends StatefulWidget {
  const DownloadsScreen({super.key, this.queue, this.storage});

  /// For tests; the app's shared queue by default.
  final DownloadQueue? queue;
  final StorageService? storage;

  @override
  State<DownloadsScreen> createState() => _DownloadsScreenState();
}

class _DownloadsScreenState extends State<DownloadsScreen> {
  late final DownloadQueue _queue = widget.queue ?? DownloadQueue.shared;
  int? _usedBytes;
  int _sizedAtDone = -1;

  Future<void> _measure() async {
    final bytes = await (widget.storage ?? StorageService())
        .getDownloadedCacheSizeBytes();
    if (mounted) setState(() => _usedBytes = bytes);
  }

  @override
  Widget build(BuildContext context) {
    final kuro = context.kuro;
    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      body: SafeArea(
        child: ListenableBuilder(
          listenable: _queue,
          builder: (context, _) {
            // Measured again each time another song lands.
            if (_sizedAtDone != _queue.doneCount) {
              _sizedAtDone = _queue.doneCount;
              WidgetsBinding.instance.addPostFrameCallback((_) => _measure());
            }
            // What is happening now first, then what waits, and the songs
            // already saved last so the whole run stays in view.
            final all = _queue.tasks;
            final shown = [
              for (final s in const [
                DownloadStatus.downloading,
                DownloadStatus.failed,
                DownloadStatus.queued,
                DownloadStatus.done,
              ])
                for (final t in all)
                  if (t.status == s) t,
            ];
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 8, 20, 4),
                  child: Row(
                    children: [
                      const GlassBackButton(),
                      const SizedBox(width: 12),
                      Text(
                        'Downloads',
                        style: TextStyle(
                          color: kuro.ink,
                          fontSize: 28,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -1,
                        ),
                      ),
                    ],
                  ),
                ),
                _Summary(queue: _queue, usedBytes: _usedBytes),
                const SizedBox(height: 4),
                Expanded(
                  child: shown.isEmpty
                      ? _Empty(finished: _queue.doneCount)
                      : ListView.builder(
                          padding: const EdgeInsets.only(bottom: 140),
                          physics: const BouncingScrollPhysics(),
                          itemCount: shown.length,
                          itemBuilder: (context, i) =>
                              _TaskRow(queue: _queue, task: shown[i]),
                        ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _Summary extends StatelessWidget {
  const _Summary({required this.queue, required this.usedBytes});

  final DownloadQueue queue;
  final int? usedBytes;

  @override
  Widget build(BuildContext context) {
    final kuro = context.kuro;
    final busy = queue.busy;
    final failed = queue.failedCount;
    final headline = busy
        ? (queue.paused
              ? 'Paused · ${queue.doneCount} of ${queue.total} saved'
              : 'Downloading ${queue.doneCount} of ${queue.total}')
        : failed > 0
        ? '${queue.doneCount} saved, $failed failed'
        : queue.doneCount > 0
        ? 'All ${queue.doneCount} saved'
        : 'Nothing downloading';
    final used = usedBytes == null
        ? null
        : '${Formatters.formatBytes(usedBytes!)} used on this phone';
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 8),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: kuro.card,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: kuro.tint(0.08)),
        ),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                headline,
                style: TextStyle(
                  color: kuro.ink,
                  fontSize: 17,
                  fontWeight: FontWeight.w800,
                ),
              ),
              if (queue.label != null && busy)
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Text(
                    queue.label!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: kuro.inkMuted, fontSize: 13.5),
                  ),
                ),
              if (busy) ...[
                const SizedBox(height: 12),
                ListenableBuilder(
                  listenable: queue.progressTick,
                  builder: (context, _) => ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: LinearProgressIndicator(
                      value: queue.overallProgress,
                      minHeight: 6,
                      color: kuro.accent,
                      backgroundColor: kuro.tint(0.1),
                    ),
                  ),
                ),
              ],
              if (used != null)
                Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: Text(
                    used,
                    style: TextStyle(color: kuro.inkMuted, fontSize: 13),
                  ),
                ),
              Align(
                alignment: Alignment.centerLeft,
                child: FlatTextButton(
                  label: 'Storage by playlist',
                  fontSize: 14,
                  color: kuro.accent,
                  onTap: () => openPlaylistStorage(context),
                ),
              ),
              if (busy || failed > 0) ...[
                const SizedBox(height: 12),
                Wrap(
                  spacing: 10,
                  runSpacing: 8,
                  children: [
                    if (busy)
                      GlassButton(
                        label: queue.paused ? 'Resume' : 'Pause',
                        icon: queue.paused
                            ? Icons.play_arrow_rounded
                            : Icons.pause_rounded,
                        primary: true,
                        onTap: queue.paused ? queue.resume : queue.pause,
                      ),
                    if (failed > 0)
                      GlassButton(
                        label: failed == 1 ? 'Retry 1 failed' : 'Retry $failed failed',
                        icon: Icons.refresh_rounded,
                        primary: !busy,
                        onTap: queue.retryFailed,
                      ),
                    if (busy)
                      GlassButton(
                        label: 'Cancel all',
                        icon: Icons.close_rounded,
                        danger: true,
                        onTap: queue.cancelAll,
                      ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _Empty extends StatelessWidget {
  const _Empty({required this.finished});

  final int finished;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: CatEmpty(
        title: finished > 0 ? 'Everything is saved' : 'No downloads waiting',
        detail: 'Use the download button on a song or playlist',
      ),
    );
  }
}

class _TaskRow extends StatelessWidget {
  const _TaskRow({required this.queue, required this.task});

  final DownloadQueue queue;
  final DownloadTask task;

  @override
  Widget build(BuildContext context) {
    final kuro = context.kuro;
    final song = task.song;
    final failed = task.status == DownloadStatus.failed;
    final downloading = task.status == DownloadStatus.downloading;
    final done = task.status == DownloadStatus.done;
    final noSpace = failed && task.failure == DownloadFailure.noSpace;
    String statusText() {
      if (failed) return (task.failure ?? DownloadFailure.unknown).label;
      if (done) return 'Saved';
      if (downloading && task.waitingToRetry) return 'Trying again soon';
      if (downloading) {
        // How far this song is; plain "Downloading" until the size is known.
        final percent = (task.progress * 100).floor();
        return task.progress > 0 ? 'Downloading · $percent%' : 'Downloading';
      }
      return queue.paused ? 'Paused' : 'Waiting';
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 6, 8, 6),
      child: Row(
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: KuroImage(
              song.thumbnailUrl,
              width: 48,
              height: 48,
              fallback: Container(
                width: 48,
                height: 48,
                color: kuro.card,
                child: const Icon(Icons.music_note, size: 20),
              ),
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  song.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: kuro.ink,
                    fontSize: 15.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 2),
                ListenableBuilder(
                  listenable: downloading ? queue.progressTick : queue,
                  builder: (context, _) => Text(
                    '${song.artist} · ${statusText()}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: failed
                          ? kuro.danger
                          : done
                          ? kuro.accent
                          : kuro.inkMuted,
                      fontSize: 13,
                    ),
                  ),
                ),
                if (downloading)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: ListenableBuilder(
                      listenable: queue.progressTick,
                      builder: (context, _) => ClipRRect(
                        borderRadius: BorderRadius.circular(3),
                        child: LinearProgressIndicator(
                          value: task.progress > 0 ? task.progress : null,
                          minHeight: 4,
                          color: kuro.accent,
                          backgroundColor: kuro.tint(0.1),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          if (noSpace)
            IconButton(
              tooltip: 'Free up space',
              icon: Icon(Icons.storage_rounded, color: kuro.ink),
              onPressed: () => openPlaylistStorage(context),
            )
          else if (failed)
            IconButton(
              tooltip: 'Retry',
              icon: Icon(Icons.refresh_rounded, color: kuro.ink),
              onPressed: () => queue.retry(song.id),
            ),
          if (done)
            Padding(
              padding: const EdgeInsets.all(12),
              child: Icon(
                Icons.check_circle_rounded,
                color: kuro.accent,
                size: 22,
              ),
            )
          else
            IconButton(
              tooltip: failed ? 'Remove' : 'Cancel',
              icon: Icon(Icons.close_rounded, color: kuro.inkMuted),
              onPressed: () => failed
                  ? queue.dismissFailed(song.id)
                  : queue.cancel(song.id),
            ),
        ],
      ),
    );
  }
}
