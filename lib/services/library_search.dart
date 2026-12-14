import '../models/playlist_model.dart';
import '../models/song_model.dart';

/// What a search of the listener's own music found.
class LibrarySearchResult {
  const LibrarySearchResult({required this.songs, required this.playlists});

  static const empty = LibrarySearchResult(songs: [], playlists: []);

  final List<SongModel> songs;
  final List<PlaylistModel> playlists;

  bool get isEmpty => songs.isEmpty && playlists.isEmpty;
}

/// Searches the music already in the library (liked songs, playlists,
/// downloads, history) on the phone, with no network. Pure, so the rules can
/// be tested.
abstract final class LibrarySearch {
  static const int songLimit = 80;

  static const Map<String, String> _accents = {
    'à': 'a', 'á': 'a', 'â': 'a', 'ã': 'a', 'ä': 'a', 'å': 'a', //
    'è': 'e', 'é': 'e', 'ê': 'e', 'ë': 'e', //
    'ì': 'i', 'í': 'i', 'î': 'i', 'ï': 'i', //
    'ò': 'o', 'ó': 'o', 'ô': 'o', 'õ': 'o', 'ö': 'o', //
    'ù': 'u', 'ú': 'u', 'û': 'u', 'ü': 'u', //
    'ñ': 'n', 'ç': 'c', 'ý': 'y', 'ÿ': 'y',
  };

  static final RegExp _wordChar = RegExp(r'[\p{L}\p{N}]', unicode: true);
  static final RegExp _spaces = RegExp(r'\s+');

  /// Lower case, accents off, anything that is not a letter or digit a space.
  static String fold(String text) {
    final out = StringBuffer();
    for (final rune in text.toLowerCase().runes) {
      final c = String.fromCharCode(rune);
      final plain = _accents[c] ?? c;
      final keep = _wordChar.hasMatch(plain);
      out.write(keep ? plain : ' ');
    }
    return out.toString().replaceAll(_spaces, ' ').trim();
  }

  /// Songs and playlists that match every word of [query].
  ///
  /// Songs come from [downloads], [favorites], the [playlists] and [history]
  /// (each once). A title that starts with the words comes first, then a
  /// title that holds them, then the artist, then the album. [offline] keeps
  /// only songs saved on the phone ([downloadedIds]), the ones that can play.
  static LibrarySearchResult find(
    String query, {
    List<SongModel> favorites = const [],
    List<SongModel> downloads = const [],
    List<SongModel> history = const [],
    List<PlaylistModel> playlists = const [],
    Set<String> downloadedIds = const {},
    bool offline = false,
  }) {
    final q = fold(query);
    if (q.isEmpty) return LibrarySearchResult.empty;
    final words = q.split(' ');

    final pool = <String, SongModel>{};
    void add(Iterable<SongModel> songs) {
      for (final s in songs) {
        if (s.id.isNotEmpty) pool.putIfAbsent(s.id, () => s);
      }
    }

    add(downloads);
    add(favorites);
    for (final p in playlists) {
      add(p.songs);
    }
    add(history);

    final ranked = <(int, int, SongModel)>[];
    var order = 0;
    for (final song in pool.values) {
      order++;
      if (offline && !downloadedIds.contains(song.id)) continue;
      final title = fold(song.title);
      final artist = fold(song.artist);
      final album = fold(song.album);
      final all = '$title $artist $album';
      if (!words.every(all.contains)) continue;
      final rank = title.startsWith(q)
          ? 0
          : title.contains(q)
          ? 1
          : artist.contains(q)
          ? 2
          : album.contains(q)
          ? 3
          : 4;
      ranked.add((rank, order, song));
    }
    ranked.sort((a, b) {
      final r = a.$1.compareTo(b.$1);
      return r != 0 ? r : a.$2.compareTo(b.$2);
    });

    return LibrarySearchResult(
      songs: [for (final r in ranked.take(songLimit)) r.$3],
      playlists: [
        for (final p in playlists)
          if (words.every(fold(p.title).contains)) p,
      ],
    );
  }
}
