import 'package:flutter/material.dart';

import '../../providers/player_provider.dart';
import '../../theme/kuro_colors.dart';
import '../../utils/haptics.dart';
import '../glass/glass_kit.dart';
import '../widgets/custom_equalizer_sheet.dart';
import '../widgets/bouncing_widget.dart';
import 'now_playing_parts.dart';
import 'track_actions.dart';

/// The bottom row of the player page: the lyrics key at the left, the queue key
/// at the right, and between them one quiet capsule of the playback keys
/// (shuffle, repeat, tools). The face that is open is lit.
class PlayerActionRow extends StatelessWidget {
  const PlayerActionRow({
    super.key,
    required this.player,
    required this.lyricsOn,
    required this.onLyrics,
    required this.onQueue,
    this.queueOn = false,
  });

  final PlayerProvider player;
  final bool lyricsOn;
  final bool queueOn;
  final VoidCallback onLyrics;
  final VoidCallback onQueue;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        LitKey(
          icon: Icons.lyrics_outlined,
          litIcon: Icons.lyrics_rounded,
          label: 'Lyrics',
          on: lyricsOn,
          onTap: onLyrics,
        ),
        Expanded(
          child: Center(
            // Shrinks a little on a very narrow screen (a foldable's cover).
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: ActionCapsule(
                segments: [
                  CapsuleSegment(
                    icon: Icons.shuffle_rounded,
                    label: 'Shuffle',
                    lit: player.isShuffle,
                    onTap: player.toggleShuffle,
                  ),
                  CapsuleSegment(
                    icon: player.repeatMode == RepeatMode.one
                        ? Icons.repeat_one_rounded
                        : Icons.repeat_rounded,
                    label: 'Repeat',
                    lit: player.repeatMode != RepeatMode.off,
                    onTap: player.toggleRepeat,
                  ),
                  if (queueOn)
                    // On the queue face the third key is the radio: lit while
                    // similar songs are being added, and a press asks for a new one.
                    CapsuleSegment(
                      icon: Icons.all_inclusive_rounded,
                      label: 'Autoplay',
                      lit: player.radioSeed != null,
                      onTap: () {
                        if (player.radioSeed != null &&
                            !player.isLoadingRadio) {
                          player.refreshRadio();
                        }
                      },
                    )
                  else
                    CapsuleSegment(
                      icon: Icons.tune_rounded,
                      label: 'Playback tools',
                      lit:
                          player.playbackSpeed != 1.0 ||
                          player.sleepTimerRemaining != null ||
                          player.stopAtEndOfSong,
                      onTap: () => showPlaybackTools(context, player),
                    ),
                ],
              ),
            ),
          ),
        ),
        LitKey(
          icon: Icons.queue_music_outlined,
          litIcon: Icons.queue_music_rounded,
          label: 'Up next',
          on: queueOn,
          onTap: onQueue,
        ),
      ],
    );
  }
}

/// A key at the end of the bottom row: a 26 dp glyph in a 44 dp box. While its
/// face is open a rounded tile is lit behind the glyph, which turns dark on it.
class LitKey extends StatelessWidget {
  const LitKey({
    super.key,
    required this.icon,
    required this.litIcon,
    required this.label,
    required this.on,
    required this.onTap,
  });

