/// Metadata for a single track read from a public Spotify playlist.
class SpotifyTrackEntry {
  const SpotifyTrackEntry({
    this.id = '',
    required this.title,
    required this.artist,
    this.duration,
    this.album,
    this.isExplicit = false,
    this.thumbnailUrl,
  });

  /// Spotify track identifier when known, or empty string.
  final String id;

  /// Track title as listed on Spotify.
  final String title;

  /// Comma-separated credited artists.
  final String artist;

  /// Track runtime when provided by Spotify.
  final Duration? duration;

  /// Release / album name when provided by pagination metadata.
  final String? album;

  /// Whether Spotify marks this track as explicit.
  final bool isExplicit;

  /// Track / album cover URL when available.
  final String? thumbnailUrl;

  /// Human-readable label used in unmatched-track summaries.
  String get displayLabel => artist.isEmpty ? title : '$title — $artist';

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is SpotifyTrackEntry &&
          other.id == id &&
          other.title == title &&
          other.artist == artist &&
          other.duration == duration &&
          other.album == album &&
          other.isExplicit == isExplicit;

  @override
  int get hashCode =>
      Object.hash(id, title, artist, duration, album, isExplicit);

  @override
  String toString() => 'SpotifyTrackEntry($displayLabel)';
}

/// Metadata and tracks extracted from a Spotify playlist.
class SpotifyPlaylistData {
  const SpotifyPlaylistData({
    required this.id,
    required this.title,
    required this.tracks,
    this.owner,
    this.description = '',
    this.thumbnailUrl,
    int? totalCount,
    this.truncated = false,
  }) : totalCount = totalCount ?? tracks.length;

  /// 22-character Spotify playlist identifier.
  final String id;

  /// Playlist title.
  final String title;

  /// Creator display name when available.
  final String? owner;

  /// Optional plain-text playlist description.
  final String description;

  /// Highest-resolution cover image URL found for the playlist.
  final String? thumbnailUrl;

  /// Playable music tracks in playlist order (podcast episodes excluded).
  final List<SpotifyTrackEntry> tracks;

  /// Total items reported by Spotify for this playlist.
  final int totalCount;

  /// True when a track cap or pagination fallback stopped before reading the
  /// entire remote playlist.
  final bool truncated;
}
