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
/// place it appears). Deduplicates both exact video-id repeats and different
/// uploads of the same recording (matching core title, edition/take markers,
/// artist credit, and compatible duration). The playlists themselves are not
/// changed.
List<SongModel> combineSongs(Iterable<PlaylistModel> playlists) {
  final seenIds = <String>{};
  final byTitleKey = <String, List<_SongSignature>>{};
  final combined = <SongModel>[];

  for (final playlist in playlists) {
    for (final song in playlist.songs) {
      if (song.id.isNotEmpty && !seenIds.add(song.id)) continue;

      final sig = _SongSignature.from(song);
      if (sig != null) {
        final bucket = byTitleKey[sig.titleAndTakesKey];
        if (bucket != null && bucket.any((kept) => kept.matches(sig))) {
          continue;
        }
        (bucket ?? (byTitleKey[sig.titleAndTakesKey] = [])).add(sig);
      }

      combined.add(song);
    }
  }
  return combined;
}

class _SongSignature {
  const _SongSignature({
    required this.titleAndTakesKey,
    required this.artists,
    required this.artistTokens,
    required this.duration,
  });

  final String titleAndTakesKey;
  final Set<String> artists;
  final Set<String> artistTokens;
  final Duration duration;

  /// Maximum runtime difference allowed between two uploads of the same track
  /// (for example Official Audio vs Official Music Video with a short intro).
  static const Duration _maxDurationGap = Duration(seconds: 25);

  static const Set<String> _takeMarkers = {
    'remix',
    'live',
    'acoustic',
    'instrumental',
    'karaoke',
    'slowed',
    'sped',
    'reverb',
    'nightcore',
    '8d',
    'cover',
    'unplugged',
    'mashup',
    'acapella',
    'demo',
  };

  static const Set<String> _noiseWords = {
    'official',
    'video',
    'audio',
    'visualizer',
    'visualiser',
    'lyric',
    'lyrics',
    'music',
    'hd',
    'hq',
    '4k',
    'mv',
    'topic',
    'remaster',
    'remastered',
    'deluxe',
    'edition',
    'bonus',
    'explicit',
    'clean',
    'version',
    'ver',
    'original',
    'motion',
    'picture',
    'soundtrack',
    'ost',
  };

  static final RegExp _brackets = RegExp(
    r'[\(\[\{【（「『][^\)\]\}】）」』]*[\)\]\}】）」』]',
  );
  static final RegExp _hyphenPackaging = RegExp(
    r'\s+[-–—]\s+(?:(?:\d{4}\s+)?remaster(?:ed)?(?:\s+\d{4})?|from\s+.+|feat\.?\s+.+|ft\.?\s+.+|deluxe.*|bonus\s+track.*|single\s+version.*|album\s+version.*)$',
    caseSensitive: false,
  );
  static final RegExp _featuredTail = RegExp(
    r'\s+\b(?:feat|ft|featuring)\b\.?\s+.*$',
    caseSensitive: false,
  );
  static final RegExp _artistSplit = RegExp(
    r'\s*(?:,|&|/|\band\b|\bx\b|\bfeat\.?|\bft\.?|\bfeaturing\b|\bwith\b)\s*',
    caseSensitive: false,
  );
  static final RegExp _titleDash = RegExp(r'\s+[-–—]\s+');
  static final RegExp _nonWord = RegExp(r'[^\p{L}\p{N}]+', unicode: true);

