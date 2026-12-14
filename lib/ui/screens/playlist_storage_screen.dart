import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../providers/library_provider.dart';
import '../../services/download_storage.dart';
import '../../services/storage_service.dart';
import '../../theme/kuro_colors.dart';
import '../../utils/formatters.dart';
import '../glass/glass_kit.dart';
import '../library/playlist_downloads.dart';
import '../widgets/kuro_image.dart';

/// Opens the "Storage by playlist" page.
Future<void> openPlaylistStorage(BuildContext context) =>
    Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => const PlaylistStorageScreen()),
    );

/// Which playlists take the room: each playlist's downloaded songs and their
/// size, with a way to remove them, and how much of the storage limit is used.
class PlaylistStorageScreen extends StatefulWidget {
  const PlaylistStorageScreen({super.key, this.sizes, this.capMB});

  /// For tests: how sizes are measured, and the limit in MB (0 = none).
  final Future<Map<String, int>> Function()? sizes;
  final int? capMB;

  @override
  State<PlaylistStorageScreen> createState() => _PlaylistStorageScreenState();
}

class _PlaylistStorageScreenState extends State<PlaylistStorageScreen> {
  Map<String, int>? _sizes;
  int _capMB = 0;
  int _measuredFor = -1;

  Future<void> _measure(LibraryProvider library) async {
    final sizes =
        await (widget.sizes?.call() ?? DownloadStorage(library).sizes());
    final cap = widget.capMB ?? await StorageService().getDownloadCapMB();
    if (!mounted) return;
    setState(() {
      _sizes = sizes;
      _capMB = cap;
    });
  }

  @override
  Widget build(BuildContext context) {
    final kuro = context.kuro;
    final library = context.watch<LibraryProvider>();
    // Measured again when the number of downloaded songs changes.
    if (_measuredFor != library.downloadedSongIds.length) {
      _measuredFor = library.downloadedSongIds.length;
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => unawaited(_measure(library)),
      );
    }
    final sizes = _sizes;
    final rows = sizes == null
        ? const <PlaylistStorage>[]
        : playlistStorage(
            library.playlists,
            downloaded: library.downloadedSongIds,
            sizes: sizes,
          );
    var total = 0;
    for (final b in (sizes ?? const <String, int>{}).values) {
      total += b;
    }
    final cap = _capMB * 1024 * 1024;
    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 20, 4),
              child: Row(
                children: [
                  const GlassBackButton(),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      'Storage',
                      style: TextStyle(
                        color: kuro.ink,
                        fontSize: 28,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -1,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Padding(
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
                        sizes == null
                            ? 'Measuring downloads'
                            : '${Formatters.formatBytes(total)} of downloads',
                        style: TextStyle(
                          color: kuro.ink,
                          fontSize: 17,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        _capMB == 0
                            ? 'No storage limit. Set one in Settings, Storage.'
                            : 'Limit ${Formatters.formatBytes(cap)}. The songs '
                                  'you play least are removed first.',
                        style: TextStyle(color: kuro.inkMuted, fontSize: 13.5),
                      ),
                      if (_capMB > 0 && sizes != null) ...[
                        const SizedBox(height: 12),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(4),
                          child: LinearProgressIndicator(
                            value: (total / cap).clamp(0.0, 1.0),
                            minHeight: 6,
                            color: total > cap ? kuro.danger : kuro.accent,
                            backgroundColor: kuro.tint(0.1),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(22, 8, 22, 6),
              child: Text(
                'BY PLAYLIST',
                style: TextStyle(
                  color: kuro.inkMuted,
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 1.2,
                ),
              ),
            ),
            Expanded(
              child: rows.isEmpty
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 32),
                        child: Text(
                          sizes == null
                              ? ''
                              : 'No playlist has downloaded songs yet',
                          textAlign: TextAlign.center,
                          style: TextStyle(color: kuro.inkMuted, fontSize: 14),
                        ),
                      ),
                    )
                  : ListView.builder(
                      padding: const EdgeInsets.only(bottom: 140),
                      itemCount: rows.length,
                      itemBuilder: (context, i) => _PlaylistRow(
                        row: rows[i],
                        library: library,
                        sizes: widget.sizes,
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PlaylistRow extends StatelessWidget {
  const _PlaylistRow({required this.row, required this.library, this.sizes});

  final PlaylistStorage row;
  final LibraryProvider library;
  final Future<Map<String, int>> Function()? sizes;

  @override
  Widget build(BuildContext context) {
    final kuro = context.kuro;
    final playlist = row.playlist;
    final cover =
        playlist.thumbnailUrl ??
        (playlist.songs.isNotEmpty ? playlist.songs.first.thumbnailUrl : null);
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 6, 8, 6),
      child: Row(
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: SizedBox(
              width: 52,
              height: 52,
              child: KuroImage(cover ?? '', width: 52, height: 52),
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  playlist.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: kuro.ink,
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  '${row.songs == 1 ? '1 song' : '${row.songs} songs'} · '
                  '${Formatters.formatBytes(row.bytes)}'
                  '${playlist.keepOffline ? ' · Kept offline' : ''}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: kuro.inkMuted, fontSize: 13),
                ),
              ],
            ),
          ),
          FlatTextButton(
            label: 'Remove',
            color: kuro.danger,
            fontSize: 14,
            onTap: () => unawaited(
              removePlaylistDownloadsFlow(
                context,
                library,
                playlist,
                sizes: sizes,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
