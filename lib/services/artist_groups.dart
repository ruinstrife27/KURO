import '../models/artist_suggestion.dart';

/// One titled set of suggested artists on the "Artists you might like" page.
class ArtistGroup {
  const ArtistGroup({
    required this.id,
    required this.title,
    required this.items,
    this.seedName,
  });

  /// Steady across rebuilds, for keys.
  final String id;
  final String title;
  final List<ArtistSuggestion> items;

  /// The artist the listener plays that this group came from, when it did.
  final String? seedName;
}

/// How the page lays the suggestions out. Pure: it only sorts them into groups.
///
/// The first suggestion (the best score) is the hero card. The rest go into
/// groups: "Because you listen to X" for each artist that brought two or more,
/// then the others together, then the artists found by "Find more artists"
/// (similar to a suggestion), then one group for each genre.
class ArtistGroups {
  const ArtistGroups._();

  /// A "Because you listen to X" group needs at least this many artists; a
  /// lone one joins the group of the others instead of standing alone.
  static const minGroup = 2;

  /// The suggestion shown large at the top.
  static ArtistSuggestion? hero(List<ArtistSuggestion> all) =>
      all.isEmpty ? null : all.first;

  /// The groups for [all], not counting the [hero].
  static List<ArtistGroup> build(List<ArtistSuggestion> all) {
    if (all.length <= 1) return const [];
    final position = {for (var i = 0; i < all.length; i++) all[i].browseId: i};
    final listened = <String, List<ArtistSuggestion>>{};
    final unreasoned = <ArtistSuggestion>[];
    final related = <ArtistSuggestion>[];
    final byTopic = <String, List<ArtistSuggestion>>{};

    for (final s in all.skip(1)) {
      final topic = s.topic;
      if (topic != null) {
        byTopic.putIfAbsent(topic, () => []).add(s);
      } else if (s.related) {
        related.add(s);
      } else if (s.becauseOf.isEmpty) {
        unreasoned.add(s);
      } else {
        listened.putIfAbsent(s.becauseOf, () => []).add(s);
      }
    }

    final groups = <ArtistGroup>[];
    final others = [...unreasoned];
    listened.forEach((seed, items) {
      if (items.length >= minGroup) {
        groups.add(
          ArtistGroup(
            id: 'because:$seed',
            title: 'Because you listen to $seed',
            items: items,
            seedName: seed,
          ),
        );
      } else {
        others.addAll(items);
      }
    });
    if (others.isNotEmpty) {
      others.sort(
        (a, b) =>
            (position[a.browseId] ?? 0).compareTo(position[b.browseId] ?? 0),
      );
      groups.add(
        ArtistGroup(
          id: 'more',
          title: groups.isEmpty ? 'Artists for you' : 'More for you',
          items: others,
        ),
      );
    }
    if (related.isNotEmpty) {
      groups.add(
        ArtistGroup(id: 'related', title: 'More to explore', items: related),
      );
    }
    byTopic.forEach((topic, items) {
      groups.add(
        ArtistGroup(
          id: 'topic:$topic',
          title: 'Popular in $topic',
          items: items,
        ),
      );
    });
    return groups;
  }
}
