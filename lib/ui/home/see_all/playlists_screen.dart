import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../models/playlist_model.dart';
import '../../../providers/library_provider.dart';
import '../../../services/home_extras_rules.dart';
import '../../../theme/kuro_colors.dart';
import '../../glass/glass_kit.dart';
import '../../library/new_playlist_dialog.dart';
import '../offline_sections.dart';
import 'see_all_scaffold.dart';

/// How the page of playlists is ordered.
enum PlaylistSort { recent, name }

/// [playlists] in the order of [sort]: newest first, or by name ignoring case.
/// The list given is not changed.
List<PlaylistModel> sortedPlaylists(
  Iterable<PlaylistModel> playlists,
  PlaylistSort sort,
) {
  final list = playlists.toList();
  switch (sort) {
    case PlaylistSort.recent:
      list.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    case PlaylistSort.name:
      list.sort(
        (a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()),
      );
  }
  return list;
}

/// "See all" of Your playlists: every playlist in a two-across grid, newest or
/// A to Z, with a button to make a new one. With [playableOnly] (offline) only
/// the playlists that are fully on the phone are listed.
class PlaylistsScreen extends StatefulWidget {
  const PlaylistsScreen({super.key, this.playableOnly = false});

  final bool playableOnly;

  @override
  State<PlaylistsScreen> createState() => _PlaylistsScreenState();
}

class _PlaylistsScreenState extends State<PlaylistsScreen> {
  PlaylistSort _sort = PlaylistSort.recent;

  Future<void> _create() async {
    final library = context.read<LibraryProvider>();
    final name = await showNewPlaylistDialog(context);
    if (name == null) return;
    await library.createPlaylist(name);
  }

  @override
  Widget build(BuildContext context) {
    final library = context.watch<LibraryProvider>();
    final all = widget.playableOnly
        ? playablePlaylists(library.playlists, library.downloadedSongIds)
        : library.playlists;
    final playlists = sortedPlaylists(all, _sort);
    final songs = playlists.fold<int>(0, (n, p) => n + p.songs.length);
    return SeeAllScaffold(
      title: widget.playableOnly ? 'Playlists' : 'Your playlists',
      subtitle: playlists.isEmpty
          ? null
          : '${playlists.length == 1 ? '1 playlist' : '${playlists.length} playlists'}'
                ' · ${HomeExtrasRules.songCount(songs)}',
      extra: Row(
        children: [
          Expanded(
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                _SortChip(
                  label: 'Recent',
                  selected: _sort == PlaylistSort.recent,
                  onTap: () => setState(() => _sort = PlaylistSort.recent),
                ),
                _SortChip(
                  label: 'A to Z',
                  selected: _sort == PlaylistSort.name,
                  onTap: () => setState(() => _sort = PlaylistSort.name),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          if (!widget.playableOnly)
            GlassButton(
              label: 'New',
              icon: Icons.add_rounded,
              onTap: () => unawaited(_create()),
              height: 40,
            ),
        ],
      ),
      slivers: [
        if (playlists.isEmpty)
          const SeeAllEmpty(
            message: 'No playlists yet. Make one and fill it with songs.',
          )
        else
          SeeAllGrid(
            itemCount: playlists.length,
            textHeight: 46,
            itemBuilder: (context, i) => PlaylistTile(
              key: ValueKey('see_all_playlist_${playlists[i].id}'),
              playlist: playlists[i],
            ),
          ),
      ],
    );
  }
}

class _SortChip extends StatelessWidget {
  const _SortChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final kuro = context.kuro;
    return Semantics(
      button: true,
      selected: selected,
      label: 'Sort by $label',
      child: GestureDetector(
        onTap: onTap,
        behavior: HitTestBehavior.opaque,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
          decoration: BoxDecoration(
            color: selected ? kuro.accent : kuro.tint(0.08),
            borderRadius: BorderRadius.circular(20),
          ),
          child: Text(
            label,
            style: TextStyle(
              color: selected ? kuro.onAccent : kuro.ink,
              fontSize: 14,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ),
    );
  }
}
