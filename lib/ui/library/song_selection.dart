import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../models/song_model.dart';
import '../../providers/library_provider.dart';
import '../../providers/player_provider.dart';
import '../../services/home_extras_rules.dart';
import '../../theme/kuro_colors.dart';
import '../glass/glass_kit.dart';
import '../player/download_all.dart';
import '../widgets/kuro_image.dart';
import '../widgets/liquid_glass_toast.dart';
import 'new_playlist_dialog.dart';

/// The songs chosen in a list (long-press a song to start). Choosing none
/// ends it, so [active] is simply "something is chosen".
class SongSelection extends ChangeNotifier {
  final Set<String> _ids = {};

  bool get active => _ids.isNotEmpty;
  int get count => _ids.length;
  Set<String> get ids => Set.unmodifiable(_ids);

  bool contains(String songId) => _ids.contains(songId);

  /// Chooses [songId], or lets it go when it was chosen.
  void toggle(String songId) {
    if (!_ids.remove(songId)) _ids.add(songId);
    notifyListeners();
  }

  /// Chooses all of [songIds], or none when all of them already are.
  void toggleAll(Iterable<String> songIds) {
    final all = songIds.toSet();
    if (all.isNotEmpty && _ids.containsAll(all)) {
      _ids.removeAll(all);
    } else {
      _ids.addAll(all);
    }
    notifyListeners();
  }

  void clear() {
    if (_ids.isEmpty) return;
    _ids.clear();
    notifyListeners();
  }

  /// The chosen songs of [list], in its order.
  List<SongModel> pickFrom(List<SongModel> list) => [
    for (final s in list)
      if (_ids.contains(s.id)) s,
  ];
}

/// Gives the song rows below it a [SongSelection]: a long press then chooses
/// a song, and while any is chosen a tap chooses or lets go.
class SongSelectionScope extends InheritedNotifier<SongSelection> {
  const SongSelectionScope({
    super.key,
    required SongSelection selection,
    required super.child,
  }) : super(notifier: selection);

  static SongSelection? maybeOf(BuildContext context) => context
      .dependOnInheritedWidgetOfExactType<SongSelectionScope>()
      ?.notifier;
}

/// Plays [songs] after the song playing now, in their order.
Future<void> playSongsNext(PlayerProvider player, List<SongModel> songs) async {
  if (songs.isEmpty) return;
  // Each "play next" goes straight after the current song, so they go in
  // backwards; an empty queue simply takes them in order.
  if (player.queue.isEmpty) {
    for (final s in songs) {
      await player.addToQueue(s);
    }
    return;
  }
  for (final s in songs.reversed) {
    await player.queueNext(s);
  }
}

/// The bar shown over a list while songs are chosen: how many, Select all, a
/// way out, and what can be done with them.
class SongSelectionBar extends StatelessWidget {
  const SongSelectionBar({
    super.key,
    required this.selection,
    required this.songs,
    this.removeLabel,
    this.onRemove,
    this.listName,
    this.canDownload = true,
  });

  final SongSelection selection;

  /// False where every song is already on the phone (the Downloads tab).
  final bool canDownload;

  /// The list shown, in its order.
  final List<SongModel> songs;

  /// What Remove does here ("Unlike", "Remove download", "Remove"); with
  /// [onRemove] null there is no Remove.
  final String? removeLabel;
  final void Function(List<SongModel> songs)? onRemove;

  /// The list's name, for the download notice.
  final String? listName;

