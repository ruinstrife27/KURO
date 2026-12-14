import 'package:flutter/material.dart';

import '../../models/playlist_model.dart';
import '../../providers/library_provider.dart';
import '../../services/download_storage.dart';
import '../../theme/kuro_colors.dart';
import '../../utils/formatters.dart';
import '../widgets/liquid_glass_toast.dart';

/// "12 songs downloaded · 84 MB" for one playlist, measured on the phone. Shows
/// nothing when none of its songs are downloaded.
class PlaylistDownloadsInfo extends StatefulWidget {
  const PlaylistDownloadsInfo({
    super.key,
    required this.playlist,
    required this.library,
    this.sizes,
    this.asPill = false,
  });

  final PlaylistModel playlist;
  final LibraryProvider library;

  /// Drawn as one of the quiet status pills of the playlist page, instead of
  /// a line of text.
  final bool asPill;

  /// For tests: how the sizes are measured.
  final Future<Map<String, int>> Function()? sizes;

  @override
  State<PlaylistDownloadsInfo> createState() => _PlaylistDownloadsInfoState();
}

class _PlaylistDownloadsInfoState extends State<PlaylistDownloadsInfo> {
  Future<Map<String, int>>? _sizes;
  int _measuredFor = -1;

  Future<Map<String, int>> _measure() =>
      widget.sizes?.call() ?? DownloadStorage(widget.library).sizes();

  @override
  Widget build(BuildContext context) {
    final kuro = context.kuro;
    final downloaded = widget.library.downloadedSongIds;
    final count = [
      for (final s in widget.playlist.songs)
        if (downloaded.contains(s.id)) s.id,
    ].length;
    if (count == 0) return const SizedBox.shrink();
    // Measured again when the number of downloaded songs changes.
    if (_measuredFor != downloaded.length) {
      _measuredFor = downloaded.length;
      _sizes = _measure();
    }
    return FutureBuilder<Map<String, int>>(
      future: _sizes,
      builder: (context, snapshot) {
        final rows = playlistStorage(
          [widget.playlist],
          downloaded: downloaded,
          sizes: snapshot.data ?? const {},
        );
        final bytes = rows.isEmpty ? 0 : rows.first.bytes;
        final text = snapshot.hasData
            ? '${count == 1 ? '1 song' : '$count songs'} downloaded · '
                  '${Formatters.formatBytes(bytes)}'
            : '${count == 1 ? '1 song' : '$count songs'} downloaded';
        if (widget.asPill) {
          return StatusPill(icon: Icons.download_done_rounded, label: text);
        }
        return Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Text(
            text,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: kuro.inkMuted,
            ),
          ),
        );
      },
    );
  }
}

/// Asks first, then deletes the downloads of [playlist] that no other playlist
/// kept offline needs, and turns "Keep offline" off for it. Says what was freed.
/// Returns how many songs were removed.
Future<int> removePlaylistDownloadsFlow(
  BuildContext context,
  LibraryProvider library,
  PlaylistModel playlist, {
  Future<Map<String, int>> Function()? sizes,
}) async {
  final ids = library.removableDownloads(playlist.id);
  if (ids.isEmpty) {
    LiquidGlassToast.show(
      context,
      message: 'No downloads to remove',
      subtitle: playlist.title,
      icon: Icons.info_outline_rounded,
    );
    return 0;
  }
  final measured = await (sizes?.call() ?? DownloadStorage(library).sizes());
  var bytes = 0;
  for (final id in ids) {
    bytes += measured[id] ?? 0;
  }
  if (!context.mounted) return 0;
  final keep = library.isKeptOffline(playlist.id);
  final sure = await showDialog<bool>(
    context: context,
    builder: (dialog) => AlertDialog(
      title: Text(
        ids.length == 1
            ? 'Remove 1 download?'
            : 'Remove ${ids.length} downloads?',
      ),
      content: Text(
        'This frees ${Formatters.formatBytes(bytes)}. The songs stay in '
        '"${playlist.title}" and can be streamed or downloaded again.'
        '${keep ? ' Keep offline is turned off for it.' : ''}',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialog).pop(false),
          child: const Text('Cancel'),
        ),
        TextButton(
          onPressed: () => Navigator.of(dialog).pop(true),
          child: const Text('Remove'),
        ),
      ],
    ),
  );
  if (sure != true) return 0;
  final removed = await library.removePlaylistDownloads(playlist.id);
  if (context.mounted) {
    LiquidGlassToast.show(
      context,
      message: removed == 1 ? 'Removed 1 download' : 'Removed $removed downloads',
      subtitle: '${Formatters.formatBytes(bytes)} freed · ${playlist.title}',
      icon: Icons.delete_outline_rounded,
    );
  }
  return removed;
}

/// A quiet rounded label with a small icon, for what is true of a playlist
/// (kept offline, shared, downloaded). Tappable when [onTap] is given.
class StatusPill extends StatelessWidget {
  const StatusPill({
    super.key,
    required this.icon,
    required this.label,
    this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final kuro = context.kuro;
    final pill = Container(
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
      decoration: BoxDecoration(
        color: kuro.tint(0.07),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: kuro.tint(0.10), width: 0.8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 15, color: kuro.inkSecondary),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: kuro.inkSecondary,
              ),
            ),
          ),
        ],
      ),
    );
    if (onTap == null) return pill;
    return Semantics(
      button: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: pill,
      ),
    );
  }
}
