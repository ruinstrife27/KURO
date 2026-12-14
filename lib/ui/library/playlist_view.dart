import '../../models/playlist_model.dart';
import '../../models/song_model.dart';
import '../../services/library_search.dart';

/// How the tracks of a playlist are shown. Only the view changes: the saved
/// order stays the listener's own.
enum PlaylistSort {
  yours('Your order'),
  title('Title'),
  artist('Artist'),
  length('Length');

  const PlaylistSort(this.label);

  final String label;
}

/// The tracks to show for what was typed in the playlist's find field and
/// the sort chosen. Pure, so it can be tested.
abstract final class PlaylistView {
  static List<SongModel> apply(
    List<SongModel> songs, {
    String query = '',
    PlaylistSort sort = PlaylistSort.yours,
  }) {
    final q = LibrarySearch.fold(query);
    final words = q.isEmpty ? const <String>[] : q.split(' ');
    final shown = [
      for (final s in songs)
        if (words.isEmpty ||
            words.every(
              LibrarySearch.fold('${s.title} ${s.artist} ${s.album}').contains,
            ))
          s,
    ];
    int byText(String a, String b) =>
        LibrarySearch.fold(a).compareTo(LibrarySearch.fold(b));
    switch (sort) {
      case PlaylistSort.yours:
        break;
      case PlaylistSort.title:
        _stableSort(shown, (a, b) => byText(a.title, b.title));
      case PlaylistSort.artist:
        _stableSort(shown, (a, b) {
          final c = byText(a.artist, b.artist);
          return c != 0 ? c : byText(a.title, b.title);
        });
      case PlaylistSort.length:
        _stableSort(shown, (a, b) => a.duration.compareTo(b.duration));
    }
    return shown;
  }

  /// Equal songs keep the listener's order.
  static void _stableSort(
    List<SongModel> list,
    int Function(SongModel, SongModel) compare,
  ) {
    final index = {for (var i = 0; i < list.length; i++) list[i]: i};
    list.sort((a, b) {
      final c = compare(a, b);
      return c != 0 ? c : index[a]!.compareTo(index[b]!);
    });
  }
}

/// The words under a playlist's title: "12 songs · 48 min".
abstract final class PlaylistLength {
  static String words(Duration total) {
    final minutes = (total.inSeconds / 60).round();
    if (minutes < 1) return total.inSeconds > 0 ? '1 min' : '0 min';
    if (minutes < 60) return '$minutes min';
    final hours = minutes ~/ 60;
    final rest = minutes % 60;
    return rest == 0 ? '$hours hr' : '$hours hr $rest min';
  }

  static String summary(PlaylistModel playlist) {
    final count = playlist.songs.length;
    var total = Duration.zero;
    for (final s in playlist.songs) {
      total += s.duration;
    }
    final songs = count == 1 ? '1 song' : '$count songs';
    return count == 0 ? songs : '$songs · ${words(total)}';
  }
}
