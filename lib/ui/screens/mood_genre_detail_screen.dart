// Renders a curated mood or genre detail page with real search results and playback actions.
// It composes UI and delegates discovery/playback to services and providers; it must not implement stream or business logic.
import '../widgets/kuro_loader.dart';
import '../glass/glass_kit.dart';
import '../../theme/kuro_colors.dart';
import '../widgets/kuro_image.dart';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../models/song_model.dart';
import '../../providers/player_provider.dart';
import '../../services/mood_track_service.dart';
import '../../services/storage_service.dart';
import '../widgets/song_tile.dart';
import '../widgets/mini_player.dart';

class MoodGenreDetailScreen extends StatefulWidget {
  final String title;
  final String query;
  final List<String> coverImages;
  final List<Color> gradient;
  final List<SongModel>? initialTracks;

  /// A song to start a radio from, mixed into the search results.
  final SongModel? seed;

  /// The tile this page opened from. Its first covers are remembered under this
  /// id, so the tile can show them next time.
  final String? moodId;

  /// For tests; defaults to the live search and radio.
  final MoodTrackService? trackService;

  const MoodGenreDetailScreen({
    super.key,
    required this.title,
    required this.query,
    this.coverImages = const [],
    this.gradient = const [Color(0xFF3B82F6), Color(0xFF1D4ED8)],
    this.initialTracks,
    this.seed,
    this.moodId,
    this.trackService,
  });

  @override
  State<MoodGenreDetailScreen> createState() => _MoodGenreDetailScreenState();
}

class _MoodGenreDetailScreenState extends State<MoodGenreDetailScreen> {
  late final MoodTrackService _trackService =
      widget.trackService ?? MoodTrackService();
  List<SongModel> _tracks = [];
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    if (widget.initialTracks != null && widget.initialTracks!.isNotEmpty) {
      _tracks = widget.initialTracks!;
      _isLoading = false;
    } else {
      _fetchGenreTracks();
    }
  }

  Future<void> _fetchGenreTracks() async {
    setState(() => _isLoading = true);
    try {
      final results = await _trackService.tracksFor(
        query: widget.query,
        seed: widget.seed,
      );
      if (mounted) {
        setState(() {
          _tracks = results;
          _isLoading = false;
        });
        _rememberCovers(results);
      }
    } catch (_) {
      if (mounted) {
        setState(() => _isLoading = false);
      }
    }
  }

  /// Keeps the first distinct covers for the tile this page came from.
  void _rememberCovers(List<SongModel> songs) {
    final id = widget.moodId;
    if (id == null) return;
    final covers = <String>{
      for (final song in songs)
        if (song.thumbnailUrl.isNotEmpty) song.thumbnailUrl,
    }.take(4).toList();
    if (covers.isNotEmpty) {
      unawaited(StorageService().saveMoodCovers(id, covers));
    }
  }

  Widget _buildMosaicHeader() {
    // The tile's own covers when it has a full set, else the songs found.
    final images = widget.coverImages.length >= 4
        ? widget.coverImages
        : <String>{
            for (final song in _tracks)
              if (song.thumbnailUrl.isNotEmpty) song.thumbnailUrl,
          }.take(4).toList();

    return Container(
      width: 140,
      height: 140,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(20),
        boxShadow: [
          BoxShadow(
            color: widget.gradient.first.withOpacity(0.35),
            blurRadius: 20,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: images.length >= 4
          ? Column(
              children: [
                Expanded(
                  child: Row(
                    children: [
                      Expanded(
                        child: KuroImage(
                          images[0],
                          fallback: ColoredBox(color: widget.gradient.first),
                        ),
                      ),
                      Expanded(
                        child: KuroImage(
                          images[1],
                          fallback: ColoredBox(color: widget.gradient.last),
                        ),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: Row(
                    children: [
                      Expanded(
                        child: KuroImage(
                          images[2],
                          fallback: ColoredBox(color: widget.gradient.last),
                        ),
                      ),
                      Expanded(
                        child: KuroImage(
                          images[3],
                          fallback: ColoredBox(color: widget.gradient.first),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            )
          : Container(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: widget.gradient,
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
              ),
              child: const Center(
                child: Icon(
                  Icons.music_note_rounded,
                  size: 54,
                  color: Colors.white,
                ),
              ),
            ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final player = context.read<PlayerProvider>();
    final hasSong = context.select<PlayerProvider, bool>(
      (p) => p.currentSong != null,
    );

    final textPrimary = context.kuro.ink;
    final textMuted = context.kuro.inkMuted;

    return Scaffold(
      backgroundColor: theme.scaffoldBackgroundColor,
      body: Stack(
        children: [
          CustomScrollView(
            physics: const AlwaysScrollableScrollPhysics(
              parent: BouncingScrollPhysics(),
            ),
            slivers: [
              SliverAppBar(
                backgroundColor: Colors.transparent,
                elevation: 0,
                pinned: true,
                leading: Padding(
                  padding: const EdgeInsets.only(left: 12),
                  child: Center(child: const GlassBackButton()),
                ),
              ),

              // Hero Collage Header
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 24,
                    vertical: 8,
                  ),
                  child: Column(
                    children: [
                      _buildMosaicHeader(),
                      const SizedBox(height: 18),
                      Text(
                        widget.title,
                        style: TextStyle(
                          fontSize: 24,
                          fontWeight: FontWeight.w900,
                          letterSpacing: -0.5,
                          color: textPrimary,
                        ),
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 6),
                      Text(
                        _isLoading
                            ? 'Curating tracks...'
                            : '${_tracks.length} tracks • Curated Playlist',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: textMuted,
                        ),
                      ),
                      const SizedBox(height: 20),

                      // Action Buttons: Play All & Shuffle
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          GlassButton(
                            label: 'Play All',
                            icon: Icons.play_arrow_rounded,
                            primary: true,
                            onTap: () {
                              if (_tracks.isNotEmpty) {
                                player.playSong(
                                  _tracks.first,
                                  newQueue: _tracks,
                                  label: widget.title,
                                );
                              }
                            },
                          ),
                          const SizedBox(width: 14),
                          GlassIconButton(
                            icon: Icons.shuffle_rounded,
                            label: 'Shuffle',
                            onTap: () {
                              if (_tracks.isNotEmpty) {
                                player.playShuffled(
                                  _tracks,
                                  label: widget.title,
                                );
                              }
                            },
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),
                    ],
                  ),
                ),
              ),

              // Tracks List
              if (_isLoading)
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: Center(child: const KuroLoader(size: 34)),
                )
              else if (_tracks.isEmpty)
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: Center(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          Icons.queue_music_rounded,
                          size: 54,
                          color: textMuted,
                        ),
                        const SizedBox(height: 12),
                        Text(
                          'No tracks found for this mood',
                          style: TextStyle(color: textMuted, fontSize: 14),
                        ),
                      ],
                    ),
                  ),
                )
              else
                SliverPadding(
                  padding: const EdgeInsets.only(
                    left: 16,
                    right: 16,
                    bottom: 140,
                  ),
                  sliver: SliverList(
                    delegate: SliverChildBuilderDelegate((context, index) {
                      final song = _tracks[index];
                      return SongTile(
                        song: song,
                        queueContext: _tracks,
                        queueLabel: widget.title,
                        showAdd: true,
                        showDownload: true,
                      );
                    }, childCount: _tracks.length),
                  ),
                ),
            ],
          ),

          // Persistent Floating Mini-Player at bottom
          if (hasSong)
            const Positioned(
              left: 0,
              right: 0,
              bottom: 12,
              child: MiniPlayer(),
            ),
        ],
      ),
    );
  }
}
