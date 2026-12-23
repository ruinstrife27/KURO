import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../models/song_model.dart';
import '../../providers/library_provider.dart';
import '../../providers/player_provider.dart';
import '../../services/home_feed_rules.dart';
import '../screens/recently_played_screen.dart';
import 'home_section_title.dart';
import 'home_track_carousel.dart';

/// "Keep listening": the tracks the user played before, most recent first.
/// Hidden until there is something to show.
class KeepListeningSection extends StatelessWidget {
  const KeepListeningSection({super.key, this.lastPlayed});

  /// Used to leave out the song the hero card already shows.
  final SongModel? lastPlayed;

  @override
  Widget build(BuildContext context) {
    final library = context.watch<LibraryProvider>();
    final blocked = library.blocklist;
    final history = blocked.isEmpty
        ? library.history
        : [
            for (final s in library.history)
              if (!blocked.isSongBlocked(s)) s,
          ];
    final anchorId = context.select<PlayerProvider, String?>((p) => p.currentSong?.id) ?? lastPlayed?.id;

    final songs = HomeFeedRules.keepListening(history, anchorId: anchorId);
    if (songs.isEmpty) return const SizedBox.shrink();

    return Padding(
      padding: const EdgeInsets.only(bottom: 32),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          HomeSectionTitle(
            'Keep Listening',
            onSeeAll: () => Navigator.of(context).push(
              MaterialPageRoute<void>(builder: (_) => const RecentlyPlayedScreen()),
            ),
          ),
          const SizedBox(height: 14),
          HomeTrackCarousel(songs: songs, queueLabel: 'Keep listening'),
        ],
      ),
    );
  }
}
