import 'dart:io';

import '../player/download_all.dart';
import '../glass/glass_kit.dart';
import '../../theme/kuro_colors.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../models/playlist_model.dart';
import '../../providers/player_provider.dart';
import '../../providers/library_provider.dart';
import '../widgets/mini_player.dart';
import '../library/playlist_collage.dart';
import '../library/playlist_header.dart';
import 'artist_screen.dart' show resolveTintLoader;
import '../../theme/color_palette.dart';
import '../library/playlist_downloads.dart';
import '../library/playlist_pick_host.dart';
import '../library/playlist_tracks.dart';
import '../library/smart_shuffle.dart';
import '../library/new_playlist_dialog.dart';
import '../brand/kuro_cat.dart';
import '../widgets/liquid_glass_toast.dart';
import '../links/share_own_playlist.dart';
import '../../services/playlist_publisher.dart';

class PlaylistDetailScreen extends StatefulWidget {
  final PlaylistModel playlist;

  const PlaylistDetailScreen({super.key, required this.playlist});

  @override
  State<PlaylistDetailScreen> createState() => _PlaylistDetailScreenState();
}

class _PlaylistDetailScreenState extends State<PlaylistDetailScreen> {
  /// Tracks show drag handles and remove buttons instead of the usual rows.
  bool _editing = false;

  final _scroll = ScrollController();

  /// How far the name in the top bar has faded in (0 at the top of the page).
  final _barOpacity = ValueNotifier<double>(0);

  /// The colour taken from the cover, washed behind the top of the page.
  Color? _tint;
  String? _tintFor;

  /// The YouTube copy made when the playlist was shared, looked up again
  /// whenever sharing changes.
  late Future<PublishedPlaylist?> _published = _lookUpShared();

