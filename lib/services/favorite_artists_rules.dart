import 'dart:math' as math;

import '../models/blocked_content.dart';
import '../models/followed_artist.dart';
import '../models/listening_stats.dart';
import '../models/song_model.dart';
import 'artist_key.dart';

/// One of the listener's favourite artists, with what is known to show and open
/// their page.
class FavoriteArtist {
  const FavoriteArtist({
    required this.key,
    required this.name,
    required this.score,
    this.plays = 0,
    this.songId = '',
    this.browseId,
    this.imageUrl,
  });

  /// [primaryArtistKey] of the artist.
  final String key;
  final String name;

  /// How strongly the listener likes them (higher is more).
  final double score;

  /// Songs played of theirs over the last months.
  final int plays;

  /// A song of theirs the listener has, used to find the page when there is no
  /// [browseId]. Empty when there is none.
  final String songId;

  /// The page id, known when the listener follows the artist.
  final String? browseId;
  final String? imageUrl;

  bool get followed => browseId != null;

  @override
  bool operator ==(Object other) =>
      other is FavoriteArtist &&
      other.key == key &&
      other.name == name &&
      other.score == score &&
      other.plays == plays &&
      other.songId == songId &&
      other.browseId == browseId &&
      other.imageUrl == imageUrl;

  @override
  int get hashCode =>
      Object.hash(key, name, score, plays, songId, browseId, imageUrl);
}

/// Who the listener's favourite artists are. Pure: no storage, no network, no
/// clock.
///
/// An artist's score is how often they were played over the last months (or,
/// where that was not counted, in the recent history), plus [favoritePoints]
/// for each liked song and [followPoints] for following them. So an artist
/// followed or liked enough counts even before many plays, and one artist
/// played once does not.
class FavoriteArtistsRules {
  const FavoriteArtistsRules._();

  static const favoritePoints = 2.0;
  static const followPoints = 4.0;

  /// An artist needs this much to be called a favourite.
  static const minScore = 3.0;

  /// Fewer than this and the row is not worth showing.
  static const minShown = 3;

  /// Most artists on the row.
  static const limit = 12;

  /// The favourites, strongest first (ties by name). Empty when fewer than
  /// [minShown] artists qualify.
  ///
  /// [listened] is the play counts over the last months
  /// (`ListeningStats.topArtists`); [history] is the newest plays, which stand
  /// in for the counts of a listener whose stats are young.
  static List<FavoriteArtist> pick({
    required Iterable<ArtistTime> listened,
    Iterable<SongModel> favorites = const [],
    Iterable<SongModel> history = const [],
    Iterable<FollowedArtist> followed = const [],
    int max = limit,
    BlocklistSnapshot? blocklist,
  }) {
    final plays = <String, int>{};
    final names = <String, String>{};
    for (final t in listened) {
      if (blocklist != null && blocklist.isArtistBlocked(name: t.name)) {
        continue;
      }
      final key = primaryArtistKey(t.name);
      if (key.isEmpty) continue;
      if (blocklist != null && blocklist.isArtistKeyBlocked(key)) continue;
      plays[key] = (plays[key] ?? 0) + t.plays;
      names.putIfAbsent(key, () => t.name);
    }

    final recent = <String, int>{};
    final songFor = <String, String>{};
    for (final song in history) {
      if (blocklist != null && blocklist.isSongBlocked(song)) continue;
      final key = primaryArtistKey(song.artist);
      if (key.isEmpty) continue;
      if (blocklist != null && blocklist.isArtistKeyBlocked(key)) continue;
      recent[key] = (recent[key] ?? 0) + 1;
      names.putIfAbsent(key, () => song.artist.split(',').first.trim());
      if (song.id.isNotEmpty) songFor.putIfAbsent(key, () => song.id);
    }

    final liked = <String, int>{};
    for (final song in favorites) {
      if (blocklist != null && blocklist.isSongBlocked(song)) continue;
      final key = primaryArtistKey(song.artist);
      if (key.isEmpty) continue;
      if (blocklist != null && blocklist.isArtistKeyBlocked(key)) continue;
      liked[key] = (liked[key] ?? 0) + 1;
      names.putIfAbsent(key, () => song.artist.split(',').first.trim());
      if (song.id.isNotEmpty) songFor.putIfAbsent(key, () => song.id);
    }

    final follows = <String, FollowedArtist>{};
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
      follows.putIfAbsent(key, () => artist);
    }

    final keys = {
      ...plays.keys,
      ...recent.keys,
      ...liked.keys,
      ...follows.keys,
    };
    final scored = <FavoriteArtist>[];
    for (final key in keys) {
      final counted = math.max(plays[key] ?? 0, recent[key] ?? 0);
      final score =
          counted +
          favoritePoints * (liked[key] ?? 0) +
          (follows.containsKey(key) ? followPoints : 0);
      if (score < minScore) continue;
      final follow = follows[key];
      scored.add(
        FavoriteArtist(
          key: key,
          name: follow?.name ?? names[key] ?? key,
          score: score,
          plays: counted,
          songId: songFor[key] ?? '',
          browseId: follow?.browseId,
          imageUrl: follow != null && follow.hasImage ? follow.imageUrl : null,
        ),
      );
    }
    scored.sort((a, b) {
      final byScore = b.score.compareTo(a.score);
      return byScore != 0
          ? byScore
          : a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });
    if (scored.length < minShown) return const [];
    return scored.take(max).toList();
  }
}
