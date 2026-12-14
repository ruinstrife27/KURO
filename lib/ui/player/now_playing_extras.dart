import 'package:flutter/material.dart';

import '../../models/song_model.dart';
import '../../theme/kuro_colors.dart';
import '../../utils/haptics.dart';
import '../widgets/kuro_image.dart';

/// When the player page has room for the extras under and over the
/// controls. A short phone keeps its cover big instead.
abstract final class NowPlayingRoom {
  /// The sung line over the scrubber needs a page this tall...
  static const double lyricLineFrom = 660;

  /// ...and the next-song peek under the controls this tall.
  static const double peekFrom = 720;

  static bool lyricLine(Size page) => page.height >= lyricLineFrom;
  static bool peek(Size page) => page.height >= peekFrom;
}

/// The line being sung, small, over the scrubber, so the words can be
/// followed without opening the lyrics. Empty (no synced lyrics, or a gap
/// between lines) keeps its room so nothing under it jumps.
class NowLyricLine extends StatelessWidget {
  const NowLyricLine({super.key, required this.text, this.onTap});

  final String text;

  /// Opens the lyrics.
  final VoidCallback? onTap;

  static const double height = 26;

  @override
  Widget build(BuildContext context) {
    final kuro = context.kuro;
    final line = text.trim();
    return Semantics(
      button: onTap != null,
      label: line.isEmpty ? null : 'Now singing: $line. Open the lyrics',
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: SizedBox(
          height: MediaQuery.textScalerOf(context).scale(height),
          width: double.infinity,
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 260),
            switchInCurve: Curves.easeOutCubic,
            switchOutCurve: Curves.easeInCubic,
            transitionBuilder: (child, animation) => FadeTransition(
              opacity: animation,
              child: SlideTransition(
                position: Tween<Offset>(
                  begin: const Offset(0, 0.35),
                  end: Offset.zero,
                ).animate(animation),
                child: child,
              ),
            ),
            child: Text(
              line,
              key: ValueKey(line),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: kuro.inkSecondary,
                fontSize: 14,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The song after this one, under the controls: its cover, title and artist.
/// A tap skips to it.
class UpNextPeek extends StatelessWidget {
  const UpNextPeek({super.key, required this.song, required this.onTap});

  final SongModel song;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final kuro = context.kuro;
    return Semantics(
      button: true,
      label: 'Next: ${song.title} by ${song.artist}. Play it now',
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () {
          KuroHaptics.tick();
          onTap();
        },
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Row(
            children: [
              Text(
                'NEXT',
                style: TextStyle(
                  color: kuro.inkMuted,
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 1.2,
                ),
              ),
              const SizedBox(width: 12),
              ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: SizedBox(
                  width: 32,
                  height: 32,
                  child: KuroImage(song.thumbnailUrl, width: 32, height: 32),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text.rich(
                  TextSpan(
                    children: [
                      TextSpan(
                        text: song.title,
                        style: TextStyle(
                          color: kuro.ink,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      TextSpan(
                        text: '  ${song.artist}',
                        style: TextStyle(color: kuro.inkMuted),
                      ),
                    ],
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 14),
                ),
              ),
              Icon(Icons.skip_next_rounded, size: 22, color: kuro.inkMuted),
            ],
          ),
        ),
      ),
    );
  }
}
