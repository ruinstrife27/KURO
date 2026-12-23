import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import '../widgets/text_fit.dart';
import 'package:provider/provider.dart';

import '../../models/artist_hit.dart';
import '../../providers/library_provider.dart';
import '../../services/artist_details_filler.dart';
import '../../services/favorite_artists_rules.dart';
import '../widgets/artist_avatar.dart';
import '../widgets/bouncing_widget.dart';
import 'favorite_artist_lookup.dart';
import 'home_palette.dart';
import 'home_section_title.dart';
import 'see_all/favorite_artists_screen.dart';

/// "Your favorite artists": round portraits of the artists the listener plays
/// and likes most, strongest first. Hidden until there are a few of them.
class FavoriteArtistsSection extends StatefulWidget {
  const FavoriteArtistsSection({super.key, this.filler, this.search});

  /// Finds the portraits of artists the listener does not follow. Tests give a
  /// fake one so nothing is fetched.
  final ArtistDetailsFiller? filler;

  /// Finds an artist's page by name, for one with no page id and no song to go
  /// by. Tests give a fake one.
  final Future<List<ArtistHit>> Function(String query)? search;

  @override
  State<FavoriteArtistsSection> createState() => _FavoriteArtistsSectionState();
}

class _FavoriteArtistsSectionState extends State<FavoriteArtistsSection>
    with FavoriteArtistLookup<FavoriteArtistsSection> {
  @override
  ArtistDetailsFiller? get fillerOverride => widget.filler;

  @override
  Future<List<ArtistHit>> Function(String query)? get searchOverride =>
      widget.search;

  @override
  Widget build(BuildContext context) {
    return Selector<LibraryProvider, List<FavoriteArtist>>(
      selector: (_, library) => FavoriteArtistsRules.pick(
        listened: library.topArtistsOverall,
        favorites: library.favorites,
        history: library.history,
        followed: library.followedArtists,
        blocklist: library.blocklist,
      ),
      shouldRebuild: (a, b) => !listEquals(a, b),
      builder: (context, artists, _) {
        if (artists.isEmpty) return const SizedBox.shrink();
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) fillMissing(artists);
        });
        return Padding(
          padding: const EdgeInsets.only(bottom: 32),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              HomeSectionTitle(
                'Your favorite artists',
                onSeeAll: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => FavoriteArtistsScreen(
                      filler: widget.filler,
                      search: widget.search,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              SizedBox(
                height: scaledRowHeight(context, 184, text: 27.5),
                child: ListView.separated(
                  key: const ValueKey('favorite_artists_row'),
                  padding: const EdgeInsets.symmetric(horizontal: 22),
                  scrollDirection: Axis.horizontal,
                  physics: const BouncingScrollPhysics(),
                  itemCount: artists.length,
                  separatorBuilder: (_, _) => const SizedBox(width: 16),
                  itemBuilder: (context, i) {
                    final artist = artists[i];
                    final image = artist.imageUrl ?? found[artist.key];
                    return _FavoriteCard(
                      artist: artist,
                      imageUrl: image,
                      onTap: () => unawaited(openArtist(artist, image)),
                    );
                  },
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _FavoriteCard extends StatelessWidget {
  const _FavoriteCard({
    required this.artist,
    required this.imageUrl,
    required this.onTap,
  });

  final FavoriteArtist artist;
  final String? imageUrl;
  final VoidCallback onTap;

  /// What sits under the name.
  static String note(FavoriteArtist artist) => favoriteArtistNote(artist);

  @override
  Widget build(BuildContext context) {
    final palette = HomePalette.of(context);
    return BouncingWidget(
      onTap: onTap,
      scaleFactor: 0.95,
      child: Semantics(
        button: true,
        label: 'Open ${artist.name}',
        child: ExcludeSemantics(
          child: SizedBox(
            width: 116,
            child: Column(
              children: [
                ArtistAvatar(name: artist.name, size: 112, imageUrl: imageUrl),
                const SizedBox(height: 10),
                Text(
                  artist.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: palette.textPrimary,
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  note(artist),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: TextStyle(color: palette.textMuted, fontSize: 12.5),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
