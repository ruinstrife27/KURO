import '../brand/kuro_logo.dart';
import '../glass/glass_kit.dart';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../models/blocked_content.dart';
import '../../models/song_model.dart';
import '../../models/year_wrapped.dart';
import '../../services/home_layout.dart';
import '../../services/made_for_you_planner.dart';
import '../../services/music_service.dart';
import '../../services/recommendation_engine_service.dart';
import '../../services/trending_songs.dart';
import '../../services/update_watch.dart';
import '../../providers/artists_for_you_provider.dart';
import '../../providers/community_playlists_provider.dart';
import '../../providers/connectivity_provider.dart';
import '../../providers/home_feed_provider.dart';
import '../../providers/library_provider.dart';
import '../../providers/settings_provider.dart';
import '../../services/storage_service.dart';
import '../../theme/kuro_colors.dart';
import '../home/artists_for_you_section.dart';
import '../home/community_playlists_section.dart';
import '../home/edit_home_screen.dart';
import '../home/quick_picks_section.dart';
import '../home/favorite_artists_section.dart';
import '../home/home_hero.dart';
import '../home/home_skeletons.dart';
import '../home/home_palette.dart';
import '../home/home_section_title.dart';
import '../home/home_track_carousel.dart';
import '../home/keep_listening_section.dart';
import '../home/mood_grid.dart';
import '../home/offline_banner.dart';
import '../home/offline_sections.dart';
import '../home/see_all/moods_screen.dart';
import '../home/see_all/song_feed_screen.dart';
import '../home/account_feed_section.dart';
import '../home/update_available_banner.dart';
import '../home/wrapped_banner.dart';
import '../home/your_mixes_section.dart';
import '../profile/wrapped_stage.dart';
import '../widgets/kuro_refresh_control.dart';
import 'profile_screen.dart';
import 'settings_screen.dart' show kuroVersion;

