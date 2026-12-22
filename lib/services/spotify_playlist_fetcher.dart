import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../models/spotify_playlist_data.dart';
import 'debug_log_service.dart';
import 'music_link.dart';

/// User-facing error raised when a Spotify playlist cannot be read.
class SpotifyFetchException implements Exception {
  const SpotifyFetchException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Reads public Spotify playlist metadata and track lists without requiring a
/// Spotify account or developer API credentials.
///
/// The first 100 tracks and playlist artwork come from Spotify's public embed
/// page (`__NEXT_DATA__`). For playlists longer than 100 tracks, the anonymous
/// web-player session token embedded in that page is used to paginate the
/// remaining tracks, degrading gracefully to the first 100 tracks if Spotify
/// rotates its query hashes.
class SpotifyPlaylistFetcher {
  SpotifyPlaylistFetcher({
    http.Client? httpClient,
    this.timeout = const Duration(seconds: 15),
    this.maxTracks = 600,
    this.maxPages = 15,
  }) : _http = httpClient ?? http.Client();

  final http.Client _http;
  final Duration timeout;

  /// Upper bound on tracks read from a single playlist so a multi-thousand-song
  /// playlist cannot stall matching indefinitely.
  final int maxTracks;

  /// Maximum pagination requests beyond the initial embed payload.
  final int maxPages;

  static const int embedTrackLimit = 100;
  static const int _pageSize = 100;

  static const String _userAgent =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/124.0.0.0 Safari/537.36';

  static const String _pathfinderV2Url =
      'https://api-partner.spotify.com/pathfinder/v2/query';
  static const String _pathfinderV1Url =
      'https://api-partner.spotify.com/pathfinder/v1/query';

  static const String _fetchPlaylistHashV2 =
      '346811f856fb0b7e4f6c59f8ebea78dd081c6e2fb01b77c954b26259d5fc6763';
  static const String _fetchPlaylistHashV1 =
      '19ff1327c29e99c208c86d7a9d8f1929cfdf3d3202a0ff4253c821f1901aa94d';

  static final RegExp _nextDataScript = RegExp(
    r'<script\s+id="__NEXT_DATA__"\s+type="application/json"[^>]*>(.*?)</script>',
    dotAll: true,
    caseSensitive: false,
  );

  /// Fetches playlist data for either a [SpotifyPlaylistLink] or a
  /// [SpotifyShortLink].
  Future<SpotifyPlaylistData> fetchFromLink(MusicLink link) async {
    switch (link) {
      case SpotifyPlaylistLink(:final id):
        return fetchPlaylist(id);
      case SpotifyShortLink(:final uri):
        final resolved = await resolveShortLink(uri);
        return fetchPlaylist(resolved.id);
      default:
        throw const SpotifyFetchException('Not a Spotify playlist link.');
    }
  }

  /// Follows a `spotify.link` or `spoti.fi` short URL (up to 5 hops) and
  /// extracts the underlying [SpotifyPlaylistLink].
  Future<SpotifyPlaylistLink> resolveShortLink(Uri shortUri) async {
    var current = shortUri;
    for (var hop = 0; hop < 5; hop++) {
      final direct = MusicLink.fromUri(current);
      if (direct is SpotifyPlaylistLink) return direct;
      if (!_isAllowedRedirectHost(current)) {
        throw const SpotifyFetchException(
          'This shortened link did not point to Spotify.',
        );
      }

      final request = http.Request('GET', current)
        ..followRedirects = false
        ..headers['User-Agent'] = _userAgent
        ..headers['Accept'] = 'text/html,application/xhtml+xml';

      final http.StreamedResponse streamed;
      try {
        streamed = await _http.send(request).timeout(timeout);
      } catch (e) {
        DebugLogService().network(
          'SpotifyFetch',
          'Short-link request failed: $e',
        );
        throw const SpotifyFetchException(
          'Could not reach Spotify. Check your connection and try again.',
        );
      }

      final status = streamed.statusCode;
      final location = streamed.headers['location'];
      if (status >= 300 &&
          status < 400 &&
          location != null &&
          location.trim().isNotEmpty) {
        await streamed.stream.drain<void>();
        final next = current.resolve(location.trim());
        final parsed = MusicLink.fromUri(next);
        if (parsed is SpotifyPlaylistLink) return parsed;
        current = next;
        continue;
      }

      final body = await streamed.stream.bytesToString();
      final embedded = MusicLink.find(body);
      if (embedded is SpotifyPlaylistLink) return embedded;
      break;
    }

    throw const SpotifyFetchException(
      'This Spotify link does not point to a playlist.',
    );
  }

