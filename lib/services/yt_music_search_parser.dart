import '../models/album_metadata.dart';
import '../models/artist_hit.dart';
import '../models/search_results.dart';
import '../models/song_model.dart';
import 'yt_image.dart';
import 'yt_json.dart';

/// Turns YouTube Music search responses into [SearchResults] and search
/// suggestions into text. Lenient: shapes it does not know give fewer results,
/// never an exception.
///
/// Every kind of result is a list row. What a row is shows in where it points
/// (an artist, album or playlist page, or a video to play) and in the line
/// under its title ("Single • Arthur Nery • 2021"), whose first part is a kind
/// label in an unfiltered search and absent in a filtered one.
class YtMusicSearchParser {
  const YtMusicSearchParser._();

  static const _bullet = ' • ';

  /// Labels the line under a title may start with in an unfiltered search.
  static const _labels = {'Song', 'Video', 'Album', 'Single', 'EP', 'Playlist', 'Artist', 'Podcast', 'Episode', 'Profile'};
  static const _albumLabels = {'Album', 'Single', 'EP'};

  static final _time = RegExp(r'^\d+(:\d{2}){1,2}$');
  static final _views = RegExp(r'\b(views?|plays?)$', caseSensitive: false);

  /// The results of a search, filtered or not.
  static SearchResults parse(Map<String, dynamic> json) {
    final cardJson = _findFirst(json, 'musicCardShelfRenderer');
    final topArtist = cardJson == null ? null : _cardArtist(cardJson);

    final songs = <SongModel>[];
    final videos = <SongModel>[];
    final artists = <ArtistHit>[];
    final albums = <AlbumHit>[];
    final playlists = <PlaylistHit>[];
    final seen = <String>{};

    void take(Map item, {List<SongModel>? into}) {
      final entry = _row(item, fallbackArtist: topArtist?.name ?? '');
      switch (entry) {
        case _SongRow(:final song, :final isVideo):
          if (!seen.add('s:${song.id}')) return;
          (into ?? (isVideo ? videos : songs)).add(song);
        case ArtistHit():
          if (seen.add('a:${entry.browseId}')) artists.add(entry);
        case AlbumHit():
          if (seen.add('b:${entry.browseId}')) albums.add(entry);
        case PlaylistHit():
          if (seen.add('p:${entry.playlistId}')) playlists.add(entry);
        default:
          break;
      }
    }

    // The songs listed inside the top result's card come first and are kept apart.
    final topSongs = <SongModel>[];
    if (cardJson != null) {
      final inner = ytAt(cardJson, ['contents']);
      if (inner is List) {
        for (final c in inner) {
          final item = ytAt(c, ['musicResponsiveListItemRenderer']);
          if (item is! Map) continue;
          final entry = _row(item, fallbackArtist: topArtist?.name ?? '');
          if (entry is _SongRow && !entry.isVideo && seen.add('s:${entry.song.id}')) topSongs.add(entry.song);
        }
      }
    }

    for (final item in _all(json, 'musicResponsiveListItemRenderer')) {
      take(item);
    }

    final top = cardJson == null ? null : _top(cardJson, topArtist);
    return SearchResults(
      top: top,
      topSongs: topSongs,
      songs: songs,
      videos: videos,
      artists: artists,
      albums: albums,
      playlists: playlists,
    );
  }

  /// The suggested searches for what was typed, in the order given.
  static List<String> parseSuggestions(Map<String, dynamic> json) {
    final out = <String>[];
    for (final renderer in _all(json, 'searchSuggestionRenderer')) {
      final text = _runsText(ytAt(renderer, ['suggestion']));
      if (text.isNotEmpty && !out.contains(text)) out.add(text);
    }
    return out;
  }

  // --- Rows ------------------------------------------------------------------

