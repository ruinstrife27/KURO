import '../glass/glass_kit.dart';
import '../../theme/kuro_colors.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../models/playlist_model.dart';
import '../../models/song_model.dart';
import '../../providers/connectivity_provider.dart';
import '../../providers/library_provider.dart';
import '../../providers/player_provider.dart';
import '../../services/home_extras_rules.dart';
import '../widgets/song_tile.dart';
import '../widgets/bouncing_widget.dart';
import '../library/combine_playlists_sheet.dart';
import '../library/downloads_strip.dart';
import '../library/library_mixes.dart';
import '../library/new_playlist_dialog.dart';
import '../library/playlist_feedback.dart';
import '../links/share_own_playlist.dart' show deleteOwnPlaylist;
import '../library/song_selection.dart';
import '../library/song_swipe.dart';
import '../../services/library_sort.dart';
import '../../services/storage_service.dart';
import '../widgets/adaptive_columns.dart';
import '../widgets/text_fit.dart';
import '../widgets/kuro_image.dart';
import '../widgets/liquid_glass_toast.dart';
import '../brand/kuro_cat.dart';
import 'playlist_detail_screen.dart';
import '../links/open_music_link.dart';

class LibraryScreen extends StatefulWidget {
  const LibraryScreen({super.key});

  @override
  State<LibraryScreen> createState() => _LibraryScreenState();
}

class _LibraryScreenState extends State<LibraryScreen> {
  final List<String> _tabs = ['Playlists', 'Favorites', 'Downloads'];
  String _selectedTab = 'Playlists';

  /// Orders and the grid choice, kept on the phone.
  LibraryView _view = const LibraryView();

  /// Songs chosen with a long press in Favorites or Downloads.
  final SongSelection _selection = SongSelection();

  @override
  void initState() {
    super.initState();
    StorageService().loadLibraryView().then((view) {
      if (mounted) setState(() => _view = view);
    });
  }

  @override
  void dispose() {
    _selection.dispose();
    super.dispose();
  }

  void _setView(LibraryView view) {
    if (view == _view) return;
    setState(() => _view = view);
    StorageService().saveLibraryView(view);
  }

  void _openTab(String tab) {
    _selection.clear();
    setState(() => _selectedTab = tab);
  }

  /// The songs of the open tab in the order shown, for the selection bar.
  List<SongModel> _shownSongs(LibraryProvider library) => switch (_selectedTab) {
    'Favorites' => LibrarySort.songs(
      library.favorites,
      _view.favorites,
      plays: library.playCount,
    ),
    'Downloads' => LibrarySort.songs(
      library.downloadedSongs,
      _view.downloads,
      plays: library.playCount,
    ),
    _ => const [],
  };

  @override
  Widget build(BuildContext context) {
    final library = context.watch<LibraryProvider>();
    final player = context.read<PlayerProvider>();
    final theme = Theme.of(context);
    final primary = theme.colorScheme.primary;
    final isLight = theme.brightness == Brightness.light;

    final textPrimary = context.kuro.ink;
    final textMuted = context.kuro.inkMuted;

    return Scaffold(
      backgroundColor: Colors.transparent,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        titleSpacing: 22,
        toolbarHeight: 72,
        title: Text(
          'Library',
          style: TextStyle(
            fontSize: 34,
            fontWeight: FontWeight.w800,
            letterSpacing: -1.3,
            color: textPrimary,
          ),
        ),
      ),
      body: SongSelectionScope(
        selection: _selection,
        child: Column(
        children: [
          // While songs are chosen, what to do with them takes the tabs' place.
          ListenableBuilder(
            listenable: _selection,
            builder: (context, tabs) {
              if (!_selection.active) return tabs!;
              final downloads = _selectedTab == 'Downloads';
              return PopScope(
                canPop: false,
                onPopInvokedWithResult: (didPop, _) {
                  if (!didPop) _selection.clear();
                },
                child: SongSelectionBar(
                  selection: _selection,
                  songs: _shownSongs(library),
                  listName: _selectedTab,
                  canDownload: !downloads,
                  removeLabel: downloads ? 'Remove download' : 'Unlike',
                  onRemove: (picked) => downloads
                      ? removeDownloadsWithUndo(context, library, picked)
                      : unlikeWithUndo(context, library, picked),
                ),
              );
            },
            child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 6),
            child: Row(
              children: _tabs.map((tab) {
                final isSelected = tab == _selectedTab;
                return Expanded(
                  child: BouncingWidget(
                    onTap: () => _openTab(tab),
                    scaleFactor: 0.95,
                    // Plain words; the chosen one is bold with a line under it.
                    child: Container(
                      height: 46,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        border: Border(
                          bottom: BorderSide(
                            color: isSelected
                                ? context.kuro.ink
                                : context.kuro.divider,
                            width: isSelected ? 2 : 0.8,
                          ),
                        ),
                      ),
                      child: Text(
                        tab,
                        style: TextStyle(
                          color: isSelected ? context.kuro.ink : textMuted,
                          fontSize: 16,
                          fontWeight: isSelected
                              ? FontWeight.w800
                              : FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                );
              }).toList(),
            ),
          ),
          ),
          const SizedBox(height: 10),

          // Tab View Content
          Expanded(
            child: _selectedTab == 'Playlists'
                ? _buildPlaylistsTab(
                    context,
                    library,
                    player,
                    primary,
                    textPrimary,
                    textMuted,
                    isLight,
                  )
                : _selectedTab == 'Favorites'
                ? _buildFavoritesTab(
                    context,
                    library,
                    player,
                    primary,
                    textPrimary,
                    textMuted,
                  )
                : _buildDownloadedTab(
                    context,
                    library,
                    player,
                    primary,
                    textPrimary,
                    textMuted,
                  ),
          ),
        ],
      ),
      ),
    );
  }

