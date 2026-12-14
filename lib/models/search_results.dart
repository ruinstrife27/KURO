import 'artist_hit.dart';
import 'song_model.dart';

/// Which kind of result a search lists.
enum SearchFilter {
  all('All'),
  songs('Songs'),
  videos('Videos'),
  artists('Artists'),
  albums('Albums'),
  playlists('Playlists');

  const SearchFilter(this.label);

  final String label;
}

/// An album, single or EP as a search lists it.
class AlbumHit {
  const AlbumHit({
    required this.browseId,
    required this.title,
    required this.artist,
    this.kind = 'Album',
    this.year,
    this.thumbnailUrl,
  });

  /// Browse id of the album page (`MPRE…`).
  final String browseId;
  final String title;
  final String artist;

  /// "Album", "Single" or "EP".
  final String kind;
  final int? year;
  final String? thumbnailUrl;

  /// "Single · Arthur Nery · 2021".
  String get subtitle => [kind, if (artist.isNotEmpty) artist, if (year != null) '$year'].join(' · ');
}

/// A playlist as a search lists it.
class PlaylistHit {
  const PlaylistHit({
    required this.playlistId,
    required this.title,
    this.owner = '',
    this.detail = '',
    this.thumbnailUrl,
  });

  /// The playlist's id, without the `VL` that browsing it adds.
  final String playlistId;
  final String title;

  /// Who made it.
  final String owner;

  /// "101K views" or "40 songs", as given.
  final String detail;
  final String? thumbnailUrl;

  /// The id to browse the playlist's page with.
  String get browseId => 'VL$playlistId';

  /// "Radiant Studios · 101K views".
  String get subtitle => [if (owner.isNotEmpty) owner, if (detail.isNotEmpty) detail].join(' · ');

  Map<String, Object?> toMap() => {
    'id': playlistId,
    'title': title,
    'owner': owner,
    'detail': detail,
    'thumb': thumbnailUrl,
  };

  /// Null for anything unreadable.
  static PlaylistHit? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final id = raw['id'], title = raw['title'];
    if (id is! String || id.isEmpty || title is! String || title.isEmpty) return null;
    final owner = raw['owner'], detail = raw['detail'], thumb = raw['thumb'];
    return PlaylistHit(
      playlistId: id,
      title: title,
      owner: owner is String ? owner : '',
      detail: detail is String ? detail : '',
      thumbnailUrl: thumb is String ? thumb : null,
    );
  }
}

/// What a search found, by kind, each list in the order the service gave it.
class SearchResults {
  const SearchResults({
    this.top,
    this.topSongs = const [],
    this.songs = const [],
    this.videos = const [],
    this.artists = const [],
    this.albums = const [],
    this.playlists = const [],
  });

  static const empty = SearchResults();

  /// The service's best guess: a [SongModel], [ArtistHit], [AlbumHit] or
  /// [PlaylistHit]; null when it gave none.
  final Object? top;

  /// Songs listed with the top result (an artist's best-known songs).
  final List<SongModel> topSongs;

  final List<SongModel> songs;
  final List<SongModel> videos;
  final List<ArtistHit> artists;
  final List<AlbumHit> albums;
  final List<PlaylistHit> playlists;

  bool get isEmpty =>
      top == null && songs.isEmpty && videos.isEmpty && artists.isEmpty && albums.isEmpty && playlists.isEmpty;

  /// The same results with [songs], [videos] and so on replaced where given.
  SearchResults copyWith({
    Object? top,
    List<SongModel>? topSongs,
    List<SongModel>? songs,
    List<SongModel>? videos,
    List<ArtistHit>? artists,
    List<AlbumHit>? albums,
    List<PlaylistHit>? playlists,
  }) =>
      SearchResults(
        top: top ?? this.top,
        topSongs: topSongs ?? this.topSongs,
        songs: songs ?? this.songs,
        videos: videos ?? this.videos,
        artists: artists ?? this.artists,
        albums: albums ?? this.albums,
        playlists: playlists ?? this.playlists,
      );
}
