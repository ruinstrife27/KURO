import '../models/playlist_page.dart';
import '../models/song_model.dart';
import 'debug_log_service.dart';
import 'yt_music_library_parser.dart';
import 'yt_music_next_client.dart';

/// Where a listener's YouTube Music library is read from. Reading only: there
/// is no way here to change anything in the account.
abstract class LibrarySource {
  /// The first page of the liked songs.
  Future<PlaylistPage> likedSongs();

  /// The saved playlists, without their songs.
  Future<List<LibraryPlaylistRef>> playlists();

  /// The first page of one playlist's songs.
  Future<PlaylistPage> playlist(String id);

  /// The page of songs after [page], appended to it.
  Future<PlaylistPage> more(PlaylistPage page);
}

/// The real source: YouTube Music, asked with the listener's sign-in headers.
/// The headers go to YouTube and nowhere else.
class ClientLibrarySource implements LibrarySource {
  ClientLibrarySource(this._client, this._auth);

  final YtMusicNextClient _client;
  final Map<String, String> _auth;

  @override
  Future<PlaylistPage> likedSongs() => _client.myPlaylist('LM', _auth);

  @override
  Future<List<LibraryPlaylistRef>> playlists() =>
      _client.libraryPlaylists(_auth);

  @override
  Future<PlaylistPage> playlist(String id) => _client.myPlaylist(id, _auth);

  @override
  Future<PlaylistPage> more(PlaylistPage page) =>
      _client.myPlaylistMore(page, _auth);
}

/// A playlist read from the library.
class ImportedPlaylist {
  const ImportedPlaylist({
    required this.id,
    required this.title,
    required this.songs,
    this.thumbnailUrl,
  });

  final String id;
  final String title;
  final String? thumbnailUrl;
  final List<SongModel> songs;
}

/// What a read of the library found.
class LibraryImport {
  const LibraryImport({
    this.songs = const [],
    this.playlists = const [],
    this.errors = const [],
    this.cut = false,
  });

  /// The liked songs, newest first.
  final List<SongModel> songs;
  final List<ImportedPlaylist> playlists;

  /// What could not be read, in words.
  final List<String> errors;

  /// True when a limit stopped the read before the end of the library.
  final bool cut;

  bool get isEmpty => songs.isEmpty && playlists.isEmpty;
}

/// Reads the liked songs and saved playlists, within limits so a very large
/// library cannot make the first sync endless.
class YoutubeLibraryImporter {
  const YoutubeLibraryImporter({
    this.maxSongs = 500,
    this.maxPlaylists = 50,
    this.maxPerPlaylist = 200,
    this.maxPages = 40,
  });

  final int maxSongs;
  final int maxPlaylists;
  final int maxPerPlaylist;

  /// Most pages followed for one list, as a guard against a source that keeps
  /// handing out a token.
  final int maxPages;

  /// Reads the library from [source], telling [onProgress] in words as it goes.
  /// A part that fails is reported in [LibraryImport.errors] and the rest is
  /// still read; when nothing at all could be read the first failure is thrown.
  Future<LibraryImport> run(
    LibrarySource source, {
    void Function(String progress)? onProgress,
  }) async {
    final errors = <String>[];
    Object? firstError;
    var cut = false;

    var songs = <SongModel>[];
    try {
      onProgress?.call('Reading your liked songs…');
      var page = await source.likedSongs();
      songs = [...page.tracks];
      for (
        var i = 0;
        i < maxPages && page.hasMore && songs.length < maxSongs;
        i++
      ) {
        onProgress?.call('Reading your liked songs… ${songs.length}');
        page = await source.more(page);
        songs = _unique([...songs, ...page.tracks]);
      }
      if (songs.length >= maxSongs) {
        cut = cut || page.hasMore || songs.length > maxSongs;
        songs = songs.take(maxSongs).toList();
      }
    } catch (e) {
      firstError ??= e;
      errors.add('Liked songs: $e');
      DebugLogService().network('LibraryImport', 'Liked songs failed: $e');
    }

    final playlists = <ImportedPlaylist>[];
    try {
      final refs = await source.playlists();
      if (refs.length > maxPlaylists) cut = true;
      final wanted = refs.take(maxPlaylists).toList();
      for (var i = 0; i < wanted.length; i++) {
        final ref = wanted[i];
        onProgress?.call('Reading playlist ${i + 1} of ${wanted.length}…');
        try {
          var page = await source.playlist(ref.id);
          var tracks = [...page.tracks];
          for (
            var p = 0;
            p < maxPages && page.hasMore && tracks.length < maxPerPlaylist;
            p++
          ) {
            page = await source.more(page);
            tracks = _unique([...tracks, ...page.tracks]);
          }
          if (tracks.length > maxPerPlaylist) {
            cut = true;
            tracks = tracks.take(maxPerPlaylist).toList();
          }
          playlists.add(
            ImportedPlaylist(
              id: ref.id,
              title: ref.title,
              thumbnailUrl: ref.thumbnailUrl ?? page.thumbnailUrl,
              songs: tracks,
            ),
          );
        } catch (e) {
          errors.add('${ref.title}: $e');
          DebugLogService().network(
            'LibraryImport',
            'Playlist "${ref.title}" failed: $e',
          );
        }
      }
    } catch (e) {
      firstError ??= e;
      errors.add('Playlists: $e');
      DebugLogService().network('LibraryImport', 'Playlist list failed: $e');
    }

    if (songs.isEmpty && playlists.isEmpty && firstError != null) {
      throw firstError;
    }
    DebugLogService().network(
      'LibraryImport',
      'Read ${songs.length} liked songs and ${playlists.length} playlists',
    );
    return LibraryImport(
      songs: songs,
      playlists: playlists,
      errors: errors,
      cut: cut,
    );
  }

  static List<SongModel> _unique(List<SongModel> songs) {
    final seen = <String>{};
    return [
      for (final s in songs)
        if (seen.add(s.id)) s,
    ];
  }
}
