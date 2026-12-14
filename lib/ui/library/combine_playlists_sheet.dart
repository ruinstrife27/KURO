import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../models/playlist_model.dart';
import '../../providers/library_provider.dart';
import '../../services/home_extras_rules.dart';
import '../../theme/kuro_colors.dart';
import '../glass/glass_kit.dart';

/// Opens the sheet for making one new playlist out of several. Gives back the
/// id of the playlist it made, or null when it was closed.
Future<String?> showCombinePlaylistsSheet(BuildContext context) {
  return showGlassSheet<String>(
    context,
    title: 'Combine playlists',
    builder: (_) => const CombinePlaylistsSheet(),
  );
}

/// Pick two or more playlists, name the new one, and see how many songs it will
/// hold. The playlists picked are only read: they stay as they are.
class CombinePlaylistsSheet extends StatefulWidget {
  const CombinePlaylistsSheet({super.key});

  @override
  State<CombinePlaylistsSheet> createState() => _CombinePlaylistsSheetState();
}

class _CombinePlaylistsSheetState extends State<CombinePlaylistsSheet> {
  final _picked = <String>{};
  final _name = TextEditingController();

  /// Once the listener types a name, picking stops suggesting one.
  bool _named = false;
  bool _busy = false;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  List<PlaylistModel> _chosen(List<PlaylistModel> all) => [
    for (final p in all)
      if (_picked.contains(p.id)) p,
  ];

  void _toggle(PlaylistModel playlist, List<PlaylistModel> all) {
    setState(() {
      if (!_picked.remove(playlist.id)) _picked.add(playlist.id);
      if (!_named) {
        _name.text = _chosen(all).map((p) => p.title).join(' + ');
      }
    });
  }

  Future<void> _combine(LibraryProvider library) async {
    final title = _name.text.trim();
    if (title.isEmpty || _picked.length < 2 || _busy) return;
    setState(() => _busy = true);
    final id = await library.combinePlaylists(
      title: title,
      sourceIds: _picked.toList(),
    );
    if (!mounted) return;
    Navigator.of(context).pop(id);
  }

  @override
  Widget build(BuildContext context) {
    final kuro = context.kuro;
    final library = context.watch<LibraryProvider>();
    final all = library.playlists;
    final chosen = _chosen(all);
    final songs = combineSongs(chosen).length;
    final ready = chosen.length >= 2 && _name.text.trim().isNotEmpty && !_busy;

    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
            child: Text(
              'Pick at least two. A new playlist is made; these stay as they are.',
              style: TextStyle(fontSize: 14, color: kuro.inkMuted),
            ),
          ),
          Flexible(
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.sizeOf(context).height * 0.38,
              ),
              child: ListView(
                shrinkWrap: true,
                children: [
                  for (final playlist in all)
                    _PickRow(
                      playlist: playlist,
                      picked: _picked.contains(playlist.id),
                      onTap: () => _toggle(playlist, all),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _name,
            textCapitalization: TextCapitalization.sentences,
            onChanged: (_) => setState(() => _named = true),
            decoration: const InputDecoration(
              hintText: 'Name of the new playlist',
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 10, 4, 12),
            child: Text(
              chosen.length < 2
                  ? 'Nothing combined yet'
                  : '${HomeExtrasRules.songCount(songs)} from ${chosen.length} playlists',
              style: TextStyle(fontSize: 14, color: kuro.inkSecondary),
            ),
          ),
          GlassButton(
            label: 'Combine',
            primary: true,
            expand: true,
            onTap: ready ? () => _combine(library) : null,
          ),
          const SizedBox(height: 8),
        ],
      ),
    );
  }
}

class _PickRow extends StatelessWidget {
  const _PickRow({
    required this.playlist,
    required this.picked,
    required this.onTap,
  });

  final PlaylistModel playlist;
  final bool picked;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final kuro = context.kuro;
    return Semantics(
      button: true,
      selected: picked,
      label: playlist.title,
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 56),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      playlist.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w600,
                        color: kuro.ink,
                      ),
                    ),
                    Text(
                      HomeExtrasRules.songCount(playlist.songs.length),
                      style: TextStyle(fontSize: 14, color: kuro.inkMuted),
                    ),
                  ],
                ),
              ),
              Icon(
                picked
                    ? Icons.check_circle_rounded
                    : Icons.radio_button_unchecked_rounded,
                color: picked ? kuro.accent : kuro.inkMuted,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
