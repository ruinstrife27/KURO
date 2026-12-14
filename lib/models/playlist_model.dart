import 'song_model.dart';

class PlaylistModel {
  final String id;
  final String title;
  final String description;
  final String? thumbnailUrl;
  final String author;
  final List<SongModel> songs;
  final DateTime createdAt;

  /// The listener asked for every song of this playlist to be kept on the
  /// phone, including songs added later.
  final bool keepOffline;

  PlaylistModel({
    required this.id,
    required this.title,
    this.description = '',
    this.thumbnailUrl,
    this.author = 'You',
    List<SongModel>? songs,
    DateTime? createdAt,
    this.keepOffline = false,
  })  : songs = songs ?? [],
        createdAt = createdAt ?? DateTime.now();

  PlaylistModel copyWith({
    String? id,
    String? title,
    String? description,
    String? thumbnailUrl,
    String? author,
    List<SongModel>? songs,
    DateTime? createdAt,
    bool? keepOffline,
  }) {
    return PlaylistModel(
      id: id ?? this.id,
      title: title ?? this.title,
      description: description ?? this.description,
      thumbnailUrl: thumbnailUrl ?? this.thumbnailUrl,
      author: author ?? this.author,
      songs: songs ?? this.songs,
      createdAt: createdAt ?? this.createdAt,
      keepOffline: keepOffline ?? this.keepOffline,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'title': title,
      'description': description,
      'thumbnailUrl': thumbnailUrl,
      'author': author,
      'songs': songs.map((s) => s.toMap()).toList(),
      'createdAt': createdAt.toIso8601String(),
      if (keepOffline) 'keepOffline': true,
    };
  }

  factory PlaylistModel.fromMap(Map<String, dynamic> map) {
    return PlaylistModel(
      id: map['id'] ?? '',
      title: map['title'] ?? 'Untitled Playlist',
      description: map['description'] ?? '',
      thumbnailUrl: map['thumbnailUrl'],
      author: map['author'] ?? 'You',
      songs: (map['songs'] as List<dynamic>? ?? [])
          .map((s) => SongModel.fromMap(Map<String, dynamic>.from(s)))
          .toList(),
      createdAt: map['createdAt'] != null
          ? DateTime.tryParse(map['createdAt']) ?? DateTime.now()
          : DateTime.now(),
      keepOffline: map['keepOffline'] == true,
    );
  }
}

/// A playlist that was just deleted and where it stood, so Undo can put it back.
class RemovedPlaylist {
  const RemovedPlaylist(this.playlist, this.index);

  final PlaylistModel playlist;
  final int index;
}

/// A song just taken out of the favourites and where it stood, so Undo can put
/// it back in the same place.
class RemovedFavorite {
  const RemovedFavorite(this.song, this.index);

  final SongModel song;
  final int index;
}

/// A song just taken out of a playlist and where it stood, so Undo can put it
/// back in the same place.
class RemovedSong {
  const RemovedSong(this.playlistId, this.song, this.index);

  final String playlistId;
  final SongModel song;
  final int index;
}

/// The songs of [playlists] one after the other, each song once (the first
/// place it appears). The playlists themselves are not changed.
List<SongModel> combineSongs(Iterable<PlaylistModel> playlists) {
  final seen = <String>{};
  return [
    for (final playlist in playlists)
      for (final song in playlist.songs)
        if (seen.add(song.id)) song,
  ];
}
