import '../glass/glass_kit.dart';
import 'dart:async';

import 'package:flutter/material.dart';

import '../../models/artist_profile.dart';
import '../../models/song_model.dart';
import '../../services/yt_image.dart';
import '../../services/yt_music_next_client.dart';
import '../../theme/color_palette.dart';
import '../artist/artist_about.dart';
import 'package:provider/provider.dart';

import '../../models/playlist_page.dart';
import '../../providers/library_provider.dart';
import '../../providers/player_provider.dart';
import '../artist/artist_actions.dart';
import '../artist/artist_all_songs.dart';
import '../artist/artist_header.dart';
import '../artist/popular_songs.dart';
import '../artist/latest_release.dart';
import '../artist/your_top_songs.dart';
import '../artist/release_carousel.dart';
import '../artist/similar_artists_row.dart';
import '../home/home_palette.dart';
import '../settings/settings_widgets.dart';
import '../widgets/block_actions.dart';
import '../widgets/mini_player.dart';
import '../widgets/skeleton.dart';
import 'album_screen.dart';
import '../../services/music_link.dart';
import '../links/share_music_link.dart';

/// Opens the page of the artist with [browseId]. The page goes on top of the
/// current one, so back returns to where the listener was.
void openArtist(
  BuildContext context, {
  required String browseId,
  required String name,
  String? imageUrl,
}) {
  Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) =>
          ArtistScreen(browseId: browseId, name: name, imageUrl: imageUrl),
    ),
  );
}

/// Opens the page of the artist credited first on [song]. The page appears at
/// once with the artist's name; the artist is looked up while it shows.
void openArtistForSong(BuildContext context, SongModel song) {
  final name = song.artist.split(',').first.trim();
  Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => ArtistScreen(
        songId: song.id,
        name: name.isEmpty ? song.artist : name,
      ),
    ),
  );
}

/// Finds the colour that tints a page from the image at [imageUrl].
typedef TintLoader = Future<Color?> Function(String imageUrl, bool isLight);

/// Reads the page tint from the image's palette. Tests replace it, so pages
/// opened by navigation do not fetch images.
@visibleForTesting
TintLoader? debugTintLoader;

/// The loader a page should use: the one it was given, else the test override,
/// else the real palette reader.
TintLoader resolveTintLoader(TintLoader? given) =>
    given ?? debugTintLoader ?? _paletteTint;

Future<Color?> _paletteTint(String imageUrl, bool isLight) async {
  final colors = await DynamicPalette.getGradientColors(
    YtImage.square(imageUrl, 96),
    isLight: isLight,
  );
  return colors.isEmpty ? null : colors.first;
}

/// An artist's page: a parallax portrait header with the name in large type,
/// play / shuffle / radio / follow, popular songs, albums and singles, the
/// story, and similar artists.
///
/// Pass [browseId] when it is known, or [songId] to find the artist from one
/// of their songs. [name] and [imageUrl] show at once while the page loads.
class ArtistScreen extends StatefulWidget {
  const ArtistScreen({
    super.key,
    this.browseId,
    this.songId,
    required this.name,
    this.imageUrl,
    this.client,
    this.tintLoader,
  }) : assert(
         browseId != null || songId != null,
         'give a browse id or a song id',
       );

  final String? browseId;
  final String? songId;
  final String name;
  final String? imageUrl;

  /// For tests; defaults to the shared client.
  final YtMusicNextClient? client;

  /// For tests; defaults to reading the portrait's palette.
  final TintLoader? tintLoader;

  @override
  State<ArtistScreen> createState() => _ArtistScreenState();
}

class _ArtistScreenState extends State<ArtistScreen> {
  final _scrollController = ScrollController();
  final _allSongsSentinelKey = GlobalKey();
  final _allSongsScrollController = ScrollController();

  late Future<ArtistProfile> _profile = _load();
  Color? _tint;
  String? _tintFor;

  List<SongModel> _allSongs = const [];
  PlaylistPage? _allSongsPlaylist;
  int _visibleCount = 10;
  bool _isLoadingAllSongs = false;
  bool _isLoadingMore = false;
  bool _hasMore = false;
  String? _loadedArtistId;

