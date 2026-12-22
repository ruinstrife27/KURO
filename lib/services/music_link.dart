/// A YouTube Music, YouTube, or Spotify playlist link that KURO can open.
///
/// [find] picks the first such link out of any text, so a whole chat message
/// with a link inside it works as well as the bare link.
sealed class MusicLink {
  const MusicLink();

  /// The id the service knows the thing by.
  String get id;

  /// The web address for this link.
  String get url;

  /// What the link points at, in a word ("Song", "Playlist", ...).
  String get kind;

  /// True when this link comes from Spotify rather than YouTube Music.
  bool get isSpotify => false;

  static final _videoId = RegExp(r'^[A-Za-z0-9_-]{11}$');
  static final _listId = RegExp(r'^[A-Za-z0-9_-]{10,80}$');
  static final _channelId = RegExp(r'^UC[A-Za-z0-9_-]{22}$');
  static final _albumId = RegExp(r'^MPREb_[A-Za-z0-9_-]{4,40}$');
  static final _spotifyPlaylistId = RegExp(r'^[A-Za-z0-9]{22}$');
  static final _shortCode = RegExp(r'^[A-Za-z0-9_-]{4,64}$');

  /// Something that looks like a supported web address or Spotify URI, with or
  /// without the scheme.
  static final _candidate = RegExp(
    r'(?<![\w.:/-])(?:spotify:playlist:\S+|(?:https?://)?(?:[a-z0-9-]+\.)*(?:youtube\.com|youtu\.be|spotify\.com|spotify\.link|spoti\.fi)/\S*)',
    caseSensitive: false,
  );

  static const _hosts = {
    'music.youtube.com',
    'youtube.com',
    'www.youtube.com',
    'm.youtube.com',
  };

  static const _spotifyHosts = {
    'open.spotify.com',
    'spotify.com',
    'www.spotify.com',
    'play.spotify.com',
  };

  static const _spotifyShortHosts = {
    'spotify.link',
    'www.spotify.link',
    'spoti.fi',
    'www.spoti.fi',
  };

  /// The first link in [text] that KURO can open, or null when there is none.
  static MusicLink? find(String? text) {
    if (text == null || text.trim().isEmpty) return null;
    for (final match in _candidate.allMatches(text)) {
      var raw = match.group(0)!;
      // Punctuation that ends a sentence is not part of the address.
      raw = raw.replaceFirst(RegExp(r'''[)\]}>.,;:!?'"]+$'''), '');
      if (raw.toLowerCase().startsWith('spotify:playlist:')) {
        final rest = raw.substring('spotify:playlist:'.length);
        final id = rest.split(RegExp(r'[?/#]')).first;
        final spotify = _spotifyPlaylist(id);
        if (spotify != null) return spotify;
        continue;
      }
      if (!raw.toLowerCase().startsWith('http')) raw = 'https://$raw';
      final uri = Uri.tryParse(raw);
      if (uri == null) continue;
      final link = fromUri(uri);
      if (link != null) return link;
    }
    return null;
  }

  /// What [uri] points at, or null when KURO cannot open it.
  static MusicLink? fromUri(Uri uri) {
    if (uri.scheme == 'spotify') {
      if (uri.host.toLowerCase() == 'playlist') {
        final parts = uri.pathSegments.where((p) => p.isNotEmpty).toList();
        return parts.isEmpty ? null : _spotifyPlaylist(parts.first);
      }
      final opaqueParts = uri.path.split(':').where((p) => p.isNotEmpty).toList();
      if (opaqueParts.length == 2 && opaqueParts.first.toLowerCase() == 'playlist') {
        return _spotifyPlaylist(opaqueParts[1]);
      }
      return null;
    }
    if (uri.scheme != 'https' && uri.scheme != 'http') return null;
    final host = uri.host.toLowerCase();
    final parts = uri.pathSegments.where((p) => p.isNotEmpty).toList();

    if (host == 'youtu.be' || host == 'www.youtu.be') {
      return parts.isEmpty ? null : _song(parts.first);
    }
    if (_spotifyHosts.contains(host)) {
      final idx = parts.indexOf('playlist');
      if (idx >= 0 && idx + 1 < parts.length) {
        return _spotifyPlaylist(parts[idx + 1]);
      }
      return null;
    }
    if (_spotifyShortHosts.contains(host)) {
      if (parts.isEmpty || !_shortCode.hasMatch(parts.first)) return null;
      final cleanUri = uri.scheme == 'http' ? uri.replace(scheme: 'https') : uri;
      return SpotifyShortLink(cleanUri);
    }
    if (!_hosts.contains(host) || parts.isEmpty) return null;

    switch (parts.first) {
      case 'watch':
        return _song(uri.queryParameters['v']) ??
            _playlist(uri.queryParameters['list']);
      case 'playlist':
        return _playlist(uri.queryParameters['list']);
      case 'embed':
      case 'shorts':
      case 'live':
        return parts.length > 1 ? _song(parts[1]) : null;
      case 'channel':
        return parts.length > 1 ? _artist(parts[1]) : null;
      case 'browse':
        if (parts.length < 2) return null;
        final id = parts[1];
        if (id.startsWith('VL')) return _playlist(id.substring(2));
        return _album(id) ?? _artist(id);
    }
    return null;
  }

