import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../models/playlist_model.dart';
import '../../models/song_model.dart';
import '../../providers/library_provider.dart';
import '../../theme/kuro_colors.dart';
import '../glass/glass_kit.dart';
import '../widgets/album_art_hero.dart';
import '../widgets/song_tile.dart';
import 'playlist_feedback.dart';
import 'playlist_view.dart';
import 'song_selection.dart';
import 'song_swipe.dart';

/// The tracks of a playlist in a box that scrolls on its own, like the artist
/// page's All Songs, so a long playlist does not make the page long.
///
/// Normally a row is swiped away to remove it (with Undo). In edit mode every
/// row has a handle to drag it to another place and a button to remove it.
class PlaylistTracks extends StatefulWidget {
  const PlaylistTracks({
    super.key,
    required this.playlist,
    required this.editing,
    required this.onToggleEditing,
  });

  final PlaylistModel playlist;
  final bool editing;
  final VoidCallback onToggleEditing;

  /// One row, art included.
  static const double rowExtent = 68;

  /// Five rows and a half, so the next row peeks out and shows it scrolls.
  static const double maxHeight = rowExtent * 5.5;

  /// The height of the box for [count] tracks.
  static double heightFor(int count) =>
      (count * rowExtent).clamp(rowExtent, maxHeight);

  @override
  State<PlaylistTracks> createState() => _PlaylistTracksState();
}

class _PlaylistTracksState extends State<PlaylistTracks> {
  /// Songs chosen with a long press (never while editing).
  final SongSelection _selection = SongSelection();

  /// The find field is open (never while editing).
  bool _finding = false;
  final TextEditingController _find = TextEditingController();
  PlaylistSort _sort = PlaylistSort.yours;

  @override
  void didUpdateWidget(PlaylistTracks old) {
    super.didUpdateWidget(old);
    if (widget.editing) {
      _selection.clear();
      // Editing moves songs in the saved order, so it shows all of them.
      _finding = false;
      _find.clear();
      _sort = PlaylistSort.yours;
    }
  }

  @override
  void dispose() {
    _selection.dispose();
    _find.dispose();
    super.dispose();
  }

  void _toggleFind() {
    setState(() {
      _finding = !_finding;
      if (!_finding) _find.clear();
    });
  }

