import '../widgets/adaptive_columns.dart';
import '../widgets/kuro_loader.dart';
import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import '../../services/artist_pick_service.dart';
import '../../services/onboarding_rules.dart';
import '../../theme/kuro_colors.dart';
import '../../theme/kuro_motion.dart';
import '../glass/glass_kit.dart';
import '../widgets/bouncing_widget.dart';
import '../widgets/kuro_image.dart';
import 'onboarding_chrome.dart';

/// Starts fetching the portraits of the first artists the artist step will show,
/// and warms the picture cache with each as it arrives. Called while an earlier
/// step is on screen, so the faces are ready by the time the grid is opened.
/// Never throws; an artist that cannot be reached keeps their initial.
void warmPortraits(
  BuildContext context,
  ArtistPickService service, {
  int count = 12,
}) {
  unawaited(
    service.prefetch(
      service.seeded(limit: count),
      onPortrait: (url) {
        if (!context.mounted) return;
        precacheImage(
          CachedNetworkImageProvider(url),
          context,
          onError: (_, _) {},
        );
      },
    ),
  );
}

/// Third step: a grid of artists to tap, there at once. The built-in artists
/// show immediately (names and page ids ship with the app); their portraits
/// fade in over their initials as they load. Searching is only for artists that
/// are not in the grid, and runs only when something is typed. Artists from the
/// genres picked earlier come in a row of their own after the built-in ones, so
/// nothing already shown ever moves.
class ArtistStep extends StatefulWidget {
  const ArtistStep({
    super.key,
    required this.service,
    required this.genres,
    required this.selected,
    required this.onToggle,
    this.debounce = const Duration(milliseconds: 450),
    this.firstCount = 18,
  });

  final ArtistPickService service;

  /// Genres picked on the previous step, to suggest more artists from.
  final List<String> genres;

  /// Picked artists by key, in the order picked.
  final Map<String, ArtistChoice> selected;
  final void Function(ArtistChoice artist) onToggle;
  final Duration debounce;

  /// How many built-in artists show before "Show more".
  final int firstCount;

  @override
  State<ArtistStep> createState() => _ArtistStepState();
}

class _ArtistStepState extends State<ArtistStep> {
  final _controller = TextEditingController();
  Timer? _timer;

  late final List<ArtistChoice> _seeds = widget.service.seeded();
  List<ArtistChoice> _fromGenres = const [];
  List<ArtistChoice> _results = const [];
  bool _expanded = false;
  bool _searching = false;
  String _query = '';

  /// Answers from earlier searches are ignored once a newer one has started.
  int _request = 0;

  @override
  void initState() {
    super.initState();
    unawaited(_loadGenreArtists());
  }

  @override
  void dispose() {
    _timer?.cancel();
    _controller.dispose();
    super.dispose();
  }

  /// Quietly, after the grid is already up; never changes what is on screen,
  /// only adds a row below it.
  Future<void> _loadGenreArtists() async {
    if (widget.genres.isEmpty) return;
    final found = await widget.service.suggest(widget.genres, limit: 9);
    if (!mounted) return;
    final shown = {for (final s in _seeds) s.key};
    setState(
      () => _fromGenres = [
        for (final c in found)
          if (!shown.contains(c.key)) c,
      ].take(6).toList(),
    );
  }

  void _onChanged(String text) {
    _timer?.cancel();
    final query = text.trim();
    if (query.isEmpty) {
      _request++;
      setState(() {
        _query = '';
        _results = const [];
        _searching = false;
      });
      return;
    }
    setState(() {
      _query = query;
      _searching = true;
    });
    _timer = Timer(widget.debounce, () async {
      final request = ++_request;
      final found = await widget.service.search(query);
      if (!mounted || request != _request) return;
      setState(() {
        _results = found;
        _searching = false;
      });
    });
  }

