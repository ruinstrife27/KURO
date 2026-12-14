import 'dart:async';

import 'package:flutter/material.dart';

import '../../models/playlist_model.dart';
import '../../models/song_model.dart';
import '../../providers/library_provider.dart';
import '../widgets/liquid_glass_toast.dart';

/// Takes [song] out of the playlist [playlistId] and says so with a toast that
/// can put it back in the same place.
///
/// It uses [context] only before it returns.
void removeSongWithUndo(
  BuildContext context,
  LibraryProvider library,
  String playlistId,
  SongModel song,
) {
  final playlist = library.playlists.where((p) => p.id == playlistId);
  if (playlist.isEmpty) return;
  final at = playlist.first.songs.indexWhere((s) => s.id == song.id);
  if (at == -1) return;
  final removed = RemovedSong(playlistId, song, at);
  unawaited(library.removeSongAt(playlistId, song.id));
  LiquidGlassToast.show(
    context,
    message: 'Removed from playlist',
    subtitle: song.title,
    icon: Icons.remove_circle_outline_rounded,
    actionLabel: 'Undo',
    onAction: () => unawaited(library.restoreSong(removed)),
    duration: const Duration(seconds: 5),
  );
}

String _what(List<SongModel> songs) =>
    songs.length == 1 ? songs.first.title : '${songs.length} songs';

/// Takes [songs] out of the playlist [playlistId] at once, with Undo.
void removeSongsWithUndo(
  BuildContext context,
  LibraryProvider library,
  String playlistId,
  List<SongModel> songs,
) {
  final removed = library.takeSongsFromPlaylist(
    playlistId,
    songs.map((s) => s.id),
  );
  if (removed.isEmpty) return;
  LiquidGlassToast.show(
    context,
    message: 'Removed from playlist',
    subtitle: _what([for (final r in removed) r.song]),
    icon: Icons.remove_circle_outline_rounded,
    actionLabel: 'Undo',
    onAction: () => unawaited(library.restoreSongs(removed)),
    duration: const Duration(seconds: 5),
  );
}

/// Unlikes [songs] at once, with Undo.
void unlikeWithUndo(
  BuildContext context,
  LibraryProvider library,
  List<SongModel> songs,
) {
  final removed = library.removeFavorites(songs.map((s) => s.id));
  if (removed.isEmpty) return;
  LiquidGlassToast.show(
    context,
    message: 'Removed from Favorites',
    subtitle: _what([for (final r in removed) r.song]),
    icon: Icons.heart_broken_outlined,
    actionLabel: 'Undo',
    onAction: () => unawaited(library.restoreFavorites(removed)),
    duration: const Duration(seconds: 5),
  );
}

/// Takes [songs] off the phone, with Undo: the files stay until the toast has
/// gone, so Undo costs nothing.
void removeDownloadsWithUndo(
  BuildContext context,
  LibraryProvider library,
  List<SongModel> songs,
) {
  const wait = Duration(seconds: 5);
  final removal = library.removeDownloadsWithUndo(
    songs.map((s) => s.id),
    // A moment longer than the toast, so Undo is never too late.
    delay: wait + const Duration(seconds: 1),
  );
  if (removal.songs.isEmpty) return;
  LiquidGlassToast.show(
    context,
    message: 'Removed from Downloads',
    subtitle: _what(removal.songs),
    icon: Icons.delete_outline_rounded,
    actionLabel: 'Undo',
    onAction: () => library.undoDownloadRemoval(removal),
    duration: wait,
  );
}

/// Deletes [playlist] and says so with a toast that can bring it back, in the
/// same place with the same songs.
///
/// It uses [context] only before it returns, so a page may close right after.
/// [onUndo] is told when the listener brings it back.
void deletePlaylistWithUndo(
  BuildContext context,
  LibraryProvider library,
  PlaylistModel playlist, {
  VoidCallback? onUndo,
}) {
  final index = library.playlists.indexWhere((p) => p.id == playlist.id);
  if (index == -1) return;
  final removed = RemovedPlaylist(library.playlists[index], index);
  unawaited(library.deletePlaylist(playlist.id));
  LiquidGlassToast.show(
    context,
    message: 'Playlist deleted',
    subtitle: removed.playlist.title,
    icon: Icons.delete_outline_rounded,
    actionLabel: 'Undo',
    onAction: () {
      onUndo?.call();
      unawaited(library.restorePlaylist(removed));
    },
    duration: playlistUndoTime,
  );
}

/// How long a deleted playlist can be brought back.
const playlistUndoTime = Duration(seconds: 6);
