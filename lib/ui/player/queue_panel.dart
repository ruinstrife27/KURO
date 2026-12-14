import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../models/song_model.dart';
import '../../providers/player_provider.dart';
import '../../theme/kuro_colors.dart';
import '../../utils/formatters.dart';
import '../../utils/haptics.dart';
import '../glass/glass_kit.dart';
import '../widgets/album_art_hero.dart';
import '../widgets/kuro_loader.dart';
import '../widgets/song_quick_actions.dart';

/// The queue as a face of the player page: the song playing and what is around
/// it, to jump to, reorder by the handle, or sweep away. Songs already played are
/// faint; the playing one is lit and the list opens with it near the top.
///
/// It draws no sheet of its own (the page behind it is the surface), so it is
/// flat: rows, hairline-free, on the page.
class QueuePanel extends StatefulWidget {
  const QueuePanel({super.key});

  /// Height of one row; fixed so the list can open on the playing song.
  static const double rowExtent = 64;

  /// The cover in a row.
  static const double coverSide = 44;

  @override
  State<QueuePanel> createState() => _QueuePanelState();
}

class _QueuePanelState extends State<QueuePanel> {
  late final ScrollController _scroll;

  @override
  void initState() {
    super.initState();
    final player = context.read<PlayerProvider>();
    final from = (player.currentIndex - 1).clamp(0, player.queue.length);
    _scroll = ScrollController(
      initialScrollOffset: from * QueuePanel.rowExtent,
    );
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final kuro = context.kuro;
    final player = context.watch<PlayerProvider>();
    final queue = player.queue;
    final current = player.currentIndex;

    final from = player.queueLabel != null
        ? (player.radioSeed != null
              ? 'From ${player.queueLabel}, then similar songs'
              : 'From ${player.queueLabel}')
        : (player.radioSeed != null
              ? 'Radio from "${player.radioSeed!.title}"'
              : null);
    final after = player.upNextCount;
    final headline = '$after ${after == 1 ? 'song' : 'songs'} after this';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(30, 0, 18, 8),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Queue',
                      style: TextStyle(
                        color: kuro.ink,
                        fontSize: 24,
                        height: 1.1,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -0.6,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      [headline, ?from].join(' · '),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: kuro.inkMuted,
                        fontSize: 13,
                        height: 1.25,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
              if (player.radioSeed != null)
                GlassIconButton(
                  icon: Icons.refresh_rounded,
                  label: 'New radio from this song',
                  size: 46,
                  onTap: player.isLoadingRadio ? null : player.refreshRadio,
                ),
            ],
          ),
        ),
        Expanded(
          child: queue.isEmpty
              ? Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.queue_music_rounded,
                        size: 46,
                        color: kuro.inkMuted,
                      ),
                      const SizedBox(height: 12),
                      Text(
                        'Nothing queued',
                        style: TextStyle(
                          color: kuro.ink,
                          fontSize: 17,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Songs you add will wait here.',
                        style: TextStyle(color: kuro.inkMuted, fontSize: 13.5),
                      ),
                    ],
                  ),
                )
              : ShaderMask(
                  blendMode: BlendMode.dstIn,
                  shaderCallback: (rect) => const LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      Color(0x00000000),
                      Color(0xFF000000),
                      Color(0xFF000000),
                      Color(0x00000000),
                    ],
                    stops: [0.0, 0.04, 0.94, 1.0],
                  ).createShader(rect),
                  child: ReorderableListView.builder(
                    scrollController: _scroll,
                    padding: const EdgeInsets.fromLTRB(22, 4, 14, 24),
                    itemExtent: QueuePanel.rowExtent,
                    physics: const BouncingScrollPhysics(),
                    buildDefaultDragHandles: false,
                    itemCount: queue.length,
                    onReorder: (from, to) =>
                        player.reorderQueue(from, to > from ? to - 1 : to),
                    proxyDecorator: (child, index, animation) => Material(
                      color: Colors.transparent,
                      elevation: 0,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: kuro.tint(0.08),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: child,
                      ),
                    ),
                    footer: player.radioSeed == null
                        ? null
                        : _AutoplayRow(loading: player.isLoadingRadio),
                    itemBuilder: (context, index) => _QueueRow(
                      key: ValueKey('${queue[index].id}_$index'),
                      song: queue[index],
                      index: index,
                      state: index == current
                          ? _RowState.playing
                          : index < current
                          ? _RowState.played
                          : _RowState.waiting,
                      isPlaying: player.isPlaying,
                      onTap: () {
                        KuroHaptics.tick();
                        player.playAt(index);
                      },
                      onRemove: () => player.removeFromQueueAt(index),
                    ),
                  ),
                ),
        ),
      ],
    );
  }
}

