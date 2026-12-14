import 'dart:async';
import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../models/lyric_line.dart';
import '../../models/song_model.dart';
import '../../providers/player_provider.dart';
import '../../theme/app_theme.dart';
import '../../theme/kuro_colors.dart';
import '../../utils/haptics.dart';
import '../glass/glass_kit.dart';
import '../player/lyrics_sheet.dart';
import 'bouncing_widget.dart';
import 'liquid_glass_toast.dart';
import 'skeleton.dart';

/// How much bigger or smaller the lines are for each of the three sizes.
const lyricsSizeScales = [0.84, 1.0, 1.2];
const lyricsSizeNames = ['Small', 'Normal', 'Large'];

/// The curve every lyrics movement settles on.
const Curve lyricsCurve = Cubic(0.41, 0, 0.12, 0.99);

/// How long the follow scroll and the line changes take.
const Duration followDuration = Duration(milliseconds: 450);
const Duration lineSettle = Duration(milliseconds: 400);

/// Where on the list the sung line comes to rest: near the top.
const double followAlignment = 0.12;

/// How long following stays paused after the listener scrolls: briefly, or
/// longer when the sung line has been scrolled out of sight.
const Duration browseShort = Duration(milliseconds: 600);
const Duration browseLong = Duration(seconds: 5);

/// The lyrics page of the player: the song at the top, then the words in big
/// type. The line being sung is bright and full size; the rest are dim and
/// softly blurred, more so the further they are from it. Lines without
/// timings are plain to read.
class SyncedLyricsView extends StatefulWidget {
  final Color accentColor;
  final SongModel? song;

  /// Opens the song's own menu (shown in the lyrics menu as "Song options").
  final VoidCallback? onMenu;

  /// Told when the listener scrolls the words: true when forward (down the
  /// song), false when back. The page uses it to hide and bring back its controls.
  final ValueChanged<bool>? onBrowse;

  const SyncedLyricsView({
    super.key,
    this.accentColor = AppTheme.neonLime,
    this.song,
    this.onMenu,
    this.onBrowse,
  });

  @override
  State<SyncedLyricsView> createState() => _SyncedLyricsViewState();
}

class _SyncedLyricsViewState extends State<SyncedLyricsView> {
  final ScrollController _scrollController = ScrollController();
  final Map<int, GlobalKey> _lineKeys = {};
  final GlobalKey _listKey = GlobalKey();
  int _lastActiveIndex = -1;

  /// The line a follow is already on its way to, so a rebuild does not start it twice.
  int _following = -1;
  bool _userIsScrolling = false;
  Timer? _resumeSyncTimer;

  /// Heights of the lines that have been built, by index. A line that is far
  /// from the screen is not built, so its place is worked out from these.
  final Map<int, double> _heights = {};

  /// Space above the first line, as in the list's padding.
  static const double _topPadding = 40;

  /// How many frames a follow may take to reach a far line.
  static const int _followFrames = 5;

  PlayerProvider? _player;

  @override
  void initState() {
    super.initState();
    // The player no longer notifies for every position tick. The dots of a wordless
    // stretch fill with the song, so while one is the sung line the view follows
    // the ticks itself; otherwise it waits for a real change.
    _player = context.read<PlayerProvider>()
      ..positionListenable.addListener(_onTick);
  }

  void _onTick() {
    final player = _player;
    if (player == null || !mounted || !player.lyricsAreSynced) return;
    final lyrics = player.lyrics;
    final i = player.activeLyricIndex;
    if (i < 0 || i >= lyrics.length || lyrics[i].text.trim().isNotEmpty) return;
    setState(() {});
  }

  @override
  void dispose() {
    _player?.positionListenable.removeListener(_onTick);
    _resumeSyncTimer?.cancel();
    _scrollController.dispose();
    super.dispose();
  }

  /// Remembers the height of every line that is built right now.
  void _measure() {
    for (final entry in _lineKeys.entries) {
      final box = entry.value.currentContext?.findRenderObject();
      if (box is RenderBox && box.attached && box.hasSize) {
        _heights[entry.key] = box.size.height;
      }
    }
  }

  /// Where the top of line [index] is in the list, guessing the lines that were
  /// never built from the average of those that were.
  double _estimatedTop(int index) {
    _measure();
    final average = _heights.isEmpty
        ? 72.0
        : _heights.values.reduce((a, b) => a + b) / _heights.length;
    var top = _topPadding;
    for (var i = 0; i < index; i++) {
      top += _heights[i] ?? average;
    }
    return top;
  }

