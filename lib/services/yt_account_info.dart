/// Who is signed in, as YouTube Music itself says it: the name on the account,
/// its channel handle and its picture. Kept on the phone so Settings and Profile
/// can say "Signed in as ..." at once, before anything is asked again.
class YtAccountInfo {
  const YtAccountInfo({required this.name, this.handle, this.photoUrl});

  final String name;

  /// "@handle", when the account has one.
  final String? handle;
  final String? photoUrl;

  /// Reads the answer of YouTube Music's account menu. The menu is a deep tree
  /// whose shape changes, so this looks for the header that holds the active
  /// account wherever it is, instead of following a fixed path. Null when the
  /// answer has no account in it (signed out, or the layout changed).
  static YtAccountInfo? fromAccountMenu(Object? json) {
    final header = _find(json, 'activeAccountHeaderRenderer');
    if (header is! Map) return null;
    final name = _text(header['accountName']);
    if (name == null) return null;
    return YtAccountInfo(
      name: name,
      handle: _text(header['channelHandle']),
      photoUrl: _lastThumbnail(header['accountPhoto']),
    );
  }

  Map<String, String> toJson() => {
    'name': name,
    'handle': ?handle,
    'photo': ?photoUrl,
  };

  static YtAccountInfo? fromJson(Map<String, Object?> json) {
    final name = json['name'];
    if (name is! String || name.isEmpty) return null;
    final handle = json['handle'];
    final photo = json['photo'];
    return YtAccountInfo(
      name: name,
      handle: handle is String && handle.isNotEmpty ? handle : null,
      photoUrl: photo is String && photo.isNotEmpty ? photo : null,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is YtAccountInfo &&
      other.name == name &&
      other.handle == handle &&
      other.photoUrl == photoUrl;

  @override
  int get hashCode => Object.hash(name, handle, photoUrl);

  static Object? _find(Object? node, String key) {
    if (node is Map) {
      if (node.containsKey(key)) return node[key];
      for (final value in node.values) {
        final found = _find(value, key);
        if (found != null) return found;
      }
    } else if (node is List) {
      for (final item in node) {
        final found = _find(item, key);
        if (found != null) return found;
      }
    }
    return null;
  }

  /// Text in either of YouTube's shapes: `{simpleText: ..}` or `{runs: [..]}`.
  static String? _text(Object? node) {
    if (node is! Map) return null;
    final simple = node['simpleText'];
    if (simple is String && simple.trim().isNotEmpty) return simple.trim();
    final runs = node['runs'];
    if (runs is List) {
      final joined = runs
          .whereType<Map>()
          .map((r) => r['text'])
          .whereType<String>()
          .join()
          .trim();
      if (joined.isNotEmpty) return joined;
    }
    return null;
  }

  static String? _lastThumbnail(Object? node) {
    final thumbs = node is Map ? node['thumbnails'] : null;
    if (thumbs is! List || thumbs.isEmpty) return null;
    final last = thumbs.last;
    final url = last is Map ? last['url'] : null;
    if (url is! String || url.isEmpty) return null;
    return url.startsWith('//') ? 'https:$url' : url;
  }
}
