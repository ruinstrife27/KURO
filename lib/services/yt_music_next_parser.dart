import '../models/album_metadata.dart';
import '../models/song_model.dart';
import '../models/track_info.dart';
import 'yt_json.dart';

/// One decoded response from the YouTube Music "next" endpoint.
class YtNextPanel {
  const YtNextPanel({required this.songs, this.continuation, this.radioEndpoint, this.info = const {}});

  /// Playable songs, in order. Items that lack an id, title, artist or a
  /// duration are left out.
  final List<SongModel> songs;

  /// What each song is (official track, user upload, ...), by song id.
  final Map<String, TrackInfo> info;

  /// Token for the following page, if the response carried one.
  final String? continuation;

  /// Request fields (playlistId, params, ...) of the "radio" link that follows
  /// the seed song, if the response carried one.
  final Map<String, dynamic>? radioEndpoint;
}

/// Pure functions that turn a decoded "next" response into [YtNextPanel].
/// Parsing is lenient: unknown shapes yield fewer songs, never an exception.
class YtMusicNextParser {
  const YtMusicNextParser._();

  static const _bullet = '•';

  static YtNextPanel parse(Map<String, dynamic> json) {
    final panel = _panel(json);
    if (panel == null) return const YtNextPanel(songs: []);

    final songs = <SongModel>[];
    final info = <String, TrackInfo>{};
    Map<String, dynamic>? radioEndpoint;

    final contents = panel['contents'];
    if (contents is List) {
      for (final item in contents) {
        final renderer = _at(item, ['playlistPanelVideoRenderer']);
        if (renderer is Map) {
          final song = _song(renderer);
          if (song != null) {
            songs.add(song);
            info[song.id] = _info(renderer);
          }
        }
        final endpoint = _at(item, [
          'automixPreviewVideoRenderer',
          'content',
          'automixPlaylistVideoRenderer',
          'navigationEndpoint',
          'watchPlaylistEndpoint',
        ]);
        if (endpoint is Map) radioEndpoint = Map<String, dynamic>.from(endpoint);
      }
    }

    return YtNextPanel(
      songs: songs,
      info: info,
      continuation: _continuation(panel),
      radioEndpoint: radioEndpoint,
    );
  }

  /// Reads the song type and whether the first credited artist has an artist
  /// page. Missing pieces give the "unknown" answer, never an exception.
  static TrackInfo _info(Map renderer) {
    final type = _at(renderer, [
      'navigationEndpoint',
      'watchEndpoint',
      'watchEndpointMusicSupportedConfigs',
      'watchEndpointMusicConfig',
      'musicVideoType',
    ]);

    String? artistId;
    var official = false;
    final runs = _at(renderer, ['longBylineText', 'runs']);
    if (runs is List) {
      for (final run in runs) {
        final text = run is Map ? run['text'] : null;
        if (text is! String) continue;
        final trimmed = text.trim();
        if (trimmed == _bullet) break;
        if (trimmed.isEmpty || trimmed == '&' || trimmed == ',') continue;
        // The first credited name decides.
        final browse = _at(run, ['navigationEndpoint', 'browseEndpoint']);
        if (browse is Map) {
          final id = browse['browseId'];
          if (id is String && id.isNotEmpty) artistId = id;
          official = _at(browse, [
                'browseEndpointContextSupportedConfigs',
                'browseEndpointContextMusicConfig',
                'pageType',
              ]) ==
              'MUSIC_PAGE_TYPE_ARTIST';
        }
        break;
      }
    }

    return TrackInfo(
      kind: TrackInfo.kindFromMusicVideoType(type is String ? type : null),
      artistId: artistId,
      artistOfficial: official,
    );
  }

