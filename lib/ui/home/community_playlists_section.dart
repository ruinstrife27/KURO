import 'dart:async';

import 'package:flutter/material.dart';
import '../widgets/text_fit.dart';
import 'package:provider/provider.dart';

import '../../models/search_results.dart';
import '../../providers/community_playlists_provider.dart';
import '../../providers/library_provider.dart';
import '../screens/playlist_screen.dart';
import '../widgets/album_art_hero.dart';
import '../widgets/bouncing_widget.dart';
import 'home_palette.dart';
import 'home_section_title.dart';
import 'home_skeletons.dart';
import 'see_all/community_playlists_screen.dart';

/// "Community playlists": lists other people made and shared, found from the
/// listener's taste. Shows placeholders while the first row is fetched, and
/// nothing when there is none (no taste yet, or no answer). A tap opens the
/// playlist, where it can be played or kept.
class CommunityPlaylistsSection extends StatefulWidget {
  const CommunityPlaylistsSection({super.key});

  @override
  State<CommunityPlaylistsSection> createState() =>
      _CommunityPlaylistsSectionState();
}

class _CommunityPlaylistsSectionState extends State<CommunityPlaylistsSection> {
  bool _asked = false;

  /// Asks for the row once the library has loaded, since the taste comes from
  /// it. Only the first time; later changes are noticed by the provider.
  void _askOnceLoaded(bool libraryLoading) {
    if (libraryLoading || _asked) return;
    _asked = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      unawaited(
        context.read<CommunityPlaylistsProvider>().ensureLoaded(
          context.read<LibraryProvider>(),
        ),
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    _askOnceLoaded(context.select<LibraryProvider, bool>((l) => l.isLoading));
    final picks = context.select<CommunityPlaylistsProvider, List<PlaylistHit>>(
      (p) => p.picks,
    );
    if (picks.isEmpty) {
      final waiting = context.select<CommunityPlaylistsProvider, bool>(
        (p) => !p.settled,
      );
      return waiting ? const CarouselSkeleton() : const SizedBox.shrink();
    }
    final palette = HomePalette.of(context);

    return Padding(
      padding: const EdgeInsets.only(bottom: 32),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          HomeSectionTitle(
            'Community playlists',
            onSeeAll: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => const CommunityPlaylistsScreen(),
              ),
            ),
          ),
          const SizedBox(height: 12),
          SizedBox(
            height: scaledRowHeight(context, 236, text: 44),
            child: ListView.separated(
              padding: const EdgeInsets.symmetric(horizontal: 22),
              scrollDirection: Axis.horizontal,
              physics: const BouncingScrollPhysics(),
              itemCount: picks.length,
              separatorBuilder: (_, _) => const SizedBox(width: 14),
              itemBuilder: (context, index) {
                final hit = picks[index];
                return BouncingWidget(
                  key: ValueKey('community_${hit.playlistId}'),
                  onTap: () => openPlaylist(
                    context,
                    playlistId: hit.playlistId,
                    title: hit.title,
                    imageUrl: hit.thumbnailUrl,
                    owner: hit.owner,
                  ),
                  scaleFactor: 0.95,
                  child: SizedBox(
                    width: 150,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        ClipRRect(
                          borderRadius: BorderRadius.circular(8),
                          child: AlbumArtHero(
                            imageUrl: hit.thumbnailUrl ?? '',
                            size: 150,
                            borderRadius: 8,
                            showShadow: false,
                          ),
                        ),
                        const SizedBox(height: 9),
                        Text(
                          hit.title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: palette.textPrimary,
                            fontSize: 15,
                            height: 1.2,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 2),
                        if (hit.subtitle.isNotEmpty)
                          Text(
                            hit.subtitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: palette.textMuted,
                              fontSize: 14,
                            ),
                          ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
