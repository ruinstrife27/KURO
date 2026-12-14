import '../widgets/kuro_loader.dart';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../models/playlist_page.dart';
import '../../providers/library_provider.dart';
import '../../providers/player_provider.dart';
import '../../services/yt_music_next_client.dart';
import '../../theme/kuro_colors.dart';
import '../../utils/formatters.dart';
import '../glass/glass_kit.dart';
import '../home/home_palette.dart';
import '../widgets/album_art_hero.dart';
import '../widgets/liquid_glass_toast.dart';
import '../widgets/mini_player.dart';
import '../widgets/skeleton.dart';
import '../widgets/song_quick_actions.dart';
import '../widgets/song_download_button.dart';
import '../player/download_all_button.dart';
import 'artist_screen.dart';
import '../../services/music_link.dart';
import '../links/share_music_link.dart';
import '../library/playlist_pick_scope.dart';

/// Opens the page of a playlist found by search.
void openPlaylist(
  BuildContext context, {
  required String playlistId,
  required String title,
  String? imageUrl,
  String? owner,
}) {
  Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => RemotePlaylistScreen(
        playlistId: playlistId,
        title: title,
        imageUrl: imageUrl,
        owner: owner,
      ),
    ),
  );
}

/// A playlist from the service: cover, who made it, its tracks to play, and a
/// button that keeps a copy in the library.
///
/// [title], [imageUrl] and [owner] show at once while the tracks load. Long
/// playlists load their later tracks as the list is scrolled.
class RemotePlaylistScreen extends StatefulWidget {
  const RemotePlaylistScreen({
    super.key,
    required this.playlistId,
    required this.title,
    this.imageUrl,
    this.owner,
    this.client,
    this.tintLoader,
  });

  final String playlistId;
  final String title;
  final String? imageUrl;
  final String? owner;

  /// For tests; defaults to the shared client.
  final YtMusicNextClient? client;

  /// For tests; defaults to reading the cover's palette.
  final TintLoader? tintLoader;

  @override
  State<RemotePlaylistScreen> createState() => _RemotePlaylistScreenState();
}

class _RemotePlaylistScreenState extends State<RemotePlaylistScreen> {
  /// A copy kept in the library takes at most this many pages of tracks.
  static const _saveMaxPages = 12;

  final _scroll = ScrollController();
  final _barOpacity = ValueNotifier<double>(0);
  PlaylistPage? _page;
  bool _failed = false;
  bool _loadingMore = false;
  bool _saving = false;
  Color? _tint;
  String? _tintFor;

  YtMusicNextClient get _client => widget.client ?? YtMusicNextClient.shared;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
    _load();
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

  void _onScroll() {
    _barOpacity.value = ((_scroll.offset - 220) / 60).clamp(0.0, 1.0);
    if (_scroll.hasClients && _scroll.position.extentAfter < 700) {
      unawaited(_loadMore());
    }
  }

  Future<void> _load() async {
    setState(() => _failed = false);
    try {
      final page = await _client.playlist(widget.playlistId);
      if (!mounted) return;
      setState(() => _page = page);
      unawaited(_ensureTint(page.thumbnailUrl));
    } on Exception {
      if (mounted) setState(() => _failed = true);
    }
  }

  Future<void> _loadMore() async {
    final page = _page;
    if (page == null || !page.hasMore || _loadingMore) return;
    _loadingMore = true;
    try {
      final more = await _client.playlistMore(page);
      if (mounted) setState(() => _page = more);
    } on Exception {
      // The tracks so far stay; scrolling again tries again.
    } finally {
      _loadingMore = false;
    }
  }

  Future<void> _ensureTint(String? url) async {
    if (!mounted || url == null || url.isEmpty || url == _tintFor) return;
    _tintFor = url;
    final isLight = Theme.of(context).brightness == Brightness.light;
    final color = await resolveTintLoader(widget.tintLoader)(url, isLight);
    if (mounted && _tintFor == url && color != null) {
      setState(() => _tint = color);
    }
  }