  Widget _grid(List<ArtistChoice> artists) {
    final width = MediaQuery.sizeOf(context).width;
    final scale = MediaQuery.textScalerOf(context).scale(1).clamp(1.0, 1.6);
    const gap = 8.0;
    final columns = adaptiveColumns(width - 40, base: 3, target: 130);
    final tile = (width - 40 - gap * (columns - 1)) / columns;
    final portrait = tile - 14;
    return SliverPadding(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 0),
      sliver: SliverGrid.builder(
        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: columns,
          crossAxisSpacing: gap,
          mainAxisSpacing: 6,
          mainAxisExtent: portrait + 14 + 38 * scale,
        ),
        itemCount: artists.length,
        itemBuilder: (context, index) {
          final artist = artists[index];
          return ArtistTile(
            key: ValueKey(artist.key),
            artist: artist,
            selected: widget.selected.containsKey(artist.key),
            portrait: portrait,
            loadDetails: widget.service.details,
            onTap: () => widget.onToggle(artist),
          );
        },
      ),
    );
  }

  Widget _heading(String text) => SliverPadding(
    padding: const EdgeInsets.fromLTRB(24, 22, 24, 8),
    sliver: SliverToBoxAdapter(
      child: Text(
        text.toUpperCase(),
        style: TextStyle(
          color: context.kuro.inkMuted,
          fontSize: 11.5,
          fontWeight: FontWeight.w900,
          letterSpacing: 1.2,
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final kuro = context.kuro;
    final searching = _query.isNotEmpty;

    // Picked artists that are not built in (found by search) stay in view first.
    final builtIn = {for (final s in _seeds) s.key};
    final extraPicks = [
      for (final a in widget.selected.values)
        if (!builtIn.contains(a.key)) a,
    ];
    final seedCount = _expanded
        ? _seeds.length
        : widget.firstCount.clamp(0, _seeds.length);
    final shown = [...extraPicks, ..._seeds.take(seedCount)];
    final hidden = _seeds.length - seedCount;

    return CustomScrollView(
      physics: const BouncingScrollPhysics(),
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      slivers: [
        const SliverPadding(
          padding: EdgeInsets.fromLTRB(24, 8, 24, 14),
          sliver: SliverToBoxAdapter(
            child: OnboardingHeader(
              kicker: '03 · ARTISTS',
              title: 'Who is always\non repeat?',
              subtitle:
                  'Tap a few you love, ${OnboardingRules.minArtists} or more. Can\'t see them? Search below.',
            ),
          ),
        ),
        SliverPersistentHeader(
          pinned: true,
          delegate: _PinnedSearch(
            extent: 64,
            background: kuro.background,
            child: _SearchField(
              controller: _controller,
              onChanged: _onChanged,
              query: _query,
            ),
          ),
        ),
        if (searching) ...[
          if (_searching && _results.isEmpty)
            const SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.only(top: 40),
                child: Center(child: KuroLoader(size: 40)),
              ),
            )
          else if (_results.isEmpty)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(32, 36, 32, 0),
                child: Text(
                  'No artists found for "$_query". Try another spelling.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: kuro.inkSecondary,
                    fontSize: 13.5,
                    height: 1.4,
                  ),
                ),
              ),
            )
          else
            _grid(_results),
        ] else ...[
          _grid(shown),
          if (hidden > 0)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.only(top: 14),
                child: Center(
                  child: FlatTextButton(
                    label: 'Show $hidden more',
                    onTap: () => setState(() => _expanded = true),
                  ),
                ),
              ),
            ),
          if (_fromGenres.isNotEmpty) ...[
            _heading('Based on your genres'),
            _grid(_fromGenres),
          ],
        ],
        const SliverToBoxAdapter(child: SizedBox(height: 24)),
      ],
    );
  }
}

class _PinnedSearch extends SliverPersistentHeaderDelegate {
  _PinnedSearch({
    required this.extent,
    required this.background,
    required this.child,
  });

  final double extent;
  final Color background;
  final Widget child;

  @override
  double get minExtent => extent;
  @override
  double get maxExtent => extent;

  @override
  Widget build(
    BuildContext context,
    double shrinkOffset,
    bool overlapsContent,
  ) {
    // The header lays its child out loose, so the box is sized here, or the
    // pinned header would be a pixel short of the room it claims.
    return SizedBox(
      height: extent,
      // Clear while the grid has not reached it (so the page's glow shows through),
      // solid once artists scroll under it.
      child: ColoredBox(
        color: overlapsContent ? background : Colors.transparent,
        child: Align(alignment: Alignment.center, child: child),
      ),
    );
  }

  @override
  bool shouldRebuild(_PinnedSearch old) =>
      old.background != background || old.child != child;
}

class _SearchField extends StatelessWidget {
  const _SearchField({
    required this.controller,
    required this.onChanged,
    required this.query,
  });

  final TextEditingController controller;
  final ValueChanged<String> onChanged;
  final String query;

