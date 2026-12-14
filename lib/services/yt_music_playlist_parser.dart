import '../models/playlist_page.dart';
import '../models/album_metadata.dart';
import '../models/song_model.dart';
import 'yt_image.dart';
import 'yt_json.dart';

/// Turns a playlist page response (and the continuations of a long one) into a
/// [PlaylistPage]. Lenient: unknown shapes give fewer tracks, never an exception.
class YtMusicPlaylistParser {
  const YtMusicPlaylistParser._();

  static const _bullet = ' • ';
  static final _time = RegExp(r'^\d+(:\d{2}){1,2}$');

  /// The page for [json], or null when it holds no playlist header.
  static PlaylistPage? parse(Map<String, dynamic> json, {required String playlistId}) {
    final header = _first(json, 'musicResponsiveHeaderRenderer') ?? _first(json, 'musicDetailHeaderRenderer');
    final title = header == null ? '' : _text(ytAt(header, ['title']));
    if (title.isEmpty) return null;

    final shelf = _first(json, 'musicPlaylistShelfRenderer');
    final contents = shelf == null ? const [] : (shelf['contents'] is List ? shelf['contents'] as List : const []);

    final thumbnails = ytAt(header, ['thumbnail', 'musicThumbnailRenderer', 'thumbnail', 'thumbnails']);
    final cover = YtImage.widest(thumbnails);
    final subtitleParts = _segments(ytAt(header, ['subtitle', 'runs']));
    final stats = _segments(ytAt(header, ['secondSubtitle', 'runs'])).join(' · ');
    final description = _text(ytAt(header, ['description', 'musicDescriptionShelfRenderer', 'description']));
    final owner = _text(ytAt(header, ['straplineTextOne'])).isNotEmpty
        ? _text(ytAt(header, ['straplineTextOne']))
        : subtitleParts.skip(1).join(' · ');

    return PlaylistPage(
      playlistId: playlistId,
      title: title,
      owner: owner,
      thumbnailUrl: cover,
      description: description,
      stats: stats,
      tracks: tracksOf(contents),
      continuation: _continuationToken(contents),
    );
  }

  /// The tracks and the next token from the answer to a continuation request.
  static ({List<SongModel> tracks, String? continuation}) parseContinuation(Map<String, dynamic> json) {
    final actions = ytAt(json, ['onResponseReceivedActions']);
    if (actions is List) {
      for (final a in actions) {
        final items = ytAt(a, ['appendContinuationItemsAction', 'continuationItems']);
        if (items is List) return (tracks: tracksOf(items), continuation: _continuationToken(items));
      }
    }
    // The older shape: a continuation of the shelf itself.
    final items = ytAt(json, ['continuationContents', 'musicPlaylistShelfContinuation', 'contents']);
    if (items is List) return (tracks: tracksOf(items), continuation: _continuationToken(items));
    return (tracks: const <SongModel>[], continuation: null);
  }

  /// The playable songs among shelf [contents].
  static List<SongModel> tracksOf(List contents) {
    final out = <SongModel>[];
    final seen = <String>{};
    for (final c in contents) {
      final item = ytAt(c, ['musicResponsiveListItemRenderer']);
      if (item is! Map) continue;
      final song = _song(item);
      if (song != null && seen.add(song.id)) out.add(song);
    }
    return out;
  }

  static SongModel? _song(Map item) {
    final id = ytAt(item, ['playlistItemData', 'videoId']);
    if (id is! String || id.isEmpty) return null;
    final columns = ytAt(item, ['flexColumns']);
    if (columns is! List || columns.isEmpty) return null;
    String col(int i) => _text(ytAt(columns, [i, 'musicResponsiveListItemFlexColumnRenderer', 'text']));
    final title = col(0);
    if (title.isEmpty) return null;

    final time = _text(ytAt(item, ['fixedColumns', 0, 'musicResponsiveListItemFixedColumnRenderer', 'text']));
    final thumb = YtImage.widest(ytAt(item, ['thumbnail', 'musicThumbnailRenderer', 'thumbnail', 'thumbnails']));
    final artist = columns.length > 1 ? col(1) : '';
    final rawAlbum = columns.length > 2 ? col(2) : '';
    final album =
        AlbumMetadata.cleanTitle(rawAlbum) ??
        AlbumMetadata.extractFromRuns(
          ytAt(columns, [
            1,
            'musicResponsiveListItemFlexColumnRenderer',
            'text',
            'runs',
          ]),
        ) ??
        '';
    return SongModel(
      id: id,
      title: title,
      artist: artist.isEmpty ? 'Unknown artist' : artist,
      album: album,
      thumbnailUrl: thumb ?? 'https://i.ytimg.com/vi/$id/hqdefault.jpg',
      duration: _time.hasMatch(time) ? _parseTime(time) : Duration.zero,
    );
  }

  static String? _continuationToken(List contents) {
    for (final c in contents) {
      final token = ytAt(c, ['continuationItemRenderer', 'continuationEndpoint', 'continuationCommand', 'token']);
      if (token is String && token.isNotEmpty) return token;
    }
    return null;
  }

  static Duration _parseTime(String text) {
    final n = text.split(':').map(int.parse).toList();
    return switch (n.length) {
      2 => Duration(minutes: n[0], seconds: n[1]),
      3 => Duration(hours: n[0], minutes: n[1], seconds: n[2]),
      _ => Duration.zero,
    };
  }

  static String _text(dynamic node) {
    final runs = ytAt(node, ['runs']);
    if (runs is! List) return '';
    return runs.map((r) => r is Map && r['text'] is String ? r['text'] as String : '').join().trim();
  }

  static List<String> _segments(dynamic runs) {
    if (runs is! List) return const [];
    final out = <String>[];
    final cur = StringBuffer();
    for (final r in runs) {
      final t = r is Map && r['text'] is String ? r['text'] as String : '';
      if (t == _bullet) {
        out.add(cur.toString().trim());
        cur.clear();
      } else {
        cur.write(t);
      }
    }
    out.add(cur.toString().trim());
    return [for (final s in out) if (s.isNotEmpty) s];
  }

  static Map? _first(dynamic node, String key) {
    Map? found;
    void walk(dynamic n) {
      if (found != null) return;
      if (n is Map) {
        final hit = n[key];
        if (hit is Map) {
          found = hit;
          return;
        }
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
    return found;
  }
}
