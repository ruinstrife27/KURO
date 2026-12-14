import 'dart:math';

import '../models/radio_page.dart';
import '../models/song_model.dart';
import '../models/track_info.dart';
import 'artist_key.dart';
import 'radio_score_weights.dart';
import 'taste_profile.dart';

/// Ranks the candidates of a radio page: scores each one, then draws an order
/// from those scores. Pure apart from the [Random] it is given.
///
/// The draw is weighted, not a sort, so the same seed does not always give the
/// same queue, yet strong candidates come first. Each pick is also less likely
/// when its artist was already picked in the batch, and a song never follows
/// another by the same artist while some other artist remains. The curator
/// then takes songs in this order, so when an artist cap bites, the better
/// scored songs are the ones kept.
class RadioScorer {
  RadioScorer({
    this.weights = const RadioScoreWeights(),
    this.taste = TasteProfile.empty,
    Random? random,
  }) : _random = random ?? Random();

  final RadioScoreWeights weights;
  final TasteProfile taste;
  final Random _random;

  /// The score of one candidate without the random nudge.
  double baseScore(SongModel song, TrackInfo? info) {
    final radio = info?.radioSignal ?? 0;
    final similar = info?.similarSignal ?? 0;
    final skips = min(taste.skipsFor(song), weights.maxCountedSkips);
    return weights.radio * radio +
        weights.similarArtist * similar +
        weights.taste * taste.affinityFor(song) +
        ((info?.inBothSources ?? false) ? weights.agreementBonus : 0) -
        weights.skipPenalty * skips -
        (taste.playedRecently(song) ? weights.recentPenalty : 0);
  }

  /// The score with the random nudge, as used for ranking.
  double score(SongModel song, TrackInfo? info) =>
      baseScore(song, info) + weights.jitter * (_random.nextDouble() * 2 - 1);

  /// [page] with its songs in ranked order. A page whose songs carry no rank
  /// from any source is returned untouched: there is nothing to rank by.
  RadioPage rank(RadioPage page) {
    final songs = page.songs;
    if (songs.length < 2) return page;
    if (!songs.any((s) => page.infoFor(s.id)?.hasSignal ?? false)) return page;

    final scores = [for (final s in songs) score(s, page.infoFor(s.id))];
    final artists = [for (final s in songs) primaryArtistKey(s.artist)];
    final remaining = List<int>.generate(songs.length, (i) => i);
    final pickedPerArtist = <String, int>{};
    final order = <int>[];
    String? last;

    while (remaining.isNotEmpty) {
      var pool = remaining.where((i) => artists[i] != last).toList();
      if (pool.isEmpty) pool = remaining; // only one artist left
      pool = _mustSpread(pool, remaining, artists, last) ?? pool;
      final chosen = _draw(pool, scores, artists, pickedPerArtist);
      order.add(chosen);
      remaining.remove(chosen);
      pickedPerArtist[artists[chosen]] = (pickedPerArtist[artists[chosen]] ?? 0) + 1;
      last = artists[chosen];
    }

    return RadioPage(
      songs: [for (final i in order) songs[i]],
      continuation: page.continuation,
      info: page.info,
    );
  }

  /// Spacing look-ahead. When one artist has so many songs left that they only
  /// fit without touching if that artist is picked now, returns just that
  /// artist's songs; otherwise null. Without this the last few picks could be
  /// forced to repeat an artist even though an earlier choice would have
  /// avoided it.
  static List<int>? _mustSpread(List<int> pool, List<int> remaining, List<String> artists, String? last) {
    final counts = <String, int>{};
    for (final i in remaining) {
      counts[artists[i]] = (counts[artists[i]] ?? 0) + 1;
    }
    for (final e in counts.entries) {
      if (e.key != last && e.value * 2 >= remaining.length + 1) {
        return pool.where((i) => artists[i] == e.key).toList();
      }
    }
    return null;
  }

  /// A weighted random pick from [pool].
  int _draw(List<int> pool, List<double> scores, List<String> artists, Map<String, int> picked) {
    final chances = [
      for (final i in pool)
        pow(max(scores[i], _floor), weights.sharpness) *
            pow(weights.sameArtistDecay, picked[artists[i]] ?? 0),
    ];
    final total = chances.fold<double>(0, (sum, c) => sum + c);
    var ticket = _random.nextDouble() * total;
    for (var k = 0; k < pool.length; k++) {
      ticket -= chances[k];
      if (ticket <= 0) return pool[k];
    }
    return pool.last;
  }

  /// Keeps a heavily penalised song possible, if unlikely, and weights positive.
  static const _floor = 0.01;
}