  /// Fetches metadata and tracks for a 22-character Spotify [playlistId].
  Future<SpotifyPlaylistData> fetchPlaylist(String playlistId) async {
    final valid = MusicLink.spotifyPlaylist(playlistId);
    if (valid == null) {
      throw const SpotifyFetchException('Invalid Spotify playlist ID.');
    }

    final embedUri = Uri.parse(
      'https://open.spotify.com/embed/playlist/${valid.id}',
    );
    final http.Response response;
    try {
      response = await _http
          .get(
            embedUri,
            headers: {
              'User-Agent': _userAgent,
              'Accept': 'text/html,application/xhtml+xml',
            },
          )
          .timeout(timeout);
    } catch (e) {
      DebugLogService().network('SpotifyFetch', 'Embed request failed: $e');
      throw const SpotifyFetchException(
        'Could not reach Spotify. Check your connection and try again.',
      );
    }

    if (response.statusCode == 404) {
      throw const SpotifyFetchException(
        'Spotify playlist not found. Make sure the playlist is public.',
      );
    }
    if (response.statusCode < 200 ||
        response.statusCode >= 300 ||
        response.body.trim().isEmpty) {
      throw SpotifyFetchException(
        'Spotify returned HTTP ${response.statusCode}.',
      );
    }

    final match = _nextDataScript.firstMatch(response.body);
    if (match == null) {
      throw const SpotifyFetchException(
        'Could not read Spotify playlist data. Make sure the playlist is public.',
      );
    }

    final Map<String, dynamic> root;
    try {
      final decoded = jsonDecode(match.group(1)!);
      if (decoded is! Map) throw const FormatException('Root is not an object');
      root = Map<String, dynamic>.from(decoded);
    } catch (e) {
      DebugLogService().network('SpotifyFetch', '__NEXT_DATA__ parse error: $e');
      throw const SpotifyFetchException(
        'Spotify returned unreadable playlist data.',
      );
    }

    final pageProps = _map(_map(root['props'])?['pageProps']);
    final state = _map(pageProps?['state']);
    final entity =
        _map(_map(state?['data'])?['entity']) ?? _map(pageProps?['entity']);
    if (entity == null) {
      throw const SpotifyFetchException(
        'This Spotify playlist is private or unavailable.',
      );
    }

    final title = _cleanText(
      _str(entity['name']) ?? _str(entity['title']) ?? 'Spotify Playlist',
    );
    var owner = _extractEmbedOwner(entity);
    final description = _cleanText(_str(entity['description']) ?? '');
    var thumbnailUrl = _extractEmbedCover(entity);

    final rawList = _list(entity['trackList']) ?? _list(entity['tracks']) ?? const [];
    final tracks = <SpotifyTrackEntry>[];
    for (final raw in rawList) {
      if (tracks.length >= maxTracks) break;
      final parsed = _parseEmbedTrack(raw);
      if (parsed != null) tracks.add(parsed);
    }

    var totalCount = tracks.length;
    var truncated = rawList.length > maxTracks;

    // Embed pages cap trackList at 100 entries (rawList.length >= embedTrackLimit).
    if (rawList.length >= embedTrackLimit && !truncated) {
      final token = _str(_map(_map(state?['settings'])?['session'])?['accessToken']);
      if (token != null && token.isNotEmpty) {
        try {
          final extra = await _fetchRemainingTracks(
            playlistId: valid.id,
            bearerToken: token,
            startOffset: rawList.length,
            remainingBudget: maxTracks - tracks.length,
          );
          tracks.addAll(extra.tracks);
          if (extra.totalCount > totalCount) totalCount = extra.totalCount;
          truncated = extra.truncated;
          thumbnailUrl ??= extra.coverUrl;
          owner ??= extra.owner;
        } catch (e) {
          // Keep the first 100 embed tracks rather than failing the whole import.
          truncated = true;
          DebugLogService().network(
            'SpotifyFetch',
            'Pagination past $embedTrackLimit tracks fell back to embed list: $e',
          );
        }
      } else {
        truncated = true;
      }
    }

    if (tracks.isEmpty) {
      throw const SpotifyFetchException(
        'No playable songs were found in this Spotify playlist.',
      );
    }

    DebugLogService().network(
      'SpotifyFetch',
      'Loaded "${title.isEmpty ? valid.id : title}": ${tracks.length} tracks '
          '(total=$totalCount, truncated=$truncated)',
    );

    return SpotifyPlaylistData(
      id: valid.id,
      title: title.isEmpty ? 'Spotify Playlist' : title,
      owner: owner,
      description: description,
      thumbnailUrl: thumbnailUrl,
      tracks: tracks,
      totalCount: totalCount < tracks.length ? tracks.length : totalCount,
      truncated: truncated,
    );
  }

