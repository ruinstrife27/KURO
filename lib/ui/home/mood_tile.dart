import '../widgets/kuro_image.dart';
import 'package:flutter/material.dart';

import '../../models/personal_mood.dart';
import '../screens/mood_genre_detail_screen.dart';
import '../widgets/bouncing_widget.dart';
import '../widgets/wave_art.dart';

/// One Moods & Moments tile. A small caps label says why it is there, the title
/// is set large, and the art is the listener's own covers fanned like records,
/// or, when there are none, sound waves drawn in the tile's colour.
class MoodTile extends StatelessWidget {
  const MoodTile({super.key, required this.mood, this.onClosed});

  final PersonalMood mood;

  /// Called when the page the tile opened is closed.
  final VoidCallback? onClosed;

  Future<void> _open(BuildContext context) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => MoodGenreDetailScreen(
          title: mood.title,
          query: mood.query,
          coverImages: mood.covers,
          gradient: [mood.color, mood.color.withOpacity(0.8)],
          initialTracks: mood.songs.isEmpty ? null : mood.songs,
          seed: mood.seed,
          moodId: mood.id,
        ),
      ),
    );
    onClosed?.call();
  }

  @override
  Widget build(BuildContext context) {
    final base = mood.color;
    return BouncingWidget(
      onTap: () => _open(context),
      scaleFactor: 0.96,
      child: Container(
        decoration: BoxDecoration(borderRadius: BorderRadius.circular(10)),
        clipBehavior: Clip.antiAlias,
        child: Stack(
          fit: StackFit.expand,
          children: [
            DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [
                    Color.lerp(base, Colors.black, 0.10)!,
                    Color.lerp(base, Colors.black, 0.62)!,
                  ],
                ),
              ),
            ),
            // Art on the right.
            Positioned(
              right: 0,
              top: 0,
              bottom: 0,
              width: 96,
              child: mood.covers.isEmpty
                  ? WaveArt(seed: mood.id.hashCode)
                  : _CoverFan(covers: mood.covers, fallback: base),
            ),
            // Keeps the words readable over the art.
            DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.centerLeft,
                  end: Alignment.centerRight,
                  colors: [Colors.black.withOpacity(0.28), Colors.transparent],
                  stops: const [0, 0.7],
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(13, 11, 13, 11),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    mood.tag,
                    maxLines: 1,
                    style: TextStyle(
                      color: Colors.white.withOpacity(0.72),
                      fontSize: 10,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 1.1,
                    ),
                  ),
                  const Spacer(),
                  Text(
                    mood.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 17,
                      height: 1.05,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.4,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    mood.subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: Colors.white.withOpacity(0.78),
                      fontSize: 12,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Up to three covers laid over each other and fanned, the nearest on top.
class _CoverFan extends StatelessWidget {
  const _CoverFan({required this.covers, required this.fallback});

  final List<String> covers;
  final Color fallback;

  static const _angles = [-0.20, 0.04, 0.24];
  static const _offsets = [Offset(-22, 8), Offset(-8, -4), Offset(6, 12)];

  @override
  Widget build(BuildContext context) {
    final shown = covers.take(3).toList();
    return Stack(
      clipBehavior: Clip.hardEdge,
      alignment: Alignment.center,
      children: [
        for (var i = 0; i < shown.length; i++)
          Transform.translate(
            offset: _offsets[i + (3 - shown.length)] + const Offset(10, 0),
            child: Transform.rotate(
              angle: _angles[i + (3 - shown.length)],
              child: Container(
                width: 58,
                height: 58,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: Colors.white.withOpacity(0.22),
                    width: 1,
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withOpacity(0.35),
                      blurRadius: 8,
                      offset: const Offset(0, 3),
                    ),
                  ],
                ),
                clipBehavior: Clip.antiAlias,
                child: KuroImage(
                  shown[i],
                  width: 58,
                  height: 58,
                  fallback: ColoredBox(color: fallback),
                ),
              ),
            ),
          ),
      ],
    );
  }
}
