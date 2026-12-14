import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../models/song_model.dart';
import '../../models/year_wrapped.dart';
import '../../services/artist_key.dart';
import '../../utils/haptics.dart';
import '../widgets/artist_avatar.dart';
import '../widgets/bouncing_widget.dart';
import '../widgets/kuro_image.dart';
import 'profile_habits.dart';
import 'profile_parts.dart';
import 'wrapped_stage.dart';

/// Shared helper to resolve a non-empty cover URL pool for cover-scroll fx.
List<String> _coverPoolFor(YearWrappedSummary s, [String? priority]) {
  final seen = <String>{};
  final out = <String>[];
  void add(String u) {
    if (u.isNotEmpty && seen.add(u)) out.add(u);
  }

  if (priority != null) add(priority);
  for (final u in s.mosaicCoverUrls) {
    add(u);
  }
  for (final item in s.topSongs) {
    add(item.song.thumbnailUrl);
  }
  for (final a in s.topAlbums) {
    add(a.coverUrl);
  }
  return out;
}

/// Chapter 7: Top Songs — Countdown (#5..#1 -> Full List) with 3-column
/// cover-matrix zoom and integrated #1 share-of-plays callout.
class WrappedTopSongsChapter extends StatefulWidget {
  const WrappedTopSongsChapter({
    super.key,
    required this.summary,
    required this.accent,
    required this.instantReveal,
    required this.playingSongId,
    required this.onPreviewSong,
    required this.onPlayAll,
    required this.onSavePlaylist,
    this.onHorizontalNavChanged,
  });

  final YearWrappedSummary summary;
  final Color accent;
  final bool instantReveal;
  final String? playingSongId;
  final ValueChanged<SongModel> onPreviewSong;
  final VoidCallback onPlayAll;
  final Future<void> Function() onSavePlaylist;
  final ValueChanged<WrappedHorizontalNavState>? onHorizontalNavChanged;

  @override
  State<WrappedTopSongsChapter> createState() => _WrappedTopSongsChapterState();
}

class _WrappedTopSongsChapterState extends State<WrappedTopSongsChapter> {
  final PageController _pager = PageController();
  int _pageIndex = 0;
  bool _showTop20 = false;
  bool _savingPlaylist = false;
  bool _savedPlaylist = false;

  int get _countdownCount => math.min(5, widget.summary.topSongs.length);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || widget.summary.topSongs.isEmpty) return;
      widget.onPreviewSong(_songForPage(_pageIndex));
      _notifyHorizontal();
    });
  }

  @override
  void didUpdateWidget(WrappedTopSongsChapter oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.summary.year != widget.summary.year) {
      if (_pager.hasClients) {
        _pager.jumpToPage(0);
      }
      setState(() => _pageIndex = 0);
      _notifyHorizontal();
    }
  }

  @override
  void dispose() {
    _pager.dispose();
    super.dispose();
  }

  void _notifyHorizontal() {
    final hasMultiCountdown = _countdownCount >= 2;
    final total = hasMultiCountdown ? _countdownCount + 1 : 1;
    widget.onHorizontalNavChanged?.call(
      WrappedHorizontalNavState(
        hasPrev: total > 1 && _pageIndex > 0,
        hasNext: total > 1 && _pageIndex < total - 1,
        onPrev: () => _selectPage((_pageIndex - 1).clamp(0, total - 1)),
        onNext: () => _selectPage((_pageIndex + 1).clamp(0, total - 1)),
      ),
    );
  }

  SongModel _songForPage(int index) {
    final songs = widget.summary.topSongs;
    if (index < _countdownCount) {
      return songs[_countdownCount - 1 - index].song;
    }
    return songs.first.song;
  }

  void _selectPage(int index) {
    KuroHaptics.tick();
    _pager.animateToPage(
      index,
      duration: const Duration(milliseconds: 280),
      curve: const Cubic(0.16, 1.0, 0.3, 1.0),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.summary;
    final songs = s.topSongs;
    if (songs.isEmpty) return const SizedBox.shrink();

    final mosaic = _coverPoolFor(s);
    final hasMultiCountdown = _countdownCount >= 2;
    final totalSubPages = hasMultiCountdown ? _countdownCount + 1 : 1;
    final isListPage = !hasMultiCountdown || _pageIndex == _countdownCount;

    return LayoutBuilder(
      key: const ValueKey('wrapped_top_songs_countdown_stage'),
      builder: (context, constraints) {
          Widget buildHeader() => WrappedKineticEntry(
            instant: widget.instantReveal,
            delayMs: 30,
            offsetY: 18,
            durationMs: 440,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      isListPage ? 'Your top songs' : 'Top songs · countdown',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: widget.accent.withOpacity(0.94),
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                        shadows: WrappedChapterPalette.headerShadows,
                      ),
                    ),
                  ),
                  if (hasMultiCountdown)
                    GestureDetector(
                      onTap: () =>
                          _selectPage(isListPage ? 0 : _countdownCount),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 4),
                        child: Text(
                          isListPage ? 'Cards' : 'Full list',
                          style: TextStyle(
                            color: widget.accent,
                            fontSize: 13,
                            fontWeight: FontWeight.w900,
                            decoration: TextDecoration.underline,
                            decorationColor: widget.accent,
                            shadows: WrappedChapterPalette.headerShadows,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          );

          Widget buildPager(double deckHeight) => PageView.builder(
            key: const ValueKey('wrapped_song_pager'),
            controller: _pager,
            itemCount: totalSubPages,
            onPageChanged: (idx) {
              KuroHaptics.tick();
              setState(() => _pageIndex = idx);
              widget.onPreviewSong(_songForPage(idx));
              _notifyHorizontal();
            },
            itemBuilder: (context, idx) {
              if (hasMultiCountdown && idx < _countdownCount) {
                final rank = _countdownCount - idx;
                final item = songs[rank - 1];
                return _SongCountdownHeroCard(
                  key: ValueKey('wrapped_song_card_$rank'),
                  rank: rank,
                  totalCountdown: _countdownCount,
                  totalYearPlays: s.plays,
                  item: item,
                  mosaicUrls: mosaic,
                  accent: widget.accent,
                  maxHeight: deckHeight,
                  isCurrentPage: idx == _pageIndex,
                  instantReveal: widget.instantReveal,
                  onTapPreview: () {
                    KuroHaptics.tick();
                    widget.onPreviewSong(item.song);
                  },
                );
              }
              final shown = _showTop20 ? songs : songs.take(5).toList();
              return _TopSongsListPage(
                songs: shown,
                allCount: songs.length,
                showTop20: _showTop20,
                accent: widget.accent,
                playingSongId: widget.playingSongId,
                animateBars: !widget.instantReveal,
                instantReveal: widget.instantReveal,
                savingPlaylist: _savingPlaylist,
                savedPlaylist: _savedPlaylist,
                onToggleTop20: () {
                  KuroHaptics.tick();
                  setState(() => _showTop20 = !_showTop20);
                },
                onTapSong: (song) {
                  KuroHaptics.tick();
                  widget.onPreviewSong(song);
                },
                onPlayAll: widget.onPlayAll,
                onSavePlaylist: _savingPlaylist
                    ? null
                    : () async {
                        setState(() => _savingPlaylist = true);
                        await widget.onSavePlaylist();
                        if (!mounted) return;
                        setState(() {
                          _savingPlaylist = false;
                          _savedPlaylist = true;
                        });
                      },
              );
            },
          );

          if (constraints.maxHeight < 460) {
            final deckHeight = (constraints.maxHeight - 132).clamp(260.0, 440.0);
            return SingleChildScrollView(
              physics: const ClampingScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(0, 8, 0, 88),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  buildHeader(),
                  const SizedBox(height: 8),
                  SizedBox(height: deckHeight, child: buildPager(deckHeight)),
                ],
              ),
            );
          }

          return Padding(
            padding: const EdgeInsets.fromLTRB(0, 8, 0, 88),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                buildHeader(),
                const SizedBox(height: 8),
                Expanded(
                  child: LayoutBuilder(
                    builder: (_, box) => buildPager(box.maxHeight),
                  ),
                ),
              ],
            ),
          );
      },
    );
  }
}

class _SongCountdownHeroCard extends StatefulWidget {
  const _SongCountdownHeroCard({
    super.key,
    required this.rank,
    required this.totalCountdown,
    required this.totalYearPlays,
    required this.item,
    required this.mosaicUrls,
    required this.accent,
    required this.maxHeight,
    required this.isCurrentPage,
    required this.instantReveal,
    required this.onTapPreview,
  });

  final int rank;
  final int totalCountdown;
  final int totalYearPlays;
  final WrappedSong item;
  final List<String> mosaicUrls;
  final Color accent;
  final double maxHeight;
  final bool isCurrentPage;
  final bool instantReveal;
  final VoidCallback onTapPreview;

  @override
  State<_SongCountdownHeroCard> createState() => _SongCountdownHeroCardState();
}