  Future<
    ({
      List<SpotifyTrackEntry> tracks,
      int totalCount,
      bool truncated,
      String? coverUrl,
      String? owner,
    })
  > _fetchRemainingTracks({
    required String playlistId,
    required String bearerToken,
    required int startOffset,
    required int remainingBudget,
  }) async {
    final collected = <SpotifyTrackEntry>[];
    var offset = startOffset;
    var totalCount = startOffset;
    var truncated = false;
    String? coverUrl;
    String? owner;
    var useV1 = false;

    for (var page = 0; page < maxPages; page++) {
      if (collected.length >= remainingBudget) {
        truncated = offset < totalCount;
        break;
      }

      Map<String, dynamic> payload;
      if (!useV1) {
        try {
          payload = await _queryPathfinderV2(
            playlistId: playlistId,
            bearerToken: bearerToken,
            offset: offset,
          );
        } catch (_) {
          useV1 = true;
          payload = await _queryPathfinderV1(
            playlistId: playlistId,
            bearerToken: bearerToken,
            offset: offset,
          );
        }
      } else {
        payload = await _queryPathfinderV1(
          playlistId: playlistId,
          bearerToken: bearerToken,
          offset: offset,
        );
      }

      final playlistV2 = _map(_map(payload['data'])?['playlistV2']);
      final content = _map(playlistV2?['content']);
      if (content == null) break;

      coverUrl ??= _largestImageSource(_map(playlistV2?['images']));
      owner ??= _cleanNonEmpty(
        _str(_map(_map(playlistV2?['ownerV2'])?['data'])?['name']),
      );

      final reportedTotal = _int(content['totalCount']);
      if (reportedTotal != null && reportedTotal > totalCount) {
        totalCount = reportedTotal;
      }

      final items = _list(content['items']);
      if (items == null || items.isEmpty) break;

      for (final item in items) {
        if (collected.length >= remainingBudget) {
          truncated = true;
          break;
        }
        final track = _parsePathfinderTrack(item);
        if (track != null) collected.add(track);
      }

      offset += items.length;
      if (offset >= totalCount) break;
      if (page == maxPages - 1 && offset < totalCount) {
        truncated = true;
      }
    }

    return (
      tracks: collected,
      totalCount: totalCount,
      truncated: truncated,
      coverUrl: coverUrl,
      owner: owner,
    );
  }

  Future<Map<String, dynamic>> _queryPathfinderV2({
    required String playlistId,
    required String bearerToken,
    required int offset,
  }) async {
    final body = jsonEncode({
      'variables': {
        'uri': 'spotify:playlist:$playlistId',
        'offset': offset,
        'limit': _pageSize,
        'enableWatchFeedEntrypoint': false,
      },
      'operationName': 'fetchPlaylist',
      'extensions': {
        'persistedQuery': {'version': 1, 'sha256Hash': _fetchPlaylistHashV2},
      },
    });

    final response = await _http
        .post(
          Uri.parse(_pathfinderV2Url),
          headers: {
            'Authorization': 'Bearer $bearerToken',
            'Content-Type': 'application/json',
            'Accept': 'application/json',
            'app-platform': 'WebPlayer',
            'Origin': 'https://open.spotify.com',
            'Referer': 'https://open.spotify.com/',
            'User-Agent': _userAgent,
          },
          body: body,
        )
        .timeout(timeout);

    return _decodeGraphQl(response);
  }

