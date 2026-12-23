import 'dart:async';

import '../../theme/kuro_colors.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../models/artist_profile.dart';
import '../../models/song_model.dart';
import '../../models/followed_artist.dart';
import '../../providers/library_provider.dart';
import '../../providers/player_provider.dart';
import '../../services/artist_pick_service.dart';
import '../../services/yt_music_next_client.dart';
import '../home/home_palette.dart';
import '../widgets/block_actions.dart';
import '../widgets/liquid_glass_toast.dart';

/// Play, shuffle, radio and follow for an artist.
class ArtistActions extends StatelessWidget {
  const ArtistActions({
    super.key,
    required this.profile,
    this.client,
    this.queueOverride,
  });

  final ArtistProfile profile;

  /// For tests; defaults to the shared client.
  final YtMusicNextClient? client;

  /// Overrides the queue when playing or shuffling from the artist page.
  final List<SongModel>? queueOverride;

  /// Plays the artist's Mix (songs by them and by similar artists). Falls back
  /// to a radio from their top song when the page has no Mix or it cannot be
  /// fetched. Everything needed from [context] is taken before the first await.
  Future<void> _startRadio(BuildContext context, PlayerProvider player) async {
    final songs = profile.topSongs;
    final seed = profile.radio;
    final label = '${profile.name} Mix';
    LiquidGlassToast.show(context, message: 'Starting $label', icon: Icons.sensors_rounded);

    if (seed != null) {
      try {
        final page = await (client ?? YtMusicNextClient.shared).mix(seed);
        // The page's first song is the one the Mix is built around.
        await player.playSong(page.songs.first, newQueue: page.songs, label: label);
        return;
      } on YtMusicNextException {
        // Falls through to the plain radio below.
      }
    }
    await player.playFromSearch(songs.first);
  }

  @override
  Widget build(BuildContext context) {
    final palette = HomePalette.of(context);
    final songs = profile.topSongs;
    final enabled = songs.isNotEmpty;
    final player = context.read<PlayerProvider>();
    final blocked = context.select<LibraryProvider?, bool>(
      (l) =>
          l?.isArtistBlocked(
            name: profile.name,
            browseId: profile.browseId,
          ) ??
          false,
    );

    void runOrPromptUnblock(VoidCallback action) {
      if (!blocked) {
        action();
        return;
      }
      promptUnblockArtistToPlay(
        context,
        name: profile.name,
        browseId: profile.browseId,
        onUnblocked: action,
      );
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(22, 4, 22, 18),
      child: Row(
        children: [
          Tooltip(
            message: 'Play',
            child: GestureDetector(
              onTap: enabled
                  ? () => runOrPromptUnblock(() {
                      final queue =
                          (queueOverride != null && queueOverride!.isNotEmpty)
                          ? queueOverride!
                          : songs;
                      player.playSong(
                        queue.first,
                        newQueue: queue,
                        label: profile.name,
                      );
                    })
                  : null,
              child: AnimatedOpacity(
                opacity: enabled ? (blocked ? 0.5 : 1) : 0.4,
                duration: const Duration(milliseconds: 200),
                child: Container(
                  width: 58,
                  height: 58,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: palette.primary,
                    boxShadow: [
                      BoxShadow(color: palette.primary.withOpacity(0.35), blurRadius: 16, offset: const Offset(0, 6)),
                    ],
                  ),
                  child: Icon(Icons.play_arrow_rounded, color: context.kuro.onAccent, size: 34),
                ),
              ),
            ),
          ),
          const SizedBox(width: 12),
          _RoundAction(
            icon: Icons.shuffle_rounded,
            tooltip: 'Shuffle',
            palette: palette,
            onTap: enabled
                ? () => runOrPromptUnblock(() {
                    final queue =
                        (queueOverride != null && queueOverride!.isNotEmpty)
                        ? queueOverride!
                        : songs;
                    player.playShuffled(List.of(queue), label: profile.name);
                  })
                : null,
          ),
          const SizedBox(width: 10),
          _RoundAction(
            icon: Icons.sensors_rounded,
            tooltip: 'Start radio',
            palette: palette,
            onTap: enabled
                ? () => runOrPromptUnblock(() => _startRadio(context, player))
                : null,
          ),
          const SizedBox(width: 12),
          // Takes what is left and shrinks its label on a very narrow screen.
          Expanded(
            child: Align(
              alignment: Alignment.centerRight,
              child: _FollowButton(profile: profile, palette: palette),
            ),
          ),
        ],
      ),
    );
  }
}