  static _SongSignature? from(SongModel song) {
    final cleanChannel = song.artist
        .replaceAll(RegExp(r'\s*-\s*Topic$', caseSensitive: false), '')
        .replaceAll(RegExp(r'VEVO$', caseSensitive: false), '')
        .replaceAll(RegExp(r'\s*\bOfficial\b', caseSensitive: false), '')
        .trim();

    final artists = <String>{
      for (final part in cleanChannel.split(_artistSplit))
        if (_fold(part).isNotEmpty) _fold(part),
    };
    final featMatch = RegExp(
      r'\b(?:feat|ft|featuring)\b\.?\s+([^\)\]\}]+)',
      caseSensitive: false,
    ).firstMatch(song.title);
    if (featMatch != null) {
      for (final part in featMatch.group(1)!.split(_artistSplit)) {
        final f = _fold(part);
        if (f.isNotEmpty) artists.add(f);
      }
    }
    if (artists.isEmpty) return null;

    final artistTokens = <String>{
      for (final name in artists)
        for (final token in name.split(' '))
          if (token.length >= 3 && token != 'the' && token != 'and') token,
    };

    final allTitleWords = _tokenize(song.title);
    final takes = {
      for (final w in allTitleWords)
        if (_takeMarkers.contains(w)) w,
    }.toList()..sort();

    var body = song.title.replaceAll(_brackets, ' ');
    body = body.replaceAll(_hyphenPackaging, ' ');
    body = body.replaceAll(_featuredTail, ' ');

    // Strip a leading "Artist - " prefix when an upload embeds the artist in
    // the video title (e.g. "Dua Lipa - Don't Start Now").
    if (body.contains(_titleDash)) {
      final parts = body.split(_titleDash);
      if (parts.length >= 2) {
        final prefix = _fold(parts.first);
        if (prefix.isNotEmpty &&
            (artists.contains(prefix) ||
                artists.any(
                  (a) =>
                      ' $a '.contains(' $prefix ') ||
                      ' $prefix '.contains(' $a '),
                ))) {
          body = parts.sublist(1).join(' ');
        }
      }
    }

    final rawCore = _tokenize(body);
    final core = [
      for (final w in rawCore)
        if (!_noiseWords.contains(w) && !_takeMarkers.contains(w)) w,
    ];
    final effectiveCore = core.isNotEmpty ? core : rawCore;
    if (effectiveCore.isEmpty) return null;

    return _SongSignature(
      titleAndTakesKey: '${effectiveCore.join(' ')}|${takes.join(',')}',
      artists: artists,
      artistTokens: artistTokens,
      duration: song.duration,
    );
  }

  bool matches(_SongSignature other) {
    if (duration > Duration.zero &&
        other.duration > Duration.zero &&
        (duration - other.duration).abs() > _maxDurationGap) {
      return false;
    }
    if (artists.intersection(other.artists).isNotEmpty) return true;
    for (final a in artists) {
      for (final b in other.artists) {
        final short = a.length <= b.length ? a : b;
        final long = a.length <= b.length ? b : a;
        if (short.length >= 3 && ' $long '.contains(' $short ')) return true;
      }
    }
    return artistTokens.isNotEmpty &&
        artistTokens.intersection(other.artistTokens).isNotEmpty;
  }

  static List<String> _tokenize(String text) {
    final f = _fold(text);
    return f.isEmpty ? const [] : f.split(' ');
  }

  static String _fold(String input) {
    var s = input.toLowerCase();
    s = s.replaceAll(RegExp(r"['’‘`]"), '');
    s = _stripAccents(s);
    s = s.replaceAll('lo-fi', 'lofi').replaceAll('8-d', '8d');
    s = s.replaceAll(_nonWord, ' ');
    return s.replaceAll(RegExp(r'\s+'), ' ').trim();
  }

  static String _stripAccents(String s) {
    const map = <String, String>{
      'à': 'a', 'á': 'a', 'â': 'a', 'ã': 'a', 'ä': 'a', 'å': 'a', 'ā': 'a',
      'æ': 'ae',
      'ç': 'c', 'ć': 'c', 'č': 'c',
      'ď': 'd', 'ð': 'd',
      'è': 'e', 'é': 'e', 'ê': 'e', 'ë': 'e', 'ē': 'e', 'ę': 'e', 'ě': 'e',
      'ì': 'i', 'í': 'i', 'î': 'i', 'ï': 'i', 'ī': 'i',
      'ñ': 'n', 'ń': 'n', 'ň': 'n',
      'ò': 'o', 'ó': 'o', 'ô': 'o', 'õ': 'o', 'ö': 'o', 'ø': 'o', 'ō': 'o',
      'œ': 'oe',
      'ř': 'r',
      'ś': 's', 'š': 's', 'ß': 'ss',
      'ť': 't',
      'ù': 'u', 'ú': 'u', 'û': 'u', 'ü': 'u', 'ū': 'u', 'ů': 'u',
      'ý': 'y', 'ÿ': 'y',
      'ź': 'z', 'ż': 'z', 'ž': 'z',
    };
    final buf = StringBuffer();
    for (var i = 0; i < s.length; i++) {
      final ch = s[i];
      buf.write(map[ch] ?? ch);
    }
    return buf.toString();
  }
}
