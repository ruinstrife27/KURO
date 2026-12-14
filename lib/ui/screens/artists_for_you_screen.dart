import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../models/artist_profile.dart';
import '../../models/artist_suggestion.dart';
import '../../providers/artists_for_you_provider.dart';
import '../../providers/library_provider.dart';
import '../../services/artist_groups.dart';
import '../../services/yt_music_next_client.dart';
import '../../theme/kuro_colors.dart';
import '../artist/follow_artist_chip.dart';
import '../glass/glass_kit.dart';
import '../home/see_all/see_all_scaffold.dart';
import '../widgets/artist_avatar.dart';
import '../widgets/bouncing_widget.dart';
import '../widgets/kuro_image.dart';
import '../widgets/kuro_loader.dart';
import 'artist_screen.dart';

/// "See all" of Artists you might like: the best suggestion large at the top,
/// then the others in groups ("Because you listen to X", more to explore,
/// popular in a genre) of round portraits, each with a Follow button. A button
/// at the end looks for more artists.
class ArtistsForYouScreen extends StatefulWidget {
  const ArtistsForYouScreen({super.key, this.profileLoader});

  /// Loads an artist's page, for the banner of the top pick. Tests give a fake
  /// one so nothing is fetched.
  final Future<ArtistProfile> Function(String browseId)? profileLoader;

  /// Replaces the loader for every page opened without one (such as from Home).
  /// For tests.
  @visibleForTesting
  static Future<ArtistProfile> Function(String browseId)?
  profileLoaderForTesting;

  @override
  State<ArtistsForYouScreen> createState() => _ArtistsForYouScreenState();
}

class _ArtistsForYouScreenState extends State<ArtistsForYouScreen> {
  /// What the last "Find more artists" found, when it found nothing new.
  String? _note;

