import 'package:flutter/foundation.dart';

import '../models/song_model.dart';
import 'library_provider.dart';

/// What tapping a song in "add songs" mode did.
enum PickOutcome {
  /// The song went into the playlist.
  added,

  /// A song added a moment ago in this session was taken out again.
  removed,

  /// The playlist already held it before this session; nothing changed.
  alreadyIn,
}

/// "Add songs" mode: the listener searches once and taps song after song to
/// put them into one playlist, without choosing the playlist each time.
///
/// It remembers what this session added, so a song added by mistake can be
/// tapped again to take it out and the whole session can be undone. Songs the
/// playlist held before are never removed by a tap.
class PlaylistPickSession extends ChangeNotifier {
  PlaylistPickSession({required this.playlistId, required this.playlistTitle});

  final String playlistId;
  final String playlistTitle;

  final List<SongModel> _added = [];

  /// Songs this session added, in the order they were added.
  List<SongModel> get added => List.unmodifiable(_added);

  int get addedCount => _added.length;

  /// Whether this session added [songId] (and it is still in).
  bool wasAdded(String songId) => _added.any((s) => s.id == songId);

  /// Adds [song], or takes it out again when this session added it.
  Future<PickOutcome> toggle(LibraryProvider library, SongModel song) async {
    if (library.playlistHasSong(playlistId, song.id)) {
      if (!wasAdded(song.id)) return PickOutcome.alreadyIn;
      await library.removeSongsFromPlaylist(playlistId, {song.id});
      _added.removeWhere((s) => s.id == song.id);
      notifyListeners();
      return PickOutcome.removed;
    }
    final done = await library.addSongsToPlaylist(playlistId, [song]);
    if (done.isNotEmpty) {
      _added.add(song);
      await library.rememberPlaylist(playlistId);
      notifyListeners();
    }
    return PickOutcome.added;
  }

  /// Adds every one of [songs] the playlist does not hold yet. Returns how
  /// many went in.
  Future<int> addAll(LibraryProvider library, List<SongModel> songs) async {
    final done = await library.addSongsToPlaylist(playlistId, songs);
    if (done.isEmpty) return 0;
    _added.addAll(done);
    await library.rememberPlaylist(playlistId);
    notifyListeners();
    return done.length;
  }

  /// Takes everything this session added back out. Returns how many.
  Future<int> undoAll(LibraryProvider library) async {
    if (_added.isEmpty) return 0;
    final ids = {for (final s in _added) s.id};
    await library.removeSongsFromPlaylist(playlistId, ids);
    _added.clear();
    notifyListeners();
    return ids.length;
  }
}