  /// The link to the playlist [id] (a `VL` in front is dropped), or null when
  /// it is not one others can open, such as a radio or the liked songs.
  static PlaylistLink? playlist(String id) =>
      _playlist(id.startsWith('VL') ? id.substring(2) : id);

  /// A validated Spotify playlist link for [id], or null if [id] is not a
  /// 22-character Spotify playlist identifier.
  static SpotifyPlaylistLink? spotifyPlaylist(String id) =>
      _spotifyPlaylist(id.trim());

  static SongLink? _song(String? id) =>
      id != null && _videoId.hasMatch(id) ? SongLink(id) : null;

  static SpotifyPlaylistLink? _spotifyPlaylist(String? id) =>
      id != null && _spotifyPlaylistId.hasMatch(id)
          ? SpotifyPlaylistLink(id)
          : null;

  static PlaylistLink? _playlist(String? id) {
    if (id == null || !_listId.hasMatch(id)) return null;
    // Mixes made on the fly (RD..., but not the service's own RDCLAK lists)
    // and the listener's liked songs are not playlists others can open.
    if (id.startsWith('RD') && !id.startsWith('RDCLAK')) return null;
    if (id == 'LM' || id == 'WL') return null;
    return PlaylistLink(id);
  }

  static ArtistLink? _artist(String id) =>
      _channelId.hasMatch(id) ? ArtistLink(id) : null;

  static AlbumLink? _album(String id) =>
      _albumId.hasMatch(id) ? AlbumLink(id) : null;
}

/// One song, by its video id.
final class SongLink extends MusicLink {
  const SongLink(this.id);

  @override
  final String id;

  @override
  String get url => 'https://music.youtube.com/watch?v=$id';

  @override
  String get kind => 'Song';

  @override
  bool operator ==(Object other) => other is SongLink && other.id == id;

  @override
  int get hashCode => Object.hash('song', id);

  @override
  String toString() => 'SongLink($id)';
}

/// A playlist, by its id (without the `VL` that browsing adds).
///
/// An album's own track list has a playlist id too (it starts with
/// `OLAK5uy_`); [isAlbum] tells those apart, since they open as albums.
final class PlaylistLink extends MusicLink {
  const PlaylistLink(this.id);

  @override
  final String id;

  bool get isAlbum => id.startsWith('OLAK5uy_');

  @override
  String get url => 'https://music.youtube.com/playlist?list=$id';

  @override
  String get kind => isAlbum ? 'Album' : 'Playlist';

  @override
  bool operator ==(Object other) => other is PlaylistLink && other.id == id;

  @override
  int get hashCode => Object.hash('playlist', id);

  @override
  String toString() => 'PlaylistLink($id)';
}

/// An album, by its browse id (`MPREb_...`).
final class AlbumLink extends MusicLink {
  const AlbumLink(this.id);

  @override
  final String id;

  @override
  String get url => 'https://music.youtube.com/browse/$id';

  @override
  String get kind => 'Album';

  @override
  bool operator ==(Object other) => other is AlbumLink && other.id == id;

  @override
  int get hashCode => Object.hash('album', id);

  @override
  String toString() => 'AlbumLink($id)';
}

/// An artist, by their channel id (`UC...`).
final class ArtistLink extends MusicLink {
  const ArtistLink(this.id);

  @override
  final String id;

  @override
  String get url => 'https://music.youtube.com/channel/$id';

  @override
  String get kind => 'Artist';

  @override
  bool operator ==(Object other) => other is ArtistLink && other.id == id;

  @override
  int get hashCode => Object.hash('artist', id);

  @override
  String toString() => 'ArtistLink($id)';
}

/// A Spotify playlist, identified by its 22-character Spotify playlist id.
final class SpotifyPlaylistLink extends MusicLink {
  const SpotifyPlaylistLink(this.id);

  @override
  final String id;

  @override
  String get url => 'https://open.spotify.com/playlist/$id';

  @override
  String get kind => 'Spotify playlist';

  @override
  bool get isSpotify => true;

  @override
  bool operator ==(Object other) =>
      other is SpotifyPlaylistLink && other.id == id;

  @override
  int get hashCode => Object.hash('spotify_playlist', id);

  @override
  String toString() => 'SpotifyPlaylistLink($id)';
}

/// A shortened Spotify share link (`spotify.link/...` or `spoti.fi/...`) that
/// redirects to a full Spotify address when resolved.
final class SpotifyShortLink extends MusicLink {
  const SpotifyShortLink(this.uri);

  final Uri uri;

  @override
  String get id => uri.pathSegments.isEmpty ? '' : uri.pathSegments.first;

  @override
  String get url => uri.toString();

  @override
  String get kind => 'Spotify link';

  @override
  bool get isSpotify => true;

  @override
  bool operator ==(Object other) =>
      other is SpotifyShortLink && other.url == url;

  @override
  int get hashCode => Object.hash('spotify_short', url);

  @override
  String toString() => 'SpotifyShortLink($url)';
}
