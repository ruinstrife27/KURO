import '../models/album_metadata.dart';
import '../models/artist_hit.dart';
import '../models/artist_profile.dart';
import '../models/song_model.dart';
import '../models/track_info.dart';
import 'yt_image.dart';
import 'yt_json.dart';

export '../models/artist_profile.dart' show SimilarArtist;

/// What an artist page tells us: their top songs and who else people like.
class ArtistPage {
  const ArtistPage({this.topSongs = const [], this.info = const {}, this.similarArtists = const []});

  /// The artist's top songs, most played first. The page gives no length, so
  /// each song's duration is zero and its [TrackInfo.durationKnown] is false.
  final List<SongModel> topSongs;

  /// What each top song is, by song id.
  final Map<String, TrackInfo> info;

  /// "Fans might also like", in the order shown.
  final List<SimilarArtist> similarArtists;
}

/// Pure functions that turn a decoded artist-page response into [ArtistPage].
/// Lenient: unknown shapes give fewer results, never an exception.
class YtMusicBrowseParser {
  const YtMusicBrowseParser._();

  static const _bullet = '•';
  static const _similarTitle = 'might also like';

  static ArtistPage parseArtist(Map<String, dynamic> json) {
    final shelves = ytAt(json, [
      'contents',
      'singleColumnBrowseResultsRenderer',
      'tabs',
      0,
      'tabRenderer',
      'content',
      'sectionListRenderer',
      'contents',
    ]);
    if (shelves is! List) return const ArtistPage();

    final songs = <SongModel>[];
    final info = <String, TrackInfo>{};
    final similar = <SimilarArtist>[];

    for (final shelf in shelves) {
      final list = ytAt(shelf, ['musicShelfRenderer', 'contents']);
      if (list is List) {
        for (final item in list) {
          final renderer = ytAt(item, ['musicResponsiveListItemRenderer']);
          if (renderer is! Map) continue;
          final song = _song(renderer);
          if (song == null || info.containsKey(song.id)) continue;
          songs.add(song);
          info[song.id] = _info(renderer);
        }
      }

      final carousel = ytAt(shelf, ['musicCarouselShelfRenderer']);
      if (carousel is Map && _isSimilarShelf(carousel)) {
        final items = carousel['contents'];
        if (items is List) {
          for (final item in items) {
            final artist = _similarArtist(ytAt(item, ['musicTwoRowItemRenderer']));
            if (artist != null) similar.add(artist);
          }
        }
      }
    }

    return ArtistPage(topSongs: songs, info: info, similarArtists: similar);
  }

  static bool _isSimilarShelf(Map carousel) {
    final title = ytAt(carousel, ['header', 'musicCarouselShelfBasicHeaderRenderer', 'title', 'runs', 0, 'text']);
    return title is String && title.toLowerCase().contains(_similarTitle);
  }

  static SimilarArtist? _similarArtist(dynamic renderer) {
    if (renderer is! Map) return null;
    final name = ytAt(renderer, ['title', 'runs', 0, 'text']);
    final id = ytAt(renderer, ['navigationEndpoint', 'browseEndpoint', 'browseId']);
    if (name is! String || name.trim().isEmpty) return null;
    if (id is! String || !id.startsWith('UC')) return null;
    final audience = ytAt(renderer, ['subtitle', 'runs', 0, 'text']);
    return SimilarArtist(
      name: name.trim(),
      browseId: id,
      thumbnailUrl: _cardThumbnail(renderer),
      audience: audience is String && audience.trim().isNotEmpty ? audience.trim() : null,
    );
  }

  // --- Artist profile --------------------------------------------------------

  static const _artistShelvesPath = <Object>[
    'contents',
    'singleColumnBrowseResultsRenderer',
    'tabs',
    0,
    'tabRenderer',
    'content',
    'sectionListRenderer',
    'contents',
  ];

  /// The artists in an artist-filtered search response, in the order listed.
  /// Results that are not artist pages, or lack a name or id, are skipped.
  static List<ArtistHit> parseArtistSearch(Map<String, dynamic> json) {
    final hits = <ArtistHit>[];
    void walk(dynamic node) {
      if (node is Map) {
        final item = node['musicResponsiveListItemRenderer'];
        if (item is Map) {
          final hit = _artistHit(item);
          if (hit != null) hits.add(hit);
          return;
        }
        for (final v in node.values) {
          walk(v);
        }
      } else if (node is List) {
        for (final v in node) {
          walk(v);
        }
      }
    }

    walk(json);
    return hits;
  }

