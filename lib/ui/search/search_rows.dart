import 'package:flutter/material.dart';
import '../widgets/text_fit.dart';
import 'package:provider/provider.dart';

import '../../models/artist_hit.dart';
import '../../models/search_results.dart';
import '../../models/song_model.dart';
import '../../providers/library_provider.dart';
import '../../providers/player_provider.dart';
import '../../theme/kuro_colors.dart';
import '../../utils/formatters.dart';
import '../glass/glass_kit.dart';
import '../library/playlist_pick_scope.dart';
import '../player/queue_guard.dart';
import '../screens/album_screen.dart';
import '../screens/artist_screen.dart';
import '../screens/playlist_screen.dart';
import '../widgets/album_art_hero.dart';
import '../widgets/artist_avatar.dart';
import '../widgets/block_actions.dart';
import '../widgets/bouncing_widget.dart';
import '../widgets/song_quick_actions.dart';
import '../widgets/song_download_button.dart';

/// Opens the page for an album a search found.
void openAlbumHit(BuildContext context, AlbumHit album) {
  Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => AlbumScreen(
        browseId: album.browseId,
        title: album.title,
        imageUrl: album.thumbnailUrl,
        artistName: album.artist,
      ),
    ),
  );
}

void openPlaylistHit(BuildContext context, PlaylistHit playlist) =>
    openPlaylist(
      context,
      playlistId: playlist.playlistId,
      title: playlist.title,
      imageUrl: playlist.thumbnailUrl,
      owner: playlist.owner,
    );

void openArtistHit(BuildContext context, ArtistHit artist) => openArtist(
  context,
  browseId: artist.browseId,
  name: artist.name,
  imageUrl: artist.photoUrl,
);

/// Plays a song a search found, with similar songs queued behind it.
void playSearchSong(BuildContext context, SongModel song) {
  FocusScope.of(context).unfocus();
  guardBlockedSongTap(
    context,
    song,
    guardQueueReplacement(
      context,
      song,
      replaceAction: () {
        context.read<PlayerProvider>().playFromSearch(song);
        context.read<LibraryProvider>().addToHistory(song);
      },
    ),
  )();
}

/// A heading for a group of results, with an optional "See all".
class SectionHeader extends StatelessWidget {
  const SectionHeader(this.title, {super.key, this.onSeeAll});

  final String title;
  final VoidCallback? onSeeAll;

  @override
  Widget build(BuildContext context) {
    final kuro = context.kuro;
    return Padding(
      padding: const EdgeInsets.fromLTRB(22, 22, 12, 6),
      child: Row(
        children: [
          Expanded(
            child: Text(
              title,
              style: TextStyle(
                color: kuro.ink,
                fontSize: 22,
                fontWeight: FontWeight.w800,
                letterSpacing: -0.7,
              ),
            ),
          ),
          if (onSeeAll != null)
            FlatTextButton(
              label: 'See all',
              onTap: onSeeAll,
              color: kuro.inkMuted,
              fontSize: 15,
            ),
        ],
      ),
    );
  }
}

/// A song as a search lists it. The title may take two lines, the length stays
/// visible, and the only controls are the quick-add and the menu, so nothing
/// squeezes the text.
class SongResultRow extends StatelessWidget {
  const SongResultRow({super.key, required this.song, this.showAlbum = true});

  final SongModel song;
  final bool showAlbum;

