import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:provider/provider.dart';

import '../../models/song_model.dart';
import '../../providers/player_provider.dart';
import '../../theme/kuro_colors.dart';
import '../../utils/haptics.dart';
import '../widgets/liquid_glass_toast.dart';
import 'song_selection.dart';

/// A song row that can be swiped: to the right it plays next (and stays), to
/// the left it is removed by [onRemove] (which should offer Undo). Swiping is
/// off while songs are being chosen.
class SongSwipe extends StatelessWidget {
  const SongSwipe({
    super.key,
    required this.song,
    required this.child,
    this.onRemove,
    this.removeIcon = Icons.remove_circle_outline_rounded,
    this.removeLabel = 'Remove',
  });

  final SongModel song;
  final Widget child;

  /// Takes the song out of the list before it returns, so the row can go.
  /// Null: no left swipe.
  final VoidCallback? onRemove;
  final IconData removeIcon;
  final String removeLabel;

  @override
  Widget build(BuildContext context) {
    final kuro = context.kuro;
    final choosing = SongSelectionScope.maybeOf(context)?.active ?? false;
    final DismissDirection direction;
    if (choosing) {
      direction = DismissDirection.none;
    } else if (onRemove == null) {
      direction = DismissDirection.startToEnd;
    } else {
      direction = DismissDirection.horizontal;
    }

    Widget side(Alignment at, IconData icon, String label, Color color) =>
        Container(
          alignment: at,
          padding: const EdgeInsets.symmetric(horizontal: 24),
          color: kuro.tint(0.06),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, color: color, size: 22),
              const SizedBox(width: 8),
              Text(
                label,
                style: TextStyle(
                  color: color,
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        );

    return Semantics(
      customSemanticsActions: choosing
          ? null
          : {
              const CustomSemanticsAction(label: 'Play next'): () =>
                  _playNext(context),
              CustomSemanticsAction(label: removeLabel): ?onRemove,
            },
      child: Dismissible(
        key: ValueKey('swipe_${song.id}'),
        direction: direction,
        // Play next is a nudge, not a removal: a shorter pull does it.
        dismissThresholds: const {DismissDirection.startToEnd: 0.3},
        confirmDismiss: (dir) async {
          if (dir == DismissDirection.startToEnd) {
            _playNext(context);
            return false;
          }
          return true;
        },
        onDismissed: (_) => onRemove?.call(),
        background: side(
          Alignment.centerLeft,
          Icons.queue_play_next_rounded,
          'Play next',
          kuro.ink,
        ),
        secondaryBackground: side(
          Alignment.centerRight,
          removeIcon,
          removeLabel,
          kuro.danger,
        ),
        child: child,
      ),
    );
  }

  void _playNext(BuildContext context) {
    KuroHaptics.light();
    playSongsNext(context.read<PlayerProvider>(), [song]);
    LiquidGlassToast.show(
      context,
      message: 'Plays next',
      subtitle: song.title,
      icon: Icons.queue_play_next_rounded,
    );
  }
}
