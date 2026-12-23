import 'dart:math';

import '../models/blocked_content.dart';
import '../models/onboarding_profile.dart';
import '../models/song_model.dart';
import 'artist_key.dart';
import 'onboarding_rules.dart';

/// The thinking behind Home's "Made for You" row. Pure: no network, no storage;
/// the random numbers come from the caller, so a test can fix them.
///
/// The row is built from songs the listener really plays. A few of those
/// (picked by weight, so the ones played most and lately come up most, but
/// differently each time) each ask for their radio; the radios are woven
/// together, leaving out what the listener just heard or already liked.
class MadeForYouPlanner {
  const MadeForYouPlanner._();

  /// How many songs are used as starting points.
  static const seedCount = 3;

  /// Most songs in the row.
  static const limit = 10;

  /// Most songs on the "See all" page.
  static const pageLimit = 40;

  /// Most songs by one artist.
  static const perArtistCap = 2;

  /// Fewer picks than this and the searches below are used to fill up.
  static const enough = 6;

  /// How many of the newest plays count as "just heard".
  static const justHeard = 10;

  /// Chooses up to [count] songs to start from, by weight: the newest plays
  /// weigh most, then how often a song was played ([playCount]), then liked
  /// songs. [mostPlayed] adds songs played often that are no longer in the
  /// short history. Two seeds by one artist are avoided while another is left.
  static List<SongModel> pickSeeds({
    required List<SongModel> history,
    required List<SongModel> favorites,
    required Random random,
    List<SongModel> mostPlayed = const [],
    int Function(String songId)? playCount,
    int count = seedCount,
    BlocklistSnapshot? blocklist,
  }) {
    final weight = <String, double>{};
    final song = <String, SongModel>{};
    void add(SongModel s, double w) {
      if (s.id.isEmpty || s.title.trim().isEmpty) return;
      if (blocklist != null && blocklist.isSongBlocked(s)) return;
      weight[s.id] = (weight[s.id] ?? 0) + w;
      song.putIfAbsent(s.id, () => s);
    }

    final newest = history.take(20).toList();
    for (var i = 0; i < newest.length; i++) {
      add(newest[i], 3.0 * (newest.length - i) / newest.length);
    }
    for (final s in mostPlayed) {
      add(s, 0);
    }
    for (final s in favorites) {
      add(s, 1.0);
    }
    if (playCount != null) {
      for (final id in weight.keys.toList()) {
        weight[id] = weight[id]! + 0.5 * min(playCount(id), 10);
      }
    }

    final chosen = <SongModel>[];
    final artists = <String>{};
    var left = weight.keys.toList()..sort();
    for (final distinctArtists in [true, false]) {
      while (chosen.length < count && left.isNotEmpty) {
        final pool = [
          for (final id in left)
            if (!distinctArtists ||
                !artists.contains(primaryArtistKey(song[id]!.artist)))
              id,
        ];
        if (pool.isEmpty) break;
        final id = _draw(pool, weight, random);
        left.remove(id);
        chosen.add(song[id]!);
        artists.add(primaryArtistKey(song[id]!.artist));
      }
      left = [
        for (final id in left)
          if (!chosen.any((s) => s.id == id)) id,
      ];
    }
    return chosen;
  }

  /// One id from [pool], more likely the heavier it is. Weights of zero still
  /// get a small chance, so every song can be picked.
  static String _draw(
    List<String> pool,
    Map<String, double> weight,
    Random random,
  ) {
    final total = pool.fold<double>(0, (sum, id) => sum + weight[id]! + 0.1);
    var at = random.nextDouble() * total;
    for (final id in pool) {
      at -= weight[id]! + 0.1;
      if (at <= 0) return id;
    }
    return pool.last;
  }

  /// Weaves [sources] (the songs found for each starting point, in the order
  /// the service gave them) into one list: one song from each in turn. Songs
  /// in [exclude], repeats, songs [isUsable] refuses and anything past
  /// [perArtist] songs by one artist are left out.
  static List<SongModel> compose({
    required List<List<SongModel>> sources,
    Set<String> exclude = const {},
    bool Function(SongModel song)? isUsable,
    int max = limit,
    int perArtist = perArtistCap,
    BlocklistSnapshot? blocklist,
  }) {
    final picks = <SongModel>[];
    final seen = {...exclude};
    final perKey = <String, int>{};
    final longest = sources.fold<int>(0, (a, s) => s.length > a ? s.length : a);
    for (var i = 0; i < longest && picks.length < max; i++) {
      for (final source in sources) {
        if (picks.length >= max) break;
        if (i >= source.length) continue;
        final song = source[i];
        if (song.id.isEmpty || seen.contains(song.id)) continue;
        if (blocklist != null && blocklist.isSongBlocked(song)) continue;
        if (isUsable != null && !isUsable(song)) continue;
        final key = primaryArtistKey(song.artist);
        if ((perKey[key] ?? 0) >= perArtist) continue;
        seen.add(song.id);
        perKey[key] = (perKey[key] ?? 0) + 1;
        picks.add(song);
      }
    }
    return picks;
  }

  /// The searches that fill the row when the starting points gave too little
  /// (or the listener has no plays yet): the artists of the [seeds], then the
  /// picks made in the introduction. Nothing for a listener with neither, so
  /// the row stays out rather than showing a general search.
  static List<String> fallbackQueries({
    required List<SongModel> seeds,
    required OnboardingProfile? profile,
  }) {
    final artists = <String>[];
    final keys = <String>{};
    for (final s in seeds) {
      final name = s.artist.split(',').first.trim();
      if (name.isNotEmpty && keys.add(primaryArtistKey(name))) {
        artists.add(name);
      }
    }
    if (artists.isEmpty && (profile == null || profile.isEmpty)) {
      return const [];
    }
    return OnboardingRules.feedQueries(
      profile: profile,
      listenedArtists: artists,
      limit: 4,
    );
  }
}