  void _chooseSort() {
    showGlassSheet<void>(
      context,
      title: 'Sort tracks',
      builder: (ctx) {
        final kuro = ctx.kuro;
        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final sort in PlaylistSort.values)
              ListTile(
                title: Text(sort.label),
                trailing: sort == _sort
                    ? Icon(Icons.check_rounded, color: kuro.accent)
                    : null,
                selected: sort == _sort,
                onTap: () {
                  Navigator.of(ctx).pop();
                  setState(() => _sort = sort);
                },
              ),
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final kuro = context.kuro;
    final playlist = widget.playlist;
    final editing = widget.editing;
    final songs = playlist.songs;
    if (songs.isEmpty) return const SizedBox.shrink();
    final library = context.read<LibraryProvider>();
    final shown = editing
        ? songs
        : PlaylistView.apply(songs, query: _find.text, sort: _sort);

    void remove(SongModel song) =>
        removeSongWithUndo(context, library, playlist.id, song);

    return SongSelectionScope(
      selection: _selection,
      child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ListenableBuilder(
          listenable: _selection,
          builder: (context, header) => _selection.active
              ? PopScope(
                  canPop: false,
                  onPopInvokedWithResult: (didPop, _) {
                    if (!didPop) _selection.clear();
                  },
                  child: SongSelectionBar(
                    selection: _selection,
                    songs: songs,
                    listName: playlist.title,
                    onRemove: (picked) =>
                        removeSongsWithUndo(context, library, playlist.id, picked),
                  ),
                )
              : header!,
          child: Padding(
          padding: const EdgeInsets.fromLTRB(22, 0, 12, 4),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  'Tracks',
                  style: TextStyle(
                    color: kuro.ink,
                    fontSize: 21,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.4,
                  ),
                ),
              ),
              if (!editing) ...[
                GlassIconButton(
                  icon: Icons.search_rounded,
                  label: 'Find in playlist',
                  selected: _finding,
                  onTap: _toggleFind,
                ),
                const SizedBox(width: 6),
                GlassIconButton(
                  icon: Icons.sort_rounded,
                  label: _sort == PlaylistSort.yours
                      ? 'Sort'
                      : 'Sorted by ${_sort.label.toLowerCase()}',
                  selected: _sort != PlaylistSort.yours,
                  onTap: _chooseSort,
                ),
                const SizedBox(width: 4),
              ],
              TextButton(
                onPressed: widget.onToggleEditing,
                style: TextButton.styleFrom(
                  foregroundColor: kuro.accent,
                  textStyle: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                child: Text(editing ? 'Done' : 'Edit'),
              ),
            ],
          ),
        ),
        ),
        if (_finding && !editing)
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 2, 20, 8),
            child: TextField(
              key: const ValueKey('playlist_find_field'),
              controller: _find,
              autofocus: true,
              onChanged: (_) => setState(() {}),
              textInputAction: TextInputAction.search,
              decoration: InputDecoration(
                hintText: 'Find in ${playlist.title}',
                prefixIcon: const Icon(Icons.search_rounded),
                isDense: true,
              ),
            ),
          ),
        if (shown.isEmpty)
          SizedBox(
            height: PlaylistTracks.rowExtent,
            child: Center(
              child: Text(
                'No songs here match "${_find.text.trim()}"',
                style: TextStyle(color: kuro.inkMuted, fontSize: 14),
              ),
            ),
          )
        else
        SizedBox(
          key: const ValueKey('playlist_tracks_box'),
          height: PlaylistTracks.heightFor(shown.length),
          child: editing
              ? ReorderableListView.builder(
                  padding: EdgeInsets.zero,
                  itemExtent: PlaylistTracks.rowExtent,
                  physics: const BouncingScrollPhysics(),
                  buildDefaultDragHandles: false,
                  itemCount: songs.length,
                  onReorder: (from, to) => library.moveSong(
                    playlist.id,
                    from,
                    to > from ? to - 1 : to,
                  ),
                  proxyDecorator: (child, index, animation) => Material(
                    color: Colors.transparent,
                    elevation: 0,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: kuro.tint(0.08),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: child,
                    ),
                  ),
                  itemBuilder: (context, index) => _EditRow(
                    key: ValueKey('edit_${songs[index].id}'),
                    song: songs[index],
                    index: index,
                    onRemove: () => remove(songs[index]),
                  ),
                )
              : ListView.builder(
                  padding: EdgeInsets.zero,
                  physics: const BouncingScrollPhysics(),
                  itemCount: shown.length,
                  itemBuilder: (context, index) {
                    final song = shown[index];
                    return SongSwipe(
                      key: ValueKey('track_${song.id}'),
                      song: song,
                      onRemove: () => remove(song),
                      child: SongTile(
                        song: song,
                        queueContext: shown,
                        queueLabel: playlist.title,
                        showAdd: true,
                        showDownload: true,
                        onRemove: () => remove(song),
                      ),
                    );
                  },
                ),
        ),
      ],
      ),
    );
  }
}

/// A track in edit mode: a handle, the cover, the name and a remove button.
class _EditRow extends StatelessWidget {
  const _EditRow({
    super.key,
    required this.song,
    required this.index,
    required this.onRemove,
  });

  final SongModel song;
  final int index;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final kuro = context.kuro;
    return Row(
      children: [
        ReorderableDragStartListener(
          index: index,
          child: Semantics(
            label: 'Drag to move ${song.title}',
            child: SizedBox(
              width: 48,
              height: PlaylistTracks.rowExtent,
              child: Icon(Icons.drag_handle_rounded, color: kuro.inkMuted),
            ),
          ),
        ),
        AlbumArtHero(
          imageUrl: song.thumbnailUrl,
          size: 48,
          borderRadius: 6,
          showShadow: false,
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                song.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: kuro.ink,
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                song.artist,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: kuro.inkSecondary, fontSize: 13.5),
              ),
            ],
          ),
        ),
        IconButton(
          tooltip: 'Remove ${song.title}',
          icon: Icon(Icons.remove_circle_outline_rounded, color: kuro.danger),
          onPressed: onRemove,
        ),
      ],
    );
  }
}