  Widget _buildPlaylistsTab(
    BuildContext context,
    LibraryProvider library,
    PlayerProvider player,
    Color primary,
    Color textPrimary,
    Color textMuted,
    bool isLight,
  ) {
    // Pinned first, then in the chosen order (newest first by default, so a
    // playlist just made is the first one under Create).
    final pinned = library.pinnedPlaylistIds;
    final playlists = LibrarySort.playlists(
      library.playlists,
      _view.playlists,
      pinned: pinned,
    );
    // Mixes are radios, which need a connection. A test without a connectivity
    // provider counts as online.
    final offline = context.watch<ConnectivityProvider?>()?.isOffline ?? false;

    return ListView(
      padding: const EdgeInsets.only(bottom: 160, top: 4),
      physics: const BouncingScrollPhysics(),
      children: [
        // Flat rows, like the system library: a bare icon, the name, a hairline.
        _LibraryRow(
          leading: const _IconBox(Icons.add_rounded),
          title: 'Create Playlist',
          subtitle: 'Custom track list',
          onTap: () => _showCreatePlaylistDialog(context, library),
        ),
        // Imports a public Spotify playlist, or opens a shared YouTube Music link.
        if (!offline)
          _LibraryRow(
            leading: const _IconBox(Icons.playlist_add_check_rounded),
            title: 'Import Spotify Playlist',
            subtitle: 'Also supports YouTube Music links',
            onTap: () => showAddFromLinkDialog(context),
          ),
        if (playlists.length >= 2)
          _LibraryRow(
            leading: const _IconBox(Icons.merge_rounded),
            title: 'Combine playlists',
            subtitle: 'Make a new one from several',
            onTap: () => _combine(library),
          ),

        // The listener's own playlists, above the mixes made for them.
        if (playlists.isNotEmpty) ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(22, 16, 10, 0),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    'Playlists',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.7,
                      color: textPrimary,
                    ),
                  ),
                ),
                _SortButton(
                  label: _view.playlists.label,
                  onTap: () => _pickSort<PlaylistSort>(
                    PlaylistSort.values,
                    _view.playlists,
                    (s) => s.label,
                    (s) => _setView(_view.copyWith(playlists: s)),
                  ),
                ),
                GlassIconButton(
                  icon: _view.playlistGrid
                      ? Icons.view_list_rounded
                      : Icons.grid_view_rounded,
                  label: _view.playlistGrid ? 'Show as list' : 'Show as grid',
                  liquid: false,
                  iconSize: 22,
                  onTap: () => _setView(
                    _view.copyWith(playlistGrid: !_view.playlistGrid),
                  ),
                ),
              ],
            ),
          ),
          if (_view.playlistGrid)
            _PlaylistGrid(
              playlists: playlists,
              pinned: pinned,
              cover: _playlistCover,
              onOpen: (pl) => _openPlaylist(context, pl),
              onMenu: (pl) => _showPlaylistMenu(context, pl, library),
            )
          else
            for (final pl in playlists)
              _LibraryRow(
                key: ValueKey('playlist_${pl.id}'),
                leading: _playlistCover(pl),
                title: pl.title,
                subtitle: HomeExtrasRules.songCount(pl.songs.length),
                pinned: pinned.contains(pl.id),
                trailing: IconButton(
                  tooltip: 'Playlist options',
                  icon: Icon(
                    Icons.more_horiz_rounded,
                    color: textMuted,
                    size: 24,
                  ),
                  onPressed: () => _showPlaylistMenu(context, pl, library),
                ),
                onLongPress: () => _showPlaylistMenu(context, pl, library),
                onTap: () => _openPlaylist(context, pl),
              ),
        ],
        const SizedBox(height: 18),

        // Mixes made from what the listener plays; none until there is a taste,
        // and none while offline (they would only fail).
        if (!offline) const LibraryMixes(),
      ],
    );
  }

  /// The picture of a playlist: its own cover, else the first song's, else its
  /// first letter.
  Widget _playlistCover(PlaylistModel pl) {
    final url = pl.thumbnailUrl ??
        (pl.songs.isEmpty ? null : pl.songs.first.thumbnailUrl);
    if (url != null && url.isNotEmpty) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(6),
        child: KuroImage(url),
      );
    }
    return _IconBox.letter(
      pl.title.isNotEmpty ? pl.title[0].toUpperCase() : 'P',
    );
  }

  Widget _buildFavoritesTab(
    BuildContext context,
    LibraryProvider library,
    PlayerProvider player,
    Color primary,
    Color textPrimary,
    Color textMuted,
  ) {
    final songs = library.favorites;

    if (songs.isEmpty) {
      return const Center(
        child: CatEmpty(
          title: 'No favorites yet',
          detail: 'Tap the heart icon on any song to save it here',
        ),
      );
    }

    final shown = LibrarySort.songs(
      songs,
      _view.favorites,
      plays: library.playCount,
    );
    return Column(
      children: [
        _sortRow(
          count: shown.length,
          current: _view.favorites,
          onPick: (s) => _setView(_view.copyWith(favorites: s)),
        ),
        Expanded(
          child: ListView.builder(
            padding: const EdgeInsets.only(left: 16, right: 16, bottom: 160),
            physics: const BouncingScrollPhysics(),
            itemCount: shown.length,
            itemBuilder: (context, index) {
              final song = shown[index];
              return SongSwipe(
                key: ValueKey('favorite_${song.id}'),
                song: song,
                removeIcon: Icons.heart_broken_outlined,
                removeLabel: 'Unlike',
                onRemove: () => unlikeWithUndo(context, library, [song]),
                child: SongTile(
                  song: song,
                  queueContext: shown,
                  queueLabel: 'Favorites',
                  showAdd: true,
                  showDownload: true,
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  /// "N songs" and the order of a song tab, above its list.
  Widget _sortRow({
    required int count,
    required SongSort current,
    required ValueChanged<SongSort> onPick,
  }) {
    final kuro = context.kuro;
    return Padding(
      padding: const EdgeInsets.fromLTRB(22, 0, 10, 0),
      child: Row(
        children: [
          Expanded(
            child: Text(
              HomeExtrasRules.songCount(count),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: kuro.inkMuted, fontSize: 14),
            ),
          ),
          _SortButton(
            label: current.label,
            onTap: () => _pickSort<SongSort>(
              SongSort.values,
              current,
              (s) => s.label,
              onPick,
            ),
          ),
        ],
      ),
    );
  }

  /// A sheet of the orders, the current one ticked.
  void _pickSort<T>(
    List<T> options,
    T current,
    String Function(T) label,
    ValueChanged<T> onPick,
  ) {
    showGlassSheet<T>(
      context,
      title: 'Sort by',
      builder: (ctx) {
        final kuro = ctx.kuro;
        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final o in options)
              ListTile(
                title: Text(
                  label(o),
                  style: TextStyle(
                    color: kuro.ink,
                    fontWeight: o == current ? FontWeight.w800 : FontWeight.w500,
                  ),
                ),
                trailing: o == current
                    ? Icon(Icons.check_rounded, color: kuro.accent)
                    : null,
                selected: o == current,
                onTap: () => Navigator.of(ctx).pop(o),
              ),
          ],
        );
      },
    ).then((picked) {
      if (picked != null && mounted) onPick(picked);
    });
  }

  void _openPlaylist(BuildContext context, PlaylistModel pl) {
    _selection.clear();
    Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => PlaylistDetailScreen(playlist: pl)),
    );
  }

  Widget _buildDownloadedTab(
    BuildContext context,
    LibraryProvider library,
    PlayerProvider player,
    Color primary,
    Color textPrimary,
    Color textMuted,
  ) {
    final downloadedTracks = library.downloadedSongs;

    return Column(
      children: [
        const DownloadsStrip(),
        Expanded(
          child: _downloadedList(
            library,
            downloadedTracks,
            textPrimary,
            textMuted,
          ),
        ),
      ],
    );
  }

  Widget _downloadedList(
    LibraryProvider library,
    List<SongModel> downloadedTracks,
    Color textPrimary,
    Color textMuted,
  ) {
    if (downloadedTracks.isEmpty) {
      return const Center(
        child: CatEmpty(
          title: 'No downloaded songs',
          detail: 'Tracks cached for offline listening will appear here',
        ),
      );
    }

    final shown = LibrarySort.songs(
      downloadedTracks,
      _view.downloads,
      plays: library.playCount,
    );
    return Column(
      children: [
        _sortRow(
          count: shown.length,
          current: _view.downloads,
          onPick: (s) => _setView(_view.copyWith(downloads: s)),
        ),
        Expanded(
          child: ListView.builder(
            padding: const EdgeInsets.only(left: 16, right: 16, bottom: 160),
            physics: const BouncingScrollPhysics(),
            itemCount: shown.length,
            itemBuilder: (context, index) {
              final song = shown[index];
              return SongSwipe(
                key: ValueKey('download_${song.id}'),
                song: song,
                removeIcon: Icons.delete_outline_rounded,
                removeLabel: 'Remove download',
                onRemove: () =>
                    removeDownloadsWithUndo(context, library, [song]),
                child: SongTile(
                  song: song,
                  queueContext: shown,
                  queueLabel: 'Downloads',
                  showAdd: true,
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  Future<void> _combine(LibraryProvider library) async {
    final id = await showCombinePlaylistsSheet(context);
    if (id == null || !mounted) return;
    final made = library.playlists.where((p) => p.id == id).firstOrNull;
    if (made == null) return;
    LiquidGlassToast.show(
      context,
      message: 'Playlist created',
      subtitle:
          '${made.title}, ${HomeExtrasRules.songCount(made.songs.length)}',
      icon: Icons.check_circle_rounded,
    );
  }

  Future<void> _showCreatePlaylistDialog(
    BuildContext context,
    LibraryProvider library,
  ) async {
    final title = await showNewPlaylistDialog(context);
    if (title == null) return;
    await library.createPlaylist(title);
    if (!mounted) return;
    LiquidGlassToast.show(
      this.context,
      message: 'Playlist created',
      subtitle: title,
      icon: Icons.check_circle_rounded,
    );
  }

  void _showPlaylistMenu(
    BuildContext context,
    PlaylistModel playlist,
    LibraryProvider library,
  ) {
    final pinned = library.isPinned(playlist.id);
    showGlassSheet<void>(
      context,
      builder: (ctx) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(
            leading: Icon(
              pinned ? Icons.push_pin_outlined : Icons.push_pin_rounded,
            ),
            title: Text(pinned ? 'Unpin' : 'Pin to top'),
            onTap: () {
              Navigator.of(ctx).pop();
              library.togglePin(playlist.id);
            },
          ),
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
          ListTile(
            leading: Icon(Icons.delete_outline_rounded, color: ctx.kuro.danger),
            title: Text(
              'Delete Playlist',
              style: TextStyle(color: ctx.kuro.danger, fontWeight: FontWeight.w700),
            ),
            onTap: () {
              Navigator.of(ctx).pop();
              deleteOwnPlaylist(context, library, playlist);
            },
          ),
        ],
      ),
    );
  }
}

/// One row of the library: a 56 dp picture or icon, two lines, an optional
/// trailing widget, and a hairline under it. Nothing is drawn behind it.
class _LibraryRow extends StatelessWidget {
  const _LibraryRow({
    super.key,
    required this.leading,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.trailing,
    this.onLongPress,
    this.pinned = false,
  });

  final Widget leading;
  final String title;
  final String subtitle;
  final Widget? trailing;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;

  /// Shows a small pin before the count.
  final bool pinned;

  @override
  Widget build(BuildContext context) {
    final kuro = context.kuro;
    return InkWell(
      onTap: onTap,
      onLongPress: onLongPress,
      child: Container(
        margin: const EdgeInsets.symmetric(horizontal: 20),
        padding: const EdgeInsets.symmetric(vertical: 8),
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: kuro.divider, width: 0.8)),
        ),
        child: Row(
          children: [
            SizedBox(width: 56, height: 56, child: leading),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w600,
                      color: kuro.ink,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Row(
                    children: [
                      if (pinned) ...[
                        Semantics(
                          label: 'Pinned',
                          child: Icon(
                            Icons.push_pin_rounded,
                            size: 14,
                            color: kuro.inkMuted,
                          ),
                        ),
                        const SizedBox(width: 4),
                      ],
                      Expanded(
                        child: Text(
                          subtitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 14, color: kuro.inkMuted),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            ?trailing,
          ],
        ),
      ),
    );
  }
}

/// The current order in words with a small arrows mark; a tap offers the
/// others.
class _SortButton extends StatelessWidget {
  const _SortButton({required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final kuro = context.kuro;
    return Semantics(
      button: true,
      label: 'Sort, $label',
      excludeSemantics: true,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.swap_vert_rounded, size: 18, color: kuro.inkMuted),
                const SizedBox(width: 4),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 140),
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: kuro.inkSecondary,
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The playlists as covers in columns: two on a phone, more on a big screen.
class _PlaylistGrid extends StatelessWidget {
  const _PlaylistGrid({
    required this.playlists,
    required this.pinned,
    required this.cover,
    required this.onOpen,
    required this.onMenu,
  });

  final List<PlaylistModel> playlists;
  final Set<String> pinned;
  final Widget Function(PlaylistModel) cover;
  final ValueChanged<PlaylistModel> onOpen;
  final ValueChanged<PlaylistModel> onMenu;

  static const double _gap = 14;

  @override
  Widget build(BuildContext context) {
    final kuro = context.kuro;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 6, 20, 0),
      child: LayoutBuilder(
        builder: (context, box) {
          final columns = adaptiveColumns(box.maxWidth);
          final tile = (box.maxWidth - _gap * (columns - 1)) / columns;
          // The square cover, then two lines of words.
          final height = tile + scaledRowHeight(context, 46, text: 16 + 13);
          return GridView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            padding: EdgeInsets.zero,
            itemCount: playlists.length,
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: columns,
              crossAxisSpacing: _gap,
              mainAxisSpacing: _gap,
              mainAxisExtent: height,
            ),
            itemBuilder: (context, i) {
              final pl = playlists[i];
              final isPinned = pinned.contains(pl.id);
              return Semantics(
                key: ValueKey('playlist_${pl.id}'),
                button: true,
                label:
                    '${pl.title}, ${HomeExtrasRules.songCount(pl.songs.length)}'
                    '${isPinned ? ', pinned' : ''}',
                onLongPressHint: 'Playlist options',
                excludeSemantics: true,
                child: InkWell(
                  onTap: () => onOpen(pl),
                  onLongPress: () => onMenu(pl),
                  borderRadius: BorderRadius.circular(10),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SizedBox(width: tile, height: tile, child: cover(pl)),
                      const SizedBox(height: 8),
                      Text(
                        pl.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: kuro.ink,
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      Row(
                        children: [
                          if (isPinned) ...[
                            Icon(
                              Icons.push_pin_rounded,
                              size: 13,
                              color: kuro.inkMuted,
                            ),
                            const SizedBox(width: 4),
                          ],
                          Expanded(
                            child: Text(
                              HomeExtrasRules.songCount(pl.songs.length),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: kuro.inkMuted,
                                fontSize: 13,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              );
            },
          );
        },
      ),
    );
  }
}

/// The 56 dp square of an icon (or a letter) on a faint tint, for rows that
/// have no cover.
class _IconBox extends StatelessWidget {
  const _IconBox(this.icon) : letter = null;
  const _IconBox.letter(this.letter) : icon = null;

  final IconData? icon;
  final String? letter;

  @override
  Widget build(BuildContext context) {
    final kuro = context.kuro;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: kuro.tint(0.08),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Center(
        child: icon != null
            ? Icon(icon, size: 26, color: kuro.ink)
            : Text(
                letter!,
                style: TextStyle(
                  color: kuro.ink,
                  fontSize: 22,
                  fontWeight: FontWeight.w800,
                ),
              ),
      ),
    );
  }
}
