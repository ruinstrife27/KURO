import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../models/song_model.dart';
import '../../providers/library_provider.dart';
import '../../providers/player_provider.dart';
import '../../services/home_feed_rules.dart';
import '../widgets/album_art_hero.dart';
import '../widgets/bouncing_widget.dart';
import 'debounced_visibility.dart';
import 'home_palette.dart';

/// "Continue listening": a large card that invites the user to resume.
///
/// It is offered when the app has just been opened, or after the app was away
/// for [HomeFeedRules.heroAwayLimit]. Playing anything (or music already
/// playing) spends the offer, so pausing later does not bring the card back.
/// With no listening history (a fresh install) it is never shown.
class HomeHero extends StatefulWidget {
  const HomeHero({super.key, this.lastPlayed, this.now = DateTime.now});

  /// The song that was playing when the app was last closed, if any.
  final SongModel? lastPlayed;

  /// The clock, so a test can say how long the app was away.
  final DateTime Function() now;

  @override
  State<HomeHero> createState() => _HomeHeroState();
}

class _HomeHeroState extends State<HomeHero> with WidgetsBindingObserver {
  /// The song on the card. Frozen while the card is leaving, so the artwork
  /// does not change under a fade-out when the next track starts.
  SongModel? _song;

  /// Whether the card is on offer. True at start; spent by playing.
  bool _offered = true;

  /// When the app went to the background, while it is there.
  DateTime? _leftAt;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) {
      _leftAt ??= widget.now();
    } else if (state == AppLifecycleState.resumed) {
      final left = _leftAt;
      _leftAt = null;
      if (left == null || _offered) return;
      // Music that kept playing while the app was away is not a return.
      final player = context.read<PlayerProvider>();
      if (player.isPlaying || player.isLoading) return;
      if (HomeFeedRules.heroOfferedAgain(widget.now().difference(left))) {
        setState(() => _offered = true);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = context
        .select<PlayerProvider, ({SongModel? song, bool active})>(
          (p) => (song: p.currentSong, active: p.isPlaying || p.isLoading),
        );
    final library = context.watch<LibraryProvider>();
    final blocked = library.blocklist;
    final recent = library.history
        .where((s) => !blocked.isSongBlocked(s))
        .firstOrNull;
    final currentUnblocked =
        state.song != null && !blocked.isSongBlocked(state.song!)
        ? state.song
        : null;
    final lastUnblocked =
        widget.lastPlayed != null && !blocked.isSongBlocked(widget.lastPlayed!)
        ? widget.lastPlayed
        : null;

    // Music playing or loading spends the offer for this visit.
    if (state.active) _offered = false;

    final song = HomeFeedRules.heroSong(
      current: currentUnblocked,
      lastPlayed: lastUnblocked,
      mostRecentHistory: recent,
    );
    final wanted = HomeFeedRules.heroWanted(
      song: song,
      isActive: state.active,
      offered: _offered,
    );
    if (wanted) _song = song;

    final shown = _song;
    if (shown == null) return const SizedBox.shrink();

    return DebouncedVisibility(
      visible: wanted,
      child: Padding(
        padding: const EdgeInsets.only(bottom: 30),
        child: _HeroCard(song: shown),
      ),
    );
  }
}

class _HeroCard extends StatelessWidget {
  const _HeroCard({required this.song});

  final SongModel song;

  @override
  Widget build(BuildContext context) {
    final palette = HomePalette.of(context);
    final player = context.read<PlayerProvider>();

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: BouncingWidget(
        onTap: () {
          if (player.currentSong?.id == song.id) {
            player.togglePlayPause();
          } else {
            player.playFromSearch(song);
          }
        },
        scaleFactor: 0.98,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'CONTINUE LISTENING',
              style: TextStyle(
                color: palette.textMuted,
                fontSize: 12,
                fontWeight: FontWeight.w700,
                letterSpacing: 1.2,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              song.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: palette.textPrimary,
                fontSize: 24,
                fontWeight: FontWeight.w800,
                letterSpacing: -0.8,
              ),
            ),
            const SizedBox(height: 1),
            Text(
              song.artist,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: palette.textMuted, fontSize: 18),
            ),
            const SizedBox(height: 14),
            // The cover, wide and plain; the play mark sits on it with no button behind it.
            SizedBox(
              height: 230,
              width: double.infinity,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    AlbumArtHero(
                      imageUrl: song.thumbnailUrl,
                      borderRadius: 10,
                      showShadow: false,
                    ),
                    const Positioned(
                      right: 12,
                      bottom: 12,
                      child: Icon(
                        Icons.play_arrow_rounded,
                        color: Colors.white,
                        size: 48,
                        shadows: [
                          Shadow(color: Color(0x99000000), blurRadius: 10),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