  static ArtistHit? _artistHit(Map item) {
    final browse = ytAt(item, ['navigationEndpoint', 'browseEndpoint']);
    if (browse is! Map) return null;
    final pageType = ytAt(browse, ['browseEndpointContextSupportedConfigs', 'browseEndpointContextMusicConfig', 'pageType']);
    final id = _str(browse['browseId']);
    if (id == null || pageType != 'MUSIC_PAGE_TYPE_ARTIST') return null;

    final columns = ytAt(item, ['flexColumns']);
    if (columns is! List || columns.isEmpty) return null;
    final name = _runsText(ytAt(columns, [0, 'musicResponsiveListItemFlexColumnRenderer', 'text']));
    if (name.isEmpty) return null;

    // "Artist • 5.28M monthly audience": what follows the kind and the bullet.
    final parts = columns.length > 1
        ? _parts(ytAt(columns, [1, 'musicResponsiveListItemFlexColumnRenderer', 'text']))
        : const <String>[];
    final audience = parts.length > 1 ? parts[1] : null;

    final photo = YtImage.widest(ytAt(item, ['thumbnail', 'musicThumbnailRenderer', 'thumbnail', 'thumbnails']));
    return ArtistHit(name: name, browseId: id, photoUrl: photo == null ? null : YtImage.square(photo, 240), audience: audience);
  }

  /// The whole artist page: header, popular songs, releases and similar artists.
  /// Returns null when the response has no artist header (nothing to show).
  /// Shelves that are missing give empty lists.
  static ArtistProfile? parseArtistProfile(Map<String, dynamic> json, {required String browseId}) {
    final header = ytAt(json, ['header', 'musicImmersiveHeaderRenderer']) ??
        ytAt(json, ['header', 'musicVisualHeaderRenderer']);
    final name = _runsText(ytAt(header, ['title']));
    if (header == null || name.isEmpty) return null;

    final songs = <SongModel>[];
    final info = <String, TrackInfo>{};
    final plays = <String, String>{};
    final albums = <AlbumSummary>[];
    final singles = <AlbumSummary>[];
    final similar = <SimilarArtist>[];
    String? allSongsBrowseId;
    String? aboutText;
    String? totalViews;

    final shelves = ytAt(json, _artistShelvesPath);
    for (final shelf in shelves is List ? shelves : const []) {
      final songShelf = ytAt(shelf, ['musicShelfRenderer']);
      if (songShelf is Map && songs.isEmpty) {
        final rows = songShelf['contents'];
        for (final row in rows is List ? rows : const []) {
          final renderer = ytAt(row, ['musicResponsiveListItemRenderer']);
          if (renderer is! Map) continue;
          final song = _song(renderer);
          if (song == null || info.containsKey(song.id)) continue;
          final rawAlbum = _runsText(ytAt(renderer, ['flexColumns', 3, 'musicResponsiveListItemFlexColumnRenderer', 'text']));
          final album = AlbumMetadata.cleanTitle(rawAlbum);
          songs.add(album == null ? song : song.copyWith(album: album));
          info[song.id] = _info(renderer);
          final count = _playCount(renderer, 2);
          if (count != null) plays[song.id] = count;
        }
        final more = _str(ytAt(songShelf, ['bottomEndpoint', 'browseEndpoint', 'browseId']));
        if (more != null && more.startsWith('VL')) allSongsBrowseId = more;
      }

      final carousel = ytAt(shelf, ['musicCarouselShelfRenderer']);
      if (carousel is Map) {
        final title = _runsText(ytAt(carousel, ['header', 'musicCarouselShelfBasicHeaderRenderer', 'title'])).toLowerCase();
        final items = carousel['contents'];
        for (final item in items is List ? items : const []) {
          final card = ytAt(item, ['musicTwoRowItemRenderer']);
          if (title == 'albums') {
            final release = _release(card, ReleaseKind.album);
            if (release != null) albums.add(release);
          } else if (title.contains('singles')) {
            final release = _release(card, ReleaseKind.single);
            if (release != null) singles.add(release);
          } else if (title.contains(_similarTitle)) {
            final artist = _similarArtist(card);
            if (artist != null) similar.add(artist);
          }
        }
      }

      final about = ytAt(shelf, ['musicDescriptionShelfRenderer']);
      if (about is Map) {
        final text = _runsText(about['description']);
        if (text.isNotEmpty) aboutText = text;
        final views = _runsText(about['subheader']);
        if (views.isNotEmpty) totalViews = views;
      }
    }

    final description = _runsText(ytAt(header, ['description']));
    final monthly = _runsText(ytAt(header, ['monthlyListenerCount']));
    final banner = YtImage.widest(ytAt(header, ['thumbnail', 'musicThumbnailRenderer', 'thumbnail', 'thumbnails'])) ??
        YtImage.widest(ytAt(header, ['foregroundThumbnail', 'musicThumbnailRenderer', 'thumbnail', 'thumbnails']));

    return ArtistProfile(
      browseId: browseId,
      name: name,
      bannerUrl: banner,
      monthlyAudience: monthly.isEmpty ? null : monthly,
      totalViews: totalViews,
      description: description.isNotEmpty ? description : (aboutText ?? ''),
      topSongs: songs,
      topSongInfo: info,
      plays: plays,
      allSongsBrowseId: allSongsBrowseId,
      albums: albums,
      singles: singles,
      similar: similar,
      shuffle: _seed(ytAt(header, ['playButton'])),
      radio: _seed(ytAt(header, ['startRadioButton'])),
    );
  }

