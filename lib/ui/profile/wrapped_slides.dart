import 'package:flutter/material.dart';

import '../../models/year_wrapped.dart';
import '../../utils/haptics.dart';
import '../widgets/bouncing_widget.dart';
import 'wrapped_poster_card.dart';
import 'wrapped_stage.dart';

export 'wrapped_chapters_intro.dart';
export 'wrapped_chapters_showcase.dart';

/// Chapters rendered inside [WrappedStoryScreen]'s vertical story deck.
enum WrappedSlideKind {
  opener,
  firstSong,
  minutes,
  rhythm,
  peakTimeline,
  phases,
  topSongs,
  albums,
  topGenres,
  favoritePlaylist,
  soundDna,
  tradingCards,
  timeMachine,
  finale,
}

/// Maps each chapter to its signature iridescent thermal contour palette.
WrappedChapterPalette paletteForWrappedChapter(WrappedSlideKind kind) =>
    switch (kind) {
      WrappedSlideKind.opener => WrappedChapterPalette.opener,
      WrappedSlideKind.firstSong => WrappedChapterPalette.firstSong,
      WrappedSlideKind.minutes => WrappedChapterPalette.minutes,
      WrappedSlideKind.rhythm => WrappedChapterPalette.rhythm,
      WrappedSlideKind.peakTimeline => WrappedChapterPalette.peakTimeline,
      WrappedSlideKind.phases => WrappedChapterPalette.phases,
      WrappedSlideKind.topSongs => WrappedChapterPalette.topSongs,
      WrappedSlideKind.albums => WrappedChapterPalette.albums,
      WrappedSlideKind.topGenres => WrappedChapterPalette.topGenres,
      WrappedSlideKind.favoritePlaylist => WrappedChapterPalette.favoritePlaylist,
      WrappedSlideKind.soundDna => WrappedChapterPalette.soundDna,
      WrappedSlideKind.tradingCards => WrappedChapterPalette.tradingCards,
      WrappedSlideKind.timeMachine => WrappedChapterPalette.timeMachine,
      WrappedSlideKind.finale => WrappedChapterPalette.finale,
    };

/// Final Chapter: "Revisit your Wrapped" gallery with horizontal peeking
/// collectible summary posters, replay button, share poster, and breakdown.
class WrappedFinaleChapter extends StatefulWidget {
  const WrappedFinaleChapter({
    super.key,
    required this.summary,
    required this.posterKey,
    required this.ambientTop,
    required this.ambientBottom,
    required this.accent,
    required this.sharing,
    required this.onShare,
    required this.onOpenBreakdown,
    this.onReplay,
    this.onSavePlaylist,
    this.savedPlaylist = false,
    this.onHorizontalNavChanged,
    this.instantReveal = false,
  });

  final YearWrappedSummary summary;
  final GlobalKey posterKey;
  final Color ambientTop;
  final Color ambientBottom;
  final Color accent;
  final bool sharing;
  final VoidCallback onShare;
  final VoidCallback onOpenBreakdown;
  final VoidCallback? onReplay;
  final Future<void> Function()? onSavePlaylist;
  final bool savedPlaylist;
  final ValueChanged<WrappedHorizontalNavState>? onHorizontalNavChanged;
  final bool instantReveal;

  @override
  State<WrappedFinaleChapter> createState() => _WrappedFinaleChapterState();
}

class _WrappedFinaleChapterState extends State<WrappedFinaleChapter> {
  late final PageController _deck = PageController(viewportFraction: 0.80);
  int _variantIndex = 0;

  bool get _hasMixPage =>
      widget.onSavePlaylist != null && widget.summary.topSongs.isNotEmpty;

