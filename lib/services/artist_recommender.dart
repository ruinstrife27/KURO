import '../models/artist_profile.dart';
import '../models/artist_suggestion.dart';
import '../models/blocked_content.dart';
import '../models/followed_artist.dart';
import '../models/song_model.dart';
import 'artist_key.dart';
import 'artist_recommend_weights.dart';
import 'taste_profile.dart';

/// One of the listener's own artists, used to ask for similar ones.
class ListenedArtist {
  const ListenedArtist({
    required this.key,
    required this.name,
    required this.songId,
    required this.weight,
    this.browseId,
  });

  /// [primaryArtistKey] of the artist.
  final String key;
  final String name;

  /// A song by this artist, used to find the artist's page. Empty for a
  /// followed artist with no songs in the library; [browseId] is set then.
  final String songId;

  /// The artist's page id, known when the listener follows the artist.
  final String? browseId;

  /// The listener's affinity for the artist, 0..1.
  final double weight;
}

/// Picks the listener's seed artists and ranks the artists similar to them.
/// Pure: no network, no storage, no clock.
class ArtistRecommender {
  const ArtistRecommender._();

  /// The listener's seed artists, strongest first. [favorites] and [history]
  /// supply a song id and display name for each artist; [history] is newest
  /// first. Artists below [ArtistRecommendWeights.minSeedAffinity] or skipped
  /// too often are left out.
  ///
  /// The seats are shared: [ArtistRecommendWeights.recentSeedCount] go to the
  /// artists played last, the others to the strongest overall. The strongest
  /// one always has a seat; the rest of those are drawn from a wider pool
  /// starting at [rotation] (the day number), so they change from day to day.
  static List<ListenedArtist> pickSeeds({
    required Iterable<SongModel> favorites,
    required Iterable<SongModel> history,
    required TasteProfile taste,
    Iterable<FollowedArtist> followed = const [],
    ArtistRecommendWeights weights = const ArtistRecommendWeights(),
    int rotation = 0,
    BlocklistSnapshot? blocklist,
  }) {
    final firstSong = <String, SongModel>{};
    for (final song in [...history, ...favorites]) {
      if (blocklist != null && blocklist.isSongBlocked(song)) continue;
      final key = primaryArtistKey(song.artist);
      if (key.isEmpty) continue;
      if (blocklist != null && blocklist.isArtistKeyBlocked(key)) continue;
      firstSong.putIfAbsent(key, () => song);
    }
    final followedByKey = <String, FollowedArtist>{};
    for (final artist in followed) {
      if (blocklist != null &&
          blocklist.isArtistBlocked(
            name: artist.name,
            browseId: artist.browseId,
          )) {
        continue;
      }
      final key = primaryArtistKey(artist.name);
      if (key.isEmpty) continue;
      followedByKey.putIfAbsent(key, () => artist);
    }

    final order = [...firstSong.keys, ...followedByKey.keys.where((k) => !firstSong.containsKey(k))];
    bool eligible(String key) =>
        !(blocklist?.isArtistKeyBlocked(key) ?? false) &&
        (taste.artistAffinity[key] ?? 0) >= weights.minSeedAffinity &&
        (taste.artistSkips[key] ?? 0) < weights.maxCountedSkips;
    int byStrength(String a, String b) {
      final byAffinity = (taste.artistAffinity[b] ?? 0).compareTo(taste.artistAffinity[a] ?? 0);
      return byAffinity != 0 ? byAffinity : order.indexOf(a).compareTo(order.indexOf(b));
    }

    // The artists played last, newest first.
    final recent = <String>[];
    for (final song in history) {
      if (recent.length >= weights.recentSeedCount) break;
      if (blocklist != null && blocklist.isSongBlocked(song)) continue;
      final key = primaryArtistKey(song.artist);
      if (key.isEmpty || recent.contains(key) || !eligible(key)) continue;
      recent.add(key);
    }

    // The strongest of the others: the first always, the rest from a pool
    // that is read from a different place each day.
    final strongest = [
      for (final key in order)
        if (eligible(key) && !recent.contains(key)) key,
    ]..sort(byStrength);
    final seats = weights.seedCount - recent.length;
    final pool = strongest.take(seats * weights.rotationPool).toList();
    final core = <String>[];
    if (pool.length <= seats || seats <= 1) {
      core.addAll(pool.take(seats));
    } else {
      core.add(pool.first);
      final others = pool.sublist(1);
      final start = rotation.abs() % others.length;
      for (var i = 0; i < seats - 1; i++) {
        core.add(others[(start + i) % others.length]);
      }
    }

    final candidates = [...recent, ...core]..sort(byStrength);

    return [
      for (final key in candidates)
        ListenedArtist(
          key: key,
          name: firstSong[key]?.artist.split(',').first.trim() ?? followedByKey[key]!.name,
          songId: firstSong[key]?.id ?? '',
          weight: taste.artistAffinity[key]!,
          browseId: followedByKey[key]?.browseId,
        ),
    ];
  }

