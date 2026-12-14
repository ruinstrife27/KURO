import '../models/song_model.dart';
import 'made_for_you_planner.dart';

/// The thinking behind Home's "Trending Now" row. Pure: the searches are made
/// by the caller and handed in.
///
/// There is no chart to read, so the row is built from live searches for what
/// is popular right now. Their results are woven together, and long videos
/// (hour-long mixes, compilations) and repeats are left out.
class TrendingSongs {
  const TrendingSongs._();

  /// What is asked of the search, most useful first.
  static const queries = [
    'top songs this week',
    'trending music right now',
    'viral songs',
  ];

  /// Songs in the Home row.
  static const homeLimit = 10;

  /// Songs on the "See all" page.
  static const pageLimit = 40;

  /// Shortest and longest a trending song may be.
  static const shortest = Duration(seconds: 60);
  static const longest = Duration(minutes: 10);

  /// Songs by one artist at most, so one name cannot fill the row.
  static const perArtist = 3;

  static bool isUsable(SongModel song) =>
      song.id.trim().isNotEmpty &&
      song.title.trim().isNotEmpty &&
      song.duration >= shortest &&
      song.duration <= longest;

  /// Weaves the [found] lists (one per query, in the order of [queries]) into
  /// at most [limit] songs.
  static List<SongModel> merge(
    List<List<SongModel>> found, {
    int limit = homeLimit,
  }) => MadeForYouPlanner.compose(
    sources: found,
    max: limit,
    isUsable: isUsable,
    perArtist: perArtist,
  );
}