  static AlbumSummary? _release(dynamic card, ReleaseKind fallback) {
    if (card is! Map) return null;
    final id = _str(ytAt(card, ['navigationEndpoint', 'browseEndpoint', 'browseId']));
    final title = _runsText(card['title']);
    if (id == null || !id.startsWith('MPRE') || title.isEmpty) return null;

    final parts = _parts(card['subtitle']);
    return AlbumSummary(
      browseId: id,
      title: title,
      kind: parts.contains('EP')
          ? ReleaseKind.ep
          : parts.contains('Single')
              ? ReleaseKind.single
              : fallback,
      year: _year(parts),
      thumbnailUrl: _cardThumbnail(card) ?? '',
    );
  }

  // --- Album page ------------------------------------------------------------

  /// An album, single or EP with its tracks. Returns null when the response has
  /// no header with a title. Rows without a video id (unavailable tracks) are
  /// left out.
  static AlbumPage? parseAlbum(Map<String, dynamic> json, {required String browseId}) {
    final twoColumn = ytAt(json, ['contents', 'twoColumnBrowseResultsRenderer']);
    final header = ytAt(twoColumn, [
          'tabs',
          0,
          'tabRenderer',
          'content',
          'sectionListRenderer',
          'contents',
          0,
          'musicResponsiveHeaderRenderer',
        ]) ??
        ytAt(json, ['header', 'musicDetailHeaderRenderer']);
    final title = _runsText(ytAt(header, ['title']));
    if (header == null || title.isEmpty) return null;

    final subtitle = _parts(ytAt(header, ['subtitle']));
    final counts = _parts(ytAt(header, ['secondSubtitle']));

    // The artist is the strapline line; older layouts put it in the subtitle.
    var artistName = _runsText(ytAt(header, ['straplineTextOne']));
    String? artistId;
    final artistRuns = ytAt(header, ['straplineTextOne', 'runs']) ?? ytAt(header, ['subtitle', 'runs']);
    for (final run in artistRuns is List ? artistRuns : const []) {
      final browse = ytAt(run, ['navigationEndpoint', 'browseEndpoint']);
      final id = _str(ytAt(browse, ['browseId']));
      if (id != null && id.startsWith('UC')) {
        artistId = id;
        if (artistName.isEmpty) artistName = _str(ytAt(run, ['text'])) ?? '';
        break;
      }
    }

    final cover = YtImage.widest(ytAt(header, ['thumbnail', 'musicThumbnailRenderer', 'thumbnail', 'thumbnails'])) ??
        YtImage.widest(ytAt(header, ['thumbnail', 'croppedSquareThumbnailRenderer', 'thumbnail', 'thumbnails'])) ??
        '';

    final shelves = ytAt(twoColumn, ['secondaryContents', 'sectionListRenderer', 'contents']) ??
        ytAt(json, _artistShelvesPath);
    final tracks = <SongModel>[];
    final info = <String, TrackInfo>{};
    final plays = <String, String>{};
    String? listId;

    for (final shelf in shelves is List ? shelves : const []) {
      final rows = ytAt(shelf, ['musicShelfRenderer', 'contents']);
      for (final row in rows is List ? rows : const []) {
        final renderer = ytAt(row, ['musicResponsiveListItemRenderer']);
        if (renderer is! Map) continue;
        final titleRun = ytAt(renderer, ['flexColumns', 0, 'musicResponsiveListItemFlexColumnRenderer', 'text', 'runs', 0]);
        final songTitle = _str(ytAt(titleRun, ['text']));
        final id = _str(ytAt(renderer, ['playlistItemData', 'videoId'])) ??
            _str(ytAt(titleRun, ['navigationEndpoint', 'watchEndpoint', 'videoId']));
        if (id == null || songTitle == null || info.containsKey(id)) continue;
        final trackList = _str(ytAt(titleRun, ['navigationEndpoint', 'watchEndpoint', 'playlistId']));
        if (listId == null && trackList != null && trackList.startsWith('OLAK5uy_')) listId = trackList;

        // The artist column is empty when the track's artist is the album's.
        final credited = _artist(ytAt(renderer, ['flexColumns', 1, 'musicResponsiveListItemFlexColumnRenderer', 'text', 'runs']));
        final trackInfo = credited.isEmpty
            ? TrackInfo(
                kind: _kind(titleRun),
                artistId: artistId,
                artistOfficial: artistId != null,
              )
            : _info(renderer).copyWith(durationKnown: true);

        tracks.add(SongModel(
          id: id,
          title: songTitle,
          artist: credited.isEmpty ? artistName : credited,
          album: title,
          thumbnailUrl: cover.isEmpty ? 'https://i.ytimg.com/vi/$id/hqdefault.jpg' : YtImage.square(cover, 544),
          duration: _duration(_runsText(ytAt(renderer, ['fixedColumns', 0, 'musicResponsiveListItemFixedColumnRenderer', 'text']))),
        ));
        info[id] = trackInfo;
        final count = _playCount(renderer, 2);
        if (count != null) plays[id] = count;
      }
      if (tracks.isNotEmpty) break;
    }

    return AlbumPage(
      browseId: browseId,
      playlistId: listId,
      title: title,
      thumbnailUrl: cover,
      typeLabel: subtitle.isEmpty || _year(subtitle.take(1).toList()) != null ? 'Album' : subtitle.first,
      year: _year(subtitle),
      artistName: artistName,
      artistId: artistId,
      tracks: tracks,
      trackInfo: info,
      plays: plays,
      trackCountText: counts.isNotEmpty ? counts[0] : null,
      durationText: counts.length > 1 ? counts[1] : null,
    );
  }