  @override
  Widget build(BuildContext context) {
    final kuro = context.kuro;
    final current = context.select<PlayerProvider, bool>(
      (p) => p.currentSong?.id == song.id,
    );
    final blocked = context.select<LibraryProvider?, bool>(
      (l) => l?.isSongBlocked(song) ?? false,
    );
    final line = [
      song.artist,
      if (showAlbum && song.album.isNotEmpty && song.album != song.title)
        song.album,
    ].join(' · ');

    return InkWell(
      // In "add songs" mode a tap adds the song instead of playing it.
      onTap: songTapOrPick(context, song, () => playSearchSong(context, song)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 72),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 7, 4, 7),
          child: Row(
            children: [
              Opacity(
                opacity: blocked ? 0.45 : 1.0,
                child: AlbumArtHero(
                  imageUrl: song.thumbnailUrl,
                  size: 56,
                  borderRadius: 6,
                  showShadow: false,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Opacity(
                  opacity: blocked ? 0.45 : 1.0,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        song.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: current ? kuro.accent : kuro.ink,
                          fontSize: 17,
                          height: 1.15,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Row(
                        children: [
                          if (blocked) ...[
                            Icon(
                              Icons.block_rounded,
                              size: 13,
                              color: kuro.inkMuted,
                            ),
                            const SizedBox(width: 4),
                          ],
                          Expanded(
                            child: Text(
                              line,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: kuro.inkMuted,
                                fontSize: 14,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
              if (song.duration > Duration.zero) ...[
                const SizedBox(width: 8),
                Text(
                  Formatters.formatDuration(song.duration),
                  style: TextStyle(color: kuro.inkMuted, fontSize: 14),
                ),
              ],
              if (PlaylistPickScope.maybeOf(context) == null)
                SongDownloadButton(song: song),
              AddToPlaylistButton(song: song),
              IconButton(
                tooltip: 'More',
                icon: Icon(Icons.more_vert_rounded, color: kuro.inkMuted),
                onPressed: () => showSongQuickActions(context, song),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A video as a search lists it: a wide picture, since it is one.
class VideoResultRow extends StatelessWidget {
  const VideoResultRow({super.key, required this.song});

  final SongModel song;

  @override
  Widget build(BuildContext context) {
    final kuro = context.kuro;
    return InkWell(
      onTap: () => playSearchSong(context, song),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 6, 4, 6),
        child: Row(
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: SizedBox(
                width: 104,
                height: 60,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    FittedBox(
                      fit: BoxFit.cover,
                      clipBehavior: Clip.hardEdge,
                      child: AlbumArtHero(
                        imageUrl: song.thumbnailUrl,
                        size: 104,
                        borderRadius: 0,
                        showShadow: false,
                      ),
                    ),
                    if (song.duration > Duration.zero)
                      Positioned(
                        right: 5,
                        bottom: 5,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: Colors.black.withOpacity(0.7),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 5,
                              vertical: 2,
                            ),
                            child: Text(
                              Formatters.formatDuration(song.duration),
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 10.5,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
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
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: kuro.ink,
                      fontSize: 16,
                      height: 1.15,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    song.artist,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: kuro.inkMuted, fontSize: 14),
                  ),
                ],
              ),
            ),
            IconButton(
              tooltip: 'More',
              icon: Icon(Icons.more_vert_rounded, color: kuro.inkMuted),
              onPressed: () => showSongQuickActions(context, song),
            ),
          ],
        ),
      ),
    );
  }
}

/// A picture, a title and up to two lines beneath, in a tappable row: the shape
/// shared by artists, albums and playlists in a full list.
class _HitRow extends StatelessWidget {
  const _HitRow({
    required this.leading,
    required this.title,
    required this.lines,
    required this.onTap,
  });

  final Widget leading;
  final String title;
  final List<String> lines;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final kuro = context.kuro;
    return InkWell(
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 72),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 7, 16, 7),
          child: Row(
            children: [
              leading,
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: kuro.ink,
                        fontSize: 17,
                        height: 1.15,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    for (final line in lines.where((l) => l.isNotEmpty))
                      Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Text(
                          line,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: kuro.inkMuted, fontSize: 14),
                        ),
                      ),
                  ],
                ),
              ),
              Icon(Icons.chevron_right_rounded, color: kuro.inkMuted),
            ],
          ),
        ),
      ),
    );
  }
}

class ArtistResultRow extends StatelessWidget {
  const ArtistResultRow({super.key, required this.artist});

  final ArtistHit artist;

  @override
  Widget build(BuildContext context) {
    final blocked = context.select<LibraryProvider?, bool>(
      (l) =>
          l?.isArtistBlocked(name: artist.name, browseId: artist.browseId) ??
          false,
    );
    return Opacity(
      opacity: blocked ? 0.5 : 1.0,
      child: _HitRow(
        leading: ArtistAvatar(
          name: artist.name,
          size: 56,
          imageUrl: artist.photoUrl,
        ),
        title: artist.name,
        lines: [blocked ? 'Artist · Blocked' : 'Artist', artist.audience ?? ''],
        onTap: () => openArtistHit(context, artist),
      ),
    );
  }
}

class AlbumResultRow extends StatelessWidget {
  const AlbumResultRow({super.key, required this.album});

  final AlbumHit album;

  @override
  Widget build(BuildContext context) => _HitRow(
    leading: AlbumArtHero(
      imageUrl: album.thumbnailUrl ?? '',
      size: 56,
      borderRadius: 6,
      showShadow: false,
    ),
    title: album.title,
    lines: [album.subtitle],
    onTap: () => openAlbumHit(context, album),
  );
}

class PlaylistResultRow extends StatelessWidget {
  const PlaylistResultRow({super.key, required this.playlist});

  final PlaylistHit playlist;

  @override
  Widget build(BuildContext context) => _HitRow(
    leading: AlbumArtHero(
      imageUrl: playlist.thumbnailUrl ?? '',
      size: 56,
      borderRadius: 6,
      showShadow: false,
    ),
    title: playlist.title,
    lines: ['Playlist', playlist.subtitle],
    onTap: () => openPlaylistHit(context, playlist),
  );
}

/// A row of artists to scroll sideways: round portraits and names.
class ArtistStrip extends StatelessWidget {
  const ArtistStrip({super.key, required this.artists});

  final List<ArtistHit> artists;

