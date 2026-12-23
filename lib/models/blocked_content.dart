import '../services/artist_key.dart';
import 'song_model.dart';

/// An artist the listener asked KURO not to play or recommend.
/// Kept on the device only and included in library backups.
class BlockedArtist {
  BlockedArtist({
    String? key,
    required this.name,
    this.browseId,
    this.imageUrl,
    DateTime? blockedAt,
  }) : key = (key != null && key.trim().isNotEmpty)
           ? normalizeArtistKey(key)
           : normalizeArtistKey(name),
       blockedAt = blockedAt ?? DateTime.now();

  /// Normalized artist name used for credit matching.
  final String key;

  /// Display name as shown in menus and Settings.
  final String name;

  /// YouTube Music channel/artist browse id when known.
  final String? browseId;

  /// Portrait URL when known, for the management list in Settings.
  final String? imageUrl;

  final DateTime blockedAt;

  bool get hasImage => imageUrl != null && imageUrl!.trim().isNotEmpty;

  BlockedArtist copyWith({
    String? name,
    String? browseId,
    String? imageUrl,
    DateTime? blockedAt,
  }) {
    final nextName = name ?? this.name;
    return BlockedArtist(
      key: key.isNotEmpty ? key : normalizeArtistKey(nextName),
      name: nextName,
      browseId: browseId ?? this.browseId,
      imageUrl: imageUrl ?? this.imageUrl,
      blockedAt: blockedAt ?? this.blockedAt,
    );
  }

  Map<String, Object?> toMap() => {
    'key': key,
    'name': name,
    if (browseId != null && browseId!.isNotEmpty) 'browseId': browseId,
    if (imageUrl != null && imageUrl!.isNotEmpty) 'imageUrl': imageUrl,
    'blockedAt': blockedAt.millisecondsSinceEpoch,
  };

  static BlockedArtist? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final name = raw['name'];
    if (name is! String || name.trim().isEmpty) return null;
    final rawKey = raw['key'];
    final key = rawKey is String && rawKey.trim().isNotEmpty
        ? normalizeArtistKey(rawKey)
        : normalizeArtistKey(name);
    if (key.isEmpty) return null;
    final browseId = raw['browseId'];
    final imageUrl = raw['imageUrl'];
    final millis = raw['blockedAt'];
    return BlockedArtist(
      key: key,
      name: name.trim(),
      browseId: browseId is String && browseId.trim().isNotEmpty
          ? browseId.trim()
          : null,
      imageUrl: imageUrl is String && imageUrl.trim().isNotEmpty
          ? imageUrl.trim()
          : null,
      blockedAt: millis is int
          ? DateTime.fromMillisecondsSinceEpoch(millis)
          : DateTime.fromMillisecondsSinceEpoch(0),
    );
  }
}

/// A song the listener asked KURO not to play or recommend.
class BlockedSong {
  BlockedSong({
    required this.id,
    required this.title,
    required this.artist,
    this.thumbnailUrl = '',
    DateTime? blockedAt,
  }) : blockedAt = blockedAt ?? DateTime.now();

  factory BlockedSong.fromSong(SongModel song, {DateTime? blockedAt}) =>
      BlockedSong(
        id: song.id,
        title: song.title,
        artist: song.artist,
        thumbnailUrl: song.thumbnailUrl,
        blockedAt: blockedAt,
      );

  final String id;
  final String title;
  final String artist;
  final String thumbnailUrl;
  final DateTime blockedAt;

  Map<String, Object?> toMap() => {
    'id': id,
    'title': title,
    'artist': artist,
    'thumbnailUrl': thumbnailUrl,
    'blockedAt': blockedAt.millisecondsSinceEpoch,
  };

  static BlockedSong? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final id = raw['id'];
    final title = raw['title'];
    if (id is! String || id.trim().isEmpty) return null;
    if (title is! String || title.trim().isEmpty) return null;
    final artist = raw['artist'];
    final thumb = raw['thumbnailUrl'];
    final millis = raw['blockedAt'];
    return BlockedSong(
      id: id.trim(),
      title: title.trim(),
      artist: artist is String && artist.trim().isNotEmpty
          ? artist.trim()
          : 'Unknown Artist',
      thumbnailUrl: thumb is String ? thumb.trim() : '',
      blockedAt: millis is int
          ? DateTime.fromMillisecondsSinceEpoch(millis)
          : DateTime.fromMillisecondsSinceEpoch(0),
    );
  }
}

/// Why a song is blocked: either the song itself, or one of its credited
/// artists.
class SongBlockReason {
  const SongBlockReason._({
    required this.isSong,
    this.songId,
    this.artistKey,
    this.artistName,
  });