  // --- Shared small helpers --------------------------------------------------

  static String? _str(dynamic v) => v is String && v.trim().isNotEmpty ? v : null;

  static String _runsText(dynamic node) {
    final runs = ytAt(node, ['runs']);
    if (runs is! List) return '';
    return runs.map((r) => r is Map && r['text'] is String ? r['text'] as String : '').join().trim();
  }

  /// The texts of a runs list with the separators and blanks taken out.
  static List<String> _parts(dynamic node) {
    final runs = ytAt(node, ['runs']);
    if (runs is! List) return const [];
    return [
      for (final r in runs)
        if (r is Map && r['text'] is String && (r['text'] as String).trim().isNotEmpty && (r['text'] as String).trim() != _bullet)
          (r['text'] as String).trim(),
    ];
  }

  static int? _year(List<String> parts) {
    for (final p in parts) {
      if (RegExp(r'^\d{4}$').hasMatch(p)) return int.parse(p);
    }
    return null;
  }

  /// "2:54" or "1:02:03" as a duration; zero when unreadable.
  static Duration _duration(String text) {
    final pieces = text.split(':');
    if (pieces.length < 2 || pieces.length > 3) return Duration.zero;
    final nums = pieces.map(int.tryParse).toList();
    if (nums.any((n) => n == null)) return Duration.zero;
    final n = nums.cast<int>();
    return pieces.length == 2
        ? Duration(minutes: n[0], seconds: n[1])
        : Duration(hours: n[0], minutes: n[1], seconds: n[2]);
  }