  /// First pages hold the panel under the watch-next tabs; continuation pages
  /// hold it under `continuationContents`.
  static Map<String, dynamic>? _panel(Map<String, dynamic> json) {
    final first = _at(json, [
      'contents',
      'singleColumnMusicWatchNextResultsRenderer',
      'tabbedRenderer',
      'watchNextTabbedResultsRenderer',
      'tabs',
      0,
      'tabRenderer',
      'content',
      'musicQueueRenderer',
      'content',
      'playlistPanelRenderer',
    ]);
    final continued = _at(json, ['continuationContents', 'playlistPanelContinuation']);
    final panel = first ?? continued;
    return panel is Map ? Map<String, dynamic>.from(panel) : null;
  }

  static String? _continuation(Map<String, dynamic> panel) {
    final continuations = panel['continuations'];
    if (continuations is! List || continuations.isEmpty) return null;
    for (final key in const ['nextRadioContinuationData', 'nextContinuationData']) {
      final token = _at(continuations.first, [key, 'continuation']);
      if (token is String && token.isNotEmpty) return token;
    }
    return null;
  }

  static SongModel? _song(Map renderer) {
    final id = renderer['videoId'];
    final title = _at(renderer, ['title', 'runs', 0, 'text']);
    final duration = parseDuration(_at(renderer, ['lengthText', 'runs', 0, 'text']));
    final runs = _at(renderer, ['longBylineText', 'runs']);
    final artist = _artist(runs);

    if (id is! String || id.isEmpty) return null;
    if (title is! String || title.trim().isEmpty) return null;
    if (artist.isEmpty) return null;
    if (duration == null || duration == Duration.zero) return null;

    final videoType = _at(renderer, [
      'navigationEndpoint',
      'watchEndpoint',
      'watchEndpointMusicSupportedConfigs',
      'watchEndpointMusicConfig',
      'musicVideoType',
    ]);
    final isVideo = videoType == 'MUSIC_VIDEO_TYPE_UGC' ||
        videoType == 'MUSIC_VIDEO_TYPE_OMV';
    final album = AlbumMetadata.extractFromRuns(runs, isVideo: isVideo);

    return SongModel(
      id: id,
      title: title.trim(),
      artist: artist,
      album: album ?? 'Single',
      thumbnailUrl: _thumbnail(renderer, id),
      duration: duration,
    );
  }

  /// The byline reads `Artist [& Artist] • views • likes`. Everything before
  /// the first bullet is the artist list, separated by "&" or ",".
  static String _artist(dynamic runs) {
    if (runs is! List) return '';
    final names = <String>[];
    for (final run in runs) {
      final text = run is Map ? run['text'] : null;
      if (text is! String) continue;
      final trimmed = text.trim();
      if (trimmed == _bullet) break;
      if (trimmed.isEmpty || trimmed == '&' || trimmed == ',') continue;
      names.add(trimmed);
    }
    return names.join(', ');
  }

  static String _thumbnail(Map renderer, String id) {
    final thumbnails = _at(renderer, ['thumbnail', 'thumbnails']);
    if (thumbnails is List && thumbnails.isNotEmpty) {
      final url = _at(thumbnails.last, ['url']);
      if (url is String && url.isNotEmpty) return url;
    }
    return 'https://i.ytimg.com/vi/$id/hqdefault.jpg';
  }

  /// Parses `m:ss` or `h:mm:ss`. Returns null for anything else.
  static Duration? parseDuration(dynamic text) {
    if (text is! String) return null;
    final parts = text.trim().split(':').map(int.tryParse).toList();
    if (parts.length < 2 || parts.length > 3 || parts.contains(null)) return null;
    final numbers = parts.cast<int>();
    if (numbers.any((n) => n < 0)) return null;
    return numbers.length == 2
        ? Duration(minutes: numbers[0], seconds: numbers[1])
        : Duration(hours: numbers[0], minutes: numbers[1], seconds: numbers[2]);
  }

  /// Walks maps by key and lists by index; returns null on any miss.
  static dynamic _at(dynamic node, List<Object> path) => ytAt(node, path);
}
