import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../models/play_counts.dart';
import '../../models/song_model.dart';
import '../../providers/library_provider.dart';
import '../../providers/player_provider.dart';
import '../../services/library_search.dart';
import '../home/home_palette.dart';
import 'popular_songs.dart';

/// "Your top songs": the listener's most played songs by this artist, from
/// their own plays on this phone. Hidden until a song was played twice.
class YourTopSongs extends StatelessWidget {
  const YourTopSongs({super.key, required this.artistName});

  final String artistName;

  static const int limit = 5;

  /// The songs by [artist] played at least [minPlays] times, most played
  /// first (ties: first counted first). A song with several artists counts
  /// for each of them.
  static List<PlayTally> pick(
    Iterable<PlayTally> tallies,
    String artist, {
    int minPlays = 2,
  }) {
    final name = LibrarySearch.fold(artist);
    if (name.isEmpty) return const [];
    final found = [
      for (final t in tallies)
        if (t.count >= minPlays &&
            ' ${LibrarySearch.fold(t.song.artist)} '.contains(' $name '))
          t,
    ];
    final order = {for (var i = 0; i < found.length; i++) found[i]: i};
    found.sort((a, b) {
      final c = b.count.compareTo(a.count);
      return c != 0 ? c : order[a]!.compareTo(order[b]!);
    });
    return found.take(limit).toList();
  }

  static String playsText(int count) =>
      count == 1 ? 'You played it once' : 'You played it $count times';

  @override
  Widget build(BuildContext context) {
    final library = context.watch<LibraryProvider?>();
    if (library == null) return const SizedBox.shrink();
    final top = pick(library.playTallies, artistName);
    if (top.isEmpty) return const SizedBox.shrink();
    final palette = HomePalette.of(context);
    final songs = <SongModel>[for (final t in top) t.song];

    return Column(
      key: const ValueKey('your_top_songs'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(22, 0, 22, 6),
          child: Text(
            'Your top songs',
            style: TextStyle(
              color: palette.textPrimary,
              fontSize: 21,
              fontWeight: FontWeight.w800,
              letterSpacing: -0.4,
            ),
          ),
        ),
        for (var i = 0; i < top.length; i++)
          PopularRow(
            rank: i + 1,
            song: top[i].song,
            plays: playsText(top[i].count),
            onTap: () => context.read<PlayerProvider>().playSong(
              top[i].song,
              newQueue: songs,
              label: 'Your top songs by $artistName',
            ),
          ),
        const SizedBox(height: 28),
      ],
    );
  }
}