  const SongBlockReason.song(String id)
    : this._(isSong: true, songId: id);

  const SongBlockReason.artist({required String key, required String name})
    : this._(isSong: false, artistKey: key, artistName: name);

  /// True when the song id itself was blocked; false when blocked via artist.
  final bool isSong;
  final String? songId;
  final String? artistKey;
  final String? artistName;
}

/// Immutable lookup table of blocked songs and artists. Pure and synchronous so
/// curation, UI tiles, and queue advancing check it without I/O.
class BlocklistSnapshot {
  BlocklistSnapshot({
    Set<String> songIds = const {},
    Set<String> artistKeys = const {},
    Set<String> artistBrowseIds = const {},
    Map<String, String> artistNamesByKey = const {},
  }) : songIds = Set.unmodifiable(songIds),
       artistKeys = Set.unmodifiable(artistKeys),
       artistBrowseIds = Set.unmodifiable(artistBrowseIds),
       _artistNamesByKey = Map.unmodifiable(artistNamesByKey),
       _compoundArtistKeys = List.unmodifiable([
         for (final k in artistKeys)
           if (k.contains(',') || k.contains('&')) k,
       ]),
       _alphanumericToKey = Map.unmodifiable({
         for (final k in artistKeys)
           if (alphanumericArtistKey(k).length >= 4)
             alphanumericArtistKey(k): k,
       });

  factory BlocklistSnapshot.fromItems({
    Iterable<BlockedSong> songs = const [],
    Iterable<BlockedArtist> artists = const [],
  }) {
    final songIds = <String>{};
    for (final s in songs) {
      if (s.id.isNotEmpty) songIds.add(s.id);
    }
    final artistKeys = <String>{};
    final browseIds = <String>{};
    final names = <String, String>{};
    for (final a in artists) {
      if (a.key.isNotEmpty) {
        artistKeys.add(a.key);
        names[a.key] = a.name;
      }
      if (a.browseId != null && a.browseId!.isNotEmpty) {
        browseIds.add(a.browseId!);
      }
    }
    return BlocklistSnapshot(
      songIds: songIds,
      artistKeys: artistKeys,
      artistBrowseIds: browseIds,
      artistNamesByKey: names,
    );
  }

  static final empty = BlocklistSnapshot();

  final Set<String> songIds;
  final Set<String> artistKeys;
  final Set<String> artistBrowseIds;
  final Map<String, String> _artistNamesByKey;
  final List<String> _compoundArtistKeys;
  final Map<String, String> _alphanumericToKey;

  bool get isEmpty =>
      songIds.isEmpty && artistKeys.isEmpty && artistBrowseIds.isEmpty;

  bool isSongIdBlocked(String songId) =>
      songId.isNotEmpty && songIds.contains(songId);

  bool isArtistBlocked({required String name, String? browseId}) {
    if (browseId != null &&
        browseId.isNotEmpty &&
        artistBrowseIds.contains(browseId)) {
      return true;
    }
    return _matchingArtistKey(name) != null;
  }

  bool isArtistKeyBlocked(String rawKeyOrName) =>
      _matchingArtistKey(rawKeyOrName) != null;

  /// Null when [song] may play; otherwise the reason it is blocked.
  SongBlockReason? reasonForSong(SongModel song) {
    if (isSongIdBlocked(song.id)) {
      return SongBlockReason.song(song.id);
    }
    if (artistKeys.isEmpty) return null;

    for (final credit in creditedArtistKeys(song)) {
      final matched = _matchingArtistKey(credit);
      if (matched != null) {
        return SongBlockReason.artist(
          key: matched,
          name: _artistNamesByKey[matched] ?? matched,
        );
      }
    }

    if (_compoundArtistKeys.isNotEmpty) {
      for (final compound in _compoundArtistKeys) {
        if (songMentionsCompoundArtist(song, compound)) {
          return SongBlockReason.artist(
            key: compound,
            name: _artistNamesByKey[compound] ?? compound,
          );
        }
      }
    }
    return null;
  }

  bool isSongBlocked(SongModel song) => reasonForSong(song) != null;

  String? _matchingArtistKey(String raw) {
    if (artistKeys.isEmpty) return null;
    final key = normalizeArtistKey(raw);
    if (key.isEmpty) return null;
    if (artistKeys.contains(key)) return key;
    final alpha = alphanumericArtistKey(key);
    if (alpha.length >= 4) {
      return _alphanumericToKey[alpha];
    }
    return null;
  }
}
