import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../models/playlist_model.dart';
import '../../models/song_model.dart';
import '../../providers/library_provider.dart';
import '../../services/home_extras_rules.dart';
import '../../theme/kuro_colors.dart';
import '../screens/downloaded_songs_screen.dart';
import '../screens/playlist_detail_screen.dart';
import '../widgets/bouncing_widget.dart';
import '../widgets/kuro_image.dart';
import '../widgets/song_tile.dart';
import 'quick_picks_section.dart';
import 'see_all/playlists_screen.dart';

/// How many downloaded songs the Home card shows before "Show all".
const int offlinePreviewCount = 4;

/// The playlists whose every song is on the phone; the only ones that can be
/// played offline. A playlist with a song that is not downloaded is left out.
List<PlaylistModel> playablePlaylists(
  Iterable<PlaylistModel> playlists,
  Set<String> downloaded,
) => [
  for (final p in playlists)
    if (p.songs.isNotEmpty && p.songs.every((s) => downloaded.contains(s.id)))
      p,
];

/// A rounded card that holds one section of the offline Home.
class OfflineCard extends StatelessWidget {
  const OfflineCard({
    super.key,
    required this.title,
    required this.icon,
    required this.child,
    this.onHeaderTap,
    this.trailingLabel,
  });

  final String title;
  final IconData icon;
  final Widget child;
  final VoidCallback? onHeaderTap;

  /// Words shown at the end of the header instead of the arrow, such as
  /// "See all".
  final String? trailingLabel;

  @override
  Widget build(BuildContext context) {
    final kuro = context.kuro;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: kuro.card,
          borderRadius: BorderRadius.circular(22),
          border: Border.all(color: kuro.tint(0.08)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            InkWell(
              borderRadius: const BorderRadius.vertical(
                top: Radius.circular(22),
              ),
              onTap: onHeaderTap,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(18, 16, 14, 8),
                child: Row(
                  children: [
                    Icon(icon, size: 22, color: kuro.accent),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        title,
                        style: TextStyle(
                          color: kuro.ink,
                          fontSize: 19,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -0.4,
                        ),
                      ),
                    ),
                    if (onHeaderTap != null && trailingLabel != null)
                      Text(
                        trailingLabel!,
                        style: TextStyle(
                          color: kuro.inkMuted,
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                        ),
                      )
                    else if (onHeaderTap != null)
                      Icon(Icons.chevron_right_rounded, color: kuro.inkMuted),
                  ],
                ),
              ),
            ),
            child,
          ],
        ),
      ),
    );
  }
}

/// The downloaded songs, kept short: the first few in a card, and a button to
/// see them all on a page of their own.
class OfflineDownloadsCard extends StatelessWidget {
  const OfflineDownloadsCard({super.key, required this.songs});

  final List<SongModel> songs;

  @override
  Widget build(BuildContext context) {
    final kuro = context.kuro;
    final shown = songs.take(offlinePreviewCount).toList();
    void openAll() => Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => const DownloadedSongsScreen()),
    );
    return OfflineCard(
      title: songs.length == 1 ? 'Downloads' : 'Downloads · ${songs.length}',
      icon: Icons.download_done_rounded,
      onHeaderTap: songs.length > offlinePreviewCount ? openAll : null,
      child: Column(
        children: [
          for (final song in shown)
            SongTile(
              key: ValueKey('offline_${song.id}'),
              song: song,
              queueContext: songs,
              queueLabel: 'Downloads',
            ),
          if (songs.length > offlinePreviewCount)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
              child: TextButton(
                onPressed: openAll,
                style: TextButton.styleFrom(
                  foregroundColor: kuro.ink,
                  minimumSize: const Size.fromHeight(44),
                ),
                child: Text(
                  'Show all ${songs.length} songs',
                  style: const TextStyle(fontWeight: FontWeight.w800),
                ),
              ),
            )
          else
            const SizedBox(height: 8),
        ],
      ),
    );
  }
}

/// Up to this many playlists share one line; more go in pages of four.
const int playlistsInOneLine = 3;

/// Playlists on a page of the grid: two across and two down.
const int playlistsPerPage = 4;

/// How many columns the two-row grid needs for [count] playlists.
int playlistColumns(int count) => (count + 1) ~/ 2;

/// How many pages of [playlistsPerPage] [count] playlists make.
int playlistPages(int count) =>
    (count + playlistsPerPage - 1) ~/ playlistsPerPage;

