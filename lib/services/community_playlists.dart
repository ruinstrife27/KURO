import '../models/search_results.dart';

/// Decides what the Home row of community playlists searches for and keeps.
/// Pure: no requests, no clock of its own.
///
/// Community playlists are lists other people made and shared. The service lists
/// them in a search, so the row is a handful of searches built from the
/// listener's taste, merged into one row.
class CommunityPlaylistRules {
  const CommunityPlaylistRules._();

  /// Most searches made at once.
  static const maxQueries = 4;

  /// Most artist searches among them; genres fill the rest.
  static const maxArtistQueries = 2;

  /// Most playlists taken from one search, so one search cannot fill the row.
  static const perQueryLimit = 8;

  /// Most playlists on the Home row.
  static const homeLimit = 12;

  /// Most playlists kept for the "See all" page.
  static const pageLimit = 30;

  /// How long a fetched row is reused.
  static const cacheTtl = Duration(hours: 6);

  /// The searches for [genres] (names the listener picked) and [artists]
  /// (strongest first). Up to [maxArtistQueries] are for artists; genres fill
  /// the rest and turn with the calendar day, so the row is not the same every
  /// morning. Empty when there is no taste to search from.
  static List<String> queries({
    required List<String> genres,
    required List<String> artists,
    required DateTime now,
  }) {
    final found = <String>[];
    final seen = <String>{};
    void add(String text) {
      if (found.length < maxQueries && seen.add(text.toLowerCase())) {
        found.add(text);
      }
    }

    for (final artist in artists) {
      final name = artist.trim();
      if (name.isEmpty) continue;
      if (found.length >= maxArtistQueries) break;
      add('$name playlist');
    }

    final cleaned = [
      for (final genre in genres)
        if (genre.trim().isNotEmpty) genre.trim(),
    ];
    if (cleaned.isNotEmpty) {
      final day = DateTime(
        now.year,
        now.month,
        now.day,
      ).difference(DateTime(2020)).inDays;
      for (var i = 0; i < cleaned.length; i++) {
        add('${cleaned[(day + i) % cleaned.length]} playlist');
      }
    }
    return found;
  }

  /// One text that stands for [queries], to tell whether a saved row was made
  /// for the same taste.
  static String signature(List<String> queries) =>
      queries.join('|').toLowerCase();

  /// Merges the answers of the searches into one row: one from each in turn, so
  /// every search is heard, with unusable and repeated playlists left out.
  static List<PlaylistHit> merge(
    List<List<PlaylistHit>> answers, {
    int limit = homeLimit,
  }) {
    final lists = [
      for (final answer in answers)
        [
          for (final hit in answer)
            if (_usable(hit)) hit,
        ].take(perQueryLimit).toList(),
    ];
    final ids = <String>{};
    final titles = <String>{};
    final merged = <PlaylistHit>[];
    for (var round = 0; merged.length < limit; round++) {
      var any = false;
      for (final list in lists) {
        if (round >= list.length) continue;
        any = true;
        final hit = list[round];
        if (merged.length < limit &&
            ids.add(hit.playlistId) &&
            titles.add(hit.title.trim().toLowerCase())) {
          merged.add(hit);
        }
      }
      if (!any) break;
    }
    return merged;
  }

  static bool _usable(PlaylistHit hit) =>
      hit.playlistId.isNotEmpty && hit.title.trim().length >= 2;
}