  /// Brings line [index] to the reading place. A line that is built scrolls
  /// there smoothly. One that is not (it is far from the screen) is first
  /// reached by a jump to where it should be, and then settled exactly on the
  /// next frame. [instant] skips the smooth scroll, for a view that has just
  /// opened. Returns by itself after a few frames if it cannot get there.
  void _followLine(
    int index,
    int totalLines, {
    bool instant = false,
    int frame = 0,
  }) {
    if (!mounted ||
        !_scrollController.hasClients ||
        index < 0 ||
        index >= totalLines) {
      if (_following == index) _following = -1;
      return;
    }
    final target = _lineKeys[index]?.currentContext;
    if (target != null && target.mounted) {
      Scrollable.ensureVisible(
        target,
        alignment: followAlignment,
        duration: instant ? Duration.zero : followDuration,
        curve: lyricsCurve,
      );
      _lastActiveIndex = index;
      if (_following == index) _following = -1;
      return;
    }
    if (frame >= _followFrames) {
      // Try again on the next change rather than leave the list stuck.
      if (_following == index) _following = -1;
      return;
    }
    final position = _scrollController.position;
    final wanted =
        _estimatedTop(index) - position.viewportDimension * followAlignment;
    _scrollController.jumpTo(
      wanted.clamp(position.minScrollExtent, position.maxScrollExtent),
    );
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => _followLine(index, totalLines, instant: true, frame: frame + 1),
    );
  }

  /// Whether line [index] is inside the visible part of the list.
  bool _onScreen(int index) {
    final line = _lineKeys[index]?.currentContext?.findRenderObject();
    final list = _listKey.currentContext?.findRenderObject();
    if (line is! RenderBox ||
        list is! RenderBox ||
        !line.attached ||
        !list.attached) {
      return false;
    }
    final top = line.localToGlobal(Offset.zero, ancestor: list).dy;
    return top + line.size.height > 0 && top < list.size.height;
  }

  void _followAgain(PlayerProvider player) {
    _resumeSyncTimer?.cancel();
    setState(() => _userIsScrolling = false);
    _following = player.activeLyricIndex;
    _followLine(player.activeLyricIndex, player.lyrics.length);
  }

  /// How far through a gap (a line with no words) the song is, 0 to 1.
  double _breakProgress(PlayerProvider player, List<LyricLine> lyrics, int i) {
    if (lyrics[i].text.trim().isNotEmpty) return 0;
    final start = lyrics[i].milliseconds;
    final end = i + 1 < lyrics.length
        ? lyrics[i + 1].milliseconds
        : player.duration.inMilliseconds;
    if (end <= start) return 0;
    // The same shift the provider uses to pick the sung line.
    final now =
        player.position.inMilliseconds +
        250 +
        player.lyricsOffset.inMilliseconds;
    return ((now - start) / (end - start)).clamp(0.0, 1.0);
  }

  void _copy(BuildContext context, String text) {
    if (text.isEmpty) return;
    KuroHaptics.tick();
    Clipboard.setData(ClipboardData(text: text));
    LiquidGlassToast.show(
      context,
      message: 'Line copied',
      icon: Icons.copy_rounded,
      accentColor: widget.accentColor,
    );
  }

  @override
  Widget build(BuildContext context) {
    final player = context.watch<PlayerProvider>();
    final scale = lyricsSizeScales[player.lyricsSize];
    final song = widget.song ?? player.currentSong;
    final lyrics = player.lyrics;
    final synced = player.lyricsAreSynced;
    final activeIndex = synced ? player.activeLyricIndex : -1;

    // Follow the singing, unless the listener is reading elsewhere. A view that
    // has just opened goes straight to the line (no scroll from the top).
    if (synced &&
        !_userIsScrolling &&
        lyrics.isNotEmpty &&
        activeIndex >= 0 &&
        activeIndex != _lastActiveIndex &&
        activeIndex != _following) {
      final first = _lastActiveIndex == -1;
      _following = activeIndex;
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => _followLine(activeIndex, lyrics.length, instant: first),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (song != null)
          _StatusLine(
            text: _statusText(player, synced),
            onTune: () => showLyricsMenu(context, onSongOptions: widget.onMenu),
          ),
        Expanded(
          child: player.isLoadingLyrics
              ? const _LoadingLines()
              : lyrics.isEmpty
              ? _NoLyrics(onFind: () => showLyricsSheet(context))
              : Stack(
                  children: [
                    _Fade(
                      child: NotificationListener<ScrollNotification>(
                        onNotification: (n) {
                          if (n is UserScrollNotification) {
                            if (n.direction != ScrollDirection.idle) {
                              _resumeSyncTimer?.cancel();
                              if (synced && !_userIsScrolling) {
                                setState(() => _userIsScrolling = true);
                              }
                              widget.onBrowse?.call(
                                n.direction == ScrollDirection.reverse,
                              );
                            } else if (synced && _userIsScrolling) {
                              // The finger is up: follow again after a pause,
                              // a longer one if the sung line is out of sight.
                              _resumeSyncTimer?.cancel();
                              _resumeSyncTimer = Timer(
                                _onScreen(player.activeLyricIndex)
                                    ? browseShort
                                    : browseLong,
                                () {
                                  if (mounted) _followAgain(player);
                                },
                              );
                            }
                          }
                          return false;
                        },
                        child: ListView.builder(
                          key: _listKey,
                          controller: _scrollController,
                          padding: EdgeInsets.fromLTRB(
                            26,
                            40,
                            26,
                            MediaQuery.sizeOf(context).height * 0.34,
                          ),
                          physics: const BouncingScrollPhysics(),
                          itemCount: lyrics.length,
                          itemBuilder: (context, i) => _Line(
                            key: _lineKeys.putIfAbsent(i, GlobalKey.new),
                            line: lyrics[i],
                            scale: scale,
                            state: !synced
                                ? _LineState.plain
                                : i == activeIndex
                                ? _LineState.active
                                : i < activeIndex
                                ? _LineState.past
                                : _LineState.coming,
                            distance: synced && activeIndex >= 0
                                ? (i - activeIndex).abs()
                                : 0,
                            browsing: _userIsScrolling,
                            breakProgress: synced && i == activeIndex
                                ? _breakProgress(player, lyrics, i)
                                : 0,
                            onTap: synced
                                ? () => player.seek(
                                    Duration(
                                      milliseconds: lyrics[i].milliseconds,
                                    ),
                                  )
                                : null,
                            onCopy: () => _copy(context, lyrics[i].text.trim()),
                          ),
                        ),
                      ),
                    ),
                    if (_userIsScrolling)
                      Positioned(
                        bottom: 14,
                        left: 0,
                        right: 0,
                        child: Center(
                          child: FlatTextButton(
                            label: 'Follow the song',
                            fontSize: 15,
                            onTap: () => _followAgain(player),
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

/// Lines fade out over the top and bottom 28 dp, so the eye stays on the middle.
class _Fade extends StatelessWidget {
  static const double edge = 28;

  const _Fade({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return ShaderMask(
      blendMode: BlendMode.dstIn,
      shaderCallback: (rect) => LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          Colors.transparent,
          Colors.black,
          Colors.black,
          Colors.transparent,
        ],
        stops: [
          0.0,
          _Fade.edge / rect.height,
          1 - _Fade.edge / rect.height,
          1.0,
        ],
      ).createShader(rect),
      child: child,
    );
  }
}

String _statusText(PlayerProvider player, bool synced) {
  if (player.isLoadingLyrics) return 'Looking for lyrics';
  if (player.lyrics.isEmpty) return 'No lyrics';
  final parts = [
    if (!synced) 'Not synced',
    ?player.lyricsSourceLabel,
    if (player.lyricsOffset != Duration.zero)
      lyricsOffsetLabel(player.lyricsOffset),
  ];
  return parts.join('  ·  ');
}

/// A slim line over the words: where they came from (or that they are not
/// synced), and the tune key that opens the lyrics menu. The song itself is in
/// the header of the page above.
class _StatusLine extends StatelessWidget {
  const _StatusLine({required this.text, required this.onTune});

  final String text;
  final VoidCallback onTune;

  @override
  Widget build(BuildContext context) {
    final kuro = context.kuro;
    return Padding(
      padding: const EdgeInsets.fromLTRB(26, 0, 14, 0),
      child: Row(
        children: [
          Expanded(
            child: Text(
              text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: kuro.inkMuted,
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          GlassIconButton(
            icon: Icons.tune_rounded,
            label: 'Lyrics options',
            size: 48,
            onTap: onTune,
          ),
        ],
      ),
    );
  }
}

/// The menu behind the lyrics page's "more" button: the size of the words,
/// fixing wrong lyrics (and where these came from), and the song's own menu.
Future<void> showLyricsMenu(
  BuildContext context, {
  VoidCallback? onSongOptions,
}) {
  return showGlassSheet<void>(
    context,
    title: 'Lyrics',
    scrollControlled: false,
    builder: (ctx) => _LyricsMenu(host: context, onSongOptions: onSongOptions),
  );
}

class _LyricsMenu extends StatelessWidget {
  const _LyricsMenu({required this.host, this.onSongOptions});

  final BuildContext host;
  final VoidCallback? onSongOptions;

  @override
  Widget build(BuildContext context) {
    final kuro = context.kuro;
    final player = context.watch<PlayerProvider>();
    final source = player.lyrics.isEmpty ? null : player.lyricsSourceLabel;
    final offset = player.lyricsOffset;
    final detail = [
      ?source,
      if (offset != Duration.zero) lyricsOffsetLabel(offset),
    ].join('  ·  ');

    void then(VoidCallback action) {
      Navigator.pop(context);
      if (host.mounted) action();
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
          child: Text(
            'Text size',
            style: TextStyle(
              color: kuro.inkMuted,
              fontSize: 13,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        // Three plain words; the chosen one is bold with a line under it.
        Row(
          children: [
            for (var i = 0; i < lyricsSizeNames.length; i++)
              Expanded(
                child: Semantics(
                  button: true,
                  selected: player.lyricsSize == i,
                  label: lyricsSizeNames[i],
                  child: ExcludeSemantics(
                    child: BouncingWidget(
                      onTap: () => player.setLyricsSize(i),
                      scaleFactor: 0.95,
                      child: Container(
                        height: 48,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          border: Border(
                            bottom: BorderSide(
                              color: player.lyricsSize == i
                                  ? kuro.ink
                                  : kuro.divider,
                              width: player.lyricsSize == i ? 2 : 0.8,
                            ),
                          ),
                        ),
                        child: Text(
                          lyricsSizeNames[i],
                          style: TextStyle(
                            color: player.lyricsSize == i
                                ? kuro.ink
                                : kuro.inkMuted,
                            fontSize: 16,
                            fontWeight: player.lyricsSize == i
                                ? FontWeight.w800
                                : FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 16),
        _MenuRow(
          icon: Icons.tune_rounded,
          title: 'Fix lyrics',
          detail: detail.isEmpty
              ? 'Pick another version or adjust the timing'
              : detail,
          onTap: () => then(() => showLyricsSheet(host)),
        ),
        if (onSongOptions != null)
          _MenuRow(
            icon: Icons.more_horiz_rounded,
            title: 'Song options',
            detail: 'Playlist, sleep timer, download',
            onTap: () => then(onSongOptions!),
          ),
      ],
    );
  }
}

class _MenuRow extends StatelessWidget {
  const _MenuRow({
    required this.icon,
    required this.title,
    required this.detail,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String detail;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final kuro = context.kuro;
    return Semantics(
      button: true,
      label: title,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 56),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
            child: Row(
              children: [
                Icon(icon, size: 22, color: kuro.inkSecondary),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: TextStyle(
                          color: kuro.ink,
                          fontSize: 17,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      Text(
                        detail,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: kuro.inkMuted, fontSize: 14),
                      ),
                    ],
                  ),
                ),
                Icon(
                  Icons.chevron_right_rounded,
                  size: 22,
                  color: kuro.inkMuted,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

enum _LineState { active, past, coming, plain }

const _blurByDistance = [0.0, 1.0, 1.0, 1.7, 2.4];
const _opacityByDistance = [1.0, 0.74, 0.6, 0.48, 0.40, 0.34];

/// How blurred a line is for its distance from the one being sung: none for it,
/// a little for the next ones, and no more than 2.4 far away.
double lyricBlurFor(int distance) => distance <= 0
    ? 0
    : _blurByDistance[distance.clamp(0, _blurByDistance.length - 1)];

/// How bright a line is for its distance from the one being sung.
double lyricOpacityFor(int distance) =>
    _opacityByDistance[distance.clamp(0, _opacityByDistance.length - 1)];

/// Lines are this bright while the listener browses, whatever their distance.
const double lyricBrowsingOpacity = 0.8;

class _Line extends StatelessWidget {
  const _Line({
    super.key,
    required this.line,
    required this.state,
    this.scale = 1,
    this.distance = 0,
    this.browsing = false,
    this.breakProgress = 0,
    this.onTap,
    this.onCopy,
  });

  final LyricLine line;
  final _LineState state;
  final double scale;

  /// How many lines away from the one being sung (0 for it, and for plain lines).
  final int distance;

  /// The listener is scrolling the words: every line is read evenly, unblurred.
  final bool browsing;

  /// For a gap line that is being sung: how far through it the song is.
  final double breakProgress;
  final VoidCallback? onTap;

  /// Long press: copy the line.
  final VoidCallback? onCopy;

  @override
  Widget build(BuildContext context) {
    final kuro = context.kuro;
    final active = state == _LineState.active;
    final plain = state == _LineState.plain;
    final opacity = switch (state) {
      _LineState.active => 1.0,
      _LineState.plain => 0.92,
      _ => browsing ? lyricBrowsingOpacity : lyricOpacityFor(distance),
    };
    final text = line.text.trim();
    final blur = plain || browsing ? 0.0 : lyricBlurFor(distance);

    final body = text.isEmpty
        ? (plain
              ? const SizedBox(height: 8)
              : _BreakDots(progress: active ? breakProgress : 0))
        : AnimatedDefaultTextStyle(
            duration: lineSettle,
            curve: lyricsCurve,
            // Built on the page's text style, so the chosen app font applies.
            style: DefaultTextStyle.of(context).style.merge(
              TextStyle(
                color: kuro.ink.withOpacity(opacity),
                fontSize: (plain ? 28 : 34) * scale,
                fontWeight: FontWeight.w800,
                letterSpacing: -1.1,
                height: 1.12,
              ),
            ),
            child: Text(text, textAlign: TextAlign.left),
          );

    Widget child = AnimatedScale(
      scale: active || plain ? 1.0 : 0.98,
      alignment: Alignment.centerLeft,
      duration: lineSettle,
      curve: lyricsCurve,
      child: body,
    );

    // The distance blur eases in and out as the song moves on.
    child = TweenAnimationBuilder<double>(
      tween: Tween(begin: blur, end: blur),
      duration: lineSettle,
      curve: lyricsCurve,
      child: child,
      builder: (context, sigma, child) => sigma < 0.05
          ? child!
          : ImageFiltered(
              imageFilter: ImageFilter.blur(
                sigmaX: sigma,
                sigmaY: sigma,
                tileMode: TileMode.decal,
              ),
              child: child,
            ),
    );

    child = Padding(
      padding: EdgeInsets.symmetric(vertical: plain ? 8 : 12),
      child: child,
    );

    if (onTap == null && onCopy == null) return child;
    return BouncingWidget(
      onTap: onTap,
      onLongPress: onCopy,
      scaleFactor: 0.96,
      child: child,
    );
  }
}

/// A gap in the song: three dots that fill, one after the other, as it passes.
class _BreakDots extends StatelessWidget {
  const _BreakDots({required this.progress});

  static const double height = 40;
  static const double dot = 13;

  final double progress;

  @override
  Widget build(BuildContext context) {
    final kuro = context.kuro;
    return SizedBox(
      height: height,
      child: Row(
        children: [
          for (var i = 0; i < 3; i++) ...[
            if (i > 0) const SizedBox(width: 9),
            Container(
              width: dot,
              height: dot,
              decoration: BoxDecoration(
                color: Color.lerp(
                  kuro.ink.withOpacity(0.25),
                  kuro.ink.withOpacity(0.92),
                  (progress * 3 - i).clamp(0.0, 1.0),
                ),
                shape: BoxShape.circle,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _LoadingLines extends StatelessWidget {
  const _LoadingLines();

  @override
  Widget build(BuildContext context) {
    return SkeletonPulse(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 34, 24, 0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final w in const [0.9, 0.65, 0.8, 0.5, 0.75])
              Padding(
                padding: const EdgeInsets.only(bottom: 24),
                child: FractionallySizedBox(
                  widthFactor: w,
                  child: const SkeletonBlock(height: 26, radius: 13),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _NoLyrics extends StatelessWidget {
  const _NoLyrics({required this.onFind});

  final VoidCallback onFind;

  @override
  Widget build(BuildContext context) {
    final kuro = context.kuro;
    // A short page (a phone on its side) scrolls it rather than cutting it.
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(32, 0, 32, 40),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.lyrics_outlined, size: 46, color: kuro.inkMuted),
            const SizedBox(height: 14),
            Text(
              'No lyrics for this version',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: kuro.ink,
                fontSize: 17,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              'It may be an instrumental, or listed under another name.',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: kuro.inkMuted,
                fontSize: 13.5,
                height: 1.3,
              ),
            ),
            const SizedBox(height: 18),
            FlatTextButton(label: 'Search for lyrics', onTap: onFind),
          ],
        ),
      ),
    );
  }
}
