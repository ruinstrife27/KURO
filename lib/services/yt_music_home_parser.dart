import '../models/album_metadata.dart';
import '../models/song_model.dart';

/// One row of the home page YouTube Music builds for the signed-in listener:
/// its own title ("Quick picks", "Listen again"...) and the songs in it.
class AccountShelf {
  const AccountShelf({required this.title, required this.songs});

  final String title;
  final List<SongModel> songs;
}

/// Reads the songs out of YouTube Music's home page for a signed-in listener.
/// The page is a stack of shelves whose layout changes often, so this does not
/// follow a fixed path: it collects every playable song card it can find, in
/// the order they appear, and ignores the rest.
class YtMusicHomeParser {
  const YtMusicHomeParser._();

  /// Most songs kept.
  static const maxSongs = 24;

  static List<SongModel> songs(Object? json) {
    final found = <SongModel>[];
    final seen = <String>{};
    void visit(Object? node) {
      if (found.length >= maxSongs) return;
      if (node is Map) {
        final list = node['musicResponsiveListItemRenderer'];
        final card = node['musicTwoRowItemRenderer'];
        final song = list is Map
            ? _fromList(list)
            : (card is Map ? _fromCard(card) : null);
        if (song != null && seen.add(song.id)) found.add(song);
        for (final value in node.values) {
          visit(value);
        }
      } else if (node is List) {
        for (final item in node) {
          visit(item);
        }
      }
    }

    visit(json);
    return found;
  }

  /// Most rows kept, and most songs in one row.
  static const maxShelves = 8;

  /// Rows YouTube Music adds that KURO does not show ("Listen together" is
  /// about sharing a session, not music for the listener).
  static bool isHidden(String? title) {
    final t = (title ?? '').toLowerCase();
    return t.contains('listen together');
  }
  static const maxPerShelf = 20;

  /// The home page as its rows, in order. A song that already appeared in an
  /// earlier row is not repeated, and a row with no song in it is left out.
  /// When the page has no recognisable rows but still has songs, they come
  /// back as one row called [fallbackTitle].
  static List<AccountShelf> shelves(
    Object? json, {
    String fallbackTitle = 'From your YouTube Music',
  }) {
    final out = <AccountShelf>[];
    final seen = <String>{};

    List<SongModel> songsIn(Object? contents) {
      final songs = <SongModel>[];
      if (contents is! List) return songs;
      for (final item in contents) {
        if (item is! Map) continue;
        final list = item['musicResponsiveListItemRenderer'];
        final card = item['musicTwoRowItemRenderer'];
        final song = list is Map
            ? _fromList(list)
            : (card is Map ? _fromCard(card) : null);
        if (song != null && seen.add(song.id)) {
          songs.add(song);
        }
        if (songs.length >= maxPerShelf) {
          break;
        }
      }
      return songs;
    }

    void visit(Object? node) {
      if (out.length >= maxShelves) return;
      if (node is Map) {
        final carousel = node['musicCarouselShelfRenderer'];
        final list = node['musicShelfRenderer'];
        final shelf = carousel is Map ? carousel : (list is Map ? list : null);
        if (shelf != null) {
          final title =
              _str(
                _at(shelf, [
                  'header',
                  'musicCarouselShelfBasicHeaderRenderer',
                  'title',
                  'runs',
                  0,
                  'text',
                ]),
              ) ??
              _str(_at(shelf, ['title', 'runs', 0, 'text']));
          if (isHidden(title)) return;
          final songs = songsIn(shelf['contents']);
          if (songs.isNotEmpty) {
            out.add(AccountShelf(title: title ?? fallbackTitle, songs: songs));
          }
          return;
        }
        for (final value in node.values) {
          visit(value);
        }
      } else if (node is List) {
        for (final item in node) {
          visit(item);
        }
      }
    }

    visit(json);
    if (out.isEmpty) {
      final all = songs(json);
      if (all.isNotEmpty) {
        out.add(AccountShelf(title: fallbackTitle, songs: all));
      }
    }
    return out;
  }

  static SongModel? _fromList(Map renderer) {
    final columns = renderer['flexColumns'];
    if (columns is! List || columns.length < 2) return null;
    final titleRuns = _runs(
      _at(columns[0], ['musicResponsiveListItemFlexColumnRenderer', 'text']),
    );
    final subtitleRuns = _runs(
      _at(columns[1], ['musicResponsiveListItemFlexColumnRenderer', 'text']),
    );
    final id =
        _str(
          _at(titleRuns.firstOrNull, [
            'navigationEndpoint',
            'watchEndpoint',
            'videoId',
          ]),
        ) ??
        _str(_at(renderer, ['playlistItemData', 'videoId']));
    return _make(
      id,
      _str(titleRuns.firstOrNull?['text']),
      subtitleRuns,
      _thumb(
        _at(renderer, [
          'thumbnail',
          'musicThumbnailRenderer',
          'thumbnail',
          'thumbnails',
        ]),
      ),
    );
  }

  static SongModel? _fromCard(Map renderer) {
    final id = _str(
      _at(renderer, ['navigationEndpoint', 'watchEndpoint', 'videoId']),
    );
    return _make(
      id,
      _str(_at(renderer, ['title', 'runs', 0, 'text'])),
      _runs(_at(renderer, ['subtitle'])),
      _thumb(
        _at(renderer, [
          'thumbnailRenderer',
          'musicThumbnailRenderer',
          'thumbnail',
          'thumbnails',
        ]),
      ),
    );
  }

  static SongModel? _make(
    String? id,
    String? title,
    List<Map> subtitle,
    String? thumb,
  ) {
    if (id == null || title == null) return null;
    // "Song • Artist • Album": the artists are what follows the kind of item
    // (when there is one), up to the next bullet.
    final parts = <String>[];
    var current = <String>[];
    for (final run in subtitle) {
      final text = _str(run['text']);
      if (text == null) continue;
      if (text == '•') {
        parts.add(current.join(''));
        current = [];
      } else {
        current.add(text);
      }
    }
    parts.add(current.join(''));
    const kinds = {'Song', 'Video', 'Single', 'Album', 'EP', 'Playlist'};
    final named = parts.where((p) => p.trim().isNotEmpty).toList();
    final artist = named.isEmpty
        ? ''
        : (kinds.contains(named.first) && named.length > 1
              ? named[1]
              : named.first);
    if (artist.isEmpty) return null;
    final isVideo = named.isNotEmpty && named.first.toLowerCase() == 'video';
    final album = AlbumMetadata.extractFromRuns(
      subtitle,
      allowLeadingKind: true,
      isVideo: isVideo,
    );
    return SongModel(
      id: id,
      title: title,
      artist: artist,
      album: album ?? 'Single',
      thumbnailUrl: thumb ?? 'https://i.ytimg.com/vi/$id/hqdefault.jpg',
      duration: Duration.zero,
    );
  }

  static List<Map> _runs(Object? node) {
    final runs = node is Map ? node['runs'] : null;
    return runs is List
        ? [
            for (final r in runs)
              if (r is Map) r,
          ]
        : const [];
  }

  static String? _thumb(Object? thumbs) {
    if (thumbs is! List || thumbs.isEmpty) return null;
    return _str(_at(thumbs.last, ['url']));
  }

  static Object? _at(Object? node, List<Object> path) {
    var current = node;
    for (final key in path) {
      if (current is Map && key is String) {
        current = current[key];
      } else if (current is List && key is int) {
        current = key < current.length ? current[key] : null;
      } else {
        return null;
      }
    }
    return current;
  }

  static String? _str(Object? v) =>
      v is String && v.trim().isNotEmpty ? v.trim() : null;
}