  /// True when [pageName] (an artist page's title) is plausibly the artist
  /// whose [primaryArtistKey] is [seedKey]: equal ignoring case,
  /// punctuation and spacing, or one contained in the other ("The Weeknd" and
  /// "Weeknd"). A song uploaded by a fan channel names the channel as its
  /// artist, so its page does not match and the seed is not used.
  static bool samePerson(String seedKey, String pageName) {
    final a = _squash(seedKey), b = _squash(pageName);
    if (a.isEmpty || b.isEmpty) return false;
    return a == b || a.contains(b) || b.contains(a);
  }

  static String _squash(String text) => text.toLowerCase().replaceAll(RegExp(r'[^\p{L}\p{N}]', unicode: true), '');

  /// Identifies a set of seeds, so a saved list can tell the taste changed.
  static String signature(Iterable<ListenedArtist> seeds) => (seeds.map((s) => s.key).toList()..sort()).join('|');

  /// Ranks the artists in [similarBySeed] (similar artists by seed key, in the
  /// order the service lists them). Candidates the listener already knows,
  /// the seeds themselves and anything scoring zero or less are left out.
  static List<ArtistSuggestion> rank({
    required List<ListenedArtist> seeds,
    required Map<String, List<SimilarArtist>> similarBySeed,
    required TasteProfile taste,
    ArtistRecommendWeights weights = const ArtistRecommendWeights(),
    Map<String, double> boosts = const {},
    BlocklistSnapshot? blocklist,
  }) {
    final seedKeys = {for (final s in seeds) s.key};
    final byId = <String, _Candidate>{};

    for (final seed in seeds) {
      final similar = similarBySeed[seed.key] ?? const [];
      for (var position = 0; position < similar.length; position++) {
        final artist = similar[position];
        if (blocklist != null &&
            blocklist.isArtistBlocked(
              name: artist.name,
              browseId: artist.browseId,
            )) {
          continue;
        }
        final key = primaryArtistKey(artist.name);
        if (key.isEmpty || seedKeys.contains(key)) continue;
        if (blocklist != null && blocklist.isArtistKeyBlocked(key)) continue;
        if ((taste.artistAffinity[key] ?? 0) >= weights.knownCutoff) continue;

        final candidate = byId.putIfAbsent(artist.browseId, () => _Candidate(artist, key));
        final contribution = seed.weight / (1 + position * weights.rankDecay);
        candidate.add(seed, contribution);
      }
    }

    final scored = <ArtistSuggestion>[];
    for (final c in byId.values) {
      final affinity = taste.artistAffinity[c.key] ?? 0;
      final skips = (taste.artistSkips[c.key] ?? 0).clamp(0, weights.maxCountedSkips);
      final agreeing = c.supporters.clamp(1, weights.maxAgreeing);
      final score = c.total +
          weights.agreementBonus * (agreeing - 1) -
          weights.knownPenalty * affinity -
          weights.skipPenalty * skips +
          weights.priorityBoost * (boosts[c.key] ?? 0);
      if (score <= 0) continue;
      scored.add(ArtistSuggestion(
        name: c.artist.name,
        browseId: c.artist.browseId,
        thumbnailUrl: c.artist.thumbnailUrl,
        audience: c.artist.audience,
        becauseOf: c.bestSeed.name,
        supporters: c.supporters,
        score: score,
      ));
    }
    scored.sort((a, b) {
      final byScore = b.score.compareTo(a.score);
      return byScore != 0 ? byScore : a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });

    return _varied(scored, weights);
  }

  /// Keeps score order but lets at most [ArtistRecommendWeights.perReasonCap]
  /// suggestions share a reason first; the rest follow only if there is room.
  static List<ArtistSuggestion> _varied(List<ArtistSuggestion> sorted, ArtistRecommendWeights weights) {
    final perReason = <String, int>{};
    final first = <ArtistSuggestion>[];
    final rest = <ArtistSuggestion>[];
    for (final s in sorted) {
      final used = perReason[s.becauseOf] ?? 0;
      if (used < weights.perReasonCap) {
        perReason[s.becauseOf] = used + 1;
        first.add(s);
      } else {
        rest.add(s);
      }
    }
    return [...first, ...rest].take(weights.limit).toList();
  }
}

class _Candidate {
  _Candidate(this.artist, this.key);

  final SimilarArtist artist;
  final String key;
  double total = 0;
  int supporters = 0;
  late ListenedArtist bestSeed;
  double _best = -1;

  void add(ListenedArtist seed, double contribution) {
    total += contribution;
    supporters++;
    if (contribution > _best) {
      _best = contribution;
      bestSeed = seed;
    }
  }
}
