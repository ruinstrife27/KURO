import '../../theme/kuro_colors.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../providers/library_provider.dart';
import '../../providers/player_provider.dart';
import '../../services/played_ago.dart';
import '../widgets/song_tile.dart';

/// Everything the user has played recently, newest first. Tapping a row plays
/// the list from there.
class RecentlyPlayedScreen extends StatelessWidget {
  const RecentlyPlayedScreen({super.key});

  static const queueLabel = 'Recently played';

  static String? _note(DateTime? playedAt, DateTime now) => playedAt == null ? null : PlayedAgo.label(playedAt, now);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final textPrimary = context.kuro.ink;
    final textMuted = context.kuro.inkMuted;
    final library = context.watch<LibraryProvider>();
    final history = library.history;
    final now = DateTime.now();

    return Scaffold(
      backgroundColor: theme.scaffoldBackgroundColor,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        title: Text(
          'Recently played',
          style: TextStyle(color: textPrimary, fontWeight: FontWeight.w800, letterSpacing: -0.4),
        ),
        actions: [
          if (history.isNotEmpty)
            IconButton(
              tooltip: 'Shuffle',
              icon: Icon(Icons.shuffle_rounded, color: theme.colorScheme.primary),
              onPressed: () => context.read<PlayerProvider>().playShuffled(List.of(history), label: queueLabel),
            ),
        ],
      ),
      body: history.isEmpty
          ? Center(child: Text('Nothing played yet', style: TextStyle(color: textMuted)))
          : ListView.builder(
              padding: const EdgeInsets.only(bottom: 160),
              itemCount: history.length,
              itemBuilder: (context, i) => SongTile(
                song: history[i],
                queueContext: history,
                queueLabel: queueLabel,
                note: _note(library.playedAt(history[i].id), now),
                showAdd: true,
                showDownload: true,
              ),
            ),
    );
  }
}