  @override
  Widget build(BuildContext context) {
    final kuro = context.kuro;
    return SizedBox(
      height: scaledRowHeight(context, 130, text: 14),
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        physics: const BouncingScrollPhysics(),
        padding: const EdgeInsets.symmetric(horizontal: 20),
        itemCount: artists.length,
        separatorBuilder: (_, _) => const SizedBox(width: 14),
        itemBuilder: (context, i) {
          final artist = artists[i];
          return BouncingWidget(
            onTap: () => openArtistHit(context, artist),
            scaleFactor: 0.95,
            child: SizedBox(
              width: 86,
              child: Column(
                children: [
                  ArtistAvatar(
                    name: artist.name,
                    size: 80,
                    imageUrl: artist.photoUrl,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    artist.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: kuro.ink,
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

/// Albums or playlists to scroll sideways: a cover over a two-line title.
class CoverStrip extends StatelessWidget {
  const CoverStrip({super.key, required this.items});

  final List<CoverItem> items;

  @override
  Widget build(BuildContext context) {
    final kuro = context.kuro;
    return SizedBox(
      height: scaledRowHeight(context, 222, text: 44),
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        physics: const BouncingScrollPhysics(),
        padding: const EdgeInsets.symmetric(horizontal: 20),
        itemCount: items.length,
        separatorBuilder: (_, _) => const SizedBox(width: 14),
        itemBuilder: (context, i) {
          final item = items[i];
          return BouncingWidget(
            onTap: item.onTap,
            scaleFactor: 0.96,
            child: SizedBox(
              width: 150,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  AlbumArtHero(
                    imageUrl: item.imageUrl ?? '',
                    size: 150,
                    borderRadius: 8,
                    showShadow: false,
                  ),
                  const SizedBox(height: 9),
                  Text(
                    item.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: kuro.ink,
                      fontSize: 15,
                      height: 1.15,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    item.subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: kuro.inkMuted, fontSize: 14),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

class CoverItem {
  const CoverItem({
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.imageUrl,
  });

  final String title;
  final String subtitle;
  final String? imageUrl;
  final VoidCallback onTap;
}

/// The service's best match, shown large: a song, artist, album or playlist.
class TopResultCard extends StatelessWidget {
  const TopResultCard({super.key, required this.top});

  final Object top;

  @override
  Widget build(BuildContext context) {
    final kuro = context.kuro;
    final info = switch (top) {
      SongModel s => (
        kind: 'Song',
        title: s.title,
        line: s.artist,
        image: s.thumbnailUrl,
        round: false,
        open: () => playSearchSong(context, s),
        icon: Icons.play_arrow_rounded,
      ),
      ArtistHit a => (
        kind: 'Artist',
        title: a.name,
        line: a.audience ?? '',
        image: a.photoUrl,
        round: true,
        open: () => openArtistHit(context, a),
        icon: Icons.arrow_forward_rounded,
      ),
      AlbumHit a => (
        kind: a.kind,
        title: a.title,
        line: [
          a.artist,
          if (a.year != null) '${a.year}',
        ].where((e) => e.isNotEmpty).join(' · '),
        image: a.thumbnailUrl,
        round: false,
        open: () => openAlbumHit(context, a),
        icon: Icons.arrow_forward_rounded,
      ),
      PlaylistHit p => (
        kind: 'Playlist',
        title: p.title,
        line: p.subtitle,
        image: p.thumbnailUrl,
        round: false,
        open: () => openPlaylistHit(context, p),
        icon: Icons.arrow_forward_rounded,
      ),
      _ => null,
    };
    if (info == null) return const SizedBox.shrink();

    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 0),
      // Flat: the best match as a large row with a hairline under it, no card.
      child: InkWell(
        onTap: info.open,
        child: DecoratedBox(
          decoration: BoxDecoration(
            border: Border(bottom: BorderSide(color: kuro.divider, width: 0.8)),
          ),
          child: Padding(
            padding: const EdgeInsets.only(bottom: 14, top: 4),
            child: Row(
              children: [
                info.round
                    ? ArtistAvatar(
                        name: info.title,
                        size: 96,
                        imageUrl: info.image,
                      )
                    : AlbumArtHero(
                        imageUrl: info.image ?? '',
                        size: 96,
                        borderRadius: 8,
                        showShadow: false,
                      ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        info.kind.toUpperCase(),
                        style: TextStyle(
                          color: kuro.inkMuted,
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 1.2,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        info.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: kuro.ink,
                          fontSize: 24,
                          height: 1.06,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -0.8,
                        ),
                      ),
                      if (info.line.isNotEmpty) ...[
                        const SizedBox(height: 4),
                        Text(
                          info.line,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: kuro.inkMuted, fontSize: 15),
                        ),
                      ],
                    ],
                  ),
                ),
                GlassIconButton(
                  icon: info.icon,
                  label: info.kind == 'Song' ? 'Play' : 'Open',
                  size: 48,
                  iconSize: 30,
                  liquid: false, // repeated down a list: stays flat
                  onTap: info.open,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