class _SongCountdownHeroCardState extends State<_SongCountdownHeroCard>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1360),
  );

  bool _playedCurrentEntry = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _syncEntry(force: true);
    });
  }

  @override
  void didUpdateWidget(_SongCountdownHeroCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.instantReveal && _ctrl.value < 1.0) {
      _ctrl.value = 1.0;
      return;
    }
    if (widget.isCurrentPage && !oldWidget.isCurrentPage) {
      _playedCurrentEntry = false;
      _syncEntry(force: true);
    } else if (!widget.isCurrentPage && oldWidget.isCurrentPage) {
      _playedCurrentEntry = false;
    }
  }

  void _syncEntry({bool force = false}) {
    final disable =
        widget.instantReveal ||
        (MediaQuery.maybeDisableAnimationsOf(context) ?? false);
    if (disable) {
      _ctrl.value = 1.0;
      return;
    }
    if (widget.isCurrentPage && (force || !_playedCurrentEntry)) {
      _playedCurrentEntry = true;
      _ctrl.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final artSize = (widget.maxHeight * 0.48).clamp(120.0, 218.0);
    final tileSize = (artSize * 0.44).clamp(52.0, 88.0);

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () {
        if (_ctrl.value < 0.98) {
          _ctrl.value = 1.0;
        } else {
          widget.onTapPreview();
        }
      },
      child: AnimatedBuilder(
        animation: _ctrl,
        builder: (context, _) {
          final t = _ctrl.value;
          final scrollPhase = const Cubic(
            0.12,
            0.90,
            0.24,
            1.0,
          ).transform((t / 0.56).clamp(0.0, 1.0));
          final zoomPhase = const Cubic(
            0.16,
            1.0,
            0.30,
            1.0,
          ).transform(((t - 0.45) / 0.43).clamp(0.0, 1.0));
          final gridOpacity = (1.0 - ((t - 0.36) / 0.24).clamp(0.0, 1.0));
          final textOpacity = const Cubic(
            0.16,
            1.0,
            0.30,
            1.0,
          ).transform(((t - 0.64) / 0.36).clamp(0.0, 1.0));

          final currentCoverScale =
              (tileSize / artSize) + (1.0 - tileSize / artSize) * zoomPhase;

          return Stack(
            alignment: Alignment.center,
            clipBehavior: Clip.hardEdge,
            children: [
              if (gridOpacity > 0.01)
                Positioned.fill(
                  child: Opacity(
                    opacity: gridOpacity,
                    child: _CoverScrollMatrix(
                      urls: widget.mosaicUrls,
                      targetUrl: widget.item.song.thumbnailUrl,
                      targetTitle: widget.item.song.title,
                      rankSeed: widget.rank,
                      scrollProgress: scrollPhase,
                      tileSize: tileSize,
                      accent: widget.accent,
                    ),
                  ),
                ),
              if (zoomPhase > 0.05)
                Positioned(
                  top: 16,
                  child: Opacity(
                    opacity: zoomPhase * 0.85,
                    child: IgnorePointer(
                      child: SizedBox(
                        width: artSize * 1.45,
                        height: artSize * 1.25,
                        child: CustomPaint(
                          painter: WrappedThermalAuraPainter(
                            accent: widget.accent,
                            phase: widget.rank * 0.9 + zoomPhase * 1.2,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              SingleChildScrollView(
                physics: const ClampingScrollPhysics(),
                padding: const EdgeInsets.symmetric(horizontal: 24),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Opacity(
                      opacity: textOpacity,
                      child: Text(
                        '0${widget.rank}',
                        style: TextStyle(
                          color: widget.accent,
                          fontSize: 30,
                          height: 0.95,
                          fontWeight: FontWeight.w900,
                          letterSpacing: -1.1,
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Transform.scale(
                      scale: currentCoverScale,
                      child: SizedBox(
                        width: artSize,
                        height: artSize,
                        child: KuroImage(
                          widget.item.song.thumbnailUrl,
                          width: artSize,
                          height: artSize,
                          fallback: WrappedCoverFallback(
                            title: widget.item.song.title,
                            accent: widget.accent,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 18),
                    Opacity(
                      opacity: textOpacity,
                      child: Transform.translate(
                        offset: Offset(0, 14 * (1 - textOpacity)),
                        child: Column(
                          children: [
                            Text(
                              widget.item.song.title,
                              textAlign: TextAlign.center,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 23,
                                height: 1.08,
                                fontWeight: FontWeight.w900,
                                letterSpacing: -0.9,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              widget.item.song.artist,
                              textAlign: TextAlign.center,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: widget.accent.withOpacity(0.88),
                                fontSize: 15,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const SizedBox(height: 8),
                            Text(
                              () {
                                final fh = widget.item.firstHeard;
                                final sharePct =
                                    widget.rank == 1 && widget.totalYearPlays > 0
                                    ? ((widget.item.plays / widget.totalYearPlays) * 100).round()
                                    : 0;
                                final parts = <String>[
                                  if (fh != null)
                                    'First heard in ${HabitWords.months[fh.month - 1]}',
                                  '${widget.item.plays} plays',
                                  if (widget.item.estimatedMinutes > 0)
                                    '${widget.item.estimatedMinutes} min',
                                  if (sharePct > 0) '$sharePct% of your year',
                                ];
                                return parts.join(' · ');
                              }(),
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                color: Colors.white.withOpacity(0.72),
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            if (widget.totalCountdown > 1) ...[
                              const SizedBox(height: 8),
                              Text(
                                widget.rank > 1
                                    ? '← Swipe for 0${widget.rank - 1}'
                                    : '← Swipe for full list',
                                style: const TextStyle(
                                  color: Colors.white54,
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _CoverScrollMatrix extends StatelessWidget {
  const _CoverScrollMatrix({
    required this.urls,
    required this.targetUrl,
    required this.targetTitle,
    required this.rankSeed,
    required this.scrollProgress,
    required this.tileSize,
    required this.accent,
  });

  final List<String> urls;
  final String targetUrl;
  final String targetTitle;
  final int rankSeed;
  final double scrollProgress;
  final double tileSize;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    const cols = 3;
    const rows = 9;
    const gap = 10.0;
    final cellSpan = tileSize + gap;
    final travel = (1.0 - scrollProgress) * cellSpan * 3.8;
    final pool = urls.isNotEmpty ? urls : [targetUrl];

    return ShaderMask(
      shaderCallback: (bounds) => const RadialGradient(
        radius: 0.72,
        colors: [Colors.white, Color(0x88FFFFFF), Colors.transparent],
        stops: [0.22, 0.62, 1.0],
      ).createShader(bounds),
      blendMode: BlendMode.dstIn,
      child: OverflowBox(
        maxHeight: double.infinity,
        child: Transform.translate(
          offset: Offset(0, travel - cellSpan * 0.7),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (var r = 0; r < rows; r++)
                Padding(
                  padding: const EdgeInsets.only(bottom: gap),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      for (var c = 0; c < cols; c++)
                        Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: gap * 0.5,
                          ),
                          child: () {
                            final isCenter = r == 4 && c == 1;
                            final url = isCenter
                                ? targetUrl
                                : pool[(r * cols + c + rankSeed * 2) %
                                      pool.length];
                            return Opacity(
                              opacity: isCenter ? 0.95 : 0.42,
                              child: SizedBox(
                                width: tileSize,
                                height: tileSize,
                                child: KuroImage(
                                  url,
                                  width: tileSize,
                                  height: tileSize,
                                  fallback: WrappedCoverFallback(
                                    title: isCenter ? targetTitle : 'KURO',
                                    accent: accent,
                                  ),
                                ),
                              ),
                            );
                          }(),
                        ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _TopSongsListPage extends StatelessWidget {
  const _TopSongsListPage({
    required this.songs,
    required this.allCount,
    required this.showTop20,
    required this.accent,
    required this.playingSongId,
    required this.animateBars,
    required this.instantReveal,
    required this.savingPlaylist,
    required this.savedPlaylist,
    required this.onToggleTop20,
    required this.onTapSong,
    required this.onPlayAll,
    required this.onSavePlaylist,
  });

  final List<WrappedSong> songs;
  final int allCount;
  final bool showTop20;
  final Color accent;
  final String? playingSongId;
  final bool animateBars;
  final bool instantReveal;
  final bool savingPlaylist;
  final bool savedPlaylist;
  final VoidCallback onToggleTop20;
  final ValueChanged<SongModel> onTapSong;
  final VoidCallback onPlayAll;
  final VoidCallback? onSavePlaylist;

  @override
  Widget build(BuildContext context) {
    const sizes = <double>[70, 63, 56, 50, 44];
    return SingleChildScrollView(
      physics: const ClampingScrollPhysics(),
      padding: const EdgeInsets.symmetric(horizontal: 22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          WrappedKineticEntry(
            instant: instantReveal,
            delayMs: 20,
            offsetY: 16,
            durationMs: 420,
            child: Row(
              children: [
                const Expanded(
                  child: Text(
                    'Your Top Songs',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 22,
                      fontWeight: FontWeight.w900,
                      letterSpacing: -0.8,
                    ),
                  ),
                ),
                if (allCount > 5)
                  GestureDetector(
                    onTap: onToggleTop20,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: Text(
                        showTop20 ? 'Top 5' : 'Top 20',
                        style: TextStyle(
                          color: accent,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w800,
                          decoration: TextDecoration.underline,
                          decorationColor: accent,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          for (var i = 0; i < songs.length; i++)
            WrappedKineticEntry(
              instant: instantReveal || i >= 5,
              delayMs: 60 + i * 45,
              offsetY: 16,
              durationMs: 420,
              child: i < 5
                  ? _TaperedSongRow(
                      rank: i + 1,
                      item: songs[i],
                      coverSize: sizes[i],
                      accent: accent,
                      active: playingSongId == songs[i].song.id,
                      animateBars: animateBars,
                      onTap: () => onTapSong(songs[i].song),
                    )
                  : _EditorialSongRow(
                      rank: i + 1,
                      item: songs[i],
                      accent: accent,
                      active: playingSongId == songs[i].song.id,
                      animateBars: animateBars,
                      onTap: () => onTapSong(songs[i].song),
                    ),
            ),
          const SizedBox(height: 16),
          WrappedKineticEntry(
            instant: instantReveal,
            delayMs: 240,
            offsetY: 14,
            durationMs: 420,
            child: Row(
            children: [
              Expanded(
                child: BouncingWidget(
                  onTap: onPlayAll,
                  scaleFactor: 0.97,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 12,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: const Text(
                      'PLAY TOP SONGS',
                      textAlign: TextAlign.center,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: Color(0xFF0A0B0E),
                        fontSize: 12,
                        fontWeight: FontWeight.w900,
                        letterSpacing: 0.4,
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: BouncingWidget(
                  onTap: onSavePlaylist,
                  scaleFactor: 0.97,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 12,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.transparent,
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(
                        color: savedPlaylist ? accent : Colors.white38,
                        width: 0.9,
                      ),
                    ),
                    child: Text(
                      savingPlaylist
                          ? 'SAVING…'
                          : (savedPlaylist ? 'SAVED' : 'SAVE PLAYLIST'),
                      textAlign: TextAlign.center,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: savedPlaylist ? accent : Colors.white,
                        fontSize: 12,
                        fontWeight: FontWeight.w900,
                        letterSpacing: 0.4,
                      ),
                    ),
                  ),
                ),
              ),
            ],
            ),
          ),
        ],
      ),
    );
  }
}

class _TaperedSongRow extends StatelessWidget {
  const _TaperedSongRow({
    required this.rank,
    required this.item,
    required this.coverSize,
    required this.accent,
    required this.active,
    required this.animateBars,
    required this.onTap,
  });

  final int rank;
  final WrappedSong item;
  final double coverSize;
  final Color accent;
  final bool active;
  final bool animateBars;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Row(
        children: [
          SizedBox(
            width: 28,
            child: Text(
              '#$rank',
              style: TextStyle(
                color: active ? Colors.white : accent,
                fontSize: 15,
                fontWeight: FontWeight.w900,
                letterSpacing: -0.3,
              ),
            ),
          ),
          SizedBox(
            width: coverSize,
            height: coverSize,
            child: KuroImage(
              item.song.thumbnailUrl,
              fit: BoxFit.cover,
              fallback: WrappedCoverFallback(
                title: item.song.title,
                accent: accent,
              ),
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  item.song.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: active ? Colors.white : accent,
                    fontSize: 17.5,
                    height: 1.08,
                    fontWeight: FontWeight.w900,
                    letterSpacing: -0.4,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  '${item.song.artist} · ${item.plays} plays',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: (active ? Colors.white : accent).withOpacity(0.76),
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
          if (active) ...[
            const SizedBox(width: 8),
            WrappedEqualizerBars(
              active: true,
              animate: animateBars,
              color: Colors.white,
              size: 13,
            ),
          ],
        ],
      ),
    );
  }
}

class _EditorialSongRow extends StatelessWidget {
  const _EditorialSongRow({
    required this.rank,
    required this.item,
    required this.accent,
    required this.active,
    required this.animateBars,
    required this.onTap,
  });

  final int rank;
  final WrappedSong item;
  final Color accent;
  final bool active;
  final bool animateBars;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 2),
        decoration: BoxDecoration(
          border: Border(
            bottom: BorderSide(
              color: accent.withOpacity(0.18),
              width: 0.6,
            ),
          ),
        ),
        child: Row(
          children: [
            SizedBox(
              width: 30,
              child: Text(
                '#$rank',
                style: TextStyle(
                  color: active ? Colors.white : accent.withOpacity(0.82),
                  fontSize: 14,
                  fontWeight: FontWeight.w900,
                ),
              ),
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    item.song.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: active ? Colors.white : accent,
                      fontSize: 16.5,
                      height: 1.08,
                      fontWeight: FontWeight.w900,
                      letterSpacing: -0.3,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    item.song.artist,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: (active ? Colors.white : accent).withOpacity(0.72),
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            if (active)
              WrappedEqualizerBars(
                active: true,
                animate: animateBars,
                color: Colors.white,
                size: 13,
              )
            else
              Text(
                '${item.plays}',
                style: TextStyle(
                  color: accent.withOpacity(0.75),
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Chapter 6: "How your year moved" — Split zine liner contrasting a
/// short-lived monthly obsession ("The Sprint") against the song that spanned
/// the most months ("The Anchor").
class WrappedPhasesChapter extends StatelessWidget {
  const WrappedPhasesChapter({
    super.key,
    required this.summary,
    required this.accent,
    required this.instantReveal,
    required this.onPreviewSong,
    this.playingSongId,
  });

  final YearWrappedSummary summary;
  final Color accent;
  final bool instantReveal;
  final ValueChanged<SongModel> onPreviewSong;
  final String? playingSongId;

  @override
  Widget build(BuildContext context) {
    final sprint = summary.sprintSong;
    final anchor = summary.anchorSong;
    if (sprint == null || anchor == null) return const SizedBox.shrink();

    final ruleColor = accent.withValues(alpha: 0.36);
    final sprintMonth = HabitWords.months[sprint.peakMonth.month - 1];
    final sprintDetail = sprint.monthsActive <= 1
        ? '${sprint.peakMonthPlays}× in $sprintMonth · burned bright fast'
        : '${sprint.peakMonthPlays}× peak in $sprintMonth · ${sprint.plays} plays total';
    final anchorDetail =
        '${anchor.plays} plays across ${anchor.monthsActive} months';

    return WrappedCenteredScroll(
      key: const ValueKey('wrapped_phases_chapter'),
      padding: const EdgeInsets.fromLTRB(24, 14, 24, 92),
      reservedVertical: 106,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          WrappedKineticEntry(
            instant: instantReveal,
            delayMs: 30,
            offsetY: 18,
            durationMs: 460,
            child: Text(
              'How your year moved',
              textAlign: TextAlign.center,
              style: WrappedTypography.editorialTitle(accent, fontSize: 22.5),
            ),
          ),
          const SizedBox(height: 18),
          WrappedHairlineRule(
            color: Colors.white.withValues(alpha: 0.42),
            thickness: 0.75,
          ),
          WrappedKineticEntry(
            instant: instantReveal,
            delayMs: 95,
            offsetY: 20,
            durationMs: 480,
            child: _PhaseLinerBlock(
              key: const ValueKey('wrapped_phase_sprint'),
              eyebrow: 'THE SPRINT · ${sprintMonth.toUpperCase()}',
              spotlight: sprint,
              detail: sprintDetail,
              accent: accent,
              playing: playingSongId == sprint.song.id,
              animateBars: !instantReveal,
              auraPhase: 0.4,
              onTap: () {
                KuroHaptics.tick();
                onPreviewSong(sprint.song);
              },
            ),
          ),
          WrappedHairlineRule(color: ruleColor, thickness: 0.75),
          WrappedKineticEntry(
            instant: instantReveal,
            delayMs: 170,
            offsetY: 20,
            durationMs: 480,
            child: _PhaseLinerBlock(
              key: const ValueKey('wrapped_phase_anchor'),
              eyebrow: 'THE ANCHOR · ${anchor.monthsActive} MONTHS',
              spotlight: anchor,
              detail: anchorDetail,
              accent: accent,
              playing: playingSongId == anchor.song.id,
              animateBars: !instantReveal,
              auraPhase: 1.9,
              onTap: () {
                KuroHaptics.tick();
                onPreviewSong(anchor.song);
              },
            ),
          ),
          WrappedHairlineRule(color: ruleColor, thickness: 0.75),
        ],
      ),
    );
  }
}

class _PhaseLinerBlock extends StatelessWidget {
  const _PhaseLinerBlock({
    super.key,
    required this.eyebrow,
    required this.spotlight,
    required this.detail,
    required this.accent,
    required this.playing,
    required this.animateBars,
    required this.auraPhase,
    required this.onTap,
  });

  final String eyebrow;
  final WrappedPhaseSpotlight spotlight;
  final String detail;
  final Color accent;
  final bool playing;
  final bool animateBars;
  final double auraPhase;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 20),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Stack(
              alignment: Alignment.center,
              clipBehavior: Clip.none,
              children: [
                if (playing)
                  IgnorePointer(
                    child: SizedBox(
                      width: 98,
                      height: 98,
                      child: CustomPaint(
                        painter: WrappedThermalAuraPainter(
                          accent: accent,
                          phase: auraPhase,
                        ),
                      ),
                    ),
                  ),
                SizedBox(
                  width: 74,
                  height: 74,
                  child: KuroImage(
                    spotlight.song.thumbnailUrl,
                    width: 74,
                    height: 74,
                    fallback: WrappedCoverFallback(
                      title: spotlight.song.title,
                      accent: accent,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    eyebrow,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: WrappedTypography.display(
                      TextStyle(
                        color: accent,
                        fontSize: 10.5,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 1.2,
                      ),
                    ),
                  ),
                  const SizedBox(height: 5),
                  Text(
                    spotlight.song.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: WrappedTypography.heroStatement(
                      Colors.white,
                      fontSize: 21,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    spotlight.song.artist,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: 0.78),
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 5),
                  Text(
                    detail,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: 0.62),
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 10),
            if (playing)
              WrappedEqualizerBars(
                active: true,
                animate: animateBars,
                color: accent,
                size: 14,
              )
            else
              WrappedPlayTriangle(
                color: accent.withValues(alpha: 0.88),
                size: 12,
              ),
          ],
        ),
      ),
    );
  }
}

/// Chapter 8: "Albums you lived in" — Counter-scrolling horizontal cover
/// filmstrips -> center zoom into clean unframed swipeable album sleeves.
class WrappedAlbumsChapter extends StatefulWidget {
  const WrappedAlbumsChapter({
    super.key,
    required this.summary,
    required this.accent,
    required this.instantReveal,
    required this.onPreviewSong,
    this.fallbackSongs = const [],
    this.onHorizontalNavChanged,
  });

  final YearWrappedSummary summary;
  final Color accent;
  final bool instantReveal;
  final ValueChanged<SongModel> onPreviewSong;
  final List<SongModel> fallbackSongs;
  final ValueChanged<WrappedHorizontalNavState>? onHorizontalNavChanged;

  @override
  State<WrappedAlbumsChapter> createState() => _WrappedAlbumsChapterState();
}

class _AlbumEntry {
  const _AlbumEntry({
    required this.rank,
    required this.title,
    required this.subtitle,
    required this.trackCount,
    required this.metric,
    this.insight,
    required this.coverUrl,
    this.previewSong,
  });

  final int rank;
  final String title;
  final String subtitle;
  final int trackCount;
  final String metric;
  final String? insight;
  final String coverUrl;
  final SongModel? previewSong;
}

class _WrappedAlbumsChapterState extends State<WrappedAlbumsChapter>
    with SingleTickerProviderStateMixin {
  int _frontIndex = 0;
  double _albumPage = 0.0;
  bool _listMode = false;

  late final PageController _albumPager = PageController(viewportFraction: 0.64)
    ..addListener(() {
      if (!mounted || !_albumPager.hasClients) return;
      final page = _albumPager.page;
      if (page != null) {
        setState(() => _albumPage = page);
      }
    });

  late final AnimationController _introCtrl = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1280),
  );

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final reduce =
          widget.instantReveal ||
          (MediaQuery.maybeDisableAnimationsOf(context) ?? false);
      if (reduce) {
        _introCtrl.value = 1.0;
      } else {
        _introCtrl.forward(from: 0);
      }
      _notifyHorizontal(_entries());
    });
  }

  void _notifyHorizontal(List<_AlbumEntry> items) {
    final total = items.length;
    if (_listMode || total <= 1) {
      widget.onHorizontalNavChanged?.call(const WrappedHorizontalNavState());
      return;
    }
    final activeIdx = _frontIndex % total;
    widget.onHorizontalNavChanged?.call(
      WrappedHorizontalNavState(
        hasPrev: activeIdx > 0,
        hasNext: activeIdx < total - 1,
        onPrev: () => _jumpToAlbum((activeIdx - 1).clamp(0, total - 1), total, items),
        onNext: () => _jumpToAlbum((activeIdx + 1).clamp(0, total - 1), total, items),
      ),
    );
  }

  @override
  void dispose() {
    _albumPager.dispose();
    _introCtrl.dispose();
    super.dispose();
  }

  SongModel? _songForAlbum(WrappedAlbum album) {
    if (album.topSong != null && album.topSong!.id.isNotEmpty) {
      return album.topSong;
    }
    final lower = album.title.trim().toLowerCase();
    final topSongs = [for (final s in widget.summary.topSongs) s.song];
    final pool = [...topSongs, ...widget.fallbackSongs];
    for (final s in pool) {
      if (s.id.isNotEmpty && s.album.trim().toLowerCase() == lower) return s;
    }
    if (album.topTrackTitle != null && album.topTrackTitle!.isNotEmpty) {
      final trackLower = album.topTrackTitle!.trim().toLowerCase();
      for (final s in pool) {
        if (s.id.isNotEmpty && s.title.trim().toLowerCase() == trackLower) {
          return s;
        }
      }
    }
    final artistKey = primaryArtistKey(album.artistName);
    if (artistKey.isNotEmpty) {
      for (final s in pool) {
        if (s.id.isNotEmpty && primaryArtistKey(s.artist) == artistKey) return s;
      }
    }
    return topSongs.firstOrNull;
  }

  List<_AlbumEntry> _entries() {
    final albums = widget.summary.topAlbums;
    if (albums.isNotEmpty) {
      return [
        for (var i = 0; i < albums.length; i++)
          _AlbumEntry(
            rank: i + 1,
            title: albums[i].title,
            subtitle: albums[i].artistName,
            trackCount: albums[i].trackCount,
            metric:
                '${albums[i].plays} plays · ${albums[i].trackCount} ${albums[i].trackCount == 1 ? 'track' : 'tracks'} · ${albums[i].estimatedMinutes} min',
            insight: () {
              final parts = <String>[];
              if (albums[i].topTrackTitle != null &&
                  albums[i].topTrackTitle!.isNotEmpty) {
                parts.add(
                  'Top track: ${albums[i].topTrackTitle} (${albums[i].topTrackPlays}×)',
                );
              }
              if (albums[i].monthsSpanned > 1) {
                parts.add('Spanned ${albums[i].monthsSpanned} months');
              }
              return parts.isEmpty ? null : parts.join(' · ');
            }(),
            coverUrl: albums[i].coverUrl,
            previewSong: _songForAlbum(albums[i]),
          ),
      ];
    }
    return const [];
  }

  void _jumpToAlbum(int index, int total, List<_AlbumEntry> items) {
    if (total <= 1 || !_albumPager.hasClients) return;
    final target = index % total;
    KuroHaptics.tick();
    _albumPager.animateToPage(
      target,
      duration: const Duration(milliseconds: 300),
      curve: const Cubic(0.16, 1.0, 0.3, 1.0),
    );
  }

  @override
  Widget build(BuildContext context) {
    final items = _entries();
    if (items.isEmpty) return const SizedBox.shrink();
    final total = items.length;
    final activeIdx = _frontIndex % total;
    final active = items[activeIdx];
    final pool = [
      for (final item in items)
        if (item.coverUrl.isNotEmpty) item.coverUrl,
      ..._coverPoolFor(widget.summary),
    ];

    return AnimatedBuilder(
      animation: _introCtrl,
      builder: (context, _) {
        final t = _introCtrl.value;
        final ribbonPhase = const Cubic(0.14, 0.9, 0.24, 1.0)
            .transform((t / 0.54).clamp(0.0, 1.0));
        final zoomPhase = const Cubic(0.16, 1.0, 0.30, 1.0)
            .transform(((t - 0.44) / 0.44).clamp(0.0, 1.0));
        final bgOpacity = (1.0 - ((t - 0.46) / 0.28).clamp(0.0, 1.0));
        final textOpacity = const Cubic(0.16, 1.0, 0.30, 1.0)
            .transform(((t - 0.62) / 0.36).clamp(0.0, 1.0));
        final stackScale = 0.62 + 0.38 * zoomPhase;

        return Stack(
          alignment: Alignment.topLeft,
          clipBehavior: Clip.hardEdge,
          children: [
            if (bgOpacity > 0.01)
              Positioned.fill(
                child: Opacity(
                  opacity: bgOpacity,
                  child: _HorizontalCoverFilmstrip(
                    urls: pool,
                    targetUrl: active.coverUrl,
                    targetTitle: active.title,
                    progress: ribbonPhase,
                    accent: widget.accent,
                  ),
                ),
              ),
            if (zoomPhase > 0.05)
              Positioned(
                top: 48,
                left: 0,
                right: 0,
                child: Opacity(
                  opacity: zoomPhase * 0.72,
                  child: IgnorePointer(
                    child: Center(
                      child: SizedBox(
                        width: 300,
                        height: 220,
                        child: CustomPaint(
                          painter: WrappedThermalAuraPainter(
                            accent: widget.accent,
                            phase: activeIdx * 0.8 + zoomPhase,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            WrappedCenteredScroll(
              padding: const EdgeInsets.fromLTRB(0, 12, 0, 92),
              reservedVertical: 104,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 24),
                    child: Opacity(
                      opacity: textOpacity,
                      child: Transform.translate(
                        offset: Offset(0, 12 * (1 - textOpacity)),
                        child: SizedBox(
                          width: double.infinity,
                          child: Wrap(
                            alignment: WrapAlignment.spaceBetween,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            spacing: 10,
                            runSpacing: 8,
                            children: [
                              Text(
                                'Albums you lived in',
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: WrappedTypography.editorialTitle(
                                  widget.accent,
                                  fontSize: 25,
                                ),
                              ),
                              if (total >= 2)
                                Container(
                                  padding: const EdgeInsets.all(2),
                                  decoration: BoxDecoration(
                                    color: Colors.white.withOpacity(0.10),
                                    borderRadius: BorderRadius.circular(999),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      _ModeChip(
                                        label: 'Cards',
                                        selected: !_listMode,
                                        accent: widget.accent,
                                        onTap: () {
                                          setState(() => _listMode = false);
                                          _notifyHorizontal(items);
                                        },
                                      ),
                                      _ModeChip(
                                        label: 'List',
                                        selected: _listMode,
                                        accent: widget.accent,
                                        onTap: () {
                                          setState(() => _listMode = true);
                                          _notifyHorizontal(items);
                                        },
                                      ),
                                    ],
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 18),
                  if (_listMode)
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 24),
                      child: Opacity(
                        opacity: textOpacity,
                        child: _AlbumsRankedView(
                          items: items,
                          accent: widget.accent,
                          onSelect: (i) {
                            final song = items[i].previewSong;
                            if (song != null) widget.onPreviewSong(song);
                          },
                        ),
                      ),
                    )
                  else ...[
                    Transform.scale(
                      scale: stackScale,
                      child: SizedBox(
                        height: 214,
                        child: PageView.builder(
                          key: const ValueKey('wrapped_crate_stack'),
                          controller: _albumPager,
                          itemCount: total,
                          onPageChanged: (idx) {
                            KuroHaptics.tick();
                            setState(() => _frontIndex = idx);
                            _notifyHorizontal(items);
                            final song = items[idx].previewSong;
                            if (song != null) widget.onPreviewSong(song);
                          },
                          itemBuilder: (context, idx) {
                            final entry = items[idx];
                            final delta = (idx - _albumPage).clamp(-1.5, 1.5);
                            final scale = (1.0 - delta.abs() * 0.16).clamp(
                              0.74,
                              1.0,
                            );
                            final rotY = delta * 0.44;
                            final itemOpacity =
                                (1.0 - delta.abs() * 0.42).clamp(0.40, 1.0);
                            return Center(
                              child: GestureDetector(
                                onTap: () {
                                  if (_introCtrl.value < 0.98) {
                                    _introCtrl.value = 1.0;
                                    return;
                                  }
                                  if (idx != activeIdx) {
                                    _jumpToAlbum(idx, total, items);
                                    return;
                                  }
                                  final song =
                                      entry.previewSong ??
                                      widget.summary.topSongs.firstOrNull?.song;
                                  if (song != null) {
                                    KuroHaptics.tick();
                                    widget.onPreviewSong(song);
                                  } else if (total > 1) {
                                    _jumpToAlbum(idx + 1, total, items);
                                  }
                                },
                                child: Transform(
                                  alignment: Alignment.center,
                                  transform: Matrix4.identity()
                                    ..setEntry(3, 2, 0.0014)
                                    ..rotateY(rotY)
                                    ..scaleByDouble(scale, scale, 1.0, 1.0),
                                  child: Opacity(
                                    opacity: itemOpacity,
                                    child: SizedBox(
                                      width: 196,
                                      height: 196,
                                      child: KuroImage(
                                        entry.coverUrl,
                                        fit: BoxFit.cover,
                                        fallback: WrappedCoverFallback(
                                          title: entry.title,
                                          accent: widget.accent,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                    ),
                    const SizedBox(height: 18),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 24),
                      child: Opacity(
                        opacity: textOpacity,
                        child: Transform.translate(
                          offset: Offset(0, 14 * (1 - textOpacity)),
                          child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            WrappedHairlineRule(
                              color: widget.accent.withOpacity(0.26),
                            ),
                            const SizedBox(height: 12),
                            AnimatedSwitcher(
                              duration: const Duration(milliseconds: 220),
                              child: Column(
                                key: ValueKey('crate_meta_$activeIdx'),
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'ALBUM · ${active.trackCount} ${active.trackCount == 1 ? 'TRACK' : 'TRACKS'}',
                                    style: TextStyle(
                                      color: widget.accent.withOpacity(0.86),
                                      fontSize: 10,
                                      fontWeight: FontWeight.w800,
                                      letterSpacing: 1.3,
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  SizedBox(
                                    width: double.infinity,
                                    child: Text(
                                      '#${active.rank} · ${active.title}',
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontSize: 22,
                                        height: 1.08,
                                        fontWeight: FontWeight.w900,
                                        letterSpacing: -0.7,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    'by ${active.subtitle}',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: widget.accent,
                                      fontSize: 14,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    active.metric,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: Colors.white.withOpacity(0.74),
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  if (active.insight != null) ...[
                                    const SizedBox(height: 4),
                                    Text(
                                      active.insight!,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        color: widget.accent.withOpacity(0.86),
                                        fontSize: 12,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                            const SizedBox(height: 12),
                            Text(
                              total > 1
                                  ? 'Swipe the sleeve for the next one · ${activeIdx + 1} of $total'
                                  : 'Your top rotation',
                              style: const TextStyle(
                                color: Colors.white54,
                                fontSize: 11.5,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}

class _AlbumsRankedView extends StatelessWidget {
  const _AlbumsRankedView({
    required this.items,
    required this.accent,
    required this.onSelect,
  });

  final List<_AlbumEntry> items;
  final Color accent;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) {
    final fan = items.take(5).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          height: 112,
          child: Center(
            child: SizedBox(
              width: math.min(270.0, 96.0 + (fan.length - 1) * 34.0),
              height: 108,
              child: Stack(
                alignment: Alignment.center,
                clipBehavior: Clip.none,
                children: [
                  for (var i = fan.length - 1; i >= 0; i--)
                    Positioned(
                      left: i * 32.0,
                      top: (i % 2) * 8.0,
                      child: Transform.rotate(
                        angle: (i - (fan.length - 1) / 2) * 0.07,
                        child: SizedBox(
                          width: 88,
                          height: 88,
                          child: KuroImage(
                            fan[i].coverUrl,
                            fit: BoxFit.cover,
                            fallback: WrappedCoverFallback(
                              title: fan[i].title,
                              accent: accent,
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(height: 16),
        WrappedHairlineRule(color: accent.withOpacity(0.24)),
        const SizedBox(height: 10),
        for (var i = 0; i < fan.length; i++)
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () {
              KuroHaptics.tick();
              onSelect(i);
            },
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Row(
                children: [
                  SizedBox(
                    width: 24,
                    child: Text(
                      '${fan[i].rank}',
                      style: TextStyle(
                        color: i == 0 ? accent : Colors.white60,
                        fontSize: 15,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          fan[i].title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        Text(
                          fan[i].subtitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: accent.withOpacity(0.85),
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

class _HorizontalCoverFilmstrip extends StatelessWidget {
  const _HorizontalCoverFilmstrip({
    required this.urls,
    required this.targetUrl,
    required this.targetTitle,
    required this.progress,
    required this.accent,
  });

  final List<String> urls;
  final String targetUrl;
  final String targetTitle;
  final double progress;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    final pool = urls.isNotEmpty ? urls : [targetUrl];
    const tile = 84.0;
    const gap = 10.0;
    final shift = (1.0 - progress) * 260.0;

    return ShaderMask(
      shaderCallback: (bounds) => const RadialGradient(
        radius: 0.72,
        colors: [Colors.white, Color(0x88FFFFFF), Colors.transparent],
        stops: [0.22, 0.62, 1.0],
      ).createShader(bounds),
      blendMode: BlendMode.dstIn,
      child: OverflowBox(
        maxWidth: double.infinity,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            for (var r = 0; r < 3; r++)
              Padding(
                padding: const EdgeInsets.only(bottom: gap),
                child: Transform.translate(
                  offset: Offset(r.isEven ? -shift : shift, 0),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      for (var c = 0; c < 7; c++)
                        Padding(
                          padding: const EdgeInsets.only(right: gap),
                          child: Opacity(
                            opacity: (r == 1 && c == 3) ? 0.94 : 0.44,
                            child: SizedBox(
                              width: tile,
                              height: tile,
                              child: KuroImage(
                                (r == 1 && c == 3)
                                    ? targetUrl
                                    : pool[(r * 7 + c) % pool.length],
                                width: tile,
                                height: tile,
                                fallback: WrappedCoverFallback(
                                  title: targetTitle,
                                  accent: accent,
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _TiltedWallDrift extends StatelessWidget {
  const _TiltedWallDrift({
    required this.urls,
    required this.targetUrl,
    required this.targetTitle,
    required this.progress,
    required this.accent,
  });

  final List<String> urls;
  final String targetUrl;
  final String targetTitle;
  final double progress;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    final pool = urls.isNotEmpty ? urls : [targetUrl];
    const tile = 78.0;
    const gap = 10.0;
    final pitch = 0.34 * (1.0 - progress * 0.72);
    final roll = -0.22 * (1.0 - progress * 0.72);
    final drift = (1.0 - progress) * 200.0;

    return ShaderMask(
      shaderCallback: (bounds) => const RadialGradient(
        radius: 0.74,
        colors: [Colors.white, Color(0x88FFFFFF), Colors.transparent],
        stops: [0.22, 0.64, 1.0],
      ).createShader(bounds),
      blendMode: BlendMode.dstIn,
      child: OverflowBox(
        maxWidth: double.infinity,
        maxHeight: double.infinity,
        child: Transform(
          alignment: Alignment.center,
          transform: Matrix4.identity()
            ..setEntry(3, 2, 0.0014)
            ..rotateX(pitch)
            ..rotateZ(roll)
            ..translateByDouble(-drift * 0.4, drift, 0, 1),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (var r = 0; r < 5; r++)
                Padding(
                  padding: const EdgeInsets.only(bottom: gap),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      for (var c = 0; c < 4; c++)
                        Padding(
                          padding: const EdgeInsets.only(right: gap),
                          child: Opacity(
                            opacity: (r == 2 && c == 1) ? 0.94 : 0.42,
                            child: SizedBox(
                              width: tile,
                              height: tile,
                              child: KuroImage(
                                (r == 2 && c == 1)
                                    ? targetUrl
                                    : pool[(r * 4 + c) % pool.length],
                                width: tile,
                                height: tile,
                                fallback: WrappedCoverFallback(
                                  title: targetTitle,
                                  accent: accent,
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Chapter 11: "Your listening identity" — 3D drifting cover backdrop behind
/// unboxed editorial persona + expectation-vs-reality, loyalty %, and scope.
class WrappedSoundDnaChapter extends StatefulWidget {
  const WrappedSoundDnaChapter({
    super.key,
    required this.summary,
    required this.accent,
    required this.instantReveal,
  });

  final YearWrappedSummary summary;
  final Color accent;
  final bool instantReveal;

  @override
  State<WrappedSoundDnaChapter> createState() => _WrappedSoundDnaChapterState();
}

class _WrappedSoundDnaChapterState extends State<WrappedSoundDnaChapter>
    with SingleTickerProviderStateMixin {
  late final AnimationController _wallCtrl = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1400),
  );

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final reduce =
          widget.instantReveal ||
          (MediaQuery.maybeDisableAnimationsOf(context) ?? false);
      if (reduce) {
        _wallCtrl.value = 1.0;
      } else {
        _wallCtrl.forward(from: 0);
      }
    });
  }

  @override
  void dispose() {
    _wallCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.summary;
    final persona = s.persona;
    final topArtist = s.topArtists.firstOrNull;
    final topShare = topArtist?.sharePercent ?? 0.0;
    final ruleColor = widget.accent.withValues(alpha: 0.40);
    final instant = widget.instantReveal;
    final pool = _coverPoolFor(s);
    final hasWall = pool.length >= 2;

    final startVibe = s.preferredVibes.isNotEmpty ? s.preferredVibes.first : null;
    final endSound = s.topSoundLabel;
    final shiftLabel = startVibe != null &&
            startVibe.toLowerCase() != endSound.toLowerCase()
        ? 'VIBE SHIFT'
        : 'TOP SOUND';
    final shiftValue = startVibe != null &&
            startVibe.toLowerCase() != endSound.toLowerCase()
        ? '$startVibe → $endSound'
        : endSound;

    return Stack(
      key: const ValueKey('wrapped_sound_dna'),
      alignment: Alignment.center,
      clipBehavior: Clip.hardEdge,
      children: [
        if (hasWall) ...[
          Positioned.fill(
            child: AnimatedBuilder(
              animation: _wallCtrl,
              builder: (context, _) => Opacity(
                opacity: 0.34,
                child: _TiltedWallDrift(
                  urls: pool,
                  targetUrl: pool.first,
                  targetTitle: '${s.year}',
                  progress: _wallCtrl.value,
                  accent: widget.accent,
                ),
              ),
            ),
          ),
          const Positioned.fill(
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: RadialGradient(
                    radius: 0.85,
                    colors: [
                      Color(0xEE0B0A0C),
                      Color(0xC90B0A0C),
                      Color(0x780B0A0C),
                    ],
                    stops: [0.20, 0.58, 1.0],
                  ),
                ),
              ),
            ),
          ),
        ],
        WrappedCenteredScroll(
          padding: const EdgeInsets.fromLTRB(26, 18, 26, 94),
          reservedVertical: 112,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              WrappedKineticEntry(
                instant: instant,
                delayMs: 35,
                offsetY: 20,
                durationMs: 460,
                child: Text(
                  'Your listening identity',
                  textAlign: TextAlign.center,
                  style: WrappedTypography.editorialTitle(
                    widget.accent,
                    fontSize: 22.5,
                  ),
                ),
              ),
              const SizedBox(height: 18),
              WrappedHairlineRule(
                color: Colors.white.withValues(alpha: 0.42),
                thickness: 0.8,
              ),
              const SizedBox(height: 24),
              WrappedKineticEntry(
                instant: instant,
                delayMs: 110,
                offsetY: 24,
                durationMs: 520,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    persona.title,
                    textAlign: TextAlign.center,
                    style: WrappedTypography.heroStatement(
                      Colors.white,
                      fontSize: 38,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 10),
              WrappedKineticEntry(
                instant: instant,
                delayMs: 180,
                offsetY: 20,
                durationMs: 500,
                child: Text(
                  persona.tagline,
                  textAlign: TextAlign.center,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: WrappedTypography.display(
                    TextStyle(
                      color: Colors.white.withValues(alpha: 0.78),
                      fontSize: 15,
                      height: 1.35,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 24),
              WrappedHairlineRule(color: ruleColor, thickness: 0.8),
              WrappedKineticEntry(
                instant: instant,
                delayMs: 240,
                offsetY: 16,
                durationMs: 460,
                child: _IdentityFactRow(
                  label: shiftLabel,
                  value: shiftValue,
                  accent: widget.accent,
                ),
              ),
              WrappedHairlineRule(color: ruleColor, thickness: 0.8),
              if (topArtist != null) ...[
                WrappedKineticEntry(
                  instant: instant,
                  delayMs: 300,
                  offsetY: 16,
                  durationMs: 460,
                  child: _IdentityFactRow(
                    label: 'TOP LOYALTY',
                    value: '${topShare.round()}% · ${topArtist.name}',
                    accent: widget.accent,
                  ),
                ),
                WrappedHairlineRule(color: ruleColor, thickness: 0.8),
              ],
              WrappedKineticEntry(
                instant: instant,
                delayMs: 360,
                offsetY: 16,
                durationMs: 460,
                child: _IdentityFactRow(
                  label: 'ORBIT SCOPE',
                  value: s.topAlbums.isNotEmpty
                      ? '${s.uniqueSongs} songs · ${s.uniqueArtists} artists · ${s.topAlbums.length} albums'
                      : '${s.uniqueSongs} songs · ${s.uniqueArtists} artists',
                  accent: widget.accent,
                ),
              ),
              WrappedHairlineRule(color: ruleColor, thickness: 0.8),
            ],
          ),
        ),
      ],
    );
  }
}

class _IdentityFactRow extends StatelessWidget {
  const _IdentityFactRow({
    required this.label,
    required this.value,
    required this.accent,
  });

  final String label;
  final String value;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 14),
      child: Row(
        children: [
          Text(
            label,
            style: WrappedTypography.display(
              TextStyle(
                color: accent.withValues(alpha: 0.90),
                fontSize: 11,
                fontWeight: FontWeight.w700,
                letterSpacing: 1.0,
              ),
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Text(
              value,
              textAlign: TextAlign.end,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: WrappedTypography.display(
                const TextStyle(
                  color: Colors.white,
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Chapter 11: Signature Foil Pack Rip -> Dramatic #1 Artist Reveal Burst ->
/// Cut-Corner Collector Cards matching the starry obsidian / iridescent #1
/// prism cards with vertical spine tab.
class WrappedTradingCardsChapter extends StatefulWidget {
  const WrappedTradingCardsChapter({
    super.key,
    required this.artists,
    required this.year,
    required this.accent,
    required this.instantReveal,
    required this.onTapArtist,
    this.onActiveArtistChanged,
    this.onHorizontalNavChanged,
  });

  final List<WrappedArtist> artists;
  final int year;
  final Color accent;
  final bool instantReveal;
  final ValueChanged<WrappedArtist> onTapArtist;
  final ValueChanged<WrappedArtist>? onActiveArtistChanged;
  final ValueChanged<WrappedHorizontalNavState>? onHorizontalNavChanged;

  @override
  State<WrappedTradingCardsChapter> createState() =>
      _WrappedTradingCardsChapterState();
}

class _WrappedTradingCardsChapterState
    extends State<WrappedTradingCardsChapter>
    with TickerProviderStateMixin {
  late bool _ripped = widget.instantReveal;
  double _ripDrag = 0;
  bool _collageMode = false;
  late final PageController _cardPager = PageController(viewportFraction: 0.78);
  double _cardPage = 0;
  final Set<int> _flipped = {};

  late final AnimationController _shimmer = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 3),
  );
  late final AnimationController _topReveal = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1180),
  );

  @override
  void initState() {
    super.initState();
    _cardPager.addListener(() {
      if (!mounted) return;
      setState(() => _cardPage = _cardPager.page ?? 0);
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final reduce =
          widget.instantReveal ||
          (MediaQuery.maybeDisableAnimationsOf(context) ?? false);
      if (reduce) {
        _topReveal.value = 1.0;
      } else {
        _shimmer.repeat();
        if (_ripped) _topReveal.forward(from: 0);
      }
      _notifyHorizontal();
    });
  }

  void _notifyHorizontal() {
    final artists = widget.artists.take(5).toList();
    if (!_ripped || _collageMode || artists.length <= 1) {
      widget.onHorizontalNavChanged?.call(const WrappedHorizontalNavState());
      return;
    }
    final idx = _cardPage.round().clamp(0, artists.length - 1);
    widget.onHorizontalNavChanged?.call(
      WrappedHorizontalNavState(
        hasPrev: idx > 0,
        hasNext: idx < artists.length - 1,
        onPrev: () {
          if (!_cardPager.hasClients) return;
          _cardPager.animateToPage(
            (idx - 1).clamp(0, artists.length - 1),
            duration: const Duration(milliseconds: 260),
            curve: const Cubic(0.16, 1.0, 0.3, 1.0),
          );
        },
        onNext: () {
          if (!_cardPager.hasClients) return;
          _cardPager.animateToPage(
            (idx + 1).clamp(0, artists.length - 1),
            duration: const Duration(milliseconds: 260),
            curve: const Cubic(0.16, 1.0, 0.3, 1.0),
          );
        },
      ),
    );
  }

  @override
  void dispose() {
    _cardPager.dispose();
    _shimmer.dispose();
    _topReveal.dispose();
    super.dispose();
  }

  void _completeRip() {
    if (_ripped) return;
    KuroHaptics.tick();
    setState(() {
      _ripped = true;
      _ripDrag = 1.0;
    });
    final artists = widget.artists.take(5).toList();
    if (artists.isNotEmpty) {
      widget.onActiveArtistChanged?.call(artists.first);
    }
    final reduce =
        widget.instantReveal ||
        (MediaQuery.maybeDisableAnimationsOf(context) ?? false);
    if (reduce) {
      _topReveal.value = 1.0;
    } else {
      _topReveal.forward(from: 0);
    }
    _notifyHorizontal();
  }

  @override
  Widget build(BuildContext context) {
    final artists = widget.artists.take(5).toList();
    if (artists.isEmpty) return const SizedBox.shrink();

    return LayoutBuilder(
      builder: (context, constraints) {
        Widget buildHeader() => WrappedKineticEntry(
          instant: widget.instantReveal,
          delayMs: 30,
          offsetY: 18,
          durationMs: 440,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: SizedBox(
              width: double.infinity,
              child: Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 10,
                runSpacing: 8,
                children: [
                  Text(
                    _collageMode
                        ? 'Artist Constellation'
                        : (artists.length == 1
                              ? 'Your #1 Artist'
                              : 'Your Top Artists'),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: WrappedTypography.editorialTitle(
                      widget.accent,
                      fontSize: 22,
                    ),
                  ),
                  if (_ripped && artists.length >= 2)
                    Container(
                      padding: const EdgeInsets.all(2),
                      decoration: BoxDecoration(
                        color: Colors.white.withOpacity(0.10),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          _ModeChip(
                            label: 'Cards',
                            selected: !_collageMode,
                            accent: widget.accent,
                            onTap: () {
                              setState(() => _collageMode = false);
                              _notifyHorizontal();
                            },
                          ),
                          _ModeChip(
                            label: 'Collage',
                            selected: _collageMode,
                            accent: widget.accent,
                            onTap: () {
                              setState(() => _collageMode = true);
                              _notifyHorizontal();
                            },
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ),
        );

        Widget buildDeck(double deckHeight) {
          final cardHeight = math.min(deckHeight, 372.0);
          if (!_ripped) {
            return Center(
              child: _FoilPackRipStage(
                year: widget.year,
                accent: widget.accent,
                shimmer: _shimmer,
                progress: _ripDrag,
                cardHeight: cardHeight,
                cardCount: artists.length,
                onDragDelta: (dx) {
                  setState(() {
                    _ripDrag = (_ripDrag + dx.abs() / 160).clamp(0.0, 1.0);
                  });
                  if (_ripDrag >= 0.78) _completeRip();
                },
                onTapRip: _completeRip,
              ),
            );
          }
          return _collageMode
              ? _ArtistBubbleCollage(
                  artists: artists,
                  accent: widget.accent,
                  onTapArtist: widget.onTapArtist,
                )
              : PageView.builder(
                  controller: _cardPager,
                  itemCount: artists.length,
                  onPageChanged: (idx) {
                    KuroHaptics.tick();
                    if (idx >= 0 && idx < artists.length) {
                      widget.onActiveArtistChanged?.call(artists[idx]);
                    }
                    _notifyHorizontal();
                  },
                  itemBuilder: (context, i) {
                    final delta = (i - _cardPage).clamp(-1.0, 1.0);
                    final rotY = delta * 0.22;
                    final scale = 1.0 - delta.abs() * 0.1;
                    final card = _FlippableArtistCard(
                      key: ValueKey('wrapped_artist_card_${i + 1}'),
                      rank: i + 1,
                      year: widget.year,
                      artist: artists[i],
                      accent: widget.accent,
                      shimmer: _shimmer,
                      flipped: _flipped.contains(i),
                      maxHeight: cardHeight,
                      onToggleFlip: () {
                        KuroHaptics.tick();
                        setState(() {
                          if (!_flipped.add(i)) _flipped.remove(i);
                        });
                      },
                      onOpenArtist: () => widget.onTapArtist(artists[i]),
                    );
                    return Transform(
                      alignment: Alignment.center,
                      transform: Matrix4.identity()
                        ..setEntry(3, 2, 0.0014)
                        ..rotateY(rotY)
                        ..scaleByDouble(scale, scale, 1.0, 1.0),
                      child: Center(
                        child: i == 0
                            ? _TopArtistRevealFx(
                                reveal: _topReveal,
                                accent: widget.accent,
                                child: card,
                              )
                            : card,
                      ),
                    );
                  },
                );
        }

        if (constraints.maxHeight < 460) {
          final deckHeight = (constraints.maxHeight - 166).clamp(250.0, 390.0);
          return SingleChildScrollView(
            physics: const ClampingScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(0, 8, 0, 88),
            child: Column(
              children: [
                buildHeader(),
                const SizedBox(height: 10),
                SizedBox(height: deckHeight, child: buildDeck(deckHeight)),
              ],
            ),
          );
        }

        return Padding(
          padding: const EdgeInsets.fromLTRB(0, 8, 0, 88),
          child: Column(
            children: [
              buildHeader(),
              const SizedBox(height: 10),
              Expanded(
                child: LayoutBuilder(
                  builder: (_, box) => buildDeck(box.maxHeight),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// Dramatic staged #1 Artist reveal burst (radial rays + flash -> zoom pop).
class _TopArtistRevealFx extends StatelessWidget {
  const _TopArtistRevealFx({
    required this.reveal,
    required this.accent,
    required this.child,
  });

  final Animation<double> reveal;
  final Color accent;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: reveal,
      builder: (context, built) {
        final t = reveal.value;
        if (t >= 0.995) return built!;
        final eased = const Cubic(0.16, 1.0, 0.30, 1.0).transform(t);
        final pop = eased < 0.7
            ? 0.84 + 0.22 * (eased / 0.7)
            : 1.06 - 0.06 * ((eased - 0.7) / 0.3);
        final flash = (1.0 - (t / 0.45).clamp(0.0, 1.0));
        final rayFade = math.sin(t * math.pi).clamp(0.0, 1.0);

        return Stack(
          alignment: Alignment.center,
          clipBehavior: Clip.none,
          children: [
            if (rayFade > 0.02)
              IgnorePointer(
                child: SizedBox(
                  width: 310,
                  height: 360,
                  child: CustomPaint(
                    painter: _TopRevealRaysPainter(
                      progress: t,
                      opacity: rayFade,
                      accent: accent,
                    ),
                  ),
                ),
              ),
            Transform.scale(
              scale: pop,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  built!,
                  if (flash > 0.02)
                    Positioned.fill(
                      child: IgnorePointer(
                        child: ClipPath(
                          clipper: const _CutCornerCardClipper(),
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                begin: Alignment.topLeft,
                                end: Alignment.bottomRight,
                                colors: [
                                  Colors.white.withOpacity(0.75 * flash),
                                  accent.withOpacity(0.55 * flash),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ],
        );
      },
      child: child,
    );
  }
}

class _TopRevealRaysPainter extends CustomPainter {
  const _TopRevealRaysPainter({
    required this.progress,
    required this.opacity,
    required this.accent,
  });

  final double progress;
  final double opacity;
  final Color accent;

  @override
  void paint(Canvas canvas, Size size) {
    final c = Offset(size.width / 2, size.height / 2);
    final maxR = size.longestSide * 0.56;
    final p = Paint()
      ..strokeWidth = 2.2
      ..strokeCap = StrokeCap.round;
    for (var i = 0; i < 18; i++) {
      final a = (i / 18) * math.pi * 2 + progress * 0.7;
      p.color = (i.isEven ? accent : Colors.white).withOpacity(0.45 * opacity);
      final inner = maxR * (0.25 + progress * 0.35);
      final outer = maxR * (0.65 + progress * 0.45);
      canvas.drawLine(
        c + Offset(math.cos(a) * inner, math.sin(a) * inner),
        c + Offset(math.cos(a) * outer, math.sin(a) * outer),
        p,
      );
    }
  }

  @override
  bool shouldRepaint(_TopRevealRaysPainter old) =>
      old.progress != progress || old.opacity != opacity || old.accent != accent;
}

class _ModeChip extends StatelessWidget {
  const _ModeChip({
    required this.label,
    required this.selected,
    required this.accent,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final Color accent;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: () {
        KuroHaptics.tick();
        onTap();
      },
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
        decoration: BoxDecoration(
          color: selected ? accent : Colors.transparent,
          borderRadius: BorderRadius.circular(999),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: selected ? const Color(0xFF08090C) : Colors.white70,
            fontSize: 11.5,
            fontWeight: FontWeight.w800,
          ),
        ),
      ),
    );
  }
}

class _FoilPackRipStage extends StatelessWidget {
  const _FoilPackRipStage({
    required this.year,
    required this.accent,
    required this.shimmer,
    required this.progress,
    required this.cardHeight,
    required this.cardCount,
    required this.onDragDelta,
    required this.onTapRip,
  });

  final int year;
  final Color accent;
  final Animation<double> shimmer;
  final double progress;
  final double cardHeight;
  final int cardCount;
  final ValueChanged<double> onDragDelta;
  final VoidCallback onTapRip;

  @override
  Widget build(BuildContext context) {
    final safeHeight = cardHeight.clamp(210.0, 372.0);
    final sleeveHeight = math.max(180.0, safeHeight - 36.0);
    final cardCountLabel = cardCount == 1 ? '1 CARD' : '$cardCount CARDS';

    return SingleChildScrollView(
      physics: const ClampingScrollPhysics(),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          GestureDetector(
            key: const ValueKey('wrapped_booster_pack'),
            onHorizontalDragUpdate: (d) => onDragDelta(d.delta.dx),
            onTap: onTapRip,
            child: AnimatedBuilder(
              animation: shimmer,
              builder: (context, _) {
                final angle = -0.8 + shimmer.value * 1.6;
                final topTearOffset = Offset(progress * 44, -progress * 18);
                return Transform.rotate(
                  angle: (progress * 0.08) * math.sin(progress * math.pi),
                  child: Container(
                    width: 262,
                    height: sleeveHeight,
                    decoration: BoxDecoration(
                      boxShadow: [
                        BoxShadow(
                          color: accent.withOpacity(0.28),
                          blurRadius: 28,
                          spreadRadius: -4,
                          offset: const Offset(0, 12),
                        ),
                      ],
                    ),
                    child: ClipPath(
                      clipper: const _CutCornerCardClipper(),
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          DecoratedBox(
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                begin: Alignment(angle, -1.0),
                                end: Alignment(-angle, 1.0),
                                colors: [
                                  const Color(0xFF282046),
                                  Color.lerp(
                                    const Color(0xFF2C3E6B),
                                    accent,
                                    0.18,
                                  )!,
                                  const Color(0xFF1A3A4A),
                                ],
                              ),
                            ),
                          ),
                          IgnorePointer(
                            child: CustomPaint(
                              painter: _ConcaveStarsPainter(t: shimmer.value),
                            ),
                          ),
                          IgnorePointer(
                            child: CustomPaint(
                              painter: _BoosterPackFoilPainter(
                                shimmer: shimmer.value,
                                progress: progress,
                                accent: accent,
                              ),
                            ),
                          ),
                          Column(
                            children: [
                              Transform.translate(
                                offset: topTearOffset,
                                child: Transform.rotate(
                                  angle: -progress * 0.08,
                                  child: Container(
                                    height: 36,
                                    padding: const EdgeInsets.only(left: 28),
                                    decoration: BoxDecoration(
                                      gradient: LinearGradient(
                                        colors: [
                                          accent.withOpacity(0.90),
                                          Colors.white.withOpacity(0.92),
                                          const Color(0xFF818CF8),
                                        ],
                                      ),
                                    ),
                                    child: Center(
                                      child: Text(
                                        'SWIPE TO RIP',
                                        style: WrappedTypography.display(
                                          const TextStyle(
                                            color: Color(0xFF08090C),
                                            fontSize: 10,
                                            fontWeight: FontWeight.w900,
                                            letterSpacing: 1.8,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                              Align(
                                alignment: Alignment.centerLeft,
                                child: FractionallySizedBox(
                                  widthFactor: progress.clamp(0.06, 1.0),
                                  child: Container(
                                    height: 2.5,
                                    decoration: BoxDecoration(
                                      color: Colors.white,
                                      boxShadow: [
                                        BoxShadow(
                                          color: accent.withOpacity(0.9),
                                          blurRadius: 10,
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                              Expanded(
                                child: Padding(
                                  padding: const EdgeInsets.fromLTRB(
                                    20,
                                    18,
                                    20,
                                    18,
                                  ),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    mainAxisAlignment:
                                        MainAxisAlignment.spaceBetween,
                                    children: [
                                      Text(
                                        'EDITION $year · $cardCountLabel',
                                        style: WrappedTypography.display(
                                          TextStyle(
                                            color: accent.withOpacity(0.92),
                                            fontSize: 10,
                                            fontWeight: FontWeight.w800,
                                            letterSpacing: 1.4,
                                          ),
                                        ),
                                      ),
                                      FittedBox(
                                        fit: BoxFit.scaleDown,
                                        alignment: Alignment.centerLeft,
                                        child: Text(
                                          'YOUR\nTOP\nARTISTS',
                                          style: WrappedTypography.display(
                                            const TextStyle(
                                              color: Colors.white,
                                              fontSize: 38,
                                              height: 0.90,
                                              fontWeight: FontWeight.w900,
                                              letterSpacing: -1.6,
                                            ),
                                          ),
                                        ),
                                      ),
                                      Row(
                                        mainAxisAlignment:
                                            MainAxisAlignment.spaceBetween,
                                        children: [
                                          Container(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 9,
                                              vertical: 4,
                                            ),
                                            decoration: BoxDecoration(
                                              border: Border.all(
                                                color: Colors.white30,
                                              ),
                                              borderRadius:
                                                  BorderRadius.circular(4),
                                            ),
                                            child: Text(
                                              '$year',
                                              style: WrappedTypography.display(
                                                const TextStyle(
                                                  color: Colors.white,
                                                  fontSize: 13,
                                                  fontWeight: FontWeight.w900,
                                                ),
                                              ),
                                            ),
                                          ),
                                          Text(
                                            cardCount == 1
                                                ? 'KURO #1'
                                                : 'KURO #1–$cardCount',
                                            style: WrappedTypography.display(
                                              TextStyle(
                                                color: accent,
                                                fontSize: 10.5,
                                                fontWeight: FontWeight.w900,
                                                letterSpacing: 1.0,
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
          const SizedBox(height: 14),
          const Text(
            'Swipe across the seal or tap to rip open',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: Colors.white70,
              fontSize: 13,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

class _BoosterPackFoilPainter extends CustomPainter {
  const _BoosterPackFoilPainter({
    required this.shimmer,
    required this.progress,
    required this.accent,
  });

  final double shimmer;
  final double progress;
  final Color accent;

  @override
  void paint(Canvas canvas, Size size) {
    // Foil crimp ridges at very bottom
    final crimp = Paint()
      ..color = Colors.white.withOpacity(0.10)
      ..strokeWidth = 1.0;
    for (var x = 6.0; x < size.width; x += 6.0) {
      canvas.drawLine(
        Offset(x, size.height - 10),
        Offset(x, size.height),
        crimp,
      );
    }
    // Hairline holographic frame
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Offset(6, 42) & Size(size.width - 12, size.height - 54),
        const Radius.circular(6),
      ),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.8
        ..color = Colors.white.withOpacity(0.16),
    );
    // Moving diagonal prism sheen
    final cx = size.width * (shimmer * 1.6 - 0.3);
    canvas.drawRect(
      Offset.zero & size,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Colors.transparent,
            accent.withOpacity(0.14),
            Colors.white.withOpacity(0.18),
            Colors.transparent,
          ],
          stops: [
            (cx / size.width - 0.30).clamp(0.0, 1.0),
            (cx / size.width - 0.12).clamp(0.0, 1.0),
            (cx / size.width).clamp(0.0, 1.0),
            (cx / size.width + 0.22).clamp(0.0, 1.0),
          ],
        ).createShader(Offset.zero & size),
    );
  }

  @override
  bool shouldRepaint(_BoosterPackFoilPainter old) =>
      old.shimmer != shimmer ||
      old.progress != progress ||
      old.accent != accent;
}

class _CutCornerCardClipper extends CustomClipper<Path> {
  const _CutCornerCardClipper();

  @override
  Path getClip(Size size) {
    final w = size.width;
    final h = size.height;
    final cut = w * 0.22;
    return Path()
      ..moveTo(cut, 0)
      ..lineTo(w - 14, 0)
      ..quadraticBezierTo(w, 0, w, 14)
      ..lineTo(w, h - 14)
      ..quadraticBezierTo(w, h, w - 14, h)
      ..lineTo(14, h)
      ..quadraticBezierTo(0, h, 0, h - 14)
      ..lineTo(0, cut)
      ..close();
  }

  @override
  bool shouldReclip(_CutCornerCardClipper old) => false;
}

class _FlippableArtistCard extends StatelessWidget {
  const _FlippableArtistCard({
    super.key,
    required this.rank,
    required this.year,
    required this.artist,
    required this.accent,
    required this.shimmer,
    required this.flipped,
    required this.maxHeight,
    required this.onToggleFlip,
    required this.onOpenArtist,
  });

  final int rank;
  final int year;
  final WrappedArtist artist;
  final Color accent;
  final Animation<double> shimmer;
  final bool flipped;
  final double maxHeight;
  final VoidCallback onToggleFlip;
  final VoidCallback onOpenArtist;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onToggleFlip,
      child: TweenAnimationBuilder<double>(
        tween: Tween(begin: 0.0, end: flipped ? 1.0 : 0.0),
        duration: const Duration(milliseconds: 420),
        curve: Curves.easeOutBack,
        builder: (context, t, _) {
          final showBack = t > 0.5;
          final angle = t * math.pi;
          return Transform(
            alignment: Alignment.center,
            transform: Matrix4.identity()
              ..setEntry(3, 2, 0.0014)
              ..rotateY(angle),
            child: ClipPath(
              clipper: const _CutCornerCardClipper(),
              child: showBack
                  ? Transform(
                      alignment: Alignment.center,
                      transform: Matrix4.identity()..rotateY(math.pi),
                      child: _ArtistCardBack(
                        rank: rank,
                        artist: artist,
                        accent: accent,
                        maxHeight: maxHeight,
                        onOpenArtist: onOpenArtist,
                      ),
                    )
                  : _ArtistCardFront(
                      rank: rank,
                      year: year,
                      artist: artist,
                      accent: accent,
                      isTop: rank == 1,
                      shimmer: shimmer,
                      maxHeight: maxHeight,
                    ),
            ),
          );
        },
      ),
    );
  }
}

class _ArtistCardFront extends StatelessWidget {
  const _ArtistCardFront({
    required this.rank,
    required this.year,
    required this.artist,
    required this.accent,
    required this.isTop,
    required this.shimmer,
    required this.maxHeight,
  });

  final int rank;
  final int year;
  final WrappedArtist artist;
  final Color accent;
  final bool isTop;
  final Animation<double> shimmer;
  final double maxHeight;

  String _ordinalRank(int r) => switch (r) {
    1 => '1ST TOP ARTIST',
    2 => '2ND TOP ARTIST',
    3 => '3RD TOP ARTIST',
    _ => '${r}TH TOP ARTIST',
  };

  @override
  Widget build(BuildContext context) {
    final avatarSize = (maxHeight * 0.34).clamp(72.0, 128.0);
    final timeStr = artist.seconds >= 60 ? listenTimeText(artist.seconds) : '—';
    final spineColors = switch (rank) {
      1 => [const Color(0xFF60A5FA), const Color(0xFFC084FC), accent],
      2 => const [Color(0xFF38BDF8), Color(0xFF818CF8), Color(0xFFE879F9)],
      3 => const [Color(0xFFEC4899), Color(0xFFF59E0B), Color(0xFF84CC16)],
      _ => [const Color(0xFF38BDF8), accent, const Color(0xFFA855F7)],
    };

    return AnimatedBuilder(
      animation: shimmer,
      builder: (context, child) {
        return Container(
          width: 262,
          constraints: BoxConstraints(maxHeight: maxHeight),
          decoration: BoxDecoration(
            gradient: isTop
                ? LinearGradient(
                    begin: Alignment(-0.8 + shimmer.value * 1.6, -1),
                    end: Alignment(0.8 + shimmer.value * 1.6, 1),
                    colors: const [
                      Color(0xFF282046),
                      Color(0xFF2C3E6B),
                      Color(0xFF1A3A4A),
                    ],
                  )
                : const LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [Color(0xFF141620), Color(0xFF0A0B10)],
                  ),
          ),
          child: CustomPaint(
            painter: isTop
                ? _ConcaveStarsPainter(t: shimmer.value)
                : const _StarDustPainter(),
            child: child,
          ),
        );
      },
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(18, 18, 12, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: isTop
                              ? accent.withOpacity(0.22)
                              : Colors.white.withOpacity(0.08),
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(
                            color: isTop
                                ? accent.withOpacity(0.7)
                                : Colors.white24,
                            width: 0.7,
                          ),
                        ),
                        child: Text(
                          '#$rank',
                          style: TextStyle(
                            color: isTop ? accent : Colors.white70,
                            fontSize: 10.5,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                      ),
                    ],
                  ),
                  Center(
                    child: Container(
                      padding: const EdgeInsets.all(3),
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: isTop
                              ? accent.withOpacity(0.8)
                              : Colors.white24,
                          width: isTop ? 1.5 : 0.8,
                        ),
                      ),
                      child: ArtistAvatar(
                        key: isTop
                            ? const ValueKey('wrapped_top_artist_avatar')
                            : null,
                        name: artist.name,
                        size: avatarSize,
                        imageUrl: artist.displayImageUrl,
                      ),
                    ),
                  ),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Text(
                          artist.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 23,
                            fontWeight: FontWeight.w900,
                            letterSpacing: -0.9,
                          ),
                        ),
                      ),
                      if (artist.topSongTitle != null &&
                          artist.topSongTitle!.isNotEmpty) ...[
                        const SizedBox(height: 2),
                        Text(
                          '#1 track: ${artist.topSongTitle}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: accent,
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text(
                                  'SHARE',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: Colors.white54,
                                    fontSize: 8.5,
                                    fontWeight: FontWeight.w800,
                                    letterSpacing: 0.7,
                                  ),
                                ),
                                Text(
                                  '${artist.sharePercent.round()}%',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 14.5,
                                    fontWeight: FontWeight.w900,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text(
                                  'TIME',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: Colors.white54,
                                    fontSize: 8.5,
                                    fontWeight: FontWeight.w800,
                                    letterSpacing: 0.7,
                                  ),
                                ),
                                Text(
                                  timeStr,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 14.5,
                                    fontWeight: FontWeight.w900,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text(
                                  'PLAYS',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: Colors.white54,
                                    fontSize: 8.5,
                                    fontWeight: FontWeight.w800,
                                    letterSpacing: 0.7,
                                  ),
                                ),
                                Text(
                                  formatWrappedCount(artist.plays),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 14.5,
                                    fontWeight: FontWeight.w900,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          // Vertical holographic spine strip
          Container(
            width: 30,
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: spineColors,
              ),
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 14),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  RotatedBox(
                    quarterTurns: 1,
                    child: Text(
                      '$year WRAPPED',
                      style: const TextStyle(
                        color: Color(0xFF0A0B0E),
                        fontSize: 9,
                        fontWeight: FontWeight.w900,
                        letterSpacing: 1.0,
                      ),
                    ),
                  ),
                  RotatedBox(
                    quarterTurns: 1,
                    child: Text(
                      _ordinalRank(rank),
                      style: const TextStyle(
                        color: Color(0xFF0A0B0E),
                        fontSize: 7.5,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.8,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _StarDustPainter extends CustomPainter {
  const _StarDustPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()..color = Colors.white.withOpacity(0.14);
    for (var i = 0; i < 42; i++) {
      final x = ((math.sin(i * 12.9898) * 43758.5453).abs() % 1.0) * size.width;
      final y = ((math.cos(i * 78.233) * 19341.123).abs() % 1.0) * size.height;
      canvas.drawCircle(Offset(x, y), i.isEven ? 0.7 : 1.1, p);
    }
  }

  @override
  bool shouldRepaint(_StarDustPainter old) => false;
}

class _ArtistCardBack extends StatelessWidget {
  const _ArtistCardBack({
    required this.rank,
    required this.artist,
    required this.accent,
    required this.maxHeight,
    required this.onOpenArtist,
  });

  final int rank;
  final WrappedArtist artist;
  final Color accent;
  final double maxHeight;
  final VoidCallback onOpenArtist;

  @override
  Widget build(BuildContext context) {
    final firstDate = artist.firstHeard == null
        ? '—'
        : '${HabitWords.months[artist.firstHeard!.month - 1].substring(0, 3)} ${artist.firstHeard!.day}';
    return Container(
      width: 262,
      constraints: BoxConstraints(maxHeight: maxHeight),
      padding: const EdgeInsets.fromLTRB(18, 22, 18, 14),
      color: const Color(0xFF11131A),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            '#$rank · ${artist.name}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: accent,
              fontSize: 15,
              fontWeight: FontWeight.w900,
            ),
          ),
          Flexible(
            child: SingleChildScrollView(
              physics: const ClampingScrollPhysics(),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _CardBackRow(
                    'DEVOTION SCORE',
                    '${artist.devotionScore} / 1000',
                    accent: accent,
                  ),
                  _CardBackRow(
                    'TIME LISTENED',
                    artist.seconds >= 60 ? listenTimeText(artist.seconds) : '—',
                  ),
                  _CardBackRow(
                    'DAYS LISTENED',
                    artist.daysListened > 0
                        ? '${artist.daysListened} days'
                        : '—',
                  ),
                  _CardBackRow('PLAYS', '${artist.plays}'),
                  _CardBackRow('FIRST HEARD', firstDate),
                  _CardBackRow('TOP TRACK', artist.topSongTitle ?? '—'),
                ],
              ),
            ),
          ),
          BouncingWidget(
            onTap: onOpenArtist,
            scaleFactor: 0.96,
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(vertical: 10),
              decoration: BoxDecoration(
                color: accent,
                borderRadius: BorderRadius.circular(999),
              ),
              child: Text(
                'Open Artist Page',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: WrappedChapterPalette.contrastingInkOn(accent),
                  fontSize: 13,
                  fontWeight: FontWeight.w900,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _CardBackRow extends StatelessWidget {
  const _CardBackRow(this.label, this.value, {this.accent});

  final String label;
  final String value;
  final Color? accent;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          Text(
            label,
            style: const TextStyle(
              color: Colors.white54,
              fontSize: 10.5,
              fontWeight: FontWeight.w800,
              letterSpacing: 1.0,
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              value,
              textAlign: TextAlign.end,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: accent ?? Colors.white,
                fontSize: 14,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ArtistBubbleCollage extends StatelessWidget {
  const _ArtistBubbleCollage({
    required this.artists,
    required this.accent,
    required this.onTapArtist,
  });

  final List<WrappedArtist> artists;
  final Color accent;
  final ValueChanged<WrappedArtist> onTapArtist;

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      physics: const ClampingScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(22, 0, 22, 12),
      child: Column(
        children: [
          FittedBox(
            fit: BoxFit.contain,
            child: SizedBox(
              width: 300,
              height: 276,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  Positioned(
                    left: 34,
                    top: 20,
                    child: GestureDetector(
                      onTap: () => onTapArtist(artists[0]),
                      child: Column(
                        children: [
                          ArtistAvatar(
                            name: artists[0].name,
                            size: 158,
                            imageUrl: artists[0].displayImageUrl,
                          ),
                          const SizedBox(height: 6),
                          Text(
                            '#1 ${artists[0].name}',
                            style: TextStyle(
                              color: accent,
                              fontSize: 14,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  if (artists.length > 1)
                    Positioned(
                      right: 16,
                      top: 10,
                      child: GestureDetector(
                        onTap: () => onTapArtist(artists[1]),
                        child: ArtistAvatar(
                          name: artists[1].name,
                          size: 86,
                          imageUrl: artists[1].displayImageUrl,
                        ),
                      ),
                    ),
                  if (artists.length > 2)
                    Positioned(
                      right: 14,
                      top: 108,
                      child: GestureDetector(
                        onTap: () => onTapArtist(artists[2]),
                        child: ArtistAvatar(
                          name: artists[2].name,
                          size: 70,
                          imageUrl: artists[2].displayImageUrl,
                        ),
                      ),
                    ),
                  if (artists.length > 3)
                    Positioned(
                      right: 48,
                      bottom: 16,
                      child: GestureDetector(
                        onTap: () => onTapArtist(artists[3]),
                        child: ArtistAvatar(
                          name: artists[3].name,
                          size: 58,
                          imageUrl: artists[3].displayImageUrl,
                        ),
                      ),
                    ),
                  if (artists.length > 4)
                    Positioned(
                      left: 34,
                      bottom: 12,
                      child: GestureDetector(
                        onTap: () => onTapArtist(artists[4]),
                        child: ArtistAvatar(
                          name: artists[4].name,
                          size: 50,
                          imageUrl: artists[4].displayImageUrl,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          WrappedHairlineRule(color: accent.withOpacity(0.24)),
          const SizedBox(height: 8),
          for (var i = 0; i < artists.length; i++)
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => onTapArtist(artists[i]),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 7),
                child: Row(
                  children: [
                    SizedBox(
                      width: 28,
                      child: Text(
                        '#${i + 1}',
                        style: TextStyle(
                          color: i == 0 ? accent : Colors.white60,
                          fontSize: 14,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                    ),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            artists[i].name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 15.5,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          Text(
                            artists[i].topSongTitle != null
                                ? '${artists[i].plays} plays · Top: ${artists[i].topSongTitle}'
                                : '${artists[i].plays} plays',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: Colors.white.withOpacity(0.62),
                              fontSize: 12,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _ConcaveStarsPainter extends CustomPainter {
  const _ConcaveStarsPainter({required this.t});

  final double t;

  @override
  void paint(Canvas canvas, Size size) {
    const spots = [
      (0.16, 0.22, 1.0),
      (0.82, 0.26, 0.7),
      (0.20, 0.74, 0.85),
      (0.80, 0.70, 0.9),
      (0.48, 0.16, 0.55),
    ];
    final p = Paint()..color = Colors.white.withOpacity(0.75);
    for (var i = 0; i < spots.length; i++) {
      final (dx, dy, scale) = spots[i];
      final pulse = 0.5 + 0.5 * math.sin((t + i * 0.22) * math.pi * 2);
      final w = (4.0 + 4.5 * pulse) * scale;
      final h = w * 1.55;
      final cx = size.width * dx;
      final cy = size.height * dy;
      final path = Path()
        ..moveTo(cx, cy - h)
        ..quadraticBezierTo(cx + w * 0.15, cy - h * 0.15, cx + w, cy)
        ..quadraticBezierTo(cx + w * 0.15, cy + h * 0.15, cx, cy + h)
        ..quadraticBezierTo(cx - w * 0.15, cy + h * 0.15, cx - w, cy)
        ..quadraticBezierTo(cx - w * 0.15, cy - h * 0.15, cx, cy - h)
        ..close();
      canvas.drawPath(path, p);
    }
  }

  @override
  bool shouldRepaint(_ConcaveStarsPainter old) => old.t != t;
}

/// Chapter 12: Multi-year timeline with starburst streaks & unboxed year tabs.
class WrappedTimeMachineChapter extends StatefulWidget {
  const WrappedTimeMachineChapter({
    super.key,
    required this.summary,
    required this.years,
    required this.summaryForYear,
    required this.accent,
    required this.onJumpYear,
    this.instantReveal = false,
  });

  final YearWrappedSummary summary;
  final List<int> years;
  final YearWrappedSummary Function(int year) summaryForYear;
  final Color accent;
  final ValueChanged<int> onJumpYear;
  final bool instantReveal;

  @override
  State<WrappedTimeMachineChapter> createState() =>
      _WrappedTimeMachineChapterState();
}

class _WrappedTimeMachineChapterState extends State<WrappedTimeMachineChapter>
    with SingleTickerProviderStateMixin {
  late int _chosenYear = widget.summary.year;
  late final AnimationController _warp = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1100),
  );

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (!(MediaQuery.maybeDisableAnimationsOf(context) ?? false)) {
        _warp.forward(from: 0);
      } else {
        _warp.value = 1.0;
      }
    });
  }

  @override
  void dispose() {
    _warp.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final active = _chosenYear == widget.summary.year
        ? widget.summary
        : widget.summaryForYear(_chosenYear);
    final topArtist =
        active.topArtists.isNotEmpty ? active.topArtists.first : null;
    final topSong = active.topSongs.isNotEmpty ? active.topSongs.first : null;
    final yearsList = widget.years.isEmpty ? [widget.summary.year] : widget.years;

    return Stack(
      fit: StackFit.expand,
      children: [
        IgnorePointer(
          child: AnimatedBuilder(
            animation: _warp,
            builder: (context, _) => CustomPaint(
              painter: _HyperspacePainter(
                progress: _warp.value,
                accent: widget.accent,
              ),
            ),
          ),
        ),
        WrappedCenteredScroll(
          padding: const EdgeInsets.fromLTRB(26, 14, 26, 92),
          reservedVertical: 106,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              WrappedKineticEntry(
                instant: widget.instantReveal,
                delayMs: 30,
                offsetY: 18,
                durationMs: 460,
                child: Text(
                  yearsList.length > 1
                      ? 'Your KURO timeline'
                      : '${active.year} Snapshot',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: widget.accent,
                    fontSize: 28,
                    fontWeight: FontWeight.w900,
                    letterSpacing: -1.1,
                  ),
                ),
              ),
              const SizedBox(height: 16),
              WrappedKineticEntry(
                instant: widget.instantReveal,
                delayMs: 90,
                offsetY: 16,
                durationMs: 440,
                child: Wrap(
                alignment: WrapAlignment.center,
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final y in yearsList)
                    GestureDetector(
                      onTap: () {
                        KuroHaptics.tick();
                        setState(() => _chosenYear = y);
                        _warp.forward(from: 0);
                      },
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 220),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 7,
                        ),
                        decoration: BoxDecoration(
                          color: y == _chosenYear
                              ? widget.accent
                              : Colors.transparent,
                          border: Border.all(
                            color: y == _chosenYear
                                ? widget.accent
                                : widget.accent.withOpacity(0.45),
                            width: 0.75,
                          ),
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          '$y',
                          style: TextStyle(
                            color: y == _chosenYear
                                ? const Color(0xFF08090C)
                                : widget.accent,
                            fontSize: 13,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              ),
              const SizedBox(height: 24),
              WrappedKineticEntry(
                instant: widget.instantReveal,
                delayMs: 160,
                offsetY: 20,
                durationMs: 480,
                child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 280),
                child: Column(
                  key: ValueKey('tm_${active.year}'),
                  children: [
                    Text(
                      '${active.year}',
                      style: TextStyle(
                        color: widget.accent,
                        fontSize: 58,
                        height: 0.94,
                        fontWeight: FontWeight.w900,
                        letterSpacing: -2.4,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      '${formatWrappedCount(active.minutes)} min · ${active.plays} plays',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 17,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 18),
                    if (topArtist != null)
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          ArtistAvatar(
                            name: topArtist.name,
                            size: 56,
                            imageUrl: topArtist.displayImageUrl,
                          ),
                          const SizedBox(width: 12),
                          Flexible(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  topArtist.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 18,
                                    fontWeight: FontWeight.w900,
                                  ),
                                ),
                                if (topSong != null)
                                  Text(
                                    'Top song: ${topSong.song.title}',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: widget.accent.withOpacity(0.8),
                                      fontSize: 12.5,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    if (_chosenYear != widget.summary.year) ...[
                      const SizedBox(height: 16),
                      BouncingWidget(
                        onTap: () => widget.onJumpYear(_chosenYear),
                        scaleFactor: 0.96,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 18,
                            vertical: 10,
                          ),
                          decoration: BoxDecoration(
                            color: widget.accent,
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            'Open $_chosenYear Wrapped',
                            style: const TextStyle(
                              color: Color(0xFF08090C),
                              fontSize: 13,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _HyperspacePainter extends CustomPainter {
  const _HyperspacePainter({required this.progress, required this.accent});

  final double progress;
  final Color accent;

  @override
  void paint(Canvas canvas, Size size) {
    if (progress <= 0 || progress >= 1) return;
    final fade = (1.0 - progress).clamp(0.0, 1.0);
    final c = Offset(size.width / 2, size.height / 2);
    final maxR = size.longestSide * 0.72;
    final p = Paint()
      ..strokeWidth = 2.0
      ..strokeCap = StrokeCap.round
      ..color = accent.withOpacity(0.42 * fade);

    for (var i = 0; i < 24; i++) {
      final a = (i / 24) * math.pi * 2;
      final inner = maxR * progress * 0.45;
      final outer = maxR * (0.2 + progress * 0.9);
      canvas.drawLine(
        c + Offset(math.cos(a) * inner, math.sin(a) * inner),
        c + Offset(math.cos(a) * outer, math.sin(a) * outer),
        p,
      );
    }
  }

  @override
  bool shouldRepaint(_HyperspacePainter old) =>
      old.progress != progress || old.accent != accent;
}

/// Interactive Top Genres ranked list matching the bare hairline editorial
/// typography (bold white #1 active genre with equalizer bars + "Tap to change
/// tracks" cue, bold theme-colored runner-ups with custom-drawn play arrows).
class WrappedTopGenresChapter extends StatefulWidget {
  const WrappedTopGenresChapter({
    super.key,
    required this.summary,
    required this.accent,
    required this.instantReveal,
    required this.onPreviewSong,
  });

  final YearWrappedSummary summary;
  final Color accent;
  final bool instantReveal;
  final ValueChanged<SongModel> onPreviewSong;

  @override
  State<WrappedTopGenresChapter> createState() =>
      _WrappedTopGenresChapterState();
}

class _WrappedTopGenresChapterState extends State<WrappedTopGenresChapter> {
  int _activeIndex = 0;
  int _trackCursor = 0;

  void _selectGenre(int idx, List<WrappedGenre> genres) {
    final g = genres[idx];
    final fallbackSongs = [for (final s in widget.summary.topSongs) s.song];
    final pool = g.songs.isNotEmpty ? g.songs : fallbackSongs;
    KuroHaptics.tick();
    setState(() {
      if (_activeIndex == idx && pool.length > 1) {
        _trackCursor = (_trackCursor + 1) % pool.length;
      } else {
        _activeIndex = idx;
        _trackCursor = 0;
      }
    });
    if (pool.isNotEmpty) {
      widget.onPreviewSong(pool[_trackCursor % pool.length]);
    }
  }

  @override
  Widget build(BuildContext context) {
    final genres = widget.summary.topGenres.take(5).toList();
    if (genres.isEmpty) return const SizedBox.shrink();
    final safeIdx = _activeIndex.clamp(0, genres.length - 1);

    return WrappedCenteredScroll(
      key: const ValueKey('wrapped_top_genres'),
      padding: const EdgeInsets.fromLTRB(26, 18, 26, 94),
      reservedVertical: 112,
      child: WrappedEditorialRankList(
        headerTitle: genres.length == 1
            ? 'Your top genre'
            : 'Your top genres',
        entries: [
          for (final g in genres)
            WrappedEditorialEntry(
              title: g.name,
              activeCue: (g.songs.isNotEmpty ||
                      widget.summary.topSongs.isNotEmpty)
                  ? 'Tap to change tracks'
                  : (g.plays > 0 ? '${g.plays} plays' : 'Signature genre'),
            ),
        ],
        activeIndex: safeIdx,
        accent: widget.accent,
        animate: !widget.instantReveal,
        onSelect: (idx) => _selectGenre(idx, genres),
      ),
    );
  }
}

/// Favorite Playlists showcase pairing a hero cover spotlight with an interactive
/// top-tracks preview list and a horizontal mini-cover playlist switcher so its
/// structure is completely distinct from Top Genres.
class WrappedFavoritePlaylistChapter extends StatefulWidget {
  const WrappedFavoritePlaylistChapter({
    super.key,
    required this.summary,
    required this.accent,
    required this.instantReveal,
    required this.onPreviewSong,
    this.playingSongId,
  });

  final YearWrappedSummary summary;
  final Color accent;
  final bool instantReveal;
  final ValueChanged<SongModel> onPreviewSong;
  final String? playingSongId;

  @override
  State<WrappedFavoritePlaylistChapter> createState() =>
      _WrappedFavoritePlaylistChapterState();
}

class _WrappedFavoritePlaylistChapterState
    extends State<WrappedFavoritePlaylistChapter> {
  int _activeIndex = 0;
  int _trackIndex = 0;

  List<SongModel> _tracksFor(WrappedPlaylist playlist) {
    if (playlist.songs.isNotEmpty) return playlist.songs.take(3).toList();
    return [for (final s in widget.summary.topSongs.take(3)) s.song];
  }

  void _selectPlaylist(int idx, List<WrappedPlaylist> playlists) {
    final p = playlists[idx];
    final tracks = _tracksFor(p);
    KuroHaptics.tick();
    setState(() {
      _activeIndex = idx;
      _trackIndex = 0;
    });
    if (tracks.isNotEmpty) {
      widget.onPreviewSong(tracks.first);
    }
  }

  void _selectTrack(int idx, List<SongModel> tracks) {
    if (tracks.isEmpty) return;
    KuroHaptics.tick();
    setState(() => _trackIndex = idx);
    widget.onPreviewSong(tracks[idx % tracks.length]);
  }

  @override
  Widget build(BuildContext context) {
    final playlists = widget.summary.topPlaylists.take(5).toList();
    if (playlists.isEmpty) return const SizedBox.shrink();

    final safeIdx = _activeIndex.clamp(0, playlists.length - 1);
    final active = playlists[safeIdx];
    final tracks = _tracksFor(active);
    final multi = playlists.length > 1;
    final instant = widget.instantReveal;
    final statParts = <String>[
      '${active.plays} plays',
      if (active.estimatedMinutes > 0)
        '${formatWrappedCount(active.estimatedMinutes)} min',
      if (active.trackCount > 0) '${active.trackCount} tracks',
    ];

    return WrappedCenteredScroll(
      key: const ValueKey('wrapped_favorite_playlist'),
      padding: const EdgeInsets.fromLTRB(24, 14, 24, 92),
      reservedVertical: 106,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          WrappedKineticEntry(
            delayMs: instant ? 0 : 40,
            durationMs: instant ? 0 : 460,
            offsetY: instant ? 0 : 20,
            child: Text(
              multi ? 'Your favorite playlists' : 'Your favorite playlist',
              textAlign: TextAlign.center,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: WrappedTypography.editorialTitle(
                widget.accent,
                fontSize: 22,
              ),
            ),
          ),
          const SizedBox(height: 18),
          WrappedKineticEntry(
            delayMs: instant ? 0 : 110,
            durationMs: instant ? 0 : 480,
            offsetY: instant ? 0 : 22,
            child: AnimatedSwitcher(
              duration: instant
                  ? Duration.zero
                  : const Duration(milliseconds: 260),
              switchInCurve: Curves.easeOutCubic,
              child: Column(
                key: ValueKey('fav_pl_${active.title}_$safeIdx'),
                mainAxisSize: MainAxisSize.min,
                children: [
                  Stack(
                    alignment: Alignment.center,
                    clipBehavior: Clip.none,
                    children: [
                      IgnorePointer(
                        child: SizedBox(
                          width: 210,
                          height: 150,
                          child: CustomPaint(
                            painter: WrappedThermalAuraPainter(
                              accent: widget.accent,
                              phase: safeIdx * 0.8 + 0.5,
                            ),
                          ),
                        ),
                      ),
                      GestureDetector(
                        onTap: () => _selectTrack(_trackIndex, tracks),
                        child: SizedBox(
                          width: 122,
                          height: 122,
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              boxShadow: [
                                BoxShadow(
                                  color: Colors.black.withValues(alpha: 0.50),
                                  blurRadius: 22,
                                  offset: const Offset(0, 10),
                                ),
                              ],
                            ),
                            child: KuroImage(
                              active.coverUrl,
                              width: 122,
                              height: 122,
                              fallback: WrappedCoverFallback(
                                title: active.title,
                                accent: widget.accent,
                                tag: 'PLAYLIST',
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Text(
                    multi
                        ? '#${safeIdx + 1} IN ROTATION'
                        : '#1 FAVORITE PLAYLIST',
                    textAlign: TextAlign.center,
                    style: WrappedTypography.display(
                      TextStyle(
                        color: widget.accent.withValues(alpha: 0.92),
                        fontSize: 10.5,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 1.4,
                      ),
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    active.title,
                    textAlign: TextAlign.center,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: WrappedTypography.heroStatement(
                      Colors.white,
                      fontSize: 26,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    statParts.join(' · '),
                    textAlign: TextAlign.center,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: 0.72),
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (tracks.isNotEmpty) ...[
            const SizedBox(height: 16),
            WrappedKineticEntry(
              delayMs: instant ? 0 : 180,
              durationMs: instant ? 0 : 480,
              offsetY: instant ? 0 : 20,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  WrappedHairlineRule(
                    color: widget.accent.withValues(alpha: 0.30),
                  ),
                  for (var i = 0; i < tracks.length; i++)
                    () {
                      final track = tracks[i];
                      final isPlaying = widget.playingSongId != null
                          ? widget.playingSongId == track.id
                          : i == (_trackIndex % tracks.length);
                      return GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () => _selectTrack(i, tracks),
                        child: Container(
                          padding: const EdgeInsets.symmetric(vertical: 9),
                          decoration: BoxDecoration(
                            border: Border(
                              bottom: BorderSide(
                                color: Colors.white.withValues(alpha: 0.10),
                                width: 0.6,
                              ),
                            ),
                          ),
                          child: Row(
                            children: [
                              SizedBox(
                                width: 22,
                                child: Text(
                                  '${i + 1}',
                                  style: WrappedTypography.display(
                                    TextStyle(
                                      color: isPlaying
                                          ? widget.accent
                                          : Colors.white54,
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                ),
                              ),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      track.title,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        color: isPlaying
                                            ? Colors.white
                                            : Colors.white.withValues(
                                                alpha: 0.88,
                                              ),
                                        fontSize: 14,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                    Text(
                                      track.artist,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        color: isPlaying
                                            ? widget.accent
                                            : Colors.white54,
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 10),
                              if (isPlaying)
                                WrappedEqualizerBars(
                                  active: true,
                                  animate: !instant,
                                  color: widget.accent,
                                  size: 13,
                                )
                              else
                                WrappedPlayTriangle(
                                  color: widget.accent.withValues(alpha: 0.85),
                                  size: 11,
                                ),
                            ],
                          ),
                        ),
                      );
                    }(),
                ],
              ),
            ),
          ],
          if (multi) ...[
            const SizedBox(height: 16),
            WrappedKineticEntry(
              instant: instant,
              delayMs: 250,
              durationMs: 480,
              offsetY: 18,
              child: Center(
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      for (var i = 0; i < playlists.length; i++) ...[
                        if (i > 0) const SizedBox(width: 12),
                        () {
                          final p = playlists[i];
                          final selected = i == safeIdx;
                          return GestureDetector(
                            onTap: () => _selectPlaylist(i, playlists),
                            child: AnimatedOpacity(
                              duration: instant
                                  ? Duration.zero
                                  : const Duration(milliseconds: 180),
                              opacity: selected ? 1.0 : 0.56,
                              child: SizedBox(
                                width: 64,
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Container(
                                      width: 44,
                                      height: 44,
                                      decoration: BoxDecoration(
                                        border: Border.all(
                                          color: selected
                                              ? widget.accent
                                              : Colors.white24,
                                          width: selected ? 1.6 : 0.8,
                                        ),
                                      ),
                                      child: KuroImage(
                                        p.coverUrl,
                                        width: 44,
                                        height: 44,
                                        fallback: WrappedCoverFallback(
                                          title: p.title,
                                          accent: widget.accent,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(height: 5),
                                    Text(
                                      p.title,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      textAlign: TextAlign.center,
                                      style: TextStyle(
                                        color: selected
                                            ? widget.accent
                                            : Colors.white70,
                                        fontSize: 10.5,
                                        fontWeight: selected
                                            ? FontWeight.w800
                                            : FontWeight.w600,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          );
                        }(),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