class _RoundAction extends StatelessWidget {
  const _RoundAction({required this.icon, required this.tooltip, required this.palette, required this.onTap});

  final IconData icon;
  final String tooltip;
  final HomePalette palette;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: GestureDetector(
        onTap: onTap,
        child: AnimatedOpacity(
          opacity: onTap == null ? 0.4 : 1,
          duration: const Duration(milliseconds: 200),
          child: Container(
            width: 48,
            height: 48,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(color: palette.textMuted.withOpacity(0.45), width: 1),
            ),
            child: Icon(icon, color: palette.textPrimary, size: 22),
          ),
        ),
      ),
    );
  }
}

class _FollowButton extends StatelessWidget {
  const _FollowButton({required this.profile, required this.palette});

  final ArtistProfile profile;
  final HomePalette palette;

  @override
  Widget build(BuildContext context) {
    final blocked = context.select<LibraryProvider?, bool>(
      (l) =>
          l?.isArtistBlocked(
            name: profile.name,
            browseId: profile.browseId,
          ) ??
          false,
    );
    if (blocked) {
      final danger = context.kuro.danger;
      return AnimatedContainer(
        duration: const Duration(milliseconds: 250),
        curve: Curves.easeOutCubic,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(24),
          color: danger.withOpacity(0.14),
          border: Border.all(color: danger.withOpacity(0.8)),
        ),
        child: TextButton(
          onPressed: () => unawaited(
            unblockArtistWithToast(
              context,
              name: profile.name,
              browseId: profile.browseId,
            ),
          ),
          style: TextButton.styleFrom(
            minimumSize: const Size(48, 48),
            padding: const EdgeInsets.symmetric(horizontal: 18),
            foregroundColor: danger,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(24),
            ),
          ),
          child: const FittedBox(
            fit: BoxFit.scaleDown,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.block_rounded, size: 17),
                SizedBox(width: 6),
                Text('Blocked', style: TextStyle(fontWeight: FontWeight.w800)),
              ],
            ),
          ),
        ),
      );
    }

    final following = context.select<LibraryProvider, bool>((l) => l.isFollowing(profile.browseId));
    return AnimatedContainer(
      duration: const Duration(milliseconds: 250),
      curve: Curves.easeOutCubic,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(24),
        color: following ? palette.primary.withOpacity(0.18) : Colors.transparent,
        border: Border.all(color: following ? palette.primary : palette.textMuted.withOpacity(0.45)),
      ),
      child: TextButton(
        onPressed: () => context.read<LibraryProvider>().toggleFollow(
              FollowedArtist(
                browseId: profile.browseId,
                name: profile.name,
                imageUrl: profile.portraitUrl(),
                audience: ArtistPickService.audienceLabel(profile.monthlyAudience),
              ),
            ),
        style: TextButton.styleFrom(
          minimumSize: const Size(48, 48),
          padding: const EdgeInsets.symmetric(horizontal: 18),
          foregroundColor: following ? palette.primary : palette.textPrimary,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        ),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (following) ...[
                const Icon(Icons.check_rounded, size: 18),
                const SizedBox(width: 6),
              ],
              Text(following ? 'Following' : 'Follow', style: const TextStyle(fontWeight: FontWeight.w800)),
            ],
          ),
        ),
      ),
    );
  }
}