/// The last row: similar songs keep coming after the queue ends.
class _AutoplayRow extends StatelessWidget {
  const _AutoplayRow({required this.loading});

  final bool loading;

  @override
  Widget build(BuildContext context) {
    final kuro = context.kuro;
    return SizedBox(
      height: QueuePanel.rowExtent,
      child: Row(
        children: [
          SizedBox(
            width: QueuePanel.coverSide,
            child: Center(
              child: loading
                  ? const KuroLoader(size: 22)
                  : Icon(
                      Icons.all_inclusive_rounded,
                      size: 22,
                      color: kuro.inkMuted,
                    ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              'Similar songs play after this',
              style: TextStyle(
                color: kuro.inkMuted,
                fontSize: 14,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

enum _RowState { played, playing, waiting }

class _QueueRow extends StatelessWidget {
  const _QueueRow({
    super.key,
    required this.song,
    required this.index,
    required this.state,
    required this.isPlaying,
    required this.onTap,
    required this.onRemove,
  });

  final SongModel song;
  final int index;
  final _RowState state;
  final bool isPlaying;
  final VoidCallback onTap;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final kuro = context.kuro;
    final lit = state == _RowState.playing;
    final faint = state == _RowState.played;

    return Dismissible(
      key: ValueKey('dismiss_${song.id}_$index'),
      direction: DismissDirection.endToStart,
      onDismissed: (_) => onRemove(),
      background: Container(
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.only(right: 24),
        child: Icon(Icons.delete_outline_rounded, color: kuro.danger),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: onTap,
        onLongPress: () => showSongQuickActions(context, song, showPlay: false),
        child: Opacity(
          opacity: faint ? 0.5 : 1,
          child: Row(
            children: [
              Stack(
                alignment: Alignment.center,
                children: [
                  AlbumArtHero(
                    imageUrl: song.thumbnailUrl,
                    size: QueuePanel.coverSide,
                    borderRadius: 6,
                    showShadow: false,
                  ),
                  if (lit)
                    Container(
                      width: QueuePanel.coverSide,
                      height: QueuePanel.coverSide,
                      decoration: BoxDecoration(
                        color: kuro.scrim.withOpacity(0.5),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Icon(
                        isPlaying
                            ? Icons.equalizer_rounded
                            : Icons.pause_rounded,
                        color: kuro.ink,
                        size: 20,
                      ),
                    ),
                ],
              ),
              const SizedBox(width: 12),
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
                        color: lit ? kuro.ink : kuro.ink.withOpacity(0.92),
                        fontSize: 16,
                        fontWeight: lit ? FontWeight.w800 : FontWeight.w600,
                        letterSpacing: -0.2,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      song.artist,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: kuro.ink.withOpacity(0.55),
                        fontSize: 13.5,
                      ),
                    ),
                  ],
                ),
              ),
              if (song.duration > Duration.zero)
                Text(
                  Formatters.formatDuration(song.duration),
                  style: TextStyle(color: kuro.inkMuted, fontSize: 12.5),
                ),
              Semantics(
                button: true,
                label: 'Remove from queue',
                child: ExcludeSemantics(
                  child: GestureDetector(
                    key: ValueKey('remove_${song.id}'),
                    behavior: HitTestBehavior.opaque,
                    onTap: () {
                      KuroHaptics.tick();
                      onRemove();
                    },
                    child: SizedBox(
                      width: 40,
                      height: 48,
                      child: Center(
                        child: Icon(
                          Icons.close_rounded,
                          size: 18,
                          color: kuro.ink.withOpacity(0.55),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              ReorderableDragStartListener(
                index: index,
                child: SizedBox(
                  width: 44,
                  height: 48,
                  child: Icon(
                    Icons.drag_handle_rounded,
                    color: kuro.ink.withOpacity(0.4),
                    size: 22,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