  YtMusicNextClient get _client => widget.client ?? YtMusicNextClient.shared;

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScroll);
    _allSongsScrollController.addListener(_onAllSongsScroll);
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => _ensureTint(widget.imageUrl),
    );
  }

  @override
  void dispose() {
    _scrollController.dispose();
    _allSongsScrollController.dispose();
    super.dispose();
  }

  void _onAllSongsScroll() {
    if (!_allSongsScrollController.hasClients || _isLoadingMore || !_hasMore) return;
    if (_allSongsScrollController.position.extentAfter < 200) {
      unawaited(_loadMoreAllSongs());
    }
  }

  void _onScroll() {
    if (!_scrollController.hasClients || _isLoadingMore || !_hasMore) return;
    final renderBox = _allSongsSentinelKey.currentContext?.findRenderObject() as RenderBox?;
    if (renderBox != null && renderBox.hasSize) {
      final position = renderBox.localToGlobal(Offset.zero);
      final screenHeight = MediaQuery.sizeOf(context).height;
            if (position.dy < screenHeight + 700) {
        unawaited(_loadMoreAllSongs());
      }
    }
  }

  Future<ArtistProfile> _load() async {
    var id = widget.browseId;
    if (id == null) {
      id = await _client.seedArtistId(widget.songId!);
      if (id == null) {
        throw const YtMusicNextException('this artist has no page');
      }
    }
    final profile = await _client.artistProfile(id);
    unawaited(_loadAllSongs(profile));
    return profile;
  }

  void _retry() => setState(() {
    _loadedArtistId = null;
    _profile = _load();
  });

  Future<void> _loadAllSongs(ArtistProfile profile) async {
    if (_loadedArtistId == profile.browseId) return;
    _loadedArtistId = profile.browseId;
    if (mounted) {
      setState(() => _isLoadingAllSongs = true);
    }
    try {
      final result = await _client.artistSongs(profile);
      if (!mounted) return;
      setState(() {
        _allSongs = result.songs;
        _allSongsPlaylist = result.playlist;
        _visibleCount = 10;
        _hasMore = _allSongs.length > 10 || (result.playlist?.hasMore ?? false);
        _isLoadingAllSongs = false;
      });
    } catch (_) {
      if (mounted) {
        setState(() {
          _allSongs = profile.topSongs;
          _visibleCount = 10;
          _hasMore = false;
          _isLoadingAllSongs = false;
        });
      }
    }
  }

  Future<void> _loadMoreAllSongs() async {
    if (_isLoadingMore || !_hasMore) return;

    if (_visibleCount < _allSongs.length) {
      setState(() {
        _visibleCount = (_visibleCount + 10).clamp(0, _allSongs.length);
        _hasMore = _visibleCount < _allSongs.length || (_allSongsPlaylist?.hasMore ?? false);
      });
      return;
    }

    if (_allSongsPlaylist != null && _allSongsPlaylist!.hasMore) {
      setState(() => _isLoadingMore = true);
      try {
        final next = await _client.playlistMore(_allSongsPlaylist!);
        if (!mounted) return;
        setState(() {
          _allSongsPlaylist = next;
          _allSongs = next.tracks;
          _visibleCount = (_visibleCount + 10).clamp(0, _allSongs.length);
          _hasMore = next.hasMore || _visibleCount < _allSongs.length;
        });
      } catch (_) {
        // Keep existing tracks
      } finally {
        if (mounted) setState(() => _isLoadingMore = false);
      }
    } else {
      setState(() => _hasMore = false);
    }
  }

  List<SongModel> _buildCombinedQueue(List<SongModel> popular, List<SongModel> all) {
    final seen = <String>{};
    final queue = <SongModel>[];
    for (final s in popular) {
      if (s.id.isNotEmpty && seen.add(s.id)) queue.add(s);
    }
    for (final s in all) {
      if (s.id.isNotEmpty && seen.add(s.id)) queue.add(s);
    }
    return queue;
  }

  void _playSong(SongModel song, ArtistProfile profile) {
    final queue = _buildCombinedQueue(profile.topSongs, _allSongs);
    context.read<PlayerProvider>().playSong(
      song,
      newQueue: queue,
      label: profile.name,
    );
  }

  void _showArtistOptions(BuildContext hostContext, ArtistProfile profile) {
    showGlassSheet<void>(
      hostContext,
      title: profile.name,
      builder: (sheetContext) {
        final library = sheetContext.watch<LibraryProvider?>();
        final blocked =
            library?.isArtistBlocked(
              name: profile.name,
              browseId: profile.browseId,
            ) ??
            false;
        return SettingsCard(
          children: [
            if (profile.browseId.isNotEmpty)
              SettingsRow(
                icon: Icons.ios_share_rounded,
                title: 'Share artist',
                detail: 'Send a link to ${profile.name}',
                onTap: () {
                  Navigator.pop(sheetContext);
                  if (hostContext.mounted) {
                    shareMusicLink(
                      hostContext,
                      ArtistLink(profile.browseId),
                      title: profile.name,
                    );
                  }
                },
              ),
            if (library != null)
              SettingsRow(
                icon: blocked
                    ? Icons.check_circle_outline_rounded
                    : Icons.person_off_outlined,
                title: blocked ? 'Unblock artist' : "Don't play this artist",
                detail: blocked
                    ? 'Allow ${profile.name} in radio and mixes again'
                    : 'Hide ${profile.name} from radio, mixes and playlists',
                onTap: () {
                  Navigator.pop(sheetContext);
                  if (!hostContext.mounted) return;
                  if (blocked) {
                    unawaited(
                      unblockArtistWithToast(
                        hostContext,
                        name: profile.name,
                        browseId: profile.browseId,
                      ),
                    );
                  } else {
                    unawaited(
                      blockArtistWithUndo(
                        hostContext,
                        name: profile.name,
                        browseId: profile.browseId,
                        imageUrl: profile.portraitUrl(),
                      ),
                    );
                  }
                },
              ),
          ],
        );
      },
    );
  }

  /// Reads the portrait's colour once per image.
  Future<void> _ensureTint(String? url) async {
    if (!mounted || url == null || url.isEmpty || url == _tintFor) return;
    _tintFor = url;
    final isLight = Theme.of(context).brightness == Brightness.light;
    final color = await resolveTintLoader(widget.tintLoader)(url, isLight);
    if (mounted && _tintFor == url && color != null) {
      setState(() => _tint = color);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = HomePalette.of(context);
    final background = theme.scaffoldBackgroundColor;
    final tint =
        _tint ??
        Color.alphaBlend(palette.primary.withOpacity(0.18), background);
    final topInset = MediaQuery.paddingOf(context).top;
    final expanded = (MediaQuery.sizeOf(context).height * 0.52).clamp(
      340.0,
      460.0,
    );

    return Scaffold(
      backgroundColor: background,
      body: Stack(
        children: [
          FutureBuilder<ArtistProfile>(
        future: _profile,
        builder: (context, snapshot) {
          final profile = snapshot.data;
          final image = profile?.bannerUrl ?? widget.imageUrl;
          if (profile != null) {
            WidgetsBinding.instance.addPostFrameCallback(
              (_) => _ensureTint(profile.bannerUrl),
            );
          }

          if (profile != null && _loadedArtistId != profile.browseId) {
            WidgetsBinding.instance.addPostFrameCallback((_) => _loadAllSongs(profile));
          }

          return CustomScrollView(
            controller: _scrollController,
            physics: const BouncingScrollPhysics(
              parent: AlwaysScrollableScrollPhysics(),
            ),
            slivers: [
              SliverPersistentHeader(
                pinned: true,
                delegate: ArtistHeaderDelegate(
                  name: profile?.name ?? widget.name,
                  imageUrl: image,
                  audience: profile?.monthlyAudience,
                  expandedHeight: expanded,
                  topInset: topInset,
                  tint: tint,
                  background: background,
                  textPrimary: palette.textPrimary,
                  onAction: profile == null || profile.browseId.isEmpty
                      ? null
                      : () => shareMusicLink(
                          context,
                          ArtistLink(profile.browseId),
                          title: profile.name,
                        ),
                  actionLabel: 'Share',
                  actionIcon: Icons.ios_share_rounded,
                  onSecondaryAction: profile == null
                      ? null
                      : () => _showArtistOptions(context, profile),
                  secondaryActionLabel: 'Artist options',
                  secondaryActionIcon: Icons.more_horiz_rounded,
                ),
              ),
              if (snapshot.hasError)
                SliverToBoxAdapter(child: _ErrorBlock(onRetry: _retry))
              else if (profile == null)
                const SliverToBoxAdapter(child: _ArtistSkeleton())
              else
                ..._content(context, profile, tint),
            ],
          );
        },
      ),
          // The song that is playing, with its controls.
          const PageMiniPlayer(),
        ],
      ),
    );
  }

  List<Widget> _content(
    BuildContext context,
    ArtistProfile profile,
    Color tint,
  ) {
    void openRelease(AlbumSummary release) => Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => AlbumScreen(
          browseId: release.browseId,
          title: release.title,
          imageUrl: release.thumbnailUrl,
          artistName: profile.name,
          artistId: profile.browseId,
          client: widget.client,
          tintLoader: widget.tintLoader,
        ),
      ),
    );

    final combinedQueue = _buildCombinedQueue(profile.topSongs, _allSongs);
    final visibleAllSongs = _allSongs.take(_visibleCount).toList();

    return [
      SliverToBoxAdapter(
        child: ArtistActions(
          profile: profile,
          client: widget.client,
          queueOverride: combinedQueue,
        ),
      ),
      SliverToBoxAdapter(
        child: LatestReleaseBanner(profile: profile, onOpen: openRelease),
      ),
      SliverToBoxAdapter(
        child: PopularSongs(
          profile: profile,
          queueOverride: combinedQueue,
          onPlaySong: (song) => _playSong(song, profile),
        ),
      ),
      SliverToBoxAdapter(child: YourTopSongs(artistName: profile.name)),
      SliverToBoxAdapter(
        child: ArtistAllSongs(
          songs: visibleAllSongs,
          hasMore: _hasMore,
          isLoadingMore: _isLoadingMore || _isLoadingAllSongs,
          onPlaySong: (song) => _playSong(song, profile),
          scrollController: _allSongsScrollController,
          onLoadMore: _loadMoreAllSongs,
        ),
      ),
      SliverToBoxAdapter(
        child: ReleaseCarousel(
          title: 'Albums',
          releases: profile.albums,
          onOpen: openRelease,
        ),
      ),
      SliverToBoxAdapter(
        child: ReleaseCarousel(
          title: 'Singles & EPs',
          releases: profile.singles,
          onOpen: openRelease,
        ),
      ),
      SliverToBoxAdapter(
        child: ArtistAbout(profile: profile, tint: tint),
      ),
      SliverToBoxAdapter(child: SimilarArtistsRow(artists: profile.similar)),
      const SliverToBoxAdapter(child: SizedBox(height: 150)),
    ];
  }
}

