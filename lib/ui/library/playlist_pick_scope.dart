import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../models/playlist_model.dart';
import '../../models/song_model.dart';
import '../../providers/library_provider.dart';
import '../../providers/playlist_pick_session.dart';
import '../../theme/kuro_colors.dart';
import '../glass/glass_kit.dart';
import '../../utils/haptics.dart';
import '../player/track_actions.dart';
import '../widgets/liquid_glass_toast.dart';

/// Hands the running "add songs" session (if there is one) to every row under
/// it.
class PlaylistPickScope extends InheritedNotifier<PlaylistPickSession> {
  const PlaylistPickScope({
    super.key,
    PlaylistPickSession? session,
    required super.child,
  }) : super(notifier: session);

  /// The session, or null when the page is not in "add songs" mode.
  static PlaylistPickSession? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<PlaylistPickScope>()?.notifier;
}

/// Adds [song] to the "add songs" playlist, or takes it out again when this
/// session added it. Says so when the playlist already held it.
Future<void> togglePickedSong(
  BuildContext context,
  PlaylistPickSession pick,
  SongModel song,
) async {
  final outcome = await pick.toggle(context.read<LibraryProvider>(), song);
  KuroHaptics.tick();
  if (!context.mounted || outcome != PickOutcome.alreadyIn) return;
  LiquidGlassToast.show(
    context,
    message: 'Already in ${pick.playlistTitle}',
    subtitle: song.title,
    icon: Icons.check_circle_rounded,
  );
}

/// What tapping a song row does: in "add songs" mode it adds the song, and
/// otherwise it is [normal] (play it, as the page decides).
VoidCallback songTapOrPick(
  BuildContext context,
  SongModel song,
  VoidCallback normal,
) {
  final pick = PlaylistPickScope.maybeOf(context);
  return pick == null ? normal : () => togglePickedSong(context, pick, song);
}

/// Adds [song] to the playlist it was last added to, in one tap. Asks which
/// playlist when there is none yet. The toast offers "Change" for a different
/// one.
Future<void> quickAddToPlaylist(BuildContext context, SongModel song) async {
  final library = context.read<LibraryProvider>();
  final target = library.lastUsedPlaylist;
  if (target == null) {
    await showAddToPlaylistSheet(context, song, library);
    return;
  }
  void change() {
    if (context.mounted) showAddToPlaylistSheet(context, song, library);
  }

  if (library.playlistHasSong(target.id, song.id)) {
    LiquidGlassToast.show(
      context,
      message: 'Already in ${target.title}',
      subtitle: song.title,
      icon: Icons.check_circle_rounded,
      actionLabel: 'Change',
      onAction: change,
    );
    return;
  }
  await library.addSongsToPlaylist(target.id, [song]);
  KuroHaptics.tick();
  if (!context.mounted) return;
  LiquidGlassToast.show(
    context,
    message: 'Added to ${target.title}',
    subtitle: song.title,
    icon: Icons.check_circle_rounded,
    actionLabel: 'Change',
    onAction: change,
  );
}

/// Adds all of [songs] (an album, a playlist) in one tap: to the "add songs"
/// playlist while that mode runs, otherwise to the playlist used last, or to
/// one chosen from a list when there is none yet.
Future<void> addAllToPlaylist(
  BuildContext context,
  List<SongModel> songs,
) async {
  if (songs.isEmpty) return;
  final library = context.read<LibraryProvider>();
  final pick = PlaylistPickScope.maybeOf(context);
  if (pick != null) {
    final n = await pick.addAll(library, songs);
    KuroHaptics.tick();
    if (!context.mounted) return;
    _toastAddedAll(context, n, songs.length, pick.playlistTitle);
    return;
  }
  var target = library.lastUsedPlaylist;
  target ??= await _choosePlaylist(context, library);
  if (target == null || !context.mounted) return;
  final n = (await library.addSongsToPlaylist(target.id, songs)).length;
  await library.rememberPlaylist(target.id);
  KuroHaptics.tick();
  if (!context.mounted) return;
  _toastAddedAll(context, n, songs.length, target.title);
}

void _toastAddedAll(BuildContext context, int added, int total, String title) {
  LiquidGlassToast.show(
    context,
    message: added == 0
        ? 'Already in $title'
        : added == 1
        ? 'Added 1 song'
        : 'Added $added songs',
    subtitle: added == 0 || added == total
        ? title
        : '$title · ${total - added} already there',
    icon: Icons.check_circle_rounded,
  );
}

Future<PlaylistModel?> _choosePlaylist(
  BuildContext context,
  LibraryProvider library,
) {
  if (library.playlists.isEmpty) {
    LiquidGlassToast.show(
      context,
      message: 'Make a playlist first',
      subtitle: 'Library, then New playlist',
      icon: Icons.playlist_add_rounded,
    );
    return Future.value(null);
  }
  return showGlassSheet<PlaylistModel>(
    context,
    title: 'Add to playlist',
    builder: (ctx) => Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final p in library.playlists)
          ListTile(
            leading: const Icon(Icons.queue_music_rounded),
            title: Text(p.title),
            subtitle: Text('${p.songs.length} songs'),
            onTap: () => Navigator.of(ctx).pop(p),
          ),
      ],
    ),
  );
}

/// A round button that adds a whole album or playlist, see [addAllToPlaylist].
class AddAllButton extends StatelessWidget {
  const AddAllButton({super.key, required this.songs, this.size = 52});

  final List<SongModel> songs;
  final double size;

  @override
  Widget build(BuildContext context) {
    return GlassIconButton(
      icon: Icons.playlist_add_rounded,
      label: 'Add all to playlist',
      size: size,
      iconSize: 24,
      onTap: songs.isEmpty ? null : () => addAllToPlaylist(context, songs),
    );
  }
}

/// The round "+" at the end of a song row. In "add songs" mode it adds the song
/// to that playlist (tap again to take back a mistake); otherwise it adds to
/// the playlist used last, and a long press chooses another one.
class AddToPlaylistButton extends StatelessWidget {
  const AddToPlaylistButton({
    super.key,
    required this.song,
    this.idleColor,
    this.doneColor,
  });

  final SongModel song;

  /// For pages with their own palette (artist, album): the colours of the
  /// button before and after the song is in. The app's own colours otherwise.
  final Color? idleColor;
  final Color? doneColor;

  @override
  Widget build(BuildContext context) {
    final kuro = context.kuro;
    final pick = PlaylistPickScope.maybeOf(context);
    final targetId =
        pick?.playlistId ??
        context.select<LibraryProvider, String?>((l) => l.lastUsedPlaylist?.id);
    final inIt = context.select<LibraryProvider, bool>(
      (l) => targetId != null && l.playlistHasSong(targetId, song.id),
    );
    // One node for a screen reader: "Add to playlist", tap to add, long press
    // to choose. Apart, the long press would be a control with no words
    // whenever the row around it has a long press of its own.
    return MergeSemantics(
      child: GestureDetector(
      onLongPress: pick != null
          ? null
          : () => showAddToPlaylistSheet(
              context,
              song,
              context.read<LibraryProvider>(),
            ),
      child: IconButton(
        tooltip: inIt ? 'In playlist' : 'Add to playlist',
        visualDensity: VisualDensity.compact,
        icon: Icon(
          inIt ? Icons.check_circle_rounded : Icons.add_circle_outline_rounded,
          color: inIt
              ? (doneColor ?? kuro.accent)
              : (idleColor ?? kuro.inkMuted),
        ),
        onPressed: () => pick != null
            ? togglePickedSong(context, pick, song)
            : quickAddToPlaylist(context, song),
      ),
      ),
    );
  }
}