  Future<Map<String, dynamic>> _queryPathfinderV1({
    required String playlistId,
    required String bearerToken,
    required int offset,
  }) async {
    final variables = jsonEncode({
      'uri': 'spotify:playlist:$playlistId',
      'offset': offset,
      'limit': _pageSize,
      'enableWatchFeedEntrypoint': false,
    });
    final extensions = jsonEncode({
      'persistedQuery': {'version': 1, 'sha256Hash': _fetchPlaylistHashV1},
    });
    final uri = Uri.parse(_pathfinderV1Url).replace(
      queryParameters: {
        'operationName': 'fetchPlaylist',
        'variables': variables,
        'extensions': extensions,
      },
    );

    final response = await _http
        .get(
          uri,
          headers: {
            'Authorization': 'Bearer $bearerToken',
            'Accept': 'application/json',
            'App-platform': 'WebPlayer',
            'User-Agent': _userAgent,
          },
        )
        .timeout(timeout);

    return _decodeGraphQl(response);
  }

  static Map<String, dynamic> _decodeGraphQl(http.Response response) {
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw SpotifyFetchException('HTTP ${response.statusCode}');
    }
    final decoded = jsonDecode(response.body);
    if (decoded is! Map) {
      throw const SpotifyFetchException('Invalid GraphQL response');
    }
    final map = Map<String, dynamic>.from(decoded);
    final errors = _list(map['errors']);
    if (errors != null && errors.isNotEmpty) {
      final msg = _str(_map(errors.first)?['message']) ?? 'GraphQL error';
      throw SpotifyFetchException(msg);
    }
    return map;
  }

  static SpotifyTrackEntry? _parseEmbedTrack(Object? raw) {
    final obj = _map(raw);
    if (obj == null) return null;

    final entityType = _str(obj['entityType'])?.toLowerCase();
    if (entityType != null && entityType.isNotEmpty && entityType != 'track') {
      return null;
    }

    final title = _cleanText(_str(obj['title']) ?? _str(obj['name']) ?? '');
    if (title.isEmpty) return null;

    var artist = _cleanText(_str(obj['subtitle']) ?? '');
    if (artist.isEmpty) {
      final artistsList = _list(obj['artists']);
      if (artistsList != null) {
        artist = [
          for (final a in artistsList)
            ?_cleanNonEmpty(_str(_map(a)?['name'])),
        ].join(', ');
      }
    }

    final uri = _str(obj['uri']) ?? '';
    final id = uri.startsWith('spotify:track:')
        ? uri.substring('spotify:track:'.length)
        : (_str(obj['id']) ?? '');

    final durationMs = _int(obj['duration']);
    final duration = durationMs != null && durationMs > 0
        ? Duration(milliseconds: durationMs)
        : null;

    final isExplicit = obj['isExplicit'] == true;

    return SpotifyTrackEntry(
      id: id,
      title: title,
      artist: artist,
      duration: duration,
      isExplicit: isExplicit,
    );
  }

