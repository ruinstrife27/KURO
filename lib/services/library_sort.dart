import '../models/playlist_model.dart';
import '../models/song_model.dart';

/// How a list of songs in the Library is ordered.
enum SongSort { recent, title, artist, mostPlayed }

/// How the playlists in the Library are ordered.
enum PlaylistSort { recent, title, size }

extension SongSortText on SongSort {
  String get label => switch (this) {
    SongSort.recent => 'Recently added',
    SongSort.title => 'Title',
    SongSort.artist => 'Artist',
    SongSort.mostPlayed => 'Most played',
  };
}

extension PlaylistSortText on PlaylistSort {
  String get label => switch (this) {
    PlaylistSort.recent => 'Recently added',
    PlaylistSort.title => 'Name',
    PlaylistSort.size => 'Most songs',
  };
}

/// What the listener chose for the Library: an order for each tab and whether
/// playlists are a grid. Saved on the phone as one small map.
class LibraryView {
  const LibraryView({
    this.playlists = PlaylistSort.recent,
    this.favorites = SongSort.recent,
    this.downloads = SongSort.recent,
    this.playlistGrid = false,
  });

  final PlaylistSort playlists;
  final SongSort favorites;
  final SongSort downloads;
  final bool playlistGrid;

  LibraryView copyWith({
    PlaylistSort? playlists,
    SongSort? favorites,
    SongSort? downloads,
    bool? playlistGrid,
  }) => LibraryView(
    playlists: playlists ?? this.playlists,
    favorites: favorites ?? this.favorites,
    downloads: downloads ?? this.downloads,
    playlistGrid: playlistGrid ?? this.playlistGrid,
  );

  Map<String, Object> toMap() => {
    'playlists': playlists.name,
    'favorites': favorites.name,
    'downloads': downloads.name,
    'playlistGrid': playlistGrid,
  };

  /// Unknown or missing words fall back to the defaults.
  factory LibraryView.fromMap(Map<String, dynamic> map) {
    T pick<T extends Enum>(List<T> values, Object? name, T fallback) {
      for (final v in values) {
        if (v.name == name) return v;
      }
      return fallback;
    }

    return LibraryView(
      playlists: pick(
        PlaylistSort.values,
        map['playlists'],
        PlaylistSort.recent,
      ),
      favorites: pick(SongSort.values, map['favorites'], SongSort.recent),
      downloads: pick(SongSort.values, map['downloads'], SongSort.recent),
      playlistGrid: map['playlistGrid'] == true,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is LibraryView &&
      other.playlists == playlists &&
      other.favorites == favorites &&
      other.downloads == downloads &&
      other.playlistGrid == playlistGrid;

  @override
  int get hashCode =>
      Object.hash(playlists, favorites, downloads, playlistGrid);
}

/// The orders themselves. Pure. Ties keep the order the list came in, so two
/// songs with the same title stay newest first.
abstract final class LibrarySort {
  /// [list] is newest first (as the library keeps favourites and downloads).
  /// [plays] gives a song's play count, for [SongSort.mostPlayed].
  static List<SongModel> songs(
    List<SongModel> list,
    SongSort sort, {
    int Function(String songId)? plays,
  }) {
    switch (sort) {
      case SongSort.recent:
        return List.of(list);
      case SongSort.title:
        return _stable(list, (a, b) => _text(a.title, b.title));
      case SongSort.artist:
        return _stable(list, (a, b) {
          final byArtist = _text(a.artist, b.artist);
          return byArtist != 0 ? byArtist : _text(a.title, b.title);
        });
      case SongSort.mostPlayed:
        final count = plays ?? (_) => 0;
        return _stable(list, (a, b) => count(b.id).compareTo(count(a.id)));
    }
  }

  /// [stored] is oldest first (as the library keeps playlists). Pinned ones
  /// come first, in the same order as the rest.
  static List<PlaylistModel> playlists(
    List<PlaylistModel> stored,
    PlaylistSort sort, {
    Set<String> pinned = const {},
  }) {
    final newestFirst = stored.reversed.toList();
    final ordered = switch (sort) {
      PlaylistSort.recent => newestFirst,
      PlaylistSort.title => _stable(
        newestFirst,
        (a, b) => _text(a.title, b.title),
      ),
      PlaylistSort.size => _stable(
        newestFirst,
        (a, b) => b.songs.length.compareTo(a.songs.length),
      ),
    };
    if (pinned.isEmpty) return ordered;
    return [
      for (final p in ordered)
        if (pinned.contains(p.id)) p,
      for (final p in ordered)
        if (!pinned.contains(p.id)) p,
    ];
  }

  static int _text(String a, String b) =>
      a.trim().toLowerCase().compareTo(b.trim().toLowerCase());

  static List<T> _stable<T>(List<T> items, int Function(T a, T b) compare) {
    final indexed = [for (var i = 0; i < items.length; i++) (i, items[i])];
    indexed.sort((x, y) {
      final c = compare(x.$2, y.$2);
      return c != 0 ? c : x.$1.compareTo(y.$1);
    });
    return [for (final e in indexed) e.$2];
  }
}
