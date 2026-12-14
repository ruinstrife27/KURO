import '../models/song_model.dart';
import 'artist_key.dart';

/// What the listener's own history says about an artist or song. Pure data:
/// built once per radio session from the library, then only read.
class TasteProfile {
  const TasteProfile({
    this.artistAffinity = const {},
    this.artistSkips = const {},
    this.recentIds = const {},
  });

  static const empty = TasteProfile();

  /// 0..1 per artist key, higher for artists the listener keeps coming back to.
  final Map<String, double> artistAffinity;

  /// Recent skips per artist key.
  final Map<String, int> artistSkips;

  /// Ids of songs played lately.
  final Set<String> recentIds;

  double affinityFor(SongModel song) => artistAffinity[primaryArtistKey(song.artist)] ?? 0;

  int skipsFor(SongModel song) => artistSkips[primaryArtistKey(song.artist)] ?? 0;

  bool playedRecently(SongModel song) => recentIds.contains(song.id);

  /// Points an artist needs to count as fully liked.
  static const _fullAffinityPoints = 3.0;

  /// What following an artist adds to their points: half of full affinity.
  static const followPoints = 1.5;

  /// How many of the newest history entries count as "recent".
  static const recentWindow = 20;

  /// How many of the very newest plays are kept out of a radio altogether.
  static const avoidWindow = 10;

  /// The songs a radio should not hand straight back. [recentIds] is in play
  /// order, newest first.
  Set<String> get avoidIds => recentIds.take(avoidWindow).toSet();

  /// A favourite is worth a full point for its artist, a play in the history
  /// half a point. [skips] is whatever skip counts have been recorded.
  /// Following an artist is a deliberate choice, so [followedKeys] (their
  /// [primaryArtistKey]s) is worth [followPoints] each.
  factory TasteProfile.fromLibrary({
    Iterable<SongModel> favorites = const [],
    Iterable<SongModel> history = const [],
    Map<String, int> skips = const {},
    Iterable<String> followedKeys = const [],
  }) {
    final points = <String, double>{};
    for (final song in favorites) {
      final key = primaryArtistKey(song.artist);
      points[key] = (points[key] ?? 0) + 1;
    }
    for (final song in history) {
      final key = primaryArtistKey(song.artist);
      points[key] = (points[key] ?? 0) + 0.5;
    }
    for (final key in followedKeys) {
      if (key.isEmpty) continue;
      points[key] = (points[key] ?? 0) + followPoints;
    }
    return TasteProfile(
      artistAffinity: {
        for (final e in points.entries) e.key: (e.value / _fullAffinityPoints).clamp(0.0, 1.0),
      },
      artistSkips: skips,
      recentIds: {for (final song in history.take(recentWindow)) song.id},
    );
  }
}
