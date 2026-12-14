import '../models/song_model.dart';

class QueueResult {
  final List<SongModel> tracks;
  final String? continuationToken;

  QueueResult({required this.tracks, this.continuationToken});
}