/// Playlists in a card: each a collage of its covers, its name and how many
/// songs. Three or fewer make one line. More make pages of four (two across,
/// two down) that swipe sideways, with a dot for each page, so a long list never
/// makes the page long and no half-cut tile shows at the edge.
class OfflinePlaylistsCard extends StatefulWidget {
  const OfflinePlaylistsCard({
    super.key,
    required this.playlists,
    this.title = 'Playlists',
    this.onSeeAll,
  });

  final List<PlaylistModel> playlists;
  final String title;

  /// Opens the page with every playlist; shows "See all" in the header.
  final VoidCallback? onSeeAll;

  /// The widest a tile gets, so a tablet does not get giant covers.
  static const maxTile = 200.0;

  @override
  State<OfflinePlaylistsCard> createState() => _OfflinePlaylistsCardState();
}

class _OfflinePlaylistsCardState extends State<OfflinePlaylistsCard> {
  int _page = 0;

  List<PlaylistModel> get _playlists => widget.playlists;

  @override
  Widget build(BuildContext context) {
    final oneLine = _playlists.length <= playlistsInOneLine;
    return OfflineCard(
      title: widget.title,
      icon: Icons.queue_music_rounded,
      onHeaderTap: widget.onSeeAll,
      trailingLabel: widget.onSeeAll == null ? null : 'See all',
      child: oneLine ? _oneLine() : _pages(),
    );
  }

