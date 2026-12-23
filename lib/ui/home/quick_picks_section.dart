import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../models/song_model.dart';
import '../../providers/library_provider.dart';
import '../../providers/player_provider.dart';
import '../../services/quick_picks_rules.dart';
import '../../theme/kuro_colors.dart';
import '../widgets/album_art_hero.dart';
import '../widgets/bouncing_widget.dart';
import '../widgets/song_quick_actions.dart';
import '../widgets/text_fit.dart';
import 'home_palette.dart';
import 'home_section_title.dart';

/// "On repeat" (Quick picks): six songs the listener goes back to, as small rows two
/// across (three across on a big screen). Offline only downloaded songs are
/// picked. Nothing until there are a few to pick from.
///
/// The picks stay put while the page is open: playing one changes the
/// history, and the grid must not reshuffle under the finger. A new key (pull
/// to refresh) picks again.
class QuickPicksSection extends StatefulWidget {
  const QuickPicksSection({super.key, this.offline = false, this.leaveOut});

  final bool offline;

  /// The song the resume card already shows.
  final SongModel? leaveOut;

  static const queueLabel = 'On repeat';

  @override
  State<QuickPicksSection> createState() => _QuickPicksSectionState();
}

class _QuickPicksSectionState extends State<QuickPicksSection> {
  List<SongModel> _picks = const [];

  @override
  void didUpdateWidget(QuickPicksSection old) {
    super.didUpdateWidget(old);
    if (old.offline != widget.offline) _picks = const [];
  }

  List<SongModel> _pickFrom(LibraryProvider l) {
    final blocked = l.blocklist;
    List<SongModel> filter(Iterable<SongModel> list) => blocked.isEmpty
        ? list.toList()
        : [for (final s in list) if (!blocked.isSongBlocked(s)) s];
    return QuickPicksRules.pick(
      mostPlayed: filter(l.topPlayed(QuickPicksRules.count * 2)),
      recent: filter(l.history.take(QuickPicksRules.count * 4)),
      leaveOut: widget.leaveOut?.id,
      downloaded: widget.offline ? l.downloadedSongIds.toSet() : null,
      fill: widget.offline ? filter(l.downloadedSongs) : const [],
    );
  }

  @override
  Widget build(BuildContext context) {
    // The library notifies on its own changes only, never on playback ticks.
    final library = context.watch<LibraryProvider>();
    final playingId = context.select<PlayerProvider, String?>(
      (p) => p.currentSong?.id,
    );
    if (_picks.isEmpty) {
      _picks = _pickFrom(library);
    } else {
      final blocked = library.blocklist;
      final kept = [
        for (final s in _picks)
          if ((!widget.offline || library.downloadedSongIds.contains(s.id)) &&
              !blocked.isSongBlocked(s))
            s,
      ];
      if (kept.length != _picks.length) {
        _picks = kept.length < QuickPicksRules.minimum
            ? _pickFrom(library)
            : kept;
      }
    }
    final songs = _picks;
    if (songs.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 32),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const HomeSectionTitle('On repeat'),
          const SizedBox(height: 10),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: LayoutBuilder(
              builder: (context, box) {
                const gap = 8.0;
                final columns = box.maxWidth >= 600 ? 3 : 2;
                final width = (box.maxWidth - gap * (columns - 1)) / columns;
                return Wrap(
                  spacing: gap,
                  runSpacing: gap,
                  children: [
                    for (final song in songs)
                      SizedBox(
                        width: width,
                        child: _PickTile(
                          key: ValueKey('quick_pick_${song.id}'),
                          song: song,
                          queue: songs,
                          playing: song.id == playingId,
                        ),
                      ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

/// A small cover with the title and artist beside it, on a faint tint.
class _PickTile extends StatelessWidget {
  const _PickTile({
    super.key,
    required this.song,
    required this.queue,
    required this.playing,
  });

  final SongModel song;
  final List<SongModel> queue;
  final bool playing;

  static const double _cover = 48;

  @override
  Widget build(BuildContext context) {
    final kuro = context.kuro;
    final palette = HomePalette.of(context);
    return Semantics(
      button: true,
      label: '${song.title}, ${song.artist}',
      onLongPressHint: 'Song options',
      excludeSemantics: true,
      child: BouncingWidget(
        onTap: () => context.read<PlayerProvider>().playSong(
          song,
          newQueue: queue,
          label: QuickPicksSection.queueLabel,
        ),
        onLongPress: () => showSongQuickActions(context, song),
        scaleFactor: 0.96,
        child: Container(
          height: scaledRowHeight(context, _cover + 12, text: 14 + 12.5),
          padding: const EdgeInsets.all(6),
          decoration: BoxDecoration(
            color: kuro.tint(0.06),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Row(
            children: [
              AlbumArtHero(
                imageUrl: song.thumbnailUrl,
                size: _cover,
                borderRadius: 6,
                showShadow: false,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      song.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: playing ? kuro.accent : palette.textPrimary,
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      song.artist,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: palette.textMuted,
                        fontSize: 12.5,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
