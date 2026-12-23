import '../models/blocked_content.dart';
import '../models/song_model.dart';
import 'artist_key.dart';
import 'artist_recommender.dart';
import 'taste_profile.dart';

/// A one-tap radio started from one of the listener's top artists.
class ArtistMix {
  const ArtistMix({
    required this.artistKey,
    required this.artistName,
    required this.seed,
    this.covers = const [],
    this.songCount = 0,
  });

  final String artistKey;
  final String artistName;

  /// The song the radio starts from: the artist's most recent play.
  final SongModel seed;

  /// Up to four different covers of the artist's songs in the library, for a
  /// collage. Fewer than four means the mix shows [seed]'s cover alone.
  final List<String> covers;

  /// How many of the listener's songs are by this artist.
  final int songCount;

  String get title => '$artistName Mix';
}

/// Decides what the home extras show. Pure: no I/O, no clock.
class HomeExtrasRules {
  const HomeExtrasRules._();

  /// Most mixes on the home row.
  static const mixLimit = 3;

  /// Most mixes on the library page (three rows of two).
  static const libraryMixLimit = 6;

  /// Most mixes on the "See all" page of Home's Your mixes.
  static const pageMixLimit = 12;

  /// A radio for each of the listener's top artists, strongest first, up to
  /// [mixLimit]. Empty until the listener has real taste. [skips] are the
  /// active skip counts by artist key; an artist skipped too often gets no mix.
  static List<ArtistMix> mixes({
    required List<SongModel> favorites,
    required List<SongModel> history,
    Map<String, int> skips = const {},
    int limit = mixLimit,
    BlocklistSnapshot? blocklist,
  }) {
    final allowedFavorites = blocklist == null || blocklist.isEmpty
        ? favorites
        : [for (final s in favorites) if (!blocklist.isSongBlocked(s)) s];
    final allowedHistory = blocklist == null || blocklist.isEmpty
        ? history
        : [for (final s in history) if (!blocklist.isSongBlocked(s)) s];
    final taste = TasteProfile.fromLibrary(
      favorites: allowedFavorites,
      history: allowedHistory,
      skips: skips,
    );
    final seeds = ArtistRecommender.pickSeeds(
      favorites: allowedFavorites,
      history: allowedHistory,
      taste: taste,
      blocklist: blocklist,
    );
    final songs = [...allowedHistory, ...allowedFavorites];
    final mixes = <ArtistMix>[];
    for (final seed in seeds) {
      if (mixes.length >= limit) break;
      // The seed's own song first; any song by the artist if it is gone.
      final song = songs.where((s) => s.id == seed.songId).firstOrNull ??
          songs.where((s) => primaryArtistKey(s.artist) == seed.key).firstOrNull;
      if (song == null) continue;
      final byArtist = <String, SongModel>{};
      for (final s in songs) {
        if (primaryArtistKey(s.artist) == seed.key) byArtist.putIfAbsent(s.id, () => s);
      }
      final covers = <String>[];
      for (final s in byArtist.values) {
        if (s.thumbnailUrl.isNotEmpty && !covers.contains(s.thumbnailUrl)) covers.add(s.thumbnailUrl);
        if (covers.length == 4) break;
      }
      mixes.add(
        ArtistMix(
          artistKey: seed.key,
          artistName: seed.name,
          seed: song,
          covers: covers.length == 4 ? covers : const [],
          songCount: byArtist.length,
        ),
      );
    }
    return mixes;
  }

  /// "1 song" / "12 songs".
  static String songCount(int n) => n == 1 ? '1 song' : '$n songs';
}