  int get _totalPages =>
      WrappedPosterVariant.values.length + (_hasMixPage ? 1 : 0);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _notifyHorizontal();
    });
  }

  @override
  void dispose() {
    _deck.dispose();
    super.dispose();
  }

  void _notifyHorizontal() {
    final total = _totalPages;
    widget.onHorizontalNavChanged?.call(
      WrappedHorizontalNavState(
        hasPrev: total > 1 && _variantIndex > 0,
        hasNext: total > 1 && _variantIndex < total - 1,
        onPrev: () => _jumpToPage((_variantIndex - 1).clamp(0, total - 1)),
        onNext: () => _jumpToPage((_variantIndex + 1).clamp(0, total - 1)),
      ),
    );
  }

  void _jumpToPage(int index) {
    if (!_deck.hasClients) return;
    KuroHaptics.tick();
    _deck.animateToPage(
      index,
      duration: const Duration(milliseconds: 260),
      curve: Curves.easeOutCubic,
    );
  }

  Widget _buildHeader() {
    return const Padding(
      padding: EdgeInsets.symmetric(horizontal: 20),
      child: Text(
        'Revisit your Wrapped',
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          color: Colors.white,
          fontSize: 27,
          height: 1.08,
          fontWeight: FontWeight.w900,
          letterSpacing: -1.0,
        ),
      ),
    );
  }

  bool _savingPlaylist = false;
  bool _savedOverride = false;

  Widget _buildMixCard(List<WrappedPosterVariant> variants) {
    final s = widget.summary;
    final songs = s.topSongs.take(5).toList();
    final isSaved = widget.savedPlaylist || _savedOverride;
    return SizedBox(
      width: 300,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(4),
        child: Container(
          padding: const EdgeInsets.fromLTRB(20, 22, 20, 20),
          decoration: BoxDecoration(
            color: const Color(0xFF141315),
            border: Border.all(
              color: Colors.white.withOpacity(0.14),
              width: 0.75,
            ),
          ),
          child: CustomPaint(
            painter: WrappedHomeContourPainter(
              colorA: WrappedChapterPalette.homeHero.colorA,
              colorB: WrappedChapterPalette.homeHero.colorB,
              colorC: WrappedChapterPalette.homeHero.colorC,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'YOUR TOP SONGS',
                  style: TextStyle(
                    color: widget.accent.withOpacity(0.9),
                    fontSize: 10,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 1.4,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  '${s.year}',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 44,
                    height: 0.96,
                    fontWeight: FontWeight.w900,
                    letterSpacing: -2.0,
                  ),
                ),
                const SizedBox(height: 12),
                for (var i = 0; i < songs.length; i++)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 7),
                    child: Row(
                      children: [
                        Text(
                          '${i + 1}',
                          style: TextStyle(
                            color: widget.accent,
                            fontSize: 12,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            '${songs[i].song.title} · ${songs[i].song.artist}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                const SizedBox(height: 16),
                if (widget.onSavePlaylist != null)
                  BouncingWidget(
                    onTap: _savingPlaylist || isSaved
                        ? null
                        : () async {
                            setState(() => _savingPlaylist = true);
                            await widget.onSavePlaylist!();
                            if (!mounted) return;
                            setState(() {
                              _savingPlaylist = false;
                              _savedOverride = true;
                            });
                          },
                    scaleFactor: 0.96,
                    child: Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(vertical: 11),
                      decoration: BoxDecoration(
                        color: isSaved ? widget.accent : Colors.white,
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        _savingPlaylist
                            ? 'Adding to Library…'
                            : (isSaved
                                ? 'Added to Library'
                                : 'Add to Your Library'),
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          color: Color(0xFF0A0B0E),
                          fontSize: 13,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildDeck(List<WrappedPosterVariant> variants) {
    final hasMixPage = widget.onSavePlaylist != null && widget.summary.topSongs.isNotEmpty;
    final total = variants.length + (hasMixPage ? 1 : 0);
    return PageView.builder(
      controller: _deck,
      padEnds: false,
      itemCount: total,
      onPageChanged: (i) {
        KuroHaptics.tick();
        setState(() => _variantIndex = i);
        _notifyHorizontal();
      },
      itemBuilder: (context, i) => Padding(
        padding: EdgeInsets.only(
          left: i == 0 ? 20 : 12,
          right: i == total - 1 ? 20 : 0,
        ),
        child: Center(
          child: FittedBox(
            fit: BoxFit.contain,
            alignment: Alignment.center,
            child: i < variants.length
                ? SizedBox(
                    width: 300,
                    child: WrappedPosterCard(
                      summary: widget.summary,
                      boundaryKey:
                          i == _variantIndex ? widget.posterKey : null,
                      ambientTop: widget.ambientTop,
                      ambientBottom: widget.ambientBottom,
                      accent: widget.accent,
                      variant: variants[i],
                    ),
                  )
                : _buildMixCard(variants),
          ),
        ),
      ),
    );
  }

  Widget _buildVariantBar(List<WrappedPosterVariant> variants) {
    final hasMixPage = widget.onSavePlaylist != null && widget.summary.topSongs.isNotEmpty;
    final labels = [
      for (final v in variants) v.label,
      if (hasMixPage) 'Mix',
    ];
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: SizedBox(
        width: double.infinity,
        child: Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 12,
          runSpacing: 6,
          children: [
            Text(
              'Your summary',
              maxLines: 1,
              softWrap: false,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: Colors.white.withOpacity(0.88),
                fontSize: 13.5,
                fontWeight: FontWeight.w700,
              ),
            ),
            Wrap(
              alignment: WrapAlignment.end,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 12,
              runSpacing: 4,
              children: [
                for (var i = 0; i < labels.length; i++)
                  GestureDetector(
                    onTap: () => _deck.animateToPage(
                      i,
                      duration: const Duration(milliseconds: 260),
                      curve: Curves.easeOutCubic,
                    ),
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 200),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 2,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        border: Border(
                          bottom: BorderSide(
                            color: i == _variantIndex
                                ? widget.accent
                                : Colors.transparent,
                            width: 2,
                          ),
                        ),
                      ),
                      child: Text(
                        labels[i],
                        maxLines: 1,
                        softWrap: false,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: i == _variantIndex
                              ? widget.accent
                              : Colors.white60,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildActions() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: Center(
        child: Wrap(
          alignment: WrapAlignment.center,
          spacing: 8,
          runSpacing: 8,
          children: [
            if (widget.onReplay != null)
              BouncingWidget(
                onTap: widget.onReplay,
                scaleFactor: 0.96,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 18,
                    vertical: 11,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: const Text(
                    'Replay',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: Color(0xFF08080C),
                      fontSize: 13,
                      fontWeight: FontWeight.w900,
                      letterSpacing: -0.1,
                    ),
                  ),
                ),
              ),
            BouncingWidget(
              onTap: widget.sharing ? null : widget.onShare,
              scaleFactor: 0.96,
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 18,
                  vertical: 11,
                ),
                decoration: BoxDecoration(
                  color: widget.accent,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  widget.sharing ? 'Preparing…' : 'Share Card',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Color(0xFF08080C),
                    fontSize: 13,
                    fontWeight: FontWeight.w900,
                    letterSpacing: -0.1,
                  ),
                ),
              ),
            ),
            BouncingWidget(
              onTap: widget.onOpenBreakdown,
              scaleFactor: 0.96,
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 11,
                ),
                decoration: BoxDecoration(
                  color: Colors.transparent,
                  border: Border.all(color: Colors.white38, width: 0.9),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: const Text(
                  'Full Breakdown',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 13,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    const variants = WrappedPosterVariant.values;
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxHeight < 460) {
          return SingleChildScrollView(
            physics: const ClampingScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(0, 6, 0, 88),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                WrappedKineticEntry(
                  instant: widget.instantReveal,
                  delayMs: 30,
                  offsetY: 18,
                  durationMs: 440,
                  child: _buildHeader(),
                ),
                const SizedBox(height: 8),
                WrappedKineticEntry(
                  instant: widget.instantReveal,
                  delayMs: 80,
                  offsetY: 16,
                  durationMs: 440,
                  child: _buildVariantBar(variants),
                ),
                const SizedBox(height: 10),
                WrappedKineticEntry(
                  instant: widget.instantReveal,
                  delayMs: 130,
                  offsetY: 22,
                  durationMs: 480,
                  child: SizedBox(height: 360, child: _buildDeck(variants)),
                ),
                const SizedBox(height: 12),
                WrappedKineticEntry(
                  instant: widget.instantReveal,
                  delayMs: 190,
                  offsetY: 16,
                  durationMs: 440,
                  child: _buildActions(),
                ),
              ],
            ),
          );
        }
        return Padding(
          padding: const EdgeInsets.fromLTRB(0, 6, 0, 88),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              WrappedKineticEntry(
                instant: widget.instantReveal,
                delayMs: 30,
                offsetY: 18,
                durationMs: 440,
                child: _buildHeader(),
              ),
              const SizedBox(height: 8),
              WrappedKineticEntry(
                instant: widget.instantReveal,
                delayMs: 80,
                offsetY: 16,
                durationMs: 440,
                child: _buildVariantBar(variants),
              ),
              const SizedBox(height: 10),
              Expanded(
                child: WrappedKineticEntry(
                  instant: widget.instantReveal,
                  delayMs: 130,
                  offsetY: 22,
                  durationMs: 480,
                  child: _buildDeck(variants),
                ),
              ),
              const SizedBox(height: 12),
              WrappedKineticEntry(
                instant: widget.instantReveal,
                delayMs: 190,
                offsetY: 16,
                durationMs: 440,
                child: _buildActions(),
              ),
            ],
          ),
        );
      },
    );
  }
}