  @override
  Widget build(BuildContext context) {
    final kuro = context.kuro;
    return ListenableBuilder(
      listenable: selection,
      builder: (context, _) {
        final picked = selection.pickFrom(songs);
        final all = picked.length == songs.length && songs.isNotEmpty;
        void done() => selection.clear();
        return Padding(
          padding: const EdgeInsets.fromLTRB(8, 0, 12, 4),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  GlassIconButton(
                    icon: Icons.close_rounded,
                    label: 'Stop choosing',
                    liquid: false,
                    onTap: done,
                  ),
                  const SizedBox(width: 4),
                  Expanded(
                    child: Semantics(
                      liveRegion: true,
                      child: Text(
                        picked.length == 1
                            ? '1 song chosen'
                            : '${picked.length} songs chosen',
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
                  FlatTextButton(
                    label: all ? 'Select none' : 'Select all',
                    fontSize: 15,
                    color: kuro.accent,
                    onTap: () => selection.toggleAll(songs.map((s) => s.id)),
                  ),
                ],
              ),
              Row(
                children: [
                  _BarAction(
                    icon: Icons.queue_play_next_rounded,
                    label: 'Play next',
                    onTap: picked.isEmpty
                        ? null
                        : () async {
                            await playSongsNext(
                              context.read<PlayerProvider>(),
                              picked,
                            );
                            if (!context.mounted) return;
                            LiquidGlassToast.show(
                              context,
                              message: picked.length == 1
                                  ? 'Plays next'
                                  : '${picked.length} songs play next',
                              icon: Icons.queue_play_next_rounded,
                            );
                            done();
                          },
                  ),
                  _BarAction(
                    icon: Icons.playlist_add_rounded,
                    label: 'Add to playlist',
                    onTap: picked.isEmpty
                        ? null
                        : () async {
                            final added = await addSongsToPlaylistSheet(
                              context,
                              picked,
                            );
                            if (added) done();
                          },
                  ),
                  if (canDownload)
                    _BarAction(
                      icon: Icons.download_rounded,
                      label: 'Download',
                      onTap: picked.isEmpty
                          ? null
                          : () async {
                              await downloadAllOffline(
                                context,
                                picked,
                                context.read<LibraryProvider>(),
                                playlistTitle: listName,
                              );
                              done();
                            },
                    ),
                  if (onRemove != null)
                    _BarAction(
                      icon: Icons.remove_circle_outline_rounded,
                      label: removeLabel ?? 'Remove',
                      danger: true,
                      onTap: picked.isEmpty
                          ? null
                          : () {
                              onRemove!(picked);
                              done();
                            },
                    ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }
}

/// One action of the bar: a bare icon with its name under it.
class _BarAction extends StatelessWidget {
  const _BarAction({
    required this.icon,
    required this.label,
    required this.onTap,
    this.danger = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onTap;
  final bool danger;

  @override
  Widget build(BuildContext context) {
    final kuro = context.kuro;
    final color = onTap == null
        ? kuro.inkMuted
        : danger
        ? kuro.danger
        : kuro.ink;
    return Expanded(
      child: Semantics(
        button: true,
        enabled: onTap != null,
        label: label,
        excludeSemantics: true,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(12),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 56),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 2),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(icon, color: color, size: 24),
                  const SizedBox(height: 4),
                  Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: color,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Asks which playlist [songs] go to (or makes a new one) and adds them.
/// True when they were added somewhere.
Future<bool> addSongsToPlaylistSheet(
  BuildContext context,
  List<SongModel> songs,
) async {
  final library = context.read<LibraryProvider>();
  final target = await showGlassSheet<String>(
    context,
    title: songs.length == 1 ? 'Add to playlist' : 'Add ${songs.length} songs',
    builder: (ctx) {
      final kuro = ctx.kuro;
      final playlists = library.playlists.reversed.toList();
      return ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(ctx).height * 0.6,
        ),
        child: ListView(
          shrinkWrap: true,
          children: [
            ListTile(
              leading: const Icon(Icons.add_rounded),
              title: const Text('New playlist'),
              onTap: () => Navigator.of(ctx).pop(''),
            ),
            for (final pl in playlists)
              ListTile(
                leading: ClipRRect(
                  borderRadius: BorderRadius.circular(6),
                  child: SizedBox(
                    width: 44,
                    height: 44,
                    child: pl.songs.isEmpty && pl.thumbnailUrl == null
                        ? ColoredBox(
                            color: kuro.tint(0.08),
                            child: Icon(Icons.music_note, color: kuro.ink),
                          )
                        : KuroImage(
                            pl.thumbnailUrl ?? pl.songs.first.thumbnailUrl,
                          ),
                  ),
                ),
                title: Text(
                  pl.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                subtitle: Text(HomeExtrasRules.songCount(pl.songs.length)),
                onTap: () => Navigator.of(ctx).pop(pl.id),
              ),
          ],
        ),
      );
    },
  );
  if (target == null || !context.mounted) return false;
  var playlistId = target;
  if (playlistId.isEmpty) {
    final title = await showNewPlaylistDialog(context);
    if (title == null || !context.mounted) return false;
    playlistId = await library.createPlaylist(title);
    if (!context.mounted) return false;
  }
  final name =
      library.playlists.where((p) => p.id == playlistId).firstOrNull?.title ??
      'playlist';
  final added = await library.addSongsToPlaylist(playlistId, songs);
  if (!context.mounted) return true;
  LiquidGlassToast.show(
    context,
    message: added.isEmpty
        ? 'Already in $name'
        : added.length == 1
        ? 'Added to $name'
        : 'Added ${added.length} songs to $name',
    icon: added.isEmpty
        ? Icons.check_circle_outline_rounded
        : Icons.check_circle_rounded,
  );
  return true;
}
