import '../glass/glass_kit.dart';
import '../../theme/kuro_colors.dart';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../models/artist_profile.dart';
import '../../providers/player_provider.dart';
import '../../services/artist_page_rules.dart';
import '../../services/yt_music_next_client.dart';
import '../../utils/formatters.dart';
import '../home/home_palette.dart';
import '../widgets/album_art_hero.dart';
import '../widgets/mini_player.dart';
import '../widgets/skeleton.dart';
import '../widgets/song_quick_actions.dart';
import '../widgets/song_download_button.dart';
import 'artist_screen.dart';
import '../library/playlist_pick_scope.dart';
import '../links/share_music_link.dart';

/// An album, single or EP: cover, who made it, and the tracks to play.
///
/// [title], [imageUrl] and [artistName] show at once while the tracks load.
/// When opened from the artist's own page ([artistId] given), tapping the
/// artist's name goes back to that page instead of opening another copy.
class AlbumScreen extends StatefulWidget {
  const AlbumScreen({
    super.key,
    required this.browseId,
    required this.title,
    this.imageUrl,
    this.artistName,
    this.artistId,
    this.client,
    this.tintLoader,
  });

  final String browseId;
  final String title;
  final String? imageUrl;
  final String? artistName;
  final String? artistId;

  /// For tests; defaults to the shared client.
  final YtMusicNextClient? client;

  /// For tests; defaults to reading the cover's palette.
  final TintLoader? tintLoader;

  @override
  State<AlbumScreen> createState() => _AlbumScreenState();
}

class _AlbumScreenState extends State<AlbumScreen> {
  late Future<AlbumPage> _album = _load();
  final _scroll = ScrollController();
  final _barOpacity = ValueNotifier<double>(0);
  Color? _tint;
  String? _tintFor;

  Future<AlbumPage> _load() =>
      (widget.client ?? YtMusicNextClient.shared).album(widget.browseId);

  @override
  void initState() {
    super.initState();
    _scroll.addListener(() {
      // The title in the bar appears once the cover has scrolled away.
      _barOpacity.value = ((_scroll.offset - 220) / 60).clamp(0.0, 1.0);
    });
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => _ensureTint(widget.imageUrl),
    );
  }

  @override
  void dispose() {
    _scroll.dispose();
    _barOpacity.dispose();
    super.dispose();
  }

  Future<void> _ensureTint(String? url) async {
    if (!mounted || url == null || url.isEmpty || url == _tintFor) return;
    _tintFor = url;
    final isLight = Theme.of(context).brightness == Brightness.light;
    final loader = resolveTintLoader(widget.tintLoader);
    final color = await loader(url, isLight);
    if (mounted && _tintFor == url && color != null) {
      setState(() => _tint = color);
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = HomePalette.of(context);
    final background = Theme.of(context).scaffoldBackgroundColor;
    final tint =
        _tint ??
        Color.alphaBlend(palette.primary.withOpacity(0.18), background);

    return Scaffold(
      backgroundColor: background,
      body: Stack(
        children: [
          // A wash of the cover's colour behind the top of the page.
          Positioned(
            left: 0,
            right: 0,
            top: 0,
            height: 480,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 500),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [tint.withOpacity(0.7), background],
                ),
              ),
            ),
          ),
          FutureBuilder<AlbumPage>(
            future: _album,
            builder: (context, snapshot) {
              final album = snapshot.data;
              final cover = album?.thumbnailUrl.isNotEmpty == true
                  ? album!.thumbnailUrl
                  : widget.imageUrl;
              if (album != null) {
                WidgetsBinding.instance.addPostFrameCallback(
                  (_) => _ensureTint(album.thumbnailUrl),
                );
              }

              return CustomScrollView(
                controller: _scroll,
                physics: const BouncingScrollPhysics(
                  parent: AlwaysScrollableScrollPhysics(),
                ),
                slivers: [
                  _AlbumBar(
                    title: album?.title ?? widget.title,
                    opacity: _barOpacity,
                    onShare: album == null
                        ? null
                        : () => shareMusicLink(
                            context,
                            albumShareLink(album),
                            title: album.title,
                            by: album.artistName,
                          ),
                  ),
                  SliverToBoxAdapter(child: _Cover(imageUrl: cover)),
                  SliverToBoxAdapter(
                    child: _TitleBlock(
                      title: album?.title ?? widget.title,
                      artistName: album?.artistName.isNotEmpty == true
                          ? album!.artistName
                          : widget.artistName,
                      meta: album == null
                          ? null
                          : ArtistPageRules.albumMeta(album),
                      onArtist: () => _openArtist(album),
                    ),
                  ),
                  if (snapshot.hasError)
                    SliverToBoxAdapter(
                      child: _ErrorBlock(
                        onRetry: () => setState(() {
                          _album = _load();
                        }),
                      ),
                    )
                  else if (album == null)
                    const SliverToBoxAdapter(child: _TrackSkeleton())
                  else ...[
                    SliverToBoxAdapter(child: _PlayRow(album: album)),
                    SliverList.builder(
                      itemCount: album.tracks.length,
                      itemBuilder: (_, i) => _TrackRow(album: album, index: i),
                    ),
                  ],
                  const SliverToBoxAdapter(child: SizedBox(height: 150)),
                ],
              );
            },
          ),
          const PageMiniPlayer(),
        ],
      ),
    );
  }

  void _openArtist(AlbumPage? album) {
    final id = album?.artistId ?? widget.artistId;
    final name = album?.artistName.isNotEmpty == true
        ? album!.artistName
        : widget.artistName;
    if (id == null || name == null) return;
    if (id == widget.artistId) {
      Navigator.of(context).maybePop();
    } else {
      openArtist(context, browseId: id, name: name);
    }
  }
}