  @override
  Widget build(BuildContext context) {
    final kuro = context.kuro;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
      child: TextField(
        controller: controller,
        onChanged: onChanged,
        textInputAction: TextInputAction.search,
        cursorColor: kuro.ink,
        style: TextStyle(color: kuro.ink, fontSize: 15),
        decoration: InputDecoration(
          hintText: 'Search any artist',
          hintStyle: TextStyle(color: kuro.inkMuted),
          prefixIcon: Icon(Icons.search_rounded, color: kuro.inkSecondary),
          suffixIcon: query.isEmpty
              ? null
              : IconButton(
                  tooltip: 'Clear',
                  icon: Icon(Icons.close_rounded, color: kuro.inkSecondary),
                  onPressed: () {
                    controller.clear();
                    onChanged('');
                  },
                ),
          filled: true,
          fillColor: kuro.tint(0.07),
          contentPadding: const EdgeInsets.symmetric(vertical: 14),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(20),
            borderSide: BorderSide.none,
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(20),
            borderSide: BorderSide(
              color: kuro.ink.withOpacity(0.5),
              width: 1.2,
            ),
          ),
        ),
      ),
    );
  }
}

/// One artist: a round portrait over their initial, and their name. A picked
/// artist's portrait gets a ring in the accent and a tick. The portrait arrives
/// a moment after the tile (it comes from the artist's page), fading in over the
/// initial, so the tile never changes size.
class ArtistTile extends StatefulWidget {
  const ArtistTile({
    super.key,
    required this.artist,
    required this.selected,
    required this.onTap,
    required this.loadDetails,
    required this.portrait,
  });

  final ArtistChoice artist;
  final bool selected;
  final VoidCallback onTap;
  final Future<ArtistCardDetails> Function(ArtistChoice artist) loadDetails;

  /// Diameter of the portrait, including the ring.
  final double portrait;

  @override
  State<ArtistTile> createState() => _ArtistTileState();
}

class _ArtistTileState extends State<ArtistTile> {
  late final Future<ArtistCardDetails> _details = widget.loadDetails(
    widget.artist,
  );

  @override
  Widget build(BuildContext context) {
    final kuro = context.kuro;
    final selected = widget.selected;
    final size = widget.portrait;
    return Semantics(
      button: true,
      selected: selected,
      label: widget.artist.name,
      child: ExcludeSemantics(
        child: BouncingWidget(
          onTap: widget.onTap,
          scaleFactor: 0.96,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.start,
            children: [
              SizedBox(
                width: size,
                height: size,
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    AnimatedContainer(
                      duration: KuroMotion.base,
                      curve: KuroMotion.standard,
                      width: size,
                      height: size,
                      padding: EdgeInsets.all(selected ? 5 : 0),
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: selected ? kuro.ink : Colors.transparent,
                          width: 2.5,
                        ),
                      ),
                      child: FutureBuilder<ArtistCardDetails>(
                        future: _details,
                        builder: (context, snapshot) => _Portrait(
                          name: widget.artist.name,
                          url: (snapshot.data ?? ArtistCardDetails.none)
                              .photoUrl,
                        ),
                      ),
                    ),
                    Positioned(
                      right: 0,
                      bottom: 2,
                      child: AnimatedScale(
                        scale: selected ? 1 : 0,
                        duration: KuroMotion.fast,
                        curve: Curves.easeOutBack,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: kuro.ink,
                            border: Border.all(
                              color: kuro.background,
                              width: 2,
                            ),
                          ),
                          child: SizedBox(
                            width: 26,
                            height: 26,
                            child: Icon(
                              Icons.check_rounded,
                              size: 16,
                              color: kuro.background,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 8),
              Text(
                widget.artist.name,
                maxLines: 2,
                textAlign: TextAlign.center,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: selected ? kuro.ink : kuro.inkSecondary,
                  fontSize: 12.5,
                  height: 1.15,
                  fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
                  letterSpacing: -0.1,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The artist's initial on a plain disc, with their portrait fading in over it
/// once there is one.
class _Portrait extends StatelessWidget {
  const _Portrait({required this.name, required this.url});

  final String name;
  final String? url;

  @override
  Widget build(BuildContext context) {
    final kuro = context.kuro;
    return LayoutBuilder(
      builder: (context, box) {
        final size = box.biggest.shortestSide;
        final initial = Container(
          color: kuro.tint(0.08),
          alignment: Alignment.center,
          child: Text(
            name.characters.isEmpty ? '' : name.characters.first.toUpperCase(),
            style: TextStyle(
              color: kuro.inkSecondary,
              fontSize: size * 0.38,
              fontWeight: FontWeight.w800,
            ),
          ),
        );
        final address = url;
        return ClipOval(
          child: SizedBox(
            width: size,
            height: size,
            child: Stack(
              fit: StackFit.expand,
              children: [
                initial,
                if (address != null && address.isNotEmpty)
                  KuroImage(
                    address,
                    width: size,
                    height: size,
                    fade: KuroMotion.slow,
                    placeholder: const SizedBox.shrink(),
                    fallback: const SizedBox.shrink(),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}
