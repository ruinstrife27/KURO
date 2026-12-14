import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../models/search_results.dart';
import '../../../providers/community_playlists_provider.dart';
import '../../../providers/library_provider.dart';
import '../../../theme/kuro_colors.dart';
import '../../screens/playlist_screen.dart';
import '../../widgets/bouncing_widget.dart';
import '../../widgets/kuro_image.dart';
import 'see_all_scaffold.dart';

/// "See all" of Community playlists: the lists other people made and shared,
/// found from the listener's taste, a few dozen in a grid. Pull down to look
/// again. A tap opens the playlist, where it can be played or kept.
class CommunityPlaylistsScreen extends StatelessWidget {
  const CommunityPlaylistsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<CommunityPlaylistsProvider>();
    final hits = provider.allPicks;
    final library = context.read<LibraryProvider>();
    return SeeAllScaffold(
      title: 'Community playlists',
      subtitle: hits.isEmpty
          ? null
          : (hits.length == 1 ? '1 playlist' : '${hits.length} playlists'),
      onRefresh: () => provider.refresh(library),
      slivers: [
        if (hits.isEmpty && !provider.settled)
          const SeeAllLoading()
        else if (hits.isEmpty)
          const SeeAllEmpty(
            message: 'Nothing found yet. Play a few songs and pull down.',
          )
        else
          SeeAllGrid(
            itemCount: hits.length,
            textHeight: 64,
            itemBuilder: (context, i) => _CommunityTile(hit: hits[i]),
          ),
      ],
    );
  }
}

class _CommunityTile extends StatelessWidget {
  const _CommunityTile({required this.hit});

  final PlaylistHit hit;

  @override
  Widget build(BuildContext context) {
    final kuro = context.kuro;
    return BouncingWidget(
      key: ValueKey('see_all_community_${hit.playlistId}'),
      onTap: () => openPlaylist(
        context,
        playlistId: hit.playlistId,
        title: hit.title,
        imageUrl: hit.thumbnailUrl,
        owner: hit.owner,
      ),
      scaleFactor: 0.96,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          AspectRatio(
            aspectRatio: 1,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: KuroImage(hit.thumbnailUrl ?? ''),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            hit.title,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: kuro.ink,
              fontSize: 15,
              height: 1.2,
              fontWeight: FontWeight.w700,
            ),
          ),
          if (hit.subtitle.isNotEmpty)
            Text(
              hit.subtitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: kuro.inkMuted, fontSize: 13.5),
            ),
        ],
      ),
    );
  }
}