class _AlbumBar extends StatelessWidget {
  const _AlbumBar({
    required this.title,
    required this.opacity,
    required this.onShare,
  });

  final String title;
  final ValueNotifier<double> opacity;

  /// Shares the album's link; null until the album has loaded.
  final VoidCallback? onShare;

  @override
  Widget build(BuildContext context) {
    final palette = HomePalette.of(context);
    return SliverAppBar(
      pinned: true,
      backgroundColor: Colors.transparent,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      leading: IconButton(
        tooltip: 'Back',
        icon: Icon(Icons.arrow_back_rounded, color: palette.textPrimary),
        onPressed: () => Navigator.of(context).maybePop(),
      ),
      actions: [
        if (onShare != null)
          Padding(
            padding: const EdgeInsets.only(right: 6),
            child: IconButton(
              tooltip: 'Share',
              icon: Icon(
                Icons.ios_share_rounded,
                color: palette.textPrimary,
              ),
              onPressed: onShare,
            ),
          ),
      ],
      title: ValueListenableBuilder<double>(
        valueListenable: opacity,
        builder: (_, value, _) => Opacity(
          opacity: value,
          child: Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: palette.textPrimary,
              fontSize: 17,
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
      ),
    );
  }
}

class _Cover extends StatelessWidget {
  const _Cover({required this.imageUrl});

  final String? imageUrl;

  @override
  Widget build(BuildContext context) {
    final size = (MediaQuery.sizeOf(context).width * 0.64).clamp(200.0, 300.0);
    return Padding(
      padding: const EdgeInsets.only(top: 6, bottom: 22),
      child: Center(
        child: Container(
          width: size,
          height: size,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withOpacity(0.45),
                blurRadius: 36,
                offset: const Offset(0, 18),
              ),
            ],
          ),
          child: AlbumArtHero(
            imageUrl: imageUrl ?? '',
            size: size,
            borderRadius: 18,
            showShadow: false,
          ),
        ),
      ),
    );
  }
}

class _TitleBlock extends StatelessWidget {
  const _TitleBlock({
    required this.title,
    required this.artistName,
    required this.meta,
    required this.onArtist,
  });

  final String title;
  final String? artistName;
  final String? meta;
  final VoidCallback onArtist;

  @override
  Widget build(BuildContext context) {
    final palette = HomePalette.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: palette.textPrimary,
              fontSize: 28,
              height: 1.05,
              fontWeight: FontWeight.w900,
              letterSpacing: -0.9,
            ),
          ),
          if (artistName != null && artistName!.isNotEmpty)
            InkWell(
              onTap: onArtist,
              borderRadius: BorderRadius.circular(8),
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 44),
                child: Align(
                  alignment: Alignment.centerLeft,
                  widthFactor: 1,
                  child: Text(
                    artistName!,
                    style: TextStyle(
                      color: palette.primary,
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ),
            ),
          if (meta != null)
            Text(
              meta!,
              style: TextStyle(color: palette.textMuted, fontSize: 13),
            ),
          const SizedBox(height: 18),
        ],
      ),
    );
  }
}

class _PlayRow extends StatelessWidget {
  const _PlayRow({required this.album});

  final AlbumPage album;