  static String? _playCount(Map renderer, int column) {
    final text = _runsText(ytAt(renderer, ['flexColumns', column, 'musicResponsiveListItemFlexColumnRenderer', 'text']));
    return text.contains(RegExp(r'\d')) ? text : null;
  }

  static TrackKind _kind(dynamic titleRun) {
    final type = ytAt(titleRun, [
      'navigationEndpoint',
      'watchEndpoint',
      'watchEndpointMusicSupportedConfigs',
      'watchEndpointMusicConfig',
      'musicVideoType',
    ]);
    return TrackInfo.kindFromMusicVideoType(type is String ? type : null);
  }

  static WatchSeed? _seed(dynamic button) {
    final endpoint = ytAt(button, ['buttonRenderer', 'navigationEndpoint', 'watchEndpoint']);
    final videoId = _str(ytAt(endpoint, ['videoId']));
    if (videoId == null) return null;
    return WatchSeed(
      videoId: videoId,
      playlistId: _str(ytAt(endpoint, ['playlistId'])),
      params: _str(ytAt(endpoint, ['params'])),
    );
  }

  /// The cover on a carousel card, as large as the service offers.
  static String? _cardThumbnail(dynamic card) =>
      YtImage.widest(ytAt(card, ['thumbnailRenderer', 'musicThumbnailRenderer', 'thumbnail', 'thumbnails']));

  static SongModel? _song(Map renderer) {
    final titleRun = ytAt(renderer, ['flexColumns', 0, 'musicResponsiveListItemFlexColumnRenderer', 'text', 'runs', 0]);
    final title = ytAt(titleRun, ['text']);
    final id = ytAt(titleRun, ['navigationEndpoint', 'watchEndpoint', 'videoId']) ??
        ytAt(renderer, ['playlistItemData', 'videoId']);
    final artist = _artist(ytAt(renderer, ['flexColumns', 1, 'musicResponsiveListItemFlexColumnRenderer', 'text', 'runs']));

    if (id is! String || id.isEmpty) return null;
    if (title is! String || title.trim().isEmpty) return null;
    if (artist.isEmpty) return null;

    return SongModel(
      id: id,
      title: title.trim(),
      artist: artist,
      thumbnailUrl: _thumbnail(renderer, id),
      duration: Duration.zero,
    );
  }

  static TrackInfo _info(Map renderer) {
    final titleRun = ytAt(renderer, ['flexColumns', 0, 'musicResponsiveListItemFlexColumnRenderer', 'text', 'runs', 0]);
    final type = ytAt(titleRun, [
      'navigationEndpoint',
      'watchEndpoint',
      'watchEndpointMusicSupportedConfigs',
      'watchEndpointMusicConfig',
      'musicVideoType',
    ]);

    String? artistId;
    var official = false;
    final runs = ytAt(renderer, ['flexColumns', 1, 'musicResponsiveListItemFlexColumnRenderer', 'text', 'runs']);
    if (runs is List) {
      for (final run in runs) {
        final text = run is Map ? run['text'] : null;
        if (text is! String) continue;
        final trimmed = text.trim();
        if (trimmed == _bullet) break;
        if (trimmed.isEmpty || trimmed == '&' || trimmed == ',') continue;
        final browse = ytAt(run, ['navigationEndpoint', 'browseEndpoint']);
        if (browse is Map) {
          final id = browse['browseId'];
          if (id is String && id.isNotEmpty) artistId = id;
          official = ytAt(browse, [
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
      durationKnown: false,
    );
  }

  /// Artist names are the runs before any bullet, joined like the radio does.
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

  /// List thumbnails are tiny (60 px); ask for a size that suits a queue row.
  static String _thumbnail(Map renderer, String id) {
    final thumbnails = ytAt(renderer, ['thumbnail', 'musicThumbnailRenderer', 'thumbnail', 'thumbnails']);
    if (thumbnails is List && thumbnails.isNotEmpty) {
      final url = ytAt(thumbnails.last, ['url']);
      if (url is String && url.isNotEmpty) {
        return url.replaceFirst(RegExp(r'=w\d+-h\d+'), '=w226-h226');
      }
    }
    return 'https://i.ytimg.com/vi/$id/hqdefault.jpg';
  }
}