  Future<void> _save() async {
    var page = _page;
    if (page == null || _saving) return;
    final library = context.read<LibraryProvider>();
    setState(() => _saving = true);
    try {
      for (var i = 0; page!.hasMore && i < _saveMaxPages; i++) {
        page = await _client.playlistMore(page);
      }
      final saved = page;
      await library.importPlaylist(
        title: saved.title,
        songs: saved.tracks,
        description: saved.description,
        thumbnailUrl: saved.thumbnailUrl,
        author: saved.owner.isEmpty ? null : saved.owner,
      );
      if (!mounted) return;
      setState(() => _page = saved);
      LiquidGlassToast.show(
        context,
        message: 'Saved to your library',
        subtitle: '${saved.tracks.length} songs',
        icon: Icons.check_rounded,
      );
    } on Exception {
      if (mounted) {
        LiquidGlassToast.show(
          context,
          message: 'Could not save the playlist',
          icon: Icons.cloud_off_rounded,
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = HomePalette.of(context);
    final background = Theme.of(context).scaffoldBackgroundColor;
    final tint =
        _tint ??
        Color.alphaBlend(palette.primary.withOpacity(0.18), background);
    final page = _page;
    final cover = page?.thumbnailUrl ?? widget.imageUrl;
    final title = page?.title ?? widget.title;
    final owner = page?.owner.isNotEmpty == true ? page!.owner : widget.owner;
    final shareLink = MusicLink.playlist(widget.playlistId);

    return Scaffold(
      backgroundColor: background,
      body: Stack(
        children: [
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
          CustomScrollView(
            controller: _scroll,
            physics: const BouncingScrollPhysics(
              parent: AlwaysScrollableScrollPhysics(),
            ),
            slivers: [
              SliverAppBar(
                pinned: true,
                backgroundColor: Colors.transparent,
                surfaceTintColor: Colors.transparent,
                elevation: 0,
                leadingWidth: 64,
                leading: const Padding(
                  padding: EdgeInsets.only(left: 10),
                  child: GlassBackButton(),
                ),
                actions: [
                  if (shareLink != null)
                    Padding(
                      padding: const EdgeInsets.only(right: 10),
                      child: GlassIconButton(
                        icon: Icons.ios_share_rounded,
                        label: 'Share',
                        iconSize: 22,
                        onTap: () => shareMusicLink(
                          context,
                          shareLink,
                          title: title,
                          by: owner,
                        ),
                      ),
                    ),
                ],
                title: ValueListenableBuilder<double>(
                  valueListenable: _barOpacity,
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
              ),
              SliverToBoxAdapter(child: _Cover(imageUrl: cover)),
              SliverToBoxAdapter(
                child: _Header(
                  title: title,
                  owner: page?.owner.isNotEmpty == true
                      ? page!.owner
                      : widget.owner,
                  stats: page?.stats,
                  description: page?.description,
                ),
              ),
              if (_failed)
                SliverToBoxAdapter(child: _ErrorBlock(onRetry: _load))
              else if (page == null)
                const SliverToBoxAdapter(child: _TrackSkeleton())
              else ...[
                SliverToBoxAdapter(
                  child: _Actions(page: page, saving: _saving, onSave: _save),
                ),
                SliverList.builder(
                  itemCount: page.tracks.length,
                  itemBuilder: (_, i) => _TrackRow(page: page, index: i),
                ),
                if (page.hasMore)
                  const SliverToBoxAdapter(
                    child: Padding(
                      padding: EdgeInsets.symmetric(vertical: 20),
                      child: Center(child: KuroLoader(size: 26)),
                    ),
                  ),
              ],
              const SliverToBoxAdapter(child: SizedBox(height: 150)),
            ],
          ),
          const PageMiniPlayer(),
        ],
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
            borderRadius: BorderRadius.circular(22),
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
            borderRadius: 22,
            showShadow: false,
          ),
        ),
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({
    required this.title,
    this.owner,
    this.stats,
    this.description,
  });

  final String title;
  final String? owner;
  final String? stats;
  final String? description;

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
          if (owner != null && owner!.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              owner!,
              style: TextStyle(
                color: palette.primary,
                fontSize: 15,
                fontWeight: FontWeight.w800,
              ),
            ),
          ],
          if (stats != null && stats!.isNotEmpty) ...[
            const SizedBox(height: 3),
            Text(
              stats!,
              style: TextStyle(color: palette.textMuted, fontSize: 13),
            ),
          ],
          if (description != null && description!.isNotEmpty) ...[
            const SizedBox(height: 10),
            Text(
              description!,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: palette.textMuted,
                fontSize: 13,
                height: 1.35,
              ),
            ),
          ],
          const SizedBox(height: 18),
        ],
      ),
    );
  }
}

