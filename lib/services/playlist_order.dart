import 'yt_music_next_client.dart' show PlaylistItem;

/// One step that puts a song in its place in a YouTube playlist: the song at
/// [setVideoId] goes right before the one at [beforeSetVideoId].
class PlaylistMove {
  const PlaylistMove({
    required this.setVideoId,
    required this.beforeSetVideoId,
  });

  final String setVideoId;
  final String beforeSetVideoId;

  @override
  bool operator ==(Object other) =>
      other is PlaylistMove &&
      other.setVideoId == setVideoId &&
      other.beforeSetVideoId == beforeSetVideoId;

  @override
  int get hashCode => Object.hash(setVideoId, beforeSetVideoId);

  @override
  String toString() => 'PlaylistMove($setVideoId before $beforeSetVideoId)';
}

/// Works out how to bring a YouTube playlist into the listener's order with
/// as few moves as it can.
abstract final class PlaylistOrder {
  /// Longer lists are left in the order they have: working out the moves
  /// grows with the square of the length.
  static const maxSongs = 2000;

  /// The moves that put the songs of [current] (the YouTube copy, in its
  /// order) into the order of [wanted] (song ids). Songs only one side has
  /// are left where they are.
  ///
  /// The longest run of songs already in the right order, ending with the
  /// last wanted song, stays put; every other song, from the end backwards,
  /// is moved right before the song that should follow it.
  static List<PlaylistMove> moves(
    List<PlaylistItem> current,
    List<String> wanted,
  ) {
    final placeOf = <String, int>{};
    final itemOf = <String, PlaylistItem>{};
    for (var i = 0; i < current.length; i++) {
      final item = current[i];
      if (itemOf.containsKey(item.videoId)) continue;
      itemOf[item.videoId] = item;
      placeOf[item.videoId] = i;
    }
    final seen = <String>{};
    final order = [
      for (final id in wanted)
        if (itemOf.containsKey(id) && seen.add(id)) id,
    ];
    final n = order.length;
    if (n < 2 || n > maxSongs) return const [];
    final at = [for (final id in order) placeOf[id]!];

    // Longest increasing run of places ending at each song.
    final length = List<int>.filled(n, 1);
    final before = List<int>.filled(n, -1);
    for (var i = 1; i < n; i++) {
      for (var j = 0; j < i; j++) {
        if (at[j] < at[i] && length[j] + 1 > length[i]) {
          length[i] = length[j] + 1;
          before[i] = j;
        }
      }
    }
    final stays = <int>{};
    for (var i = n - 1; i != -1; i = before[i]) {
      stays.add(i);
    }

    final result = <PlaylistMove>[];
    for (var i = n - 2; i >= 0; i--) {
      if (stays.contains(i)) continue;
      result.add(
        PlaylistMove(
          setVideoId: itemOf[order[i]]!.setVideoId,
          beforeSetVideoId: itemOf[order[i + 1]]!.setVideoId,
        ),
      );
    }
    return result;
  }

  /// [current] after [moves], as song ids: what YouTube will hold.
  static List<String> apply(
    List<PlaylistItem> current,
    List<PlaylistMove> moves,
  ) {
    final list = List.of(current);
    for (final move in moves) {
      final from = list.indexWhere((i) => i.setVideoId == move.setVideoId);
      if (from == -1) continue;
      final item = list.removeAt(from);
      final to = list.indexWhere((i) => i.setVideoId == move.beforeSetVideoId);
      list.insert(to == -1 ? list.length : to, item);
    }
    return [for (final i in list) i.videoId];
  }
}