  static Object? _row(Map item, {required String fallbackArtist}) {
    final columns = ytAt(item, ['flexColumns']);
    if (columns is! List || columns.isEmpty) return null;
    final title = _runsText(ytAt(columns, [0, 'musicResponsiveListItemFlexColumnRenderer', 'text']));
    if (title.isEmpty) return null;

    var parts = columns.length > 1
        ? _segments(ytAt(columns, [1, 'musicResponsiveListItemFlexColumnRenderer', 'text', 'runs']))
        : const <String>[];
    String? label;
    if (parts.isNotEmpty && _labels.contains(parts.first)) {
      label = parts.first;
      parts = parts.sublist(1);
    }

    final thumbnail = YtImage.widest(ytAt(item, ['thumbnail', 'musicThumbnailRenderer', 'thumbnail', 'thumbnails']));
    final browse = ytAt(item, ['navigationEndpoint', 'browseEndpoint']);
    final pageType = browse is Map
        ? ytAt(browse, ['browseEndpointContextSupportedConfigs', 'browseEndpointContextMusicConfig', 'pageType'])
        : null;
    final browseId = browse is Map && browse['browseId'] is String ? browse['browseId'] as String : '';

    switch (pageType) {
      case 'MUSIC_PAGE_TYPE_ARTIST':
        if (browseId.isEmpty) return null;
        return ArtistHit(
          name: title,
          browseId: browseId,
          photoUrl: thumbnail == null ? null : YtImage.square(thumbnail, 240),
          audience: parts.isEmpty ? null : parts.first,
        );
      case 'MUSIC_PAGE_TYPE_ALBUM':
        if (browseId.isEmpty) return null;
        return _album(title, browseId, label, parts, thumbnail);
      case 'MUSIC_PAGE_TYPE_PLAYLIST':
        if (browseId.isEmpty) return null;
        return _playlist(title, browseId, parts, thumbnail);
      case null:
        break;
      default:
        return null; // channels, podcasts and the like
    }

    if (label == 'Podcast' || label == 'Episode' || label == 'Profile') return null;
    final videoId = ytAt(item, ['playlistItemData', 'videoId']);
    if (videoId is! String || videoId.isEmpty) return null;
    final subtitleRuns = columns.length > 1
        ? ytAt(columns, [1, 'musicResponsiveListItemFlexColumnRenderer', 'text', 'runs'])
        : null;
    return _song(videoId, title, label, parts, thumbnail, fallbackArtist, subtitleRuns);
  }

  static AlbumHit _album(String title, String browseId, String? label, List<String> parts, String? thumbnail) {
    var rest = parts;
    var kind = label ?? 'Album';
    // A filtered search has no label: the kind is the first part ("Single").
    if (label == null && rest.isNotEmpty && _albumLabels.contains(rest.first)) {
      kind = rest.first;
      rest = rest.sublist(1);
    }
    int? year;
    final names = <String>[];
    for (final p in rest) {
      final y = RegExp(r'^(19|20)\d{2}$').hasMatch(p) ? int.tryParse(p) : null;
      if (y != null) {
        year = y;
      } else {
        names.add(p);
      }
    }
    return AlbumHit(
      browseId: browseId,
      title: title,
      artist: names.join(', '),
      kind: kind,
      year: year,
      thumbnailUrl: thumbnail,
    );
  }

  static PlaylistHit _playlist(String title, String browseId, List<String> parts, String? thumbnail) {
    var owner = '';
    var detail = '';
    for (final p in parts) {
      if (_views.hasMatch(p) || RegExp(r'\bsongs?$', caseSensitive: false).hasMatch(p)) {
        detail = p;
      } else if (owner.isEmpty) {
        owner = p;
      }
    }
    return PlaylistHit(
      playlistId: browseId.startsWith('VL') ? browseId.substring(2) : browseId,
      title: title,
      owner: owner,
      detail: detail,
      thumbnailUrl: thumbnail,
    );
  }

  static _SongRow _song(
    String id,
    String title,
    String? label,
    List<String> parts,
    String? thumbnail,
    String fallbackArtist, [
    dynamic subtitleRuns,
  ]) {
    final isVideo = label == 'Video' || parts.any(_views.hasMatch);
    var duration = Duration.zero;
    final names = <String>[];
    for (final p in parts) {
      if (_time.hasMatch(p)) {
        duration = _parseTime(p);
      } else if (!_views.hasMatch(p)) {
        names.add(p);
      }
    }
    // "Artist • Album" (songs) or "Artist" (videos); an unfiltered row may have
    // no artist at all, when it is listed under an artist's card.
    final artist = names.isNotEmpty ? names.first : fallbackArtist;
    final linkedAlbum = isVideo
        ? null
        : AlbumMetadata.extractFromRuns(
            subtitleRuns,
            allowLeadingKind: true,
            isVideo: isVideo,
            artistName: artist,
          );
    final rawAlbum = !isVideo && names.length > 1 ? names[1] : '';
    final fallbackAlbum = rawAlbum.trim().toLowerCase() == artist.trim().toLowerCase()
        ? null
        : AlbumMetadata.cleanTitle(rawAlbum);
    final album = linkedAlbum ?? fallbackAlbum ?? '';
    return _SongRow(
      SongModel(
        id: id,
        title: title,
        artist: artist.isEmpty ? 'Unknown artist' : artist,
        album: album,
        thumbnailUrl: thumbnail ?? 'https://i.ytimg.com/vi/$id/hqdefault.jpg',
        duration: duration,
      ),
      isVideo: isVideo,
    );
  }