  Future<PublishedPlaylist?> _lookUpShared() =>
      PlaylistPublisher().publishedFor(widget.playlist.id);

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
    PublishedPlaylistStore.changes.addListener(_sharingChanged);
  }

  @override
  void dispose() {
    PublishedPlaylistStore.changes.removeListener(_sharingChanged);
    _scroll.dispose();
    _barOpacity.dispose();
    super.dispose();
  }

  void _sharingChanged() {
    if (!mounted) return;
    setState(() {
      _published = _lookUpShared();
    });
  }

  /// The name fades into the top bar as the big one goes under it (it sits
  /// just below the cover and its margins).
  void _onScroll() {
    final cover = PlaylistHeroCover.sizeFor(MediaQuery.sizeOf(context).width);
    final nameTop = cover + PlaylistHeroCover.margins;
    _barOpacity.value = ((_scroll.offset - nameTop + 10) / 40).clamp(0.0, 1.0);
  }

  Future<void> _ensureTint(String? url) async {
    if (!mounted || url == null || url.isEmpty || url == _tintFor) return;
    _tintFor = url;
    final isLight = Theme.of(context).brightness == Brightness.light;
    try {
      // A cover saved on the phone is read from its file; others online.
      final color = url.startsWith('http')
          ? await resolveTintLoader(null)(url, isLight)
          : File(url).existsSync()
          ? await DynamicPalette.tintOfFile(url, isLight: isLight)
          : null;
      if (mounted && _tintFor == url && color != null) {
        setState(() => _tint = color);
      }
    } catch (_) {
      // No colour from this cover: the page keeps its quiet default.
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final player = context.read<PlayerProvider>();
    final hasSong = context.select<PlayerProvider, bool>(
      (p) => p.currentSong != null,
    );
    final library = context.watch<LibraryProvider>();
    final kuro = context.kuro;
    final background = theme.scaffoldBackgroundColor;

    // Get live playlist state from library provider if it exists
    final livePlaylist = library.playlists.firstWhere(
      (p) => p.id == widget.playlist.id,
      orElse: () => widget.playlist,
    );

    final songs = livePlaylist.songs;
    final covers = PlaylistCollage.covers(livePlaylist);
    final coverUrl = livePlaylist.thumbnailUrl?.isNotEmpty == true
        ? livePlaylist.thumbnailUrl
        : (covers.isEmpty ? null : covers.first);
    if (coverUrl != _tintFor) {
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => _ensureTint(coverUrl),
      );
    }
    final tint = _tint ?? Color.alphaBlend(kuro.tint(0.10), background);

    return Scaffold(
      backgroundColor: background,
      body: Stack(
        children: [
          // A soft wash of the cover's colour behind the top of the page.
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
                  colors: [tint.withValues(alpha: 0.55), background],
                ),
              ),
            ),
          ),
          CustomScrollView(
            controller: _scroll,
            physics: const AlwaysScrollableScrollPhysics(
              parent: BouncingScrollPhysics(),
            ),
            slivers: [
              SliverAppBar(
                backgroundColor: Colors.transparent,
                surfaceTintColor: Colors.transparent,
                elevation: 0,
                pinned: true,
                leading: Padding(
                  padding: const EdgeInsets.only(left: 12),
                  child: Center(child: const GlassBackButton()),
                ),
                // The name comes up here once the header has scrolled away.
                title: ValueListenableBuilder<double>(
                  valueListenable: _barOpacity,
                  builder: (_, value, _) => value == 0
                      ? const SizedBox.shrink()
                      : Opacity(
                          opacity: value,
                          child: Text(
                            livePlaylist.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: kuro.ink,
                              fontSize: 17,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                ),
                actions: [
                  Center(
                    child: GlassIconButton(
                      icon: Icons.ios_share_rounded,
                      label: 'Share',
                      iconSize: 22,
                      onTap: () => shareOwnPlaylist(context, livePlaylist),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Padding(
                    padding: const EdgeInsets.only(right: 16),
                    child: Center(
                      child: GlassIconButton(
                        icon: Icons.more_horiz_rounded,
                        label: 'More',
                        onTap: () => _showPlaylistActions(
                          context,
                          library,
                          livePlaylist,
                        ),
                      ),
                    ),
                  ),
                ],
              ),

              SliverToBoxAdapter(
                child: PlaylistHeroCover(playlist: livePlaylist),
              ),
              SliverToBoxAdapter(
                child: FutureBuilder<PublishedPlaylist?>(
                  future: _published,
                  builder: (context, shared) => PlaylistPageHeader(
                    playlist: livePlaylist,
                    library: library,
                    published: shared.data,
                    onPlay: () => player.playSong(
                      songs.first,
                      newQueue: songs,
                      label: livePlaylist.title,
                    ),
                    onShuffle: () =>
                        player.playShuffled(songs, label: livePlaylist.title),
                    onSmartShuffle: () =>
                        playSmartShuffle(context, livePlaylist),
                    onAddSongs: () =>
                        _showAddSongsModal(context, library, livePlaylist),
                    onShare: () => shareOwnPlaylist(context, livePlaylist),
                  ),
                ),
              ),

              const SliverToBoxAdapter(child: SizedBox(height: 14)),

              // Tracks List
              if (songs.isEmpty)
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: Center(
                    child: CatEmpty(
                      title: 'No tracks in this playlist yet',
                      action: GlassButton(
                        label: 'Add Songs to Playlist',
                        icon: Icons.add_rounded,
                        primary: true,
                        onTap: () =>
                            _showAddSongsModal(context, library, livePlaylist),
                      ),
                    ),
                  ),
                )
              else
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.only(
                      left: 4,
                      right: 4,
                      bottom: 140,
                    ),
                    child: PlaylistTracks(
                      playlist: livePlaylist,
                      editing: _editing,
                      onToggleEditing: () =>
                          setState(() => _editing = !_editing),
                    ),
                  ),
                ),
            ],
          ),

          // Persistent Floating Mini-Player at bottom
          if (hasSong)
            const Positioned(
              left: 0,
              right: 0,
              bottom: 12,
              child: MiniPlayer(),
            ),
        ],
      ),
    );
  }

  void _showAddSongsModal(
    BuildContext context,
    LibraryProvider library,
    PlaylistModel playlist,
  ) {
    openAddSongsSearch(context, playlist);
  }

  /// Switches "Keep offline" and, when it goes on, starts fetching the songs
  /// that are missing (asking about mobile data and space as any download
  /// does). If that has to wait, the app fetches them later on Wi-Fi.
  Future<void> _setKeepOffline(
    BuildContext context,
    LibraryProvider library,
    PlaylistModel playlist,
    bool keep,
  ) async {
    await library.setKeepOffline(playlist.id, keep);
    if (!context.mounted) return;
    if (!keep) {
      LiquidGlassToast.show(
        context,
        message: 'No longer kept offline',
        subtitle: 'Songs already downloaded stay on this phone',
        icon: Icons.offline_pin_outlined,
      );
      return;
    }
    final live = library.playlists.firstWhere(
      (p) => p.id == playlist.id,
      orElse: () => playlist,
    );
    if (live.songs.isEmpty) {
      LiquidGlassToast.show(
        context,
        message: 'Kept offline',
        subtitle: 'Songs you add will download on Wi-Fi',
        icon: Icons.offline_pin_rounded,
      );
      return;
    }
    await downloadAllOffline(
      context,
      live.songs,
      library,
      playlistTitle: live.title,
    );
  }

  void _showPlaylistActions(
    BuildContext context,
    LibraryProvider library,
    PlaylistModel playlist,
  ) {
    showGlassSheet<void>(
      context,
      builder: (ctx) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(
            leading: const Icon(Icons.edit_rounded),
            title: const Text('Rename Playlist'),
            onTap: () async {
              Navigator.of(ctx).pop();
              final newName = await showRenamePlaylistDialog(
                context,
                currentTitle: playlist.title,
              );
              if (newName != null && context.mounted) {
                await library.renamePlaylist(playlist.id, newName);
                if (context.mounted) {
                  LiquidGlassToast.show(
                    context,
                    message: 'Playlist renamed',
                    subtitle: newName,
                    icon: Icons.check_circle_rounded,
                  );
                }
              }
            },
          ),
          ListenableBuilder(
            listenable: library,
            builder: (_, _) {
              final keep = library.isKeptOffline(playlist.id);
              return SwitchListTile(
                secondary: const Icon(Icons.offline_pin_rounded),
                title: const Text('Keep offline'),
                subtitle: Text(
                  keep
                      ? 'New songs download on Wi-Fi'
                      : 'Download every song, and the ones you add later',
                ),
                value: keep,
                onChanged: (value) {
                  Navigator.of(ctx).pop();
                  _setKeepOffline(context, library, playlist, value);
                },
              );
            },
          ),
          ListenableBuilder(
            listenable: library,
            builder: (_, _) {
              if (library.removableDownloads(playlist.id).isEmpty) {
                return const SizedBox.shrink();
              }
              return ListTile(
                leading: const Icon(Icons.download_done_rounded),
                title: const Text('Remove downloads'),
                subtitle: const Text('Free the room these songs take'),
                onTap: () {
                  Navigator.of(ctx).pop();
                  removePlaylistDownloadsFlow(context, library, playlist);
                },
              );
            },
          ),
          ListTile(
            leading: const Icon(Icons.add_rounded),
            title: const Text('Add Songs'),
            onTap: () {
              Navigator.of(ctx).pop();
              _showAddSongsModal(context, library, playlist);
            },
          ),
          // Only once the playlist was shared as a link.
          FutureBuilder<PublishedPlaylist?>(
            future: PlaylistPublisher().publishedFor(playlist.id),
            builder: (_, snapshot) {
              if (snapshot.data == null) return const SizedBox.shrink();
              return ListTile(
                leading: const Icon(Icons.link_off_rounded),
                title: const Text('Stop sharing'),
                subtitle: const Text('The shared link stops opening'),
                onTap: () {
                  Navigator.of(ctx).pop();
                  stopSharingPlaylist(context, playlist);
                },
              );
            },
          ),
          ListTile(
            leading: Icon(Icons.delete_outline_rounded, color: ctx.kuro.danger),
            title: Text(
              'Delete Playlist',
              style: TextStyle(
                color: ctx.kuro.danger,
                fontWeight: FontWeight.w700,
              ),
            ),
            onTap: () {
              Navigator.of(ctx).pop();
              deleteOwnPlaylist(
                context,
                library,
                playlist,
                onDeleted: () {
                  if (Navigator.of(context).canPop()) {
                    Navigator.of(context).pop();
                  }
                },
              );
            },
          ),
        ],
      ),
    );
  }
}
