import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../models/song_model.dart';
import '../../providers/library_provider.dart';
import '../../providers/player_provider.dart';
import '../../services/artist_key.dart';
import '../../utils/haptics.dart';
import 'liquid_glass_toast.dart';

/// Blocks [song], purges it from the live queue (skipping immediately if it is
/// currently playing), and shows a frosted toast with an inline `Undo` action.
Future<void> blockSongWithUndo(BuildContext context, SongModel song) async {
  final library = context.read<LibraryProvider>();
  final player = context.read<PlayerProvider?>();
  final overlay = Overlay.maybeOf(context);
  KuroHaptics.medium();

  final undo = await library.blockSong(song);
  if (player != null) {
    unawaited(player.purgeBlockedFromQueue());
  }
  if (!context.mounted) return;
  LiquidGlassToast.show(
    context,
    overlay: overlay,
    message: "Won't play this song",
    subtitle: song.title,
    icon: Icons.block_rounded,
    duration: const Duration(seconds: 4),
    actionLabel: 'Undo',
    onAction: () {
      unawaited(library.undoSongBlock(undo));
    },
  );
}

/// Unblocks [song] and confirms with a frosted toast.
Future<void> unblockSongWithToast(BuildContext context, SongModel song) async {
  final library = context.read<LibraryProvider>();
  final overlay = Overlay.maybeOf(context);
  KuroHaptics.tick();

  await library.unblockSong(song.id);
  if (!context.mounted) return;
  LiquidGlassToast.show(
    context,
    overlay: overlay,
    message: 'Song unblocked',
    subtitle: song.title,
    icon: Icons.check_circle_outline_rounded,
  );
}

/// Blocks an artist, purges their tracks from the live queue (skipping if one
/// is playing now), and shows a frosted toast with an inline `Undo` action.
Future<void> blockArtistWithUndo(
  BuildContext context, {
  required String name,
  String? browseId,
  String? imageUrl,
}) async {
  final cleanName = primaryArtistName(name);
  final displayName = cleanName.isEmpty ? name.trim() : cleanName;
  if (displayName.isEmpty) return;

  final library = context.read<LibraryProvider>();
  final player = context.read<PlayerProvider?>();
  final overlay = Overlay.maybeOf(context);
  KuroHaptics.medium();

  final undo = await library.blockArtist(
    name: displayName,
    browseId: browseId,
    imageUrl: imageUrl,
  );
  if (player != null) {
    unawaited(player.purgeBlockedFromQueue());
  }
  if (!context.mounted) return;
  LiquidGlassToast.show(
    context,
    overlay: overlay,
    message: "Won't play $displayName",
    subtitle: 'Hidden from radio and recommendations',
    icon: Icons.person_off_outlined,
    duration: const Duration(seconds: 4),
    actionLabel: 'Undo',
    onAction: () {
      unawaited(library.undoArtistBlock(undo));
    },
  );
}

/// Unblocks an artist and confirms with a frosted toast.
Future<void> unblockArtistWithToast(
  BuildContext context, {
  required String name,
  String? key,
  String? browseId,
}) async {
  final library = context.read<LibraryProvider>();
  final overlay = Overlay.maybeOf(context);
  KuroHaptics.tick();

  await library.unblockArtist(key: key, browseId: browseId, name: name);
  if (!context.mounted) return;
  LiquidGlassToast.show(
    context,
    overlay: overlay,
    message: 'Unblocked $name',
    icon: Icons.check_circle_outline_rounded,
  );
}

/// Guards a direct song tap: plays normally when [song] is unblocked, or
/// refuses accidental playback and shows a frosted toast with a one-tap
/// `Unblock` action that unblocks and starts playback immediately.
VoidCallback guardBlockedSongTap(
  BuildContext context,
  SongModel song,
  VoidCallback playAction,
) {
  return () {
    final library = context.read<LibraryProvider?>();
    final reason = library?.blocklist.reasonForSong(song);
    if (reason == null || library == null) {
      playAction();
      return;
    }

    KuroHaptics.light();
    final overlay = Overlay.maybeOf(context);
    final artistLabel = reason.artistName ?? primaryArtistName(song.artist);
    LiquidGlassToast.show(
      context,
      overlay: overlay,
      message: reason.isSong
          ? "Blocked · Won't play"
          : '$artistLabel is blocked',
      subtitle: reason.isSong
          ? song.title
          : 'Tap Unblock to play "${song.title}"',
      icon: Icons.block_rounded,
      duration: const Duration(seconds: 4),
      actionLabel: 'Unblock',
      onAction: () async {
        if (reason.isSong) {
          await library.unblockSong(song.id);
        } else {
          await library.unblockArtist(
            key: reason.artistKey,
            name: reason.artistName,
          );
        }
        // If both the song and its artist were blocked, clear any remaining
        // block on this track so the explicit Unblock tap always plays it.
        while (library.isSongBlocked(song)) {
          final next = library.blocklist.reasonForSong(song);
          if (next == null) break;
          if (next.isSong) {
            await library.unblockSong(song.id);
          } else if (next.artistKey != null) {
            await library.unblockArtist(key: next.artistKey);
          } else {
            break;
          }
        }
        if (context.mounted) {
          playAction();
        }
      },
    );
  };
}

/// Shows a one-tap `Unblock` toast when Play, Shuffle, or Radio is tapped on a
/// blocked artist's page.
void promptUnblockArtistToPlay(
  BuildContext context, {
  required String name,
  String? browseId,
  required VoidCallback onUnblocked,
}) {
  final library = context.read<LibraryProvider>();
  final overlay = Overlay.maybeOf(context);
  KuroHaptics.light();
  LiquidGlassToast.show(
    context,
    overlay: overlay,
    message: '$name is blocked',
    subtitle: 'Tap Unblock to play their music',
    icon: Icons.block_rounded,
    duration: const Duration(seconds: 4),
    actionLabel: 'Unblock',
    onAction: () async {
      await library.unblockArtist(browseId: browseId, name: name);
      if (context.mounted) {
        onUnblocked();
      }
    },
  );
}
