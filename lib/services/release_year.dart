import 'music_service.dart';

/// The year a song came out, for the Song info sheet.
///
/// Official tracks carry a line such as "Released on: 2019-05-03" in their
/// description; that is the real release. Without it the upload date is the
/// best there is.
abstract final class ReleaseYear {
  static final RegExp _released = RegExp(
    r'Released on:\s*(\d{4})',
    caseSensitive: false,
  );

  /// The year from [description], or from [uploaded] when it has none.
  static int? from({String? description, DateTime? uploaded}) {
    final match = _released.firstMatch(description ?? '');
    final year = match == null ? null : int.tryParse(match.group(1)!);
    if (year != null && year > 1800) return year;
    return uploaded?.year;
  }

  static final Map<String, int?> _known = {};

  /// Looks the year up online, once per song. Null when it cannot be found
  /// (offline, or the song is gone).
  static Future<int?> lookUp(String songId) async {
    if (_known.containsKey(songId)) return _known[songId];
    try {
      final video = await MusicService().videoDetails(songId);
      final year = from(
        description: video.description,
        uploaded: video.publishDate ?? video.uploadDate,
      );
      _known[songId] = year;
      return year;
    } catch (_) {
      return null;
    }
  }
}
