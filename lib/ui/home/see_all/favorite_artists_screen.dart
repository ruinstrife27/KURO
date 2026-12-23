import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../models/artist_hit.dart';
import '../../../providers/library_provider.dart';
import '../../../services/artist_details_filler.dart';
import '../../../services/favorite_artists_rules.dart';
import '../../../theme/kuro_colors.dart';
import '../../artist/follow_artist_chip.dart';
import '../../widgets/artist_avatar.dart';
import '../../widgets/bouncing_widget.dart';
import '../favorite_artist_lookup.dart';
import 'see_all_scaffold.dart';

/// Most artists on the page.
const int favoriteArtistsPageLimit = 40;

/// "See all" of Your favorite artists: the artists the listener plays and likes
/// most, strongest first, as a ranked list. A tap opens the artist.
class FavoriteArtistsScreen extends StatefulWidget {
  const FavoriteArtistsScreen({super.key, this.filler, this.search});

  /// Tests give a fake one so nothing is fetched.
  final ArtistDetailsFiller? filler;
  final Future<List<ArtistHit>> Function(String query)? search;

  @override
  State<FavoriteArtistsScreen> createState() => _FavoriteArtistsScreenState();
}

class _FavoriteArtistsScreenState extends State<FavoriteArtistsScreen>
    with FavoriteArtistLookup<FavoriteArtistsScreen> {
  @override
  ArtistDetailsFiller? get fillerOverride => widget.filler;

  @override
  Future<List<ArtistHit>> Function(String query)? get searchOverride =>
      widget.search;

  @override
  Widget build(BuildContext context) {
    final library = context.watch<LibraryProvider>();
    final artists = FavoriteArtistsRules.pick(
      listened: library.topArtistsOverall,
      favorites: library.favorites,
      history: library.history,
      followed: library.followedArtists,
      max: favoriteArtistsPageLimit,
      blocklist: library.blocklist,
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) fillMissing(artists);
    });
    return SeeAllScaffold(
      title: 'Your favorite artists',
      subtitle: artists.isEmpty
          ? null
          : (artists.length == 1 ? '1 artist' : '${artists.length} artists'),
      slivers: [
        if (artists.isEmpty)
          const SeeAllEmpty(
            icon: Icons.person_outline_rounded,
            message: 'Listen to a few artists and your favorites show here.',
          )
        else
          SliverList(
            delegate: SliverChildBuilderDelegate((context, i) {
              final artist = artists[i];
              final image = artist.imageUrl ?? found[artist.key];
              return _ArtistRow(
                key: ValueKey('favorite_row_${artist.key}'),
                rank: i + 1,
                artist: artist,
                imageUrl: image,
                onTap: () => unawaited(openArtist(artist, image)),
                resolveId: () => resolveBrowseId(artist),
              );
            }, childCount: artists.length),
          ),
      ],
    );
  }
}

class _ArtistRow extends StatelessWidget {
  const _ArtistRow({
    super.key,
    required this.rank,
    required this.artist,
    required this.imageUrl,
    required this.onTap,
    required this.resolveId,
  });

  final int rank;
  final FavoriteArtist artist;
  final String? imageUrl;
  final VoidCallback onTap;
  final Future<String?> Function() resolveId;

  @override
  Widget build(BuildContext context) {
    final kuro = context.kuro;
    return BouncingWidget(
      onTap: onTap,
      scaleFactor: 0.98,
      child: Semantics(
        button: true,
        label: 'Open ${artist.name}',
        child: ExcludeSemantics(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 8),
            child: Row(
              children: [
                SizedBox(
                  width: 30,
                  child: Text(
                    '$rank',
                    style: TextStyle(
                      color: rank <= 3 ? kuro.accent : kuro.inkMuted,
                      fontSize: 17,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                ),
                ArtistAvatar(name: artist.name, size: 56, imageUrl: imageUrl),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        artist.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: kuro.ink,
                          fontSize: 16.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        favoriteArtistNote(artist),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: kuro.inkMuted, fontSize: 13.5),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                FollowArtistChip(
                  browseId: artist.browseId ?? '',
                  name: artist.name,
                  imageUrl: imageUrl,
                  resolveId: resolveId,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