class _Actions extends StatelessWidget {
  const _Actions({
    required this.page,
    required this.saving,
    required this.onSave,
  });

  final PlaylistPage page;
  final bool saving;
  final VoidCallback onSave;

  @override
  Widget build(BuildContext context) {
    final player = context.read<PlayerProvider>();
    // Play and Shuffle get the whole width, so "Play" always reads; the round
    // buttons sit on a row of their own below.
    return Padding(
      padding: const EdgeInsets.fromLTRB(22, 0, 22, 12),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: GlassButton(
                  label: 'Play',
                  icon: Icons.play_arrow_rounded,
                  primary: true,
                  expand: true,
                  height: 52,
                  onTap: page.tracks.isEmpty
                      ? null
                      : () => player.playSong(
                          page.tracks.first,
                          newQueue: page.tracks,
                          label: page.title,
                        ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: FlatTextButton(
                  label: 'Shuffle',
                  fontSize: 17,
                  onTap: page.tracks.isEmpty
                      ? null
                      : () => player.playShuffled(
                          List.of(page.tracks),
                          label: page.title,
                        ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (page.tracks.isNotEmpty) ...[
                DownloadAllButton(
                  songs: page.tracks,
                  playlistTitle: page.title,
                  size: 48,
                  iconSize: 22,
                ),
                const SizedBox(width: 14),
                AddAllButton(songs: page.tracks, size: 48),
                const SizedBox(width: 14),
              ],
              GlassIconButton(
                icon: saving
                    ? Icons.hourglass_top_rounded
                    : Icons.library_add_outlined,
                label: 'Save to library',
                size: 48,
                iconSize: 22,
                onTap: saving ? null : onSave,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _TrackRow extends StatelessWidget {
  const _TrackRow({required this.page, required this.index});

  final PlaylistPage page;
  final int index;

  @override
  Widget build(BuildContext context) {
    final palette = HomePalette.of(context);
    final song = page.tracks[index];
    final state = context
        .select<PlayerProvider, ({bool current, bool playing})>(
          (p) => (current: p.currentSong?.id == song.id, playing: p.isPlaying),
        );
    final color = state.current ? palette.primary : palette.textPrimary;

    return InkWell(
      onTap: songTapOrPick(
        context,
        song,
        () => context.read<PlayerProvider>().playSong(
          song,
          newQueue: page.tracks,
          label: page.title,
        ),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 64),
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
                          fontSize: 14,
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
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: color,
                        fontSize: 15.5,
                        height: 1.15,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.2,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      song.artist,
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
              if (song.duration > Duration.zero) ...[
                const SizedBox(width: 8),
                Text(
                  Formatters.formatDuration(song.duration),
                  style: TextStyle(color: palette.textMuted, fontSize: 12.5),
                ),
              ],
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
    final kuro = context.kuro;
    return Padding(
      padding: const EdgeInsets.fromLTRB(22, 24, 22, 0),
      child: Column(
        children: [
          Icon(Icons.cloud_off_rounded, size: 36, color: kuro.inkMuted),
          const SizedBox(height: 10),
          Text(
            'Could not load this playlist',
            style: TextStyle(color: kuro.ink, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 14),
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
            const SkeletonBlock(height: 52, radius: 26),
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
