/// A playlist in the signed-in listener's YouTube Music library: enough to list
/// it and to ask for its songs.
class LibraryPlaylistRef {
  const LibraryPlaylistRef({
    required this.id,
    required this.title,
    this.thumbnailUrl,
    this.subtitle = '',
  });

  /// The playlist id, without the `VL` that browsing adds.
  final String id;
  final String title;
  final String? thumbnailUrl;

  /// "Playlist • 24 songs", as the page words it.
  final String subtitle;
}

/// Reads the page of saved playlists. The page's layout changes often, so this
/// collects every playlist card it can find wherever it is, in order, and
/// ignores everything else.
class YtMusicLibraryParser {
  const YtMusicLibraryParser._();

  /// Most playlists kept.
  static const maxPlaylists = 100;

  /// Pages that are not playlists a listener made or saved: the liked songs
  /// (imported on their own) and saved podcast episodes.
  static const _skip = {'LM', 'SE'};

  static List<LibraryPlaylistRef> playlists(Object? json) {
    final out = <LibraryPlaylistRef>[];
    final seen = <String>{};
    void visit(Object? node) {
      if (out.length >= maxPlaylists) return;
      if (node is Map) {
        final card = node['musicTwoRowItemRenderer'];
        if (card is Map) {
          final ref = _fromCard(card);
          if (ref != null && seen.add(ref.id)) out.add(ref);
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
    return out;
  }

  static LibraryPlaylistRef? _fromCard(Map card) {
    final browseId = _at(card, [
      'navigationEndpoint',
      'browseEndpoint',
      'browseId',
    ]);
    if (browseId is! String || !browseId.startsWith('VL')) return null;
    final id = browseId.substring(2);
    if (id.isEmpty || _skip.contains(id)) return null;
    final title = _runsText(_at(card, ['title']));
    if (title.isEmpty) return null;
    final thumbs = _at(card, [
      'thumbnailRenderer',
      'musicThumbnailRenderer',
      'thumbnail',
      'thumbnails',
    ]);
    String? thumb;
    if (thumbs is List && thumbs.isNotEmpty) {
      final last = thumbs.last;
      final url = last is Map ? last['url'] : null;
      if (url is String && url.isNotEmpty) {
        thumb = url.startsWith('//') ? 'https:$url' : url;
      }
    }
    return LibraryPlaylistRef(
      id: id,
      title: title,
      thumbnailUrl: thumb,
      subtitle: _runsText(_at(card, ['subtitle'])),
    );
  }

  static String _runsText(Object? node) {
    final runs = node is Map ? node['runs'] : null;
    if (runs is! List) return '';
    return runs
        .whereType<Map>()
        .map((r) => r['text'])
        .whereType<String>()
        .join()
        .trim();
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
}
