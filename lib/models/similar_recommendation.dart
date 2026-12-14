import 'song_model.dart';

/// Wrapper for a song that is considered similar to a seed track.
class SimilarRecommendation {
  final SongModel song;
  final String reason; // optional description

  const SimilarRecommendation({
    required this.song,
    this.reason = '',
  });
}
