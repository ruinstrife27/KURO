import '../models/song_model.dart';

/// Quick picks: six songs the listener goes back to, at the top of Home.
///
/// Pure. Most-played songs and recent ones take turns, so it is neither only
/// old favourites nor only the last few plays (Keep listening shows those).
abstract final class QuickPicksRules {
  /// Two across, three down.
  static const int count = 6;

  /// With fewer than this the section is left out (a new install).
  static const int minimum = 4;

  /// [mostPlayed] and [recent] are each best first. [leaveOut] is the song
  /// the resume card already shows. Offline, [downloaded] holds the songs on
  /// the phone: only those may be picked, and [fill] (downloads, newest first)
  /// tops the six up.
  static List<SongModel> pick({
    required List<SongModel> mostPlayed,
    required List<SongModel> recent,
    String? leaveOut,
    Set<String>? downloaded,
    List<SongModel> fill = const [],
  }) {
    final seen = <String>{?leaveOut};
    final out = <SongModel>[];
    bool take(SongModel s) {
      if (out.length >= count) return false;
      if (s.id.isEmpty) return true;
      if (downloaded != null && !downloaded.contains(s.id)) return true;
      if (seen.add(s.id)) out.add(s);
      return true;
    }

    final longest = mostPlayed.length > recent.length
        ? mostPlayed.length
        : recent.length;
    for (var i = 0; i < longest && out.length < count; i++) {
      if (i < mostPlayed.length) take(mostPlayed[i]);
      if (i < recent.length) take(recent[i]);
    }
    if (downloaded != null) {
      for (final s in fill) {
        if (!take(s)) break;
      }
    }
    return out.length < minimum ? const [] : out;
  }
}
