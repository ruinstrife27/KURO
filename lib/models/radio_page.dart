import 'song_model.dart';
import 'track_info.dart';

/// One batch of songs from a radio queue source, plus the token needed to ask
/// for the next batch (null when there is no more).
class RadioPage {
  const RadioPage({required this.songs, this.continuation, this.info = const {}});

  final List<SongModel> songs;
  final String? continuation;

  /// Extra facts per song id. A song without an entry has no label, which is
  /// treated as [TrackKind.unknown].
  final Map<String, TrackInfo> info;

  bool get isEmpty => songs.isEmpty;

  TrackInfo? infoFor(String songId) => info[songId];
}
