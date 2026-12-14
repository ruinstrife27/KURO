/// Helpers for the image URLs YouTube Music returns. The image host resizes and
/// crops on request: the size lives in the URL as `=w<width>-h<height>`.
class YtImage {
  const YtImage._();

  static final _size = RegExp(r'=w\d+-h\d+');

  /// [url] asking for a [size] by [size] square (cropped from the centre when
  /// the original is not square). URLs without a size marker are returned as is.
  static String square(String url, int size) =>
      url.replaceFirst(_size, '=w$size-h$size');

  static final _wh = RegExp(r'=w(\d+)-h(\d+)');
  static final _side = RegExp(r'=s(\d+)(?=-|$)');

  /// The largest picture that is asked for, in pixels across.
  static const maxPixels = 1536;

  static bool _resizable(String url) =>
      url.contains('googleusercontent.com') || url.contains('ggpht.com');

  /// [url] asking for a picture [pixels] across, when it is smaller than that.
  ///
  /// The lists YouTube Music returns carry 60 to 226 px pictures, which look soft
  /// once they are drawn large. The image host makes any size on request, so this
  /// asks for what is going to be drawn. The shape is kept (a wide banner stays
  /// wide), a picture already big enough is left alone, and an address that has no
  /// size in it (a video thumbnail) comes back as it was.
  static String atWidth(String url, int pixels) {
    if (!_resizable(url)) return url;
    final wanted = pixels.clamp(1, maxPixels);
    final box = _wh.firstMatch(url);
    if (box != null) {
      final w = int.parse(box.group(1)!);
      final h = int.parse(box.group(2)!);
      if (w <= 0 || w >= wanted) return url;
      final scaledH = (h * wanted / w).round().clamp(1, maxPixels * 4);
      return url.replaceRange(box.start, box.end, '=w$wanted-h$scaledH');
    }
    final side = _side.firstMatch(url);
    if (side != null) {
      final s = int.parse(side.group(1)!);
      if (s <= 0 || s >= wanted) return url;
      return url.replaceRange(side.start, side.end, '=s$wanted');
    }
    return url;
  }

  /// What makes two addresses the same picture: the address without the size
  /// and crop settings that follow `=` on the image host. A small cover from a
  /// list and the large one of the player are the same picture.
  static String identity(String url) {
    if (!_resizable(url)) return url;
    final i = url.indexOf('=');
    return i < 0 ? url : url.substring(0, i);
  }

  /// The URL of the widest image in a `thumbnails` list, or null when empty.
  static String? widest(dynamic thumbnails) {
    if (thumbnails is! List) return null;
    String? best;
    var bestWidth = -1;
    for (final t in thumbnails) {
      if (t is! Map) continue;
      final url = t['url'];
      if (url is! String || url.isEmpty) continue;
      final width = t['width'] is int ? t['width'] as int : 0;
      if (width >= bestWidth) {
        best = url;
        bestWidth = width;
      }
    }
    return best;
  }
}