  // --- The top result --------------------------------------------------------

  static ArtistHit? _cardArtist(Map card) {
    final browse = ytAt(card, ['onTap', 'browseEndpoint']);
    if (browse is! Map) return null;
    final pageType = ytAt(browse, ['browseEndpointContextSupportedConfigs', 'browseEndpointContextMusicConfig', 'pageType']);
    final id = browse['browseId'];
    if (pageType != 'MUSIC_PAGE_TYPE_ARTIST' || id is! String) return null;
    final parts = _segments(ytAt(card, ['subtitle', 'runs']));
    final photo = YtImage.widest(ytAt(card, ['thumbnail', 'musicThumbnailRenderer', 'thumbnail', 'thumbnails']));
    return ArtistHit(
      name: _runsText(ytAt(card, ['title'])),
      browseId: id,
      photoUrl: photo == null ? null : YtImage.square(photo, 240),
      audience: parts.length > 1 ? parts[1] : null,
    );
  }

  static Object? _top(Map card, ArtistHit? artist) {
    if (artist != null) return artist;
    final title = _runsText(ytAt(card, ['title']));
    if (title.isEmpty) return null;
    var parts = _segments(ytAt(card, ['subtitle', 'runs']));
    String? label;
    if (parts.isNotEmpty && _labels.contains(parts.first)) {
      label = parts.first;
      parts = parts.sublist(1);
    }
    final thumbnail = YtImage.widest(ytAt(card, ['thumbnail', 'musicThumbnailRenderer', 'thumbnail', 'thumbnails']));

    final browse = ytAt(card, ['onTap', 'browseEndpoint']);
    if (browse is Map && browse['browseId'] is String) {
      final id = browse['browseId'] as String;
      final pageType = ytAt(browse, ['browseEndpointContextSupportedConfigs', 'browseEndpointContextMusicConfig', 'pageType']);
      if (pageType == 'MUSIC_PAGE_TYPE_ALBUM') return _album(title, id, label, parts, thumbnail);
      if (pageType == 'MUSIC_PAGE_TYPE_PLAYLIST') return _playlist(title, id, parts, thumbnail);
      return null;
    }
    final videoId = ytAt(card, ['onTap', 'watchEndpoint', 'videoId']);
    if (videoId is String && videoId.isNotEmpty) {
      return _song(videoId, title, label, parts, thumbnail, '').song;
    }
    return null;
  }

  // --- Small helpers ---------------------------------------------------------

  static Duration _parseTime(String text) {
    final nums = text.split(':').map(int.parse).toList();
    return switch (nums.length) {
      2 => Duration(minutes: nums[0], seconds: nums[1]),
      3 => Duration(hours: nums[0], minutes: nums[1], seconds: nums[2]),
      _ => Duration.zero,
    };
  }

  static String _runsText(dynamic node) {
    final runs = ytAt(node, ['runs']);
    if (runs is! List) return '';
    return runs.map((r) => r is Map && r['text'] is String ? r['text'] as String : '').join().trim();
  }

  /// The line under a title split at its bullets, so "Arthur Nery • Pagsamo •
  /// 4:58" gives three parts and "A & B" stays one.
  static List<String> _segments(dynamic runs) {
    if (runs is! List) return const [];
    final out = <String>[];
    final current = StringBuffer();
    for (final r in runs) {
      final text = r is Map && r['text'] is String ? r['text'] as String : '';
      if (text == _bullet) {
        out.add(current.toString().trim());
        current.clear();
      } else {
        current.write(text);
      }
    }
    out.add(current.toString().trim());
    return [for (final s in out) if (s.isNotEmpty) s];
  }

  static Map? _findFirst(dynamic node, String key) => _all(node, key).firstOrNull;

  /// Every map under [key], in document order.
  static List<Map> _all(dynamic node, String key) {
    final out = <Map>[];
    void walk(dynamic n) {
      if (n is Map) {
        final hit = n[key];
        if (hit is Map) out.add(hit);
        for (final v in n.values) {
          walk(v);
        }
      } else if (n is List) {
        for (final v in n) {
          walk(v);
        }
      }
    }

    walk(node);
    return out;
  }
}

class _SongRow {
  const _SongRow(this.song, {required this.isVideo});

  final SongModel song;
  final bool isVideo;
}
