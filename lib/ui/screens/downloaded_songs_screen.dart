import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../providers/library_provider.dart';
import '../../providers/player_provider.dart';
import '../../theme/kuro_colors.dart';
import '../widgets/mini_player.dart';
import '../brand/kuro_cat.dart';
import '../widgets/song_tile.dart';

/// Every song saved on the phone, for the "Show all" button of the offline
/// Home. Tapping a row plays the downloads from there.
class DownloadedSongsScreen extends StatelessWidget {
  const DownloadedSongsScreen({super.key});

  static const queueLabel = 'Downloads';

  @override
  Widget build(BuildContext context) {
    final kuro = context.kuro;
    final songs = context.watch<LibraryProvider>().downloadedSongs;
    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        title: Text(
          songs.isEmpty ? 'Downloads' : 'Downloads · ${songs.length}',
          style: TextStyle(
            color: kuro.ink,
            fontWeight: FontWeight.w800,
            letterSpacing: -0.4,
          ),
        ),
        actions: [
          if (songs.isNotEmpty)
            IconButton(
              tooltip: 'Shuffle',
              icon: Icon(Icons.shuffle_rounded, color: kuro.accent),
              onPressed: () => context.read<PlayerProvider>().playShuffled(
                List.of(songs),
                label: queueLabel,
              ),
            ),
        ],
      ),
      body: Stack(
        children: [
          songs.isEmpty
              ? const Center(
                  child: CatEmpty(
                    title: 'Nothing downloaded yet',
                    detail: 'Saved songs play without a connection',
                  ),
                )
              : ListView.builder(
                  padding: const EdgeInsets.only(bottom: 160),
                  itemCount: songs.length,
                  itemBuilder: (context, i) => SongTile(
                    key: ValueKey('downloaded_${songs[i].id}'),
                    song: songs[i],
                    queueContext: songs,
                    queueLabel: queueLabel,
                  ),
                ),
          const PageMiniPlayer(),
        ],
      ),
    );
  }
}