  final IconData icon;
  final IconData litIcon;
  final String label;
  final bool on;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final kuro = context.kuro;
    return Semantics(
      button: true,
      selected: on,
      label: label,
      child: ExcludeSemantics(
        child: Tooltip(
          message: label,
          child: BouncingWidget(
            onTap: () {
              KuroHaptics.tick();
              onTap();
            },
            scaleFactor: 0.9,
            child: SizedBox(
              width: 48,
              height: 48,
              child: Center(
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 200),
                  curve: Curves.easeOutCubic,
                  width: 35,
                  height: 35,
                  decoration: BoxDecoration(
                    color: on ? kuro.ink.withOpacity(0.62) : Colors.transparent,
                    borderRadius: BorderRadius.circular(7),
                  ),
                  child: Icon(
                    on ? litIcon : icon,
                    size: 26,
                    color: on ? kuro.background : kuro.inkSecondary,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// One key of the capsule.
class CapsuleSegment {
  const CapsuleSegment({
    required this.icon,
    required this.label,
    required this.onTap,
    this.lit = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  /// On: a setting that is not at rest (shuffle on, a timer running).
  final bool lit;
}

/// A quiet capsule of keys: 44 dp tall, a soft fill, fully rounded ends, a hair
/// line between the keys, and a stronger fill behind a key that is on.
class ActionCapsule extends StatelessWidget {
  const ActionCapsule({super.key, required this.segments});

  final List<CapsuleSegment> segments;

  /// The width of one key.
  static const double segmentWidth = 52;

  static const double height = 44;

  @override
  Widget build(BuildContext context) {
    final kuro = context.kuro;
    return Container(
      height: height,
      decoration: BoxDecoration(
        color: kuro.tint(0.12),
        borderRadius: BorderRadius.circular(height / 2),
      ),
      clipBehavior: Clip.antiAlias,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < segments.length; i++) ...[
            if (i > 0) Container(width: 1, height: 20, color: kuro.tint(0.20)),
            _Segment(segment: segments[i]),
          ],
        ],
      ),
    );
  }
}

class _Segment extends StatelessWidget {
  const _Segment({required this.segment});

  final CapsuleSegment segment;

  @override
  Widget build(BuildContext context) {
    final kuro = context.kuro;
    return Semantics(
      button: true,
      selected: segment.lit,
      toggled: segment.lit,
      label: segment.label,
      child: ExcludeSemantics(
        child: Tooltip(
          message: segment.label,
          child: BouncingWidget(
            onTap: () {
              KuroHaptics.tick();
              segment.onTap();
            },
            scaleFactor: 0.94,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 200),
              width: ActionCapsule.segmentWidth,
              height: ActionCapsule.height,
              color: segment.lit ? kuro.tint(0.14) : Colors.transparent,
              child: Icon(
                segment.icon,
                size: 22,
                color: segment.lit ? kuro.ink : kuro.inkSecondary,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The sheet behind the capsule's tools key: how fast the song plays, the sleep
/// timer and the equalizer.
Future<void> showPlaybackTools(BuildContext context, PlayerProvider player) {
  return showGlassSheet<void>(
    context,
    title: 'Playback',
    scrollControlled: false,
    builder: (ctx) => _PlaybackTools(host: context, player: player),
  );
}

class _PlaybackTools extends StatelessWidget {
  const _PlaybackTools({required this.host, required this.player});

  final BuildContext host;
  final PlayerProvider player;

  @override
  Widget build(BuildContext context) {
    final kuro = context.kuro;
    return ListenableBuilder(
      listenable: player,
      builder: (context, _) {
        final speed = player.playbackSpeed;
        final timer = player.sleepTimerRemaining;
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
              child: Text(
                'Speed',
                style: TextStyle(
                  color: kuro.inkMuted,
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            Row(
              children: [
                for (final choice in PlayerProvider.speedChoices)
                  Expanded(
                    child: Semantics(
                      button: true,
                      selected: (speed - choice).abs() < 0.001,
                      label: 'Speed ${speedLabel(choice)}',
                      child: ExcludeSemantics(
                        child: BouncingWidget(
                          onTap: () {
                            KuroHaptics.tick();
                            player.setPlaybackSpeed(choice);
                          },
                          scaleFactor: 0.95,
                          child: Container(
                            height: 48,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              border: Border(
                                bottom: BorderSide(
                                  color: (speed - choice).abs() < 0.001
                                      ? kuro.ink
                                      : kuro.divider,
                                  width: (speed - choice).abs() < 0.001
                                      ? 2
                                      : 0.8,
                                ),
                              ),
                            ),
                            child: Text(
                              speedLabel(choice),
                              style: TextStyle(
                                color: (speed - choice).abs() < 0.001
                                    ? kuro.ink
                                    : kuro.inkMuted,
                                fontSize: 16,
                                fontWeight: (speed - choice).abs() < 0.001
                                    ? FontWeight.w800
                                    : FontWeight.w600,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            _ToolRow(
              label: 'Sleep timer',
              icon: timer == null && !player.stopAtEndOfSong
                  ? Icons.bedtime_outlined
                  : Icons.bedtime_rounded,
              value: player.stopAtEndOfSong
                  ? 'Song end'
                  : (timer == null ? 'Off' : sleepLabel(timer)),
              onTap: () {
                Navigator.pop(context);
                if (host.mounted) showSleepTimerSheet(host, player);
              },
            ),
            _ToolRow(
              label: 'Equalizer',
              icon: Icons.tune_rounded,
              value: !player.equalizerSupported
                  ? 'Not available'
                  : player.isEqualizerEnabled
                  ? player.equalizerPreset
                  : 'Off',
              onTap: () {
                Navigator.pop(context);
                if (host.mounted) CustomEqualizerSheet.show(host);
              },
            ),
          ],
        );
      },
    );
  }
}

/// One row of the Playback sheet: an icon, a name, how it is set and a chevron.
class _ToolRow extends StatelessWidget {
  const _ToolRow({
    required this.label,
    required this.icon,
    required this.value,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final String value;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final kuro = context.kuro;
    return Semantics(
      button: true,
      label: label,
      child: ExcludeSemantics(
        child: BouncingWidget(
          onTap: onTap,
          scaleFactor: 0.98,
          child: Container(
            height: 56,
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Row(
              children: [
                Icon(icon, size: 22, color: kuro.ink),
                const SizedBox(width: 14),
                Expanded(
                  child: Text(
                    label,
                    style: TextStyle(
                      color: kuro.ink,
                      fontSize: 17,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                Flexible(
                  child: Text(
                    value,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: kuro.inkMuted,
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                const SizedBox(width: 4),
                Icon(
                  Icons.chevron_right_rounded,
                  size: 20,
                  color: kuro.inkMuted,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
