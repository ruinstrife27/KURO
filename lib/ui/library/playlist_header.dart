import 'package:flutter/material.dart';

import '../../models/playlist_model.dart';
import '../../providers/library_provider.dart';
import '../../services/playlist_publisher.dart';
import '../../theme/kuro_colors.dart';
import '../glass/glass_kit.dart';
import '../player/download_all_button.dart';
import 'playlist_collage.dart';
import 'playlist_downloads.dart';
import 'playlist_view.dart';

/// The cover of one of the listener's playlists, large, centred, with a soft
/// shadow; its own picture or four song covers.
class PlaylistHeroCover extends StatelessWidget {
  const PlaylistHeroCover({super.key, required this.playlist});

  final PlaylistModel playlist;

  /// About two thirds of the width, within limits for small and wide screens.
  static double sizeFor(double width) => (width * 0.64).clamp(180.0, 300.0);

  /// The room above and below the cover.
  static const double margins = 28;

  @override
  Widget build(BuildContext context) {
    final size = sizeFor(MediaQuery.sizeOf(context).width);
    return Padding(
      padding: const EdgeInsets.only(top: 6, bottom: margins - 6),
      child: Center(
        child: PlaylistCover(playlist: playlist, size: size, radius: 22),
      ),
    );
  }
}

/// Who made the playlist, in words: "By you" for the listener's own.
String playlistByline(PlaylistModel playlist) {
  final author = playlist.author.trim();
  if (author.isEmpty || author == 'You') return 'By you';
  return 'By $author';
}

/// Under the cover: the name, who made it and how long it is, its description,
/// what is true of it (kept offline, shared, downloaded), then Play and Shuffle
/// and the round keys.
class PlaylistPageHeader extends StatelessWidget {
  const PlaylistPageHeader({
    super.key,
    required this.playlist,
    required this.library,
    required this.onPlay,
    required this.onShuffle,
    required this.onSmartShuffle,
    required this.onAddSongs,
    required this.onShare,
    this.published,
  });

  final PlaylistModel playlist;
  final LibraryProvider library;
  final VoidCallback onPlay;
  final VoidCallback onShuffle;
  final VoidCallback onSmartShuffle;
  final VoidCallback onAddSongs;
  final VoidCallback onShare;

  /// The YouTube copy made when it was shared as a link, or null.
  final PublishedPlaylist? published;

  @override
  Widget build(BuildContext context) {
    final kuro = context.kuro;
    final songs = playlist.songs;
    final hasSongs = songs.isNotEmpty;
    final shared = published;
    final pills = <Widget>[
      if (playlist.keepOffline)
        const StatusPill(
          icon: Icons.offline_pin_rounded,
          label: 'Kept offline',
        ),
      if (shared != null)
        StatusPill(
          key: const ValueKey('playlist_shared_pill'),
          icon: Icons.link_rounded,
          label: shared.privacy == SharedPrivacy.public
              ? 'Shared · Public'
              : 'Shared · Unlisted',
          onTap: onShare,
        ),
      PlaylistDownloadsInfo(playlist: playlist, library: library, asPill: true),
    ];

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            header: true,
            child: Text(
              playlist.title,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: kuro.ink,
                fontSize: 28,
                height: 1.08,
                fontWeight: FontWeight.w900,
                letterSpacing: -0.9,
              ),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            playlistByline(playlist),
            style: TextStyle(
              color: kuro.ink,
              fontSize: 15,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 3),
          Text(
            PlaylistLength.summary(playlist),
            style: TextStyle(color: kuro.inkMuted, fontSize: 13),
          ),
          if (playlist.description.trim().isNotEmpty) ...[
            const SizedBox(height: 10),
            _Description(text: playlist.description.trim()),
          ],
          const SizedBox(height: 12),
          Wrap(spacing: 8, runSpacing: 8, children: pills),
          const SizedBox(height: 18),
          // Play and Shuffle take the whole width, so both always read.
          Row(
            children: [
              Expanded(
                child: GlassButton(
                  label: 'Play',
                  icon: Icons.play_arrow_rounded,
                  primary: true,
                  expand: true,
                  height: 52,
                  onTap: hasSongs ? onPlay : null,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: GlassButton(
                  label: 'Shuffle',
                  icon: Icons.shuffle_rounded,
                  expand: true,
                  height: 52,
                  onTap: hasSongs ? onShuffle : null,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (hasSongs) ...[
                GlassIconButton(
                  icon: Icons.auto_awesome_rounded,
                  label: 'Smart shuffle',
                  size: 48,
                  iconSize: 22,
                  onTap: onSmartShuffle,
                ),
                const SizedBox(width: 18),
                DownloadAllButton(
                  songs: songs,
                  playlistTitle: playlist.title,
                  size: 48,
                  iconSize: 22,
                ),
                const SizedBox(width: 18),
              ],
              GlassIconButton(
                icon: Icons.add_rounded,
                label: 'Add songs',
                size: 48,
                iconSize: 24,
                onTap: onAddSongs,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// The playlist's description: two lines, the rest on a tap.
class _Description extends StatefulWidget {
  const _Description({required this.text});

  final String text;

  @override
  State<_Description> createState() => _DescriptionState();
}

class _DescriptionState extends State<_Description> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final kuro = context.kuro;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => setState(() => _open = !_open),
      child: AnimatedSize(
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
        alignment: Alignment.topLeft,
        child: Text(
          widget.text,
          maxLines: _open ? null : 2,
          overflow: _open ? TextOverflow.visible : TextOverflow.ellipsis,
          style: TextStyle(
            color: kuro.inkSecondary,
            fontSize: 14,
            height: 1.35,
          ),
        ),
      ),
    );
  }
}