  Future<void> _findMore() async {
    final provider = context.read<ArtistsForYouProvider>();
    final library = context.read<LibraryProvider>();
    setState(() => _note = null);
    final added = await provider.findMore(library);
    if (!mounted) return;
    setState(() {
      _note = added == 0 ? 'No new artists this time. Try again later.' : null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<ArtistsForYouProvider>();
    final all = provider.suggestions;
    final hero = ArtistGroups.hero(all);
    final groups = ArtistGroups.build(all);
    return SeeAllScaffold(
      title: 'Artists you might like',
      subtitle: all.isEmpty
          ? null
          : (all.length == 1 ? '1 artist' : '${all.length} artists'),
      onRefresh: () => provider.refresh(context.read<LibraryProvider>()),
      slivers: [
        if (hero == null)
          provider.isLoading
              ? const SeeAllLoading()
              : const SeeAllEmpty(
                  icon: Icons.person_search_rounded,
                  message: 'Play some music and suggestions will show up here',
                )
        else ...[
          SliverToBoxAdapter(
            child: _HeroCard(
              suggestion: hero,
              profileLoader:
                  widget.profileLoader ??
                  ArtistsForYouScreen.profileLoaderForTesting ??
                  YtMusicNextClient.shared.artistProfile,
            ),
          ),
          for (final group in groups) ...[
            SliverToBoxAdapter(child: _GroupTitle(group: group)),
            SeeAllGrid(
              columns: 3,
              itemCount: group.items.length,
              textHeight: 84,
              itemBuilder: (context, i) => _ArtistTile(
                key: ValueKey('artist_${group.items[i].browseId}'),
                suggestion: group.items[i],
              ),
            ),
          ],
          SliverToBoxAdapter(
            child: _FindMore(
              busy: provider.isFindingMore,
              note: _note,
              onTap: () => unawaited(_findMore()),
            ),
          ),
        ],
      ],
    );
  }
}

void _open(BuildContext context, ArtistSuggestion s) => openArtist(
  context,
  browseId: s.browseId,
  name: s.name,
  imageUrl: s.thumbnailUrl,
);

/// The best suggestion, large: portrait, name, why, audience and Follow. Once
/// the artist's page has loaded, its banner fills the card behind the words.
class _HeroCard extends StatefulWidget {
  const _HeroCard({required this.suggestion, required this.profileLoader});

  final ArtistSuggestion suggestion;
  final Future<ArtistProfile> Function(String browseId) profileLoader;

  @override
  State<_HeroCard> createState() => _HeroCardState();
}

class _HeroCardState extends State<_HeroCard> {
  String? _banner;

  @override
  void initState() {
    super.initState();
    unawaited(_loadBanner());
  }

  @override
  void didUpdateWidget(_HeroCard old) {
    super.didUpdateWidget(old);
    if (old.suggestion.browseId != widget.suggestion.browseId) {
      _banner = null;
      unawaited(_loadBanner());
    }
  }

  /// Asks for the artist's page (kept by the client, so it costs little the
  /// second time) and takes its banner. Without one the card stays plain.
  Future<void> _loadBanner() async {
    final id = widget.suggestion.browseId;
    try {
      final profile = await widget
          .profileLoader(id)
          .timeout(const Duration(seconds: 8));
      final url = profile.bannerUrl;
      if (!mounted || id != widget.suggestion.browseId) return;
      if (url != null && url.isNotEmpty) setState(() => _banner = url);
    } catch (_) {
      // The card is fine without a banner.
    }
  }

  @override
  Widget build(BuildContext context) {
    final kuro = context.kuro;
    final s = widget.suggestion;
    final onBanner = _banner != null;
    final ink = onBanner ? Colors.white : kuro.ink;
    final muted = onBanner ? Colors.white70 : kuro.inkMuted;
    final accent = onBanner ? Colors.white : kuro.accent;
    final follow = FollowArtistChip(
      browseId: s.browseId,
      name: s.name,
      imageUrl: s.thumbnailUrl,
      audience: s.audience,
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(22, 0, 22, 8),
      child: BouncingWidget(
        key: const ValueKey('artists_hero'),
        onTap: () => _open(context, s),
        scaleFactor: 0.98,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(24),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: kuro.card,
              borderRadius: BorderRadius.circular(24),
              border: Border.all(color: kuro.tint(0.08)),
            ),
            child: Stack(
              children: [
                if (_banner != null) ...[
                  Positioned.fill(
                    child: KuroImage(
                      _banner!,
                      key: const ValueKey('artists_hero_banner'),
                    ),
                  ),
                  // Keeps the words readable over any picture.
                  Positioned.fill(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.centerLeft,
                          end: Alignment.centerRight,
                          colors: [
                            Colors.black.withValues(alpha: 0.82),
                            Colors.black.withValues(alpha: 0.45),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Row(
                    children: [
                      ArtistAvatar(
                        name: s.name,
                        size: 104,
                        imageUrl: s.thumbnailUrl,
                      ),
                      const SizedBox(width: 16),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'TOP PICK',
                              style: TextStyle(
                                color: accent,
                                fontSize: 11.5,
                                fontWeight: FontWeight.w900,
                                letterSpacing: 1.2,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              s.name,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: ink,
                                fontSize: 22,
                                height: 1.1,
                                fontWeight: FontWeight.w900,
                                letterSpacing: -0.6,
                              ),
                            ),
                            const SizedBox(height: 6),
                            if (s.reason.isNotEmpty)
                              Text(
                                s.reason,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(color: muted, fontSize: 13.5),
                              ),
                            if (s.audience != null && s.becauseOf.isNotEmpty)
                              Text(
                                s.audience!,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(color: muted, fontSize: 12.5),
                              ),
                            if (s.supporters >= 2) ...[
                              const SizedBox(height: 4),
                              Text(
                                'Matches ${s.supporters} of your artists',
                                key: const ValueKey('artists_hero_matches'),
                                style: TextStyle(
                                  color: accent,
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ],
                            const SizedBox(height: 12),
                            // On a picture the pill gets a card behind it, so
                            // its words read on any banner.
                            if (onBanner)
                              DecoratedBox(
                                decoration: BoxDecoration(
                                  color: kuro.card.withValues(alpha: 0.92),
                                  borderRadius: BorderRadius.circular(15),
                                ),
                                child: follow,
                              )
                            else
                              follow,
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _GroupTitle extends StatelessWidget {
  const _GroupTitle({required this.group});

  final ArtistGroup group;

  @override
  Widget build(BuildContext context) {
    final kuro = context.kuro;
    return Padding(
      padding: const EdgeInsets.fromLTRB(22, 26, 22, 12),
      child: Text(
        group.title,
        key: ValueKey('artists_group_${group.id}'),
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          color: kuro.ink,
          fontSize: 20,
          fontWeight: FontWeight.w800,
          letterSpacing: -0.5,
        ),
      ),
    );
  }
}

/// One suggested artist in a group: round portrait, name, audience, Follow.
class _ArtistTile extends StatelessWidget {
  const _ArtistTile({super.key, required this.suggestion});

  final ArtistSuggestion suggestion;

  @override
  Widget build(BuildContext context) {
    final kuro = context.kuro;
    final s = suggestion;
    return LayoutBuilder(
      builder: (context, box) => BouncingWidget(
        onTap: () => _open(context, s),
        scaleFactor: 0.96,
        child: Column(
          children: [
            ArtistAvatar(
              name: s.name,
              size: box.maxWidth,
              imageUrl: s.thumbnailUrl,
            ),
            const SizedBox(height: 8),
            Text(
              s.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: kuro.ink,
                fontSize: 14.5,
                fontWeight: FontWeight.w700,
              ),
            ),
            Text(
              s.audience ?? '',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: TextStyle(color: kuro.inkMuted, fontSize: 11.5),
            ),
            const SizedBox(height: 8),
            FollowArtistChip(
              browseId: s.browseId,
              name: s.name,
              imageUrl: s.thumbnailUrl,
              audience: s.audience,
            ),
          ],
        ),
      ),
    );
  }
}

/// The button at the end of the page that looks for more artists.
class _FindMore extends StatelessWidget {
  const _FindMore({
    required this.busy,
    required this.note,
    required this.onTap,
  });

  final bool busy;
  final String? note;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final kuro = context.kuro;
    return Padding(
      padding: const EdgeInsets.fromLTRB(22, 28, 22, 0),
      child: Column(
        children: [
          if (busy)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 10),
              child: KuroLoader(size: 30),
            )
          else
            GlassButton(
              label: 'Find more artists',
              icon: Icons.travel_explore_rounded,
              onTap: onTap,
              expand: true,
            ),
          if (note != null) ...[
            const SizedBox(height: 12),
            Text(
              note!,
              key: const ValueKey('artists_find_more_note'),
              textAlign: TextAlign.center,
              style: TextStyle(color: kuro.inkMuted, fontSize: 13.5),
            ),
          ],
        ],
      ),
    );
  }
}
