import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../models/song_model.dart';
import '../../providers/library_provider.dart';
import '../../services/download_queue.dart';
import '../glass/glass_kit.dart';
import 'download_all.dart';

/// "Download all" for a list of songs: saves every song not on the phone yet.
/// It shows how far the download of these songs is, and ticks once everything
/// is saved.
class DownloadAllButton extends StatelessWidget {
  const DownloadAllButton({
    super.key,
    required this.songs,
    this.playlistTitle,
    this.queue,
    this.size = 42,
    this.iconSize = 24,
  });

  final List<SongModel> songs;

  /// The name of the playlist being downloaded, shown in completion notifications.
  final String? playlistTitle;

  /// For tests; the app's shared queue by default.
  final DownloadQueue? queue;

  final double size;
  final double iconSize;

  @override
  Widget build(BuildContext context) {
    final q = queue ?? DownloadQueue.shared;
    final downloaded = context.select<LibraryProvider, Set<String>>(
      (l) => l.downloadedSongIds,
    );
    return ListenableBuilder(
      listenable: q,
      builder: (context, _) {
        final missing = notYetDownloaded(songs, downloaded);
        final allSaved = songs.isNotEmpty && missing.isEmpty;
        // Only the songs of this list count: another playlist downloading
        // does not make this button look busy.
        var waiting = 0;
        var inQueue = 0;
        for (final s in songs) {
          final status = q.statusOf(s.id);
          if (status == null) continue;
          inQueue++;
          if (status == DownloadStatus.queued ||
              status == DownloadStatus.downloading) {
            waiting++;
          }
        }
        final running = waiting > 0;
        final label = running
            ? 'Downloading ${inQueue - waiting} of $inQueue'
            : allSaved
            ? 'All downloaded'
            : 'Download all';
        return GlassIconButton(
          icon: running
              ? Icons.downloading_rounded
              : allSaved
              ? Icons.download_done_rounded
              : Icons.download_for_offline_outlined,
          label: label,
          selected: allSaved,
          size: size,
          iconSize: iconSize,
          onTap: () => downloadAllOffline(
            context,
            songs,
            context.read<LibraryProvider>(),
            playlistTitle: playlistTitle,
            queue: q,
          ),
        );
      },
    );
  }
}