  static SpotifyTrackEntry? _parsePathfinderTrack(Object? raw) {
    final item = _map(raw);
    final itemV2 = _map(item?['itemV2']);
    final data = _map(itemV2?['data']);
    if (data == null) return null;

    final typeName = _str(data['__typename']) ?? _str(itemV2?['__typename']);
    if (typeName != null &&
        typeName.isNotEmpty &&
        !typeName.toLowerCase().contains('track')) {
      return null;
    }

    final title = _cleanText(_str(data['name']) ?? '');
    if (title.isEmpty) return null;

    final artistItems = _list(_map(data['artists'])?['items']) ?? const [];
    final artist = [
      for (final a in artistItems)
        ?_cleanNonEmpty(_str(_map(_map(a)?['profile'])?['name'])),
    ].join(', ');

    final uri = _str(data['uri']) ?? _str(data['_uri']) ?? '';
    final id = uri.contains(':') ? uri.split(':').last : '';

    final albumObj = _map(data['albumOfTrack']);
    final album = _cleanNonEmpty(_str(albumObj?['name']));
    final thumb = _bestSourceFromList(
      _list(_map(albumObj?['coverArt'])?['sources']),
    );

    final durationObj = _map(data['duration']) ?? _map(data['trackDuration']);
    final durationMs = _int(durationObj?['totalMilliseconds']);
    final duration = durationMs != null && durationMs > 0
        ? Duration(milliseconds: durationMs)
        : null;

    final ratingLabel = _str(_map(data['contentRating'])?['label']);
    final isExplicit = ratingLabel?.toUpperCase() == 'EXPLICIT';

    return SpotifyTrackEntry(
      id: id,
      title: title,
      artist: artist,
      duration: duration,
      album: album,
      isExplicit: isExplicit,
      thumbnailUrl: thumb,
    );
  }

  static String? _extractEmbedOwner(Map<String, dynamic> entity) {
    final authors = _list(entity['authors']);
    if (authors != null) {
      final names = [
        for (final a in authors)
          ?_cleanNonEmpty(_str(_map(a)?['name'])),
      ];
      if (names.isNotEmpty) return names.join(', ');
    }
    return _cleanNonEmpty(_str(entity['subtitle']));
  }

  static String? _extractEmbedCover(Map<String, dynamic> entity) {
    final visualImages = _list(_map(entity['visualIdentity'])?['image']);
    final fromVisual = _bestSourceFromList(visualImages);
    if (fromVisual != null) return fromVisual;

    final coverSources = _list(_map(entity['coverArt'])?['sources']);
    final fromCover = _bestSourceFromList(coverSources);
    if (fromCover != null) return fromCover;

    return _largestImageSource(_map(entity['images']));
  }

  static String? _largestImageSource(Map<String, dynamic>? images) {
    if (images == null) return null;
    final items = _list(images['items']);
    if (items == null || items.isEmpty) return null;
    final sources = _list(_map(items.first)?['sources']);
    return _bestSourceFromList(sources);
  }

  static String? _bestSourceFromList(List<dynamic>? sources) {
    if (sources == null || sources.isEmpty) return null;
    String? bestUrl;
    var bestWidth = -1;
    for (final raw in sources) {
      final src = _map(raw);
      if (src == null) continue;
      final url = _str(src['url'])?.trim();
      if (url == null || url.isEmpty) continue;
      final width = _int(src['maxWidth']) ?? _int(src['width']) ?? 0;
      if (width >= bestWidth) {
        bestWidth = width;
        bestUrl = url;
      }
    }
    return bestUrl;
  }

  static bool _isAllowedRedirectHost(Uri uri) {
    if (uri.scheme != 'https' && uri.scheme != 'http') return false;
    final host = uri.host.toLowerCase();
    return host == 'spotify.com' ||
        host.endsWith('.spotify.com') ||
        host == 'spotify.link' ||
        host.endsWith('.spotify.link') ||
        host == 'spoti.fi' ||
        host.endsWith('.spoti.fi') ||
        host == 'spotify.app.link';
  }

  static String _cleanText(String input) =>
      input.replaceAll('\u00A0', ' ').replaceAll(RegExp(r'\s+'), ' ').trim();

  static String? _cleanNonEmpty(String? input) {
    if (input == null) return null;
    final clean = _cleanText(input);
    return clean.isEmpty ? null : clean;
  }

  static Map<String, dynamic>? _map(Object? value) =>
      value is Map ? Map<String, dynamic>.from(value) : null;

  static List<dynamic>? _list(Object? value) => value is List ? value : null;

  static String? _str(Object? value) => value is String ? value : null;

  static int? _int(Object? value) {
    if (value is int) return value;
    if (value is num) return value.toInt();
    if (value is String) return int.tryParse(value);
    return null;
  }
}
