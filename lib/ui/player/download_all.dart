import 'package:flutter/material.dart';

import '../../models/song_model.dart';
import '../../providers/library_provider.dart';
import '../../services/download_queue.dart';
import '../../services/free_space.dart';
import '../../services/storage_service.dart';
import '../../theme/kuro_colors.dart';
import '../../utils/formatters.dart';
import '../screens/downloads_screen.dart';
import '../widgets/liquid_glass_toast.dart';
import 'download_gate.dart';

/// The songs of [songs] that are not on the phone yet, each once.
List<SongModel> notYetDownloaded(
  List<SongModel> songs,
  Set<String> downloadedIds,
) {
  final seen = <String>{};
  return [
    for (final s in songs)
      if (s.id.isNotEmpty && !downloadedIds.contains(s.id) && seen.add(s.id)) s,
  ];
}

/// Opens the page that shows what is downloading.
void openDownloads(BuildContext context) {
  Navigator.of(context).push(downloadsRoute());
}

/// Puts every song of a playlist in the download queue.
///
/// Songs already on the phone, or already waiting, are skipped. On mobile data
/// it waits for Wi-Fi or asks first, as a single download does (once for the
/// whole list). It returns as soon as the songs are in line: the queue, the
/// notification and the Downloads page say how it goes. [queue] is for tests.
Future<void> downloadAllOffline(
  BuildContext context,
  List<SongModel> songs,
  LibraryProvider library, {
  String? playlistTitle,
  DownloadQueue? queue,
}) async {
  final q = queue ?? DownloadQueue.shared;
  final todo = notYetDownloaded(songs, library.downloadedSongIds);
  if (todo.isEmpty) {
    LiquidGlassToast.show(
      context,
      message: songs.isEmpty ? 'Nothing to download' : 'Already downloaded',
      subtitle: songs.isEmpty ? null : 'Every song is on this phone',
      icon: Icons.download_done_rounded,
    );
    return;
  }
  if (!await mayDownloadNow(context)) return;
  if (!context.mounted) return;
  if (!await haveRoomFor(context, todo)) return;
  final size = Formatters.formatBytes(
    FreeSpace.estimate(
      todo,
      await StorageService().getEffectiveDownloadQuality(),
    ),
  );
  if (!context.mounted) return;

  final added = q.enqueue(
    todo,
    label: playlistTitle,
    skip: library.downloadedSongIds,
  );
  if (added == 0) {
    LiquidGlassToast.show(
      context,
      message: 'Already downloading',
      subtitle: '${q.doneCount} of ${q.total} saved so far',
      icon: Icons.downloading_rounded,
      actionLabel: 'View',
      onAction: () {
        if (context.mounted) openDownloads(context);
      },
      duration: const Duration(seconds: 4),
    );
    return;
  }
  LiquidGlassToast.show(
    context,
    message: added == 1 ? 'Downloading 1 song' : 'Downloading $added songs',
    subtitle: [
      if (playlistTitle != null && playlistTitle.isNotEmpty)
        playlistTitle
      else
        'Added to the download queue',
      'about $size',
    ].join(' · '),
    icon: Icons.downloading_rounded,
    isLoading: true,
    actionLabel: 'View',
    onAction: () {
      if (context.mounted) openDownloads(context);
    },
    duration: const Duration(seconds: 4),
  );
}

/// Puts one song in the download queue. Asks first on mobile data.
Future<void> queueSongDownload(
  BuildContext context,
  SongModel song,
  LibraryProvider library, {
  DownloadQueue? queue,
}) async {
  final q = queue ?? DownloadQueue.shared;
  if (library.downloadedSongIds.contains(song.id)) return;
  if (!await mayDownloadNow(context)) return;
  if (!context.mounted) return;
  if (!await haveRoomFor(context, [song])) return;
  if (!context.mounted) return;
  final added = q.enqueue([song], skip: library.downloadedSongIds);
  LiquidGlassToast.show(
    context,
    message: added == 0 ? 'Already downloading' : 'Downloading for Offline',
    subtitle: song.title,
    iconUrl: song.thumbnailUrl,
    isLoading: added > 0,
    actionLabel: 'View',
    onAction: () {
      if (context.mounted) openDownloads(context);
    },
  );
}

/// Says how a run of downloads ended, in the app (the notification does it
/// outside the app).
void showDownloadSummaryToast(BuildContext context, DownloadSummary summary) {
  final label = summary.label;
  final named = label != null && label.isNotEmpty;
  if (summary.cancelled) {
    LiquidGlassToast.show(
      context,
      message: named ? '"$label" download cancelled' : 'Download cancelled',
      subtitle: summary.saved == 1
          ? '1 song saved'
          : summary.saved > 1
          ? '${summary.saved} songs saved'
          : 'No songs saved',
      icon: Icons.cancel_outlined,
    );
    return;
  }
  if (summary.allSaved) {
    LiquidGlassToast.show(
      context,
      message: named ? '"$label" downloaded' : 'Saved to Offline Library',
      subtitle: summary.saved == 1 ? '1 song' : '${summary.saved} songs',
      icon: Icons.check_circle_rounded,
      accentColor: context.kuro.accent,
      duration: const Duration(seconds: 4),
    );
    return;
  }
  final total = summary.saved + summary.failed.length;
  LiquidGlassToast.show(
    context,
    message: named
        ? 'Saved ${summary.saved} of $total for "$label"'
        : 'Saved ${summary.saved} of $total',
    subtitle: summary.failed.length == 1
        ? '1 song could not be downloaded'
        : '${summary.failed.length} songs could not be downloaded',
    icon: Icons.error_outline_rounded,
    accentColor: context.kuro.danger,
    actionLabel: 'Retry',
    onAction: DownloadQueue.shared.retryFailed,
    duration: const Duration(seconds: 6),
  );
}