/// The Home tab, headed by the KURO logo. This widget only lays the page out; the song rows live
/// in [HomeFeedProvider] (loaded at start-up, before this screen opens) and each
/// section listens to just the state it needs, so playback progress does not
/// rebuild the page.
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key, this.clock});

  final DateTime Function()? clock;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen>
    with SingleTickerProviderStateMixin {
  bool _wasOffline = false;

  /// Goes up on pull to refresh, so Quick picks picks again.
  int _round = 0;

  late final AnimationController _wrappedBackdropMotion = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 16),
  )..value = 0.25;

  @override
  void initState() {
    super.initState();
    unawaited(HomeLayoutStore.shared.load());
    // Normally already done by the start-up loader; this covers a screen that
    // opens without it, and does nothing when the rows are there.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(context.read<HomeFeedProvider>().ensureLoaded());
    });
  }

  @override
  void dispose() {
    _wrappedBackdropMotion.dispose();
    super.dispose();
  }

  void _syncWrappedBackdropMotion(bool showGlow) {
    if (!mounted) return;
    final disable = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (showGlow && !disable) {
      if (!_wrappedBackdropMotion.isAnimating) _wrappedBackdropMotion.repeat();
    } else if (_wrappedBackdropMotion.isAnimating) {
      _wrappedBackdropMotion.stop();
    }
  }

  Future<void> _refreshAll() async {
    final connectivity = context.read<ConnectivityProvider>();
    final feed = context.read<HomeFeedProvider>();
    final artists = context.read<ArtistsForYouProvider>();
    final library = context.read<LibraryProvider>();
    final community = context.read<CommunityPlaylistsProvider>();
    final autoUpdate = context.read<SettingsProvider?>()?.autoUpdateCheck;
    setState(() => _round++);
    final online = await connectivity.check();
    if (!online) return;
    final allowUpdateCheck =
        autoUpdate ?? await StorageService().getAutoUpdateCheck();
    if (allowUpdateCheck) {
      unawaited(
        UpdateWatch.shared.refreshSilently(
          current: kuroVersion,
          isOffline: () => connectivity.isOffline,
        ),
      );
    }
    await Future.wait([feed.load(), artists.refresh(library), community.refresh(library)]);
  }

  /// Loads the feed again when the connection comes back.
  void _onConnectivity(bool offline) {
    final recovered = _wasOffline && !offline;
    _wasOffline = offline;
    if (!recovered) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_refreshAll());
    });
  }

  @override
  Widget build(BuildContext context) {
    final palette = HomePalette.of(context);
    final offline = context.select<ConnectivityProvider, bool>(
      (c) => c.isOffline,
    );
    final feed = context.watch<HomeFeedProvider>();
    _onConnectivity(offline);
    final library = context.watch<LibraryProvider>();
    final now = (widget.clock ?? DateTime.now)();
    final wrappedTarget = library.wrappedForYear(WrappedSchedule.targetYear(now));
    final showWrappedGlow =
        !offline &&
        WrappedSchedule.isHomeVisible(now: now, summary: wrappedTarget);
    final isRouteCurrent = ModalRoute.of(context)?.isCurrent ?? true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _syncWrappedBackdropMotion(showWrappedGlow && isRouteCurrent);
    });

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: Stack(
        fit: StackFit.expand,
        children: [
          if (showWrappedGlow)
            Positioned.fill(
              child: IgnorePointer(
                child: AnimatedBuilder(
                  animation: _wrappedBackdropMotion,
                  builder: (context, _) => CustomPaint(
                    painter: WrappedHomeContourPainter(
                      colorA: WrappedChapterPalette.homeHero.colorA,
                      colorB: WrappedChapterPalette.homeHero.colorB,
                      colorC: WrappedChapterPalette.homeHero.colorC,
                      isScreenBackdrop: true,
                      screenCanvasColor: context.kuro.background,
                      isLight: palette.isLight,
                      phase: _wrappedBackdropMotion.value,
                    ),
                  ),
                ),
              ),
            ),
          CustomScrollView(
            physics: const AlwaysScrollableScrollPhysics(
              parent: BouncingScrollPhysics(),
            ),
            slivers: [
              KuroRefreshControl(onRefresh: _refreshAll),
              _HomeAppBar(palette: palette),
              // Offline, Home is only the music saved on the phone.
              if (offline)
                const OfflineHomeSlivers()
              else
                SliverPadding(
                  padding: const EdgeInsets.only(top: 4, bottom: 160),
                  sliver: ListenableBuilder(
                    listenable: HomeLayoutStore.shared,
                    builder: (context, _) {
                      final sections = HomeLayoutStore.shared.layout.visible;
                      final blocklist = library.blocklist;
                      final lastPlayed =
                          (feed.lastPlayed != null &&
                              !blocklist.isSongBlocked(feed.lastPlayed!))
                          ? feed.lastPlayed
                          : null;
                      return SliverList(
                        delegate: SliverChildListDelegate([
                          const SlowConnectionBanner(),
                          const UpdateAvailableBanner(),
                          // Wrapped spotlight sits right above the Continue Listening banner during Dec 1 – Jan 7.
                          WrappedBanner(clock: widget.clock),
                          // Resume card: collapses while playing, never shown on a fresh install.
                          HomeHero(lastPlayed: lastPlayed),
                          // In the listener's order (Edit Home), hidden ones left out.
                          for (var i = 0; i < sections.length; i++)
                            ..._section(
                              sections[i],
                              feed,
                              blocklist,
                              lastPlayed,
                            ),
                        ]),
                      );
                    },
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }

  List<SongModel> _unblocked(
    List<SongModel> songs,
    BlocklistSnapshot blocklist,
  ) => blocklist.isEmpty
      ? songs
      : [for (final s in songs) if (!blocklist.isSongBlocked(s)) s];

  /// What one section of Home is made of.
  List<Widget> _section(
    HomeSection section,
    HomeFeedProvider feed,
    BlocklistSnapshot blocklist,
    SongModel? lastPlayed,
  ) => switch (section) {
    HomeSection.quickPicks => [
      QuickPicksSection(
        key: ValueKey('quick_picks_$_round'),
        leaveOut: lastPlayed,
      ),
    ],
    HomeSection.keepListening => [
      KeepListeningSection(lastPlayed: lastPlayed),
    ],
    HomeSection.account => const [AccountFeedSection()],
    HomeSection.mixes => const [YourMixesSection()],
    HomeSection.favoriteArtists => const [FavoriteArtistsSection()],
    HomeSection.artistsForYou => const [ArtistsForYouSection()],
    HomeSection.madeForYou => _carouselSection(
      feed,
      'Made for You',
      _unblocked(feed.quickPicks, blocklist),
      'Made for you',
      onSeeAll: () => _open(
        SongFeedScreen(
          title: 'Made for You',
          queueLabel: 'Made for you',
          initial: _unblocked(feed.quickPicks, blocklist),
          loader: () => RecommendationEngineService().getQuickPicks(
            limit: MadeForYouPlanner.pageLimit,
          ),
          emptyMessage:
              'Play a few songs and picks made for you show up here.',
        ),
      ),
    ),
    HomeSection.playlists => const [HomePlaylistsSection()],
    HomeSection.trending => _carouselSection(
      feed,
      'Trending Now',
      _unblocked(feed.trending, blocklist),
      'Trending now',
      onSeeAll: () => _open(
        SongFeedScreen(
          title: 'Trending Now',
          queueLabel: 'Trending now',
          initial: _unblocked(feed.trending, blocklist),
          loader: () => MusicService().getTrendingTracks(
            limit: TrendingSongs.pageLimit,
          ),
          emptyMessage: 'Nothing is trending right now.',
        ),
      ),
    ),
    HomeSection.community => const [CommunityPlaylistsSection()],
    HomeSection.moods => [
      HomeSectionTitle(
        'Moods & Moments',
        onSeeAll: () => _open(const MoodsScreen()),
      ),
      const SizedBox(height: 12),
      const MoodGrid(),
      const SizedBox(height: 32),
    ],
    HomeSection.fresh => _carouselSection(
      feed,
      'Fresh Finds',
      _unblocked(feed.fresh, blocklist),
      'Fresh finds',
      onSeeAll: () => _open(
        SongFeedScreen(
          title: 'Fresh Finds',
          queueLabel: 'Fresh finds',
          initial: _unblocked(feed.fresh, blocklist),
          loader: () =>
              RecommendationEngineService().getNewReleases(limit: 40),
          emptyMessage: 'No new releases found right now.',
        ),
      ),
    ),
  };

  /// Opens a "See all" page over Home.
  void _open(Widget page) {
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page));
  }

  List<Widget> _carouselSection(
    HomeFeedProvider feed,
    String title,
    List<SongModel> songs,
    String queueLabel, {
    VoidCallback? onSeeAll,
  }) {
    if (songs.isEmpty) {
      return feed.settled ? const [] : const [CarouselSkeleton()];
    }
    return [
      HomeSectionTitle(title, onSeeAll: onSeeAll),
      const SizedBox(height: 12),
      HomeTrackCarousel(songs: songs, queueLabel: queueLabel),
      const SizedBox(height: 32),
    ];
  }
}

class _HomeAppBar extends StatelessWidget {
  const _HomeAppBar({required this.palette});

  final HomePalette palette;

  @override
  Widget build(BuildContext context) {
    return SliverAppBar(
      backgroundColor: Colors.transparent,
      elevation: 0,
      floating: true,
      pinned: false,
      titleSpacing: 22,
      toolbarHeight: 72,
      // The letters take the page's ink and the dot the accent, so the dot
      // changes colour when the listener picks another accent.
      title: KuroLogo(height: 30, color: palette.textPrimary, dotColor: context.kuro.accent),
      actions: [
        GlassIconButton(
          // A layout mark, not the tune icon: Home has no settings button.
          icon: Icons.dashboard_customize_outlined,
          label: 'Edit Home',
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute<void>(builder: (_) => const EditHomeScreen()),
          ),
        ),
        Padding(
          padding: const EdgeInsets.only(right: 10),
          child: GlassIconButton(
            icon: Icons.person_outline_rounded,
            label: 'Profile',
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(builder: (_) => const ProfileScreen()),
            ),
          ),
        ),
      ],
    );
  }
}
