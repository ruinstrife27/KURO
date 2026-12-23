import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../models/blocked_content.dart';
import '../../providers/account_feed_provider.dart';
import '../../providers/library_provider.dart';
import '../../services/yt_music_home_parser.dart';
import 'home_section_title.dart';
import 'home_track_carousel.dart';
import 'see_all/song_feed_screen.dart';

/// The rows YouTube Music built for the signed-in listener, each under its own
/// title. Nothing at all while signed out or while there is nothing to show.
class AccountFeedSection extends StatelessWidget {
  const AccountFeedSection({super.key});

  @override
  Widget build(BuildContext context) {
    final shelves = context.select<AccountFeedProvider, List<AccountShelf>>(
      (feed) => feed.shelves,
    );
    if (shelves.isEmpty) return const SizedBox.shrink();
    final blocked =
        context.select<LibraryProvider?, BlocklistSnapshot?>(
          (l) => l?.blocklist,
        ) ??
        BlocklistSnapshot.empty;
    final filtered = [
      for (final shelf in shelves)
        (
          title: shelf.title,
          songs: blocked.isEmpty
              ? shelf.songs
              : [
                  for (final s in shelf.songs)
                    if (!blocked.isSongBlocked(s)) s,
                ],
        ),
    ].where((s) => s.songs.isNotEmpty).toList();
    if (filtered.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final shelf in filtered) ...[
          HomeSectionTitle(
            shelf.title,
            onSeeAll: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => SongFeedScreen(
                  title: shelf.title,
                  queueLabel: shelf.title,
                  initial: shelf.songs,
                ),
              ),
            ),
          ),
          const SizedBox(height: 12),
          HomeTrackCarousel(songs: shelf.songs, queueLabel: shelf.title),
          const SizedBox(height: 32),
        ],
      ],
    );
  }
}