  @override
  Widget build(BuildContext context) {
    final palette = HomePalette.of(context);
    final player = context.read<PlayerProvider>();
    return Padding(
      padding: const EdgeInsets.fromLTRB(22, 0, 22, 12),
      child: Row(
        children: [
          Expanded(
            child: FilledButton.icon(
              onPressed: () => player.playSong(
                album.tracks.first,
                newQueue: album.tracks,
                label: album.title,
              ),
              icon: const Icon(Icons.play_arrow_rounded),
              label: const Text(
                'Play',
                style: TextStyle(fontWeight: FontWeight.w800),
              ),
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(50),
                backgroundColor: palette.primary,
                foregroundColor: context.kuro.onAccent,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(26),
                ),
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: FlatTextButton(
              label: 'Shuffle',
              fontSize: 17,
              onTap: () => player.playShuffled(
                List.of(album.tracks),
                label: album.title,
              ),
            ),
          ),
          const SizedBox(width: 6),
          AddAllButton(songs: album.tracks, size: 44),
        ],
      ),
    );
  }
}

class _TrackRow extends StatelessWidget {
  const _TrackRow({required this.album, required this.index});

  final AlbumPage album;
  final int index;

  @override
  Widget build(BuildContext context) {
    final palette = HomePalette.of(context);
    final song = album.tracks[index];
    final state = context
        .select<PlayerProvider, ({bool current, bool playing})>(
          (p) => (current: p.currentSong?.id == song.id, playing: p.isPlaying),
        );
    final color = state.current ? palette.primary : palette.textPrimary;
    final differentArtist =
        song.artist.isNotEmpty && song.artist != album.artistName;
    final subtitle = [
      if (differentArtist) song.artist,
      ?album.plays[song.id],
    ].join(' · ');

    return InkWell(
      onTap: songTapOrPick(
        context,
        song,
        () => context.read<PlayerProvider>().playSong(
          song,
          newQueue: album.tracks,
          label: album.title,
        ),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 60),
        child: Padding(
          padding: const EdgeInsets.only(left: 22, right: 6, top: 6, bottom: 6),
          child: Row(
            children: [
              SizedBox(
                width: 28,
                child: state.current
                    ? Icon(
                        state.playing
                            ? Icons.equalizer_rounded
                            : Icons.pause_rounded,
                        color: palette.primary,
                        size: 20,
                      )
                    : Text(
                        '${index + 1}',
                        style: TextStyle(
                          color: palette.textMuted,
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      song.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: color,
                        fontSize: 15.5,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.2,
                      ),
                    ),
                    if (subtitle.isNotEmpty)
                      Text(
                        subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: palette.textMuted,
                          fontSize: 12.5,
                        ),
                      ),
                  ],
                ),
              ),
              if (song.duration > Duration.zero)
                Text(
                  Formatters.formatDuration(song.duration),
                  style: TextStyle(color: palette.textMuted, fontSize: 12.5),
                ),
              // Every track can be saved for offline and added to a playlist
              // from its row. While songs are being picked for a playlist the
              // download button steps aside.
              if (PlaylistPickScope.maybeOf(context) == null)
                SongDownloadButton(
                  song: song,
                  idleColor: palette.textMuted,
                  doneColor: palette.primary,
                ),
              AddToPlaylistButton(
                song: song,
                idleColor: palette.textMuted,
                doneColor: palette.primary,
              ),
              IconButton(
                tooltip: 'More',
                icon: Icon(Icons.more_vert_rounded, color: palette.textMuted),
                onPressed: () => showSongQuickActions(context, song),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ErrorBlock extends StatelessWidget {
  const _ErrorBlock({required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final palette = HomePalette.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(22, 24, 22, 0),
      child: Column(
        children: [
          Icon(Icons.cloud_off_rounded, size: 36, color: palette.textMuted),
          const SizedBox(height: 10),
          Text(
            'Could not load the tracks',
            style: TextStyle(
              color: palette.textPrimary,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 12),
          FlatTextButton(label: 'Try again', onTap: onRetry),
        ],
      ),
    );
  }
}

class _TrackSkeleton extends StatelessWidget {
  const _TrackSkeleton();

  @override
  Widget build(BuildContext context) {
    return SkeletonPulse(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(22, 4, 22, 0),
        child: Column(
          children: [
            const Row(
              children: [
                Expanded(child: SkeletonBlock(height: 50, radius: 26)),
                SizedBox(width: 12),
                Expanded(child: SkeletonBlock(height: 50, radius: 26)),
              ],
            ),
            const SizedBox(height: 22),
            for (var i = 0; i < 6; i++)
              const Padding(
                padding: EdgeInsets.only(bottom: 18),
                child: Row(
                  children: [
                    SkeletonBlock(width: 20, height: 14),
                    SizedBox(width: 16),
                    SkeletonBlock(width: 200, height: 14),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}
