import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../models/blocked_content.dart';
import '../../providers/library_provider.dart';
import '../../theme/kuro_colors.dart';
import '../../utils/haptics.dart';
import '../glass/glass_kit.dart';
import '../screens/artist_screen.dart';
import '../widgets/album_art_hero.dart';
import '../widgets/artist_avatar.dart';
import '../widgets/liquid_glass_toast.dart';
import 'settings_widgets.dart';

/// Compact summary shown on the Settings row ("None", "2 artists · 1 song").
String formatBlockedSummary(LibraryProvider library) {
  final artists = library.blockedArtists.length;
  final songs = library.blockedSongs.length;
  if (artists == 0 && songs == 0) return 'None';
  final parts = <String>[
    if (artists > 0) artists == 1 ? '1 artist' : '$artists artists',
    if (songs > 0) songs == 1 ? '1 song' : '$songs songs',
  ];
  return parts.join(' · ');
}

void openBlockedContent(BuildContext context) {
  Navigator.of(context).push(
    MaterialPageRoute<void>(builder: (_) => const BlockedContentScreen()),
  );
}

/// Settings page listing every blocked artist and song with one-tap Unblock.
class BlockedContentScreen extends StatelessWidget {
  const BlockedContentScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final library = context.watch<LibraryProvider>();
    final artists = library.blockedArtists;
    final songs = library.blockedSongs;
    final kuro = context.kuro;

    return SettingsFrame(
      title: 'Blocked',
      onBack: () => Navigator.of(context).maybePop(),
      children: [
        if (artists.isEmpty && songs.isEmpty)
          SettingsCard(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 36),
            children: [
              Column(
                children: [
                  Icon(Icons.block_rounded, size: 38, color: kuro.inkMuted),
                  const SizedBox(height: 12),
                  Text(
                    'Nothing blocked',
                    style: TextStyle(
                      color: kuro.ink,
                      fontSize: 18,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Artists and songs you choose not to hear show up here so '
                    'you can unblock them any time.',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: kuro.inkMuted,
                      fontSize: 14,
                      height: 1.35,
                    ),
                  ),
                ],
              ),
            ],
          )
        else ...[
          if (artists.isNotEmpty) ...[
            SettingsCaption('ARTISTS · ${artists.length}'),
            SettingsCard(
              children: [
                for (final artist in artists)
                  _BlockedArtistRow(
                    key: ValueKey('blocked_artist_${artist.key}'),
                    artist: artist,
                  ),
              ],
            ),
          ],
          if (songs.isNotEmpty) ...[
            SettingsCaption('SONGS · ${songs.length}'),
            SettingsCard(
              children: [
                for (final song in songs)
                  _BlockedSongRow(
                    key: ValueKey('blocked_song_${song.id}'),
                    song: song,
                  ),
              ],
            ),
          ],
          const SettingsFooter(
            'Blocked artists and songs are skipped in playlists and albums, '
            'and left out of Smart Radio, mixes, and Home recommendations.',
          ),
        ],
      ],
    );
  }
}

class _BlockedArtistRow extends StatelessWidget {
  const _BlockedArtistRow({super.key, required this.artist});

  final BlockedArtist artist;

  @override
  Widget build(BuildContext context) {
    final kuro = context.kuro;
    final browseId = artist.browseId;
    return SettingsRow(
      leading: ArtistAvatar(
        name: artist.name,
        size: 44,
        imageUrl: artist.imageUrl,
      ),
      title: artist.name,
      detail: 'Hidden from radio and mixes',
      chevron: false,
      onTap: browseId == null || browseId.isEmpty
          ? null
          : () => openArtist(
              context,
              browseId: browseId,
              name: artist.name,
              imageUrl: artist.imageUrl,
            ),
      trailing: FlatTextButton(
        label: 'Unblock',
        color: kuro.accent,
        fontSize: 14.5,
        onTap: () {
          KuroHaptics.tick();
          final library = context.read<LibraryProvider>();
          final overlay = Overlay.maybeOf(context);
          unawaited(
            library
                .unblockArtist(
                  key: artist.key,
                  browseId: artist.browseId,
                  name: artist.name,
                )
                .then((_) {
                  if (context.mounted) {
                    LiquidGlassToast.show(
                      context,
                      overlay: overlay,
                      message: 'Unblocked ${artist.name}',
                      icon: Icons.check_circle_outline_rounded,
                    );
                  }
                }),
          );
        },
      ),
    );
  }
}

class _BlockedSongRow extends StatelessWidget {
  const _BlockedSongRow({super.key, required this.song});

  final BlockedSong song;

  @override
  Widget build(BuildContext context) {
    final kuro = context.kuro;
    return SettingsRow(
      leading: AlbumArtHero(
        imageUrl: song.thumbnailUrl,
        size: 44,
        borderRadius: 8,
        showShadow: false,
      ),
      title: song.title,
      detail: song.artist,
      chevron: false,
      trailing: FlatTextButton(
        label: 'Unblock',
        color: kuro.accent,
        fontSize: 14.5,
        onTap: () {
          KuroHaptics.tick();
          final library = context.read<LibraryProvider>();
          final overlay = Overlay.maybeOf(context);
          unawaited(
            library.unblockSong(song.id).then((_) {
              if (context.mounted) {
                LiquidGlassToast.show(
                  context,
                  overlay: overlay,
                  message: 'Song unblocked',
                  subtitle: song.title,
                  icon: Icons.check_circle_outline_rounded,
                );
              }
            }),
          );
        },
      ),
    );
  }
}