class _ErrorBlock extends StatelessWidget {
  const _ErrorBlock({required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final palette = HomePalette.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(22, 40, 22, 0),
      child: Column(
        children: [
          Icon(Icons.cloud_off_rounded, size: 40, color: palette.textMuted),
          const SizedBox(height: 12),
          Text(
            'Could not load this artist',
            style: TextStyle(
              color: palette.textPrimary,
              fontSize: 16,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'Check your connection and try again',
            style: TextStyle(color: palette.textMuted),
          ),
          const SizedBox(height: 16),
          FlatTextButton(label: 'Try again', onTap: onRetry),
        ],
      ),
    );
  }
}

/// Stands in for the page body while the artist loads.
class _ArtistSkeleton extends StatelessWidget {
  const _ArtistSkeleton();

  @override
  Widget build(BuildContext context) {
    return SkeletonPulse(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(22, 4, 22, 0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Row(
              children: [
                SkeletonBlock(width: 58, height: 58, circle: true),
                SizedBox(width: 12),
                SkeletonBlock(width: 48, height: 48, circle: true),
                SizedBox(width: 10),
                SkeletonBlock(width: 48, height: 48, circle: true),
              ],
            ),
            const SizedBox(height: 26),
            const SkeletonBlock(width: 110, height: 22),
            const SizedBox(height: 16),
            for (var i = 0; i < 5; i++)
              const Padding(
                padding: EdgeInsets.only(bottom: 14),
                child: Row(
                  children: [
                    SkeletonBlock(width: 48, height: 48, radius: 8),
                    SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          SkeletonBlock(width: 180, height: 14),
                          SizedBox(height: 8),
                          SkeletonBlock(width: 90, height: 11),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}