  Widget _oneLine() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
      child: LayoutBuilder(
        builder: (context, box) {
          const gap = 10.0;
          final tile =
              (box.maxWidth - gap * (playlistsInOneLine - 1)) /
              playlistsInOneLine;
          return Wrap(
            spacing: gap,
            runSpacing: 16,
            children: [
              for (final p in _playlists)
                SizedBox(
                  width: tile,
                  child: PlaylistTile(playlist: p, compact: true),
                ),
            ],
          );
        },
      ),
    );
  }

  Widget _pages() {
    final pages = playlistPages(_playlists.length);
    final scaler = MediaQuery.textScalerOf(context);
    return LayoutBuilder(
      builder: (context, box) {
        const gap = 16.0;
        const edge = 16.0;
        const rowGap = 16.0;
        // Two columns always fill the card, edge to edge, so nothing of a
        // neighbouring page shows; a wide screen caps the tile and centres.
        final tile = math.min(
          (box.maxWidth - edge * 2 - gap) / 2,
          OfflinePlaylistsCard.maxTile,
        );
        // Cover, then the name and the song count under it (text may be scaled).
        final textHeight =
            scaler.scale(15.5) * 1.45 + scaler.scale(13) * 1.45 + 8;
        final pageHeight = 2 * (tile + textHeight) + rowGap;
        return Column(
          children: [
            SizedBox(
              height: pageHeight + 4,
              child: PageView.builder(
                key: const ValueKey('playlist_grid'),
                physics: const BouncingScrollPhysics(),
                itemCount: pages,
                onPageChanged: (i) => setState(() => _page = i),
                itemBuilder: (context, page) {
                  final first = page * playlistsPerPage;
                  return Align(
                    alignment: Alignment.topCenter,
                    child: Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: SizedBox(
                        width: tile * 2 + gap,
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            for (var c = 0; c < 2; c++) ...[
                              if (c > 0) const SizedBox(width: gap),
                              Expanded(
                                child: Column(
                                  children: [
                                    for (var r = 0; r < 2; r++)
                                      if (first + c * 2 + r <
                                          _playlists.length) ...[
                                        if (r > 0)
                                          const SizedBox(height: rowGap),
                                        PlaylistTile(
                                          playlist:
                                              _playlists[first + c * 2 + r],
                                        ),
                                      ],
                                  ],
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
            if (pages > 1) _PageDots(count: pages, current: _page),
            const SizedBox(height: 14),
          ],
        );
      },
    );
  }
}

/// Small dots under a paged card: the page in view is a longer bar in the
/// accent colour.
class _PageDots extends StatelessWidget {
  const _PageDots({required this.count, required this.current});

  final int count;
  final int current;

  @override
  Widget build(BuildContext context) {
    final kuro = context.kuro;
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Row(
        key: const ValueKey('playlist_dots'),
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          for (var i = 0; i < count; i++)
            AnimatedContainer(
              key: ValueKey('playlist_dot_$i'),
              duration: const Duration(milliseconds: 220),
              curve: Curves.easeOutCubic,
              margin: const EdgeInsets.symmetric(horizontal: 3),
              width: i == current ? 18 : 6,
              height: 6,
              decoration: BoxDecoration(
                color: i == current ? kuro.accent : kuro.tint(0.22),
                borderRadius: BorderRadius.circular(3),
              ),
            ),
        ],
      ),
    );
  }
}

/// The listener's own playlists on Home (online), under Quick picks. Nothing
/// while there is none with a song in it.
class HomePlaylistsSection extends StatelessWidget {
  const HomePlaylistsSection({super.key});

  @override
  Widget build(BuildContext context) {
    final playlists = context.select<LibraryProvider, List<PlaylistModel>>(
      (l) => [
        for (final p in l.playlists)
          if (p.songs.isNotEmpty) p,
      ],
    );
    if (playlists.isEmpty) return const SizedBox.shrink();
    return OfflinePlaylistsCard(
      playlists: playlists,
      title: 'Your playlists',
      onSeeAll: () => Navigator.of(
        context,
      ).push(MaterialPageRoute<void>(builder: (_) => const PlaylistsScreen())),
    );
  }
}

class PlaylistTile extends StatelessWidget {
  const PlaylistTile({super.key, required this.playlist, this.compact = false});

  final PlaylistModel playlist;

  /// Three to a line: smaller type so the name still reads.
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final kuro = context.kuro;
    return BouncingWidget(
      onTap: () => Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => PlaylistDetailScreen(playlist: playlist),
        ),
      ),
      scaleFactor: 0.97,
      child: Semantics(
        button: true,
        label: 'Open ${playlist.title}',
        child: ExcludeSemantics(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              AspectRatio(
                aspectRatio: 1,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(14),
                  child: PlaylistCollage(playlist: playlist),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                playlist.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: kuro.ink,
                  fontSize: compact ? 13.5 : 15.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
              Text(
                HomeExtrasRules.songCount(playlist.songs.length),
                style: TextStyle(
                  color: kuro.inkMuted,
                  fontSize: compact ? 12 : 13,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A playlist's picture: a 2x2 collage of the covers of its songs (different
/// ones first). With fewer than four different covers it shows the first one
/// alone, and with none a note.
class PlaylistCollage extends StatelessWidget {
  const PlaylistCollage({super.key, required this.playlist});

  final PlaylistModel playlist;

  /// Up to four different covers, in song order.
  static List<String> coversOf(PlaylistModel playlist) {
    final seen = <String>{};
    final covers = <String>[];
    for (final s in playlist.songs) {
      final url = s.thumbnailUrl;
      if (url.isNotEmpty && seen.add(url)) covers.add(url);
      if (covers.length == 4) break;
    }
    return covers;
  }

  @override
  Widget build(BuildContext context) {
    final kuro = context.kuro;
    final covers = coversOf(playlist);
    if (covers.length < 4) {
      final own = playlist.thumbnailUrl;
      final single = (own != null && own.isNotEmpty)
          ? own
          : (covers.isEmpty ? null : covers.first);
      if (single == null) {
        return ColoredBox(
          color: kuro.tint(0.10),
          child: Center(
            child: Icon(Icons.music_note_rounded, color: kuro.inkMuted),
          ),
        );
      }
      return KuroImage(single);
    }
    return Column(
      key: const ValueKey('playlist_collage'),
      children: [
        for (var row = 0; row < 2; row++)
          Expanded(
            child: Row(
              children: [
                for (var col = 0; col < 2; col++)
                  Expanded(child: KuroImage(covers[row * 2 + col])),
              ],
            ),
          ),
      ],
    );
  }
}

/// What the offline Home shows besides the notice: the downloads card and the
/// playlists card. Reads the library itself.
class OfflineSections extends StatelessWidget {
  const OfflineSections({super.key});

  @override
  Widget build(BuildContext context) {
    final songs = context.select<LibraryProvider, List<SongModel>>(
      (l) => l.downloadedSongs,
    );
    final playlists = context.select<LibraryProvider, List<PlaylistModel>>(
      (l) => playablePlaylists(l.playlists, l.downloadedSongIds),
    );
    return Column(
      children: [
        // Only downloaded songs; nothing until there are a few.
        const QuickPicksSection(offline: true),
        if (playlists.isNotEmpty)
          OfflinePlaylistsCard(
            playlists: playlists,
            onSeeAll: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => const PlaylistsScreen(playableOnly: true),
              ),
            ),
          ),
        if (songs.isNotEmpty) OfflineDownloadsCard(songs: songs),
      ],
    );
  }
}
