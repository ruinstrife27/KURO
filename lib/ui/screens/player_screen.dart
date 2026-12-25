import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../models/song_model.dart';
import '../../providers/library_provider.dart';
import '../../providers/player_provider.dart';
import '../../providers/settings_provider.dart';
import '../../services/screen_wake.dart';
import '../../theme/app_theme.dart';
import '../../theme/color_palette.dart';
import '../../theme/kuro_colors.dart';
import '../../theme/kuro_motion.dart';
import '../../utils/constants.dart';
import '../../utils/haptics.dart';
import '../player/cover_seek.dart';
import '../player/now_playing_extras.dart';
import '../player/now_playing_parts.dart';
import '../player/player_action_row.dart';
import '../player/player_backdrop.dart';
import '../player/player_deck_geometry.dart';
import '../player/player_route.dart';
import '../player/queue_panel.dart';
import '../player/song_info_sheet.dart';
import '../player/track_actions.dart';
import '../player/track_options_sheet.dart';
import '../widgets/kuro_image.dart';
import '../widgets/liquid_glass_box.dart';
import '../widgets/synced_lyrics_view.dart';
import 'artist_screen.dart';

/// The three faces of the page: the cover, the lyrics, the queue.
enum PlayerCenterView { cover, lyrics, queue }

/// The page of the playing song: a big cover, the title, the scrubber and the
/// controls, with the lyrics a key away. Pull it down to close.
///
/// The page is always dark, whatever look the rest of the app has, with a soft
/// field of colour from the cover behind it.
///
/// The page is a sheet that rises from the bottom. One value (0 closed, 1 open,
/// from [PlayerRoute]) moves the sheet, fades the controls in, and flies the
/// cover from the mini player's cover to its place on the page. A second value
/// (0 cover page, 1 lyrics page) folds the cover and the title up into a header.
class PlayerScreen extends StatefulWidget {
  const PlayerScreen({super.key});

  @override
  State<PlayerScreen> createState() => _PlayerScreenState();
}

class _PlayerScreenState extends State<PlayerScreen>
    with SingleTickerProviderStateMixin {
  PlayerCenterView _centerView = PlayerCenterView.cover;

  /// Whether the controls (scrubber, transport, bottom row) show. On the
  /// lyrics face they fade away after a while untouched, so the words have the
  /// page; a touch, or scrolling back, brings them again. They give their room to
  /// the words, which are anchored at the top and so do not move.
  final ValueNotifier<bool> _controls = ValueNotifier<bool>(true);
  Timer? _idle;

  /// "Playing from ..." over the Cover look's banner: shown for a moment when the
  /// page opens, the song changes or the screen is touched, then it fades so the
  /// picture is clear.
  final ValueNotifier<bool> _label = ValueNotifier<bool>(true);
  Timer? _labelTimer;
  String? _labelSong;
  Animation<double>? _watchedOpen;
  bool _openSeen = false;
  static const Duration labelAfter = Duration(seconds: 2);

  /// How long the lyrics face stays untouched before the controls fade.
  static const Duration idleAfter = Duration(seconds: 5);

  /// Songs being downloaded from the page, so a second tap does not start
  /// the same download again.
  final Set<String> _downloading = {};

  Future<void> _download(SongModel song, LibraryProvider library) async {
    if (_downloading.contains(song.id)) return;
    setState(() => _downloading.add(song.id));
    try {
      await toggleDownload(context, song, library);
    } finally {
      if (mounted) setState(() => _downloading.remove(song.id));
    }
  }

  /// Whether the vertical drag in progress began over the cover and the title.
  bool _dragStartedOnDeck = false;

  /// How fast an upward flick over the cover must be to open the queue, in
  /// logical pixels a second.
  static const double queueFlickSpeed = 450;

  /// The face whose panel is (or was last) shown, so it can fade out while the
  /// page folds back to the cover.
  PlayerCenterView _panelFace = PlayerCenterView.lyrics;
  List<Color> _ambientColors = [
    const Color(0xFF1E1E2C),
    const Color(0xFF0F0F14),
  ];
  String _lastThumbnailUrl = '';

  /// What moves this page (a route, or the overlay that carries it while a
  /// finger pulls it up); null when the page is shown on its own.
  PlayerSheetHandle? _sheet;

  /// 0 on the cover page, 1 with the cover folded up for the lyrics.
  late final AnimationController _fold = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 420),
  );
  late final Animation<double> _foldCurve = CurvedAnimation(
    parent: _fold,
    curve: Curves.easeInOutCubicEmphasized,
    reverseCurve: Curves.easeInOutCubicEmphasized.flipped,
  );

  /// The middle of the page (the "deck"), measured inside the sheet. The cover
  /// and the folded header are placed from it.
  final ValueNotifier<Rect?> _deck = ValueNotifier<Rect?>(null);

  /// How far down the sheet the cover's lower edge is; the colour field starts there.
  final ValueNotifier<double> _seam = ValueNotifier<double>(0);
  final GlobalKey _sheetKey = GlobalKey();
  Size _screen = Size.zero;

  /// Whether the page wears the Cover look: the cover as a banner across the top.
  bool _banner = false;

  /// The last place the deck sat and the last background colours, kept so a
  /// page that takes over from another (or opens again) has them on its very
  /// first frame instead of a frame late.
  static ({Size screen, Rect rect})? _deckMemory;
  static final Map<String, List<Color>> _ambientMemory = {};

  /// The dark look the page wears when the app is in the light look.
  ThemeData? _darkTheme;
  ({Color primary, String font})? _darkThemeKey;

  Animation<double> get _open => _sheet?.open ?? kAlwaysCompleteAnimation;

  @override
  void initState() {
    super.initState();
    _deck.addListener(() {
      final rect = _deck.value;
      if (rect != null) _deckMemory = (screen: _screen, rect: rect);
      _syncSeam();
    });
    _fold.addListener(_syncSeam);
  }

  @override
  void dispose() {
    unawaited(ScreenWakeService.release(this));
    _idle?.cancel();
    _labelTimer?.cancel();
    _watchedOpen?.removeListener(_onOpenTick);
    _label.dispose();
    _controls.dispose();
    _fold.dispose();
    _deck.dispose();
    _seam.dispose();
    super.dispose();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sheet = PlayerSheetScope.maybeOf(context);
    if (_watchedOpen != _open) {
      _watchedOpen?.removeListener(_onOpenTick);
      _watchedOpen = _open..addListener(_onOpenTick);
      _openSeen = _open.value >= 0.6;
    }
    _screen = MediaQuery.sizeOf(context);
    final remembered = _deckMemory;
    if (_deck.value == null &&
        remembered != null &&
        remembered.screen == _screen) {
      _deck.value = remembered.rect;
    }
    _updatePalette();
  }

  void _syncSeam() {
    final deck = _deck.value;
    if (deck == null) return;
    if (_banner) {
      final folded = _foldCurve.value;
      final cover = PlayerDeckGeometry.bannerCover(deck, _screen, folded);
      // The colour field begins where the banner starts to fade.
      _seam.value =
          cover.bottom -
          cover.height * PlayerDeckGeometry.bannerFade * (1 - folded);
      return;
    }
    final frame = PlayerDeckGeometry.frame(deck.size, _foldCurve.value);
    _seam.value = deck.top + frame.cover.bottom;
  }

  void _updatePalette() async {
    final player = Provider.of<PlayerProvider>(context, listen: false);
    final song = player.currentSong;
    if (song == null || song.thumbnailUrl == _lastThumbnailUrl) return;
    _lastThumbnailUrl = song.thumbnailUrl;
    final known = _ambientMemory[song.thumbnailUrl];
    if (known != null) {
      _ambientColors = known;
      return;
    }
    final colors = await DynamicPalette.getGradientColors(
      song.thumbnailUrl,
      isLight: false,
    );
    _ambientMemory[song.thumbnailUrl] = colors;
    if (mounted && _lastThumbnailUrl == song.thumbnailUrl) {
      setState(() => _ambientColors = colors);
    }
  }

  /// The page's own dark theme: the app's, or, in the light look, a dark one
  /// with the same accent and font.
  ThemeData _pageTheme(ThemeData base, String font) {
    if (base.brightness == Brightness.dark) return base;
    final key = (primary: base.colorScheme.primary, font: font);
    if (_darkTheme == null || _darkThemeKey != key) {
      _darkThemeKey = key;
      _darkTheme = AppTheme.createTheme(
        background: AppTheme.midnightBackground,
        surface: AppTheme.midnightSurface,
        cardSurface: AppTheme.midnightCardSurface,
        primary: key.primary,
        primaryLight: key.primary,
        fontFamily: font,
      );
    }
    return _darkTheme!;
  }

  /// Shows [target]; asking for the face that is already open goes back to the
  /// cover. The fold is one value for both panels: the cover is folded up while
  /// either of them is open.
  void _showFace(PlayerCenterView target) {
    final next = _centerView == target ? PlayerCenterView.cover : target;
    if (next == _centerView) return;
    setState(() {
      _centerView = next;
      if (next != PlayerCenterView.cover) _panelFace = next;
    });
    _wake();
    final fold = next == PlayerCenterView.cover ? 0.0 : 1.0;
    if (MediaQuery.disableAnimationsOf(context)) {
      _fold.value = fold;
    } else if (_fold.value != fold) {
      _fold.animateTo(fold);
    }
  }

  /// Shows the "Playing from" label and starts the wait before it fades.
  void _showLabel() {
    _labelTimer?.cancel();
    _label.value = true;
    _labelTimer = Timer(labelAfter, () {
      if (mounted) _label.value = false;
    });
  }

  /// The label is shown again each time the page has opened.
  void _onOpenTick() {
    final open = _open.value >= 0.6;
    if (open && !_openSeen) _showLabel();
    _openSeen = open;
    if (_open.value <= 0.05) {
      unawaited(ScreenWakeService.update(this, keepOn: false));
    }
  }

  /// Brings the controls back and, on the lyrics face, starts the wait again.
  void _wake() {
    _idle?.cancel();
    _controls.value = true;
    if (_centerView == PlayerCenterView.lyrics) {
      _idle = Timer(idleAfter, () {
        if (mounted && _centerView == PlayerCenterView.lyrics) {
          _controls.value = false;
        }
      });
    }
  }

  /// The words were scrolled: forward hides the controls, back shows them.
  void _onBrowse(bool forward) {
    if (forward) {
      _idle?.cancel();
      _controls.value = false;
    } else {
      _wake();
    }
  }

  void _backToCover() {
    if (_centerView != PlayerCenterView.cover) _showFace(_centerView);
  }

  /// Back closes the open face first, then the page.
  void _back() {
    if (_centerView != PlayerCenterView.cover) {
      _backToCover();
    } else {
      _close();
    }
  }

  void _close() {
    final sheet = _sheet;
    if (sheet != null) {
      sheet.close();
    } else if (Navigator.of(context).canPop()) {
      Navigator.of(context).pop();
    }
  }

  void _openQueue() {
    if (_centerView != PlayerCenterView.queue) {
      _showFace(PlayerCenterView.queue);
    }
  }

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SettingsProvider?>();
    final theme = _pageTheme(
      Theme.of(context),
      settings?.fontFamily ?? 'Default',
    );
    return Theme(
      data: theme,
      child: Builder(
        builder: (context) => _page(
          context,
          settings?.playerLook,
          keepScreenOnLyrics: settings?.keepScreenOnLyrics ?? true,
        ),
      ),
    );
  }

  Widget _page(
    BuildContext context,
    String? look, {
    required bool keepScreenOnLyrics,
  }) {
    final player = context.watch<PlayerProvider>();
    final library = context.watch<LibraryProvider>();
    final song = player.currentSong;

    if (song == null) {
      unawaited(ScreenWakeService.update(this, keepOn: false));
      return const Scaffold(
        backgroundColor: Colors.transparent,
        body: Center(child: Text('No song selected')),
      );
    }

    if (song.id != _labelSong) {
      _labelSong = song.id;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _showLabel();
      });
    }
    final page = MediaQuery.sizeOf(context);
    // Held wide, the cover sits beside the controls; the Cover look's banner
    // across the top would leave no room under it, so the cover is square.
    final wide = PlayerDeckGeometry.sideBySide(page);
    final banner = PlayerLook.normalise(look) == PlayerLook.cover && !wide;
    if (banner != _banner) {
      _banner = banner;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _syncSeam();
      });
    }
    final lyricsMode = _centerView == PlayerCenterView.lyrics;
    final keepAwake =
        lyricsMode &&
        player.isPlaying &&
        keepScreenOnLyrics &&
        _open.value > 0.05;
    unawaited(ScreenWakeService.update(this, keepOn: keepAwake));
    final folded = _centerView != PlayerCenterView.cover;
    // The sung line over the scrubber, and the next song under the controls,
    // on a page with room for them. They keep their room on every face (so
    // folding never resizes the page) and only show on the cover face.
    final lyricLine =
        NowPlayingRoom.lyricLine(page) &&
        player.lyricsAreSynced &&
        player.lyrics.isNotEmpty;
    final next = player.nextSong;
    final peek = NowPlayingRoom.peek(page) && next != null;
    final reduce = MediaQuery.disableAnimationsOf(context);
    final height = MediaQuery.sizeOf(context).height;
    const gutter = PlayerDeckGeometry.gutter;

    final deck = _deckView(song, player, library, banner);
    // The scrubber, the transport and the bottom row: under the deck, or
    // beside it when the page is held wide.
    final controls = ValueListenableBuilder<bool>(
      valueListenable: _controls,
      builder: (context, shown, child) {
        // Beside the words they take none of their room, so they stay.
        final visible = shown || !lyricsMode || wide;
        // Hidden, the controls give their room back: the words reach
        // the bottom of the page instead of ending above nothing.
        // The list is anchored at its top, so nothing moves up.
        return IgnorePointer(
          ignoring: !visible,
          child: TweenAnimationBuilder<double>(
            tween: Tween<double>(end: visible ? 1 : 0),
            duration: reduce
                ? Duration.zero
                : const Duration(milliseconds: 300),
            curve: Curves.easeOutCubic,
            builder: (context, room, faded) => ClipRect(
              child: Align(
                alignment: Alignment.topCenter,
                heightFactor: room,
                child: faded,
              ),
            ),
            child: AnimatedOpacity(
              opacity: visible ? 1 : 0,
              duration: const Duration(milliseconds: 300),
              curve: Curves.easeOutCubic,
              child: child,
            ),
          ),
        );
      },
      child: Padding(
        padding: const EdgeInsets.fromLTRB(gutter, 8, gutter, 10),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              maxWidth: PlayerDeckGeometry.contentMax,
            ),
            child: Column(
              children: [
                _Extra(
                  shown: lyricLine,
                  visible: !folded,
                  reduce: reduce,
                  child: NowLyricLine(
                    text: _sungLine(player),
                    onTap: () => _showFace(PlayerCenterView.lyrics),
                  ),
                ),
                // Only the scrubber follows the position; the
                // rest of the page waits for a real change.
                Builder(
                  builder: (context) {
                    final showBadge = context.select<SettingsProvider?, bool>(
                      (s) => s?.showAudioBadge ?? false,
                    );
                    final badgeText = showBadge
                        ? player.activeStreamSpec?.badgeLabel
                        : null;
                    return ValueListenableBuilder<Duration>(
                      valueListenable: player.positionListenable,
                      builder: (context, position, _) => NowPlayingScrubber(
                        position: position,
                        duration: player.duration,
                        onSeek: player.seek,
                        badgeLabel: badgeText,
                        onBadgeTap: () => showSongInfo(context, song),
                      ),
                    );
                  },
                ),
                TransportControls(player: player),
                const SizedBox(height: 4),
                PlayerActionRow(
                  player: player,
                  lyricsOn: lyricsMode,
                  queueOn: _centerView == PlayerCenterView.queue,
                  onLyrics: () => _showFace(PlayerCenterView.lyrics),
                  onQueue: () => _showFace(PlayerCenterView.queue),
                ),
                _Extra(
                  shown: peek,
                  visible: !folded,
                  reduce: reduce,
                  child: next == null
                      ? const SizedBox.shrink()
                      : Padding(
                          padding: const EdgeInsets.only(top: 2),
                          child: UpNextPeek(song: next, onTap: player.playNext),
                        ),
                ),
              ],
            ),
          ),
        ),
      ),
    );

    // Everything on the sheet is built once per change of state; the open value
    // only moves and fades it, so a drag does not rebuild the page.
    final sheet = Stack(
      key: _sheetKey,
      fit: StackFit.expand,
      children: [
        PlayerBackdrop(
          look: PlayerLook.normalise(look),
          url: song.thumbnailUrl,
          seam: _seam,
          gradient: _ambientColors,
        ),
        FadeTransition(
          opacity: _open.drive(CurveTween(curve: const Interval(0.15, 1.0))),
          child: SafeArea(
            child: Column(
              children: [
                // On the Cover look the bar is drawn again above the banner, so
                // this one only keeps the room.
                Visibility(
                  visible: !banner,
                  maintainSize: true,
                  maintainAnimation: true,
                  maintainState: true,
                  child: _TopBar(label: player.queueLabel, onClose: _close),
                ),
                if (player.isSlowNetwork)
                  _SlowNetworkNote(onDismiss: player.clearSlowNetwork),
                Expanded(
                  child: wide
                      ? Row(
                          children: [
                            Expanded(child: deck),
                            Expanded(
                              child: Center(
                                child: SingleChildScrollView(child: controls),
                              ),
                            ),
                          ],
                        )
                      : deck,
                ),
                if (!wide) controls,
              ],
            ),
          ),
        ),
      ],
    );

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) {
        if (didPop) return;
        _back();
      },
      child: Scaffold(
        backgroundColor: Colors.transparent,
        body: Listener(
          behavior: HitTestBehavior.translucent,
          onPointerDown: (_) {
            _wake();
            _showLabel();
          },
          child: GestureDetector(
            behavior: HitTestBehavior.translucent,
            onVerticalDragStart: (d) {
              final deckRect = _deck.value;
              _dragStartedOnDeck =
                  (deckRect?.contains(d.localPosition) ?? false) ||
                  (_banner &&
                      deckRect != null &&
                      d.localPosition.dy < deckRect.top);
              _sheet?.beginDrag();
            },
            onVerticalDragUpdate: (d) => _sheet?.dragBy(-d.delta.dy),
            onVerticalDragEnd: (d) {
              final v = d.primaryVelocity ?? 0;
              // A flick up from the cover and title opens the queue.
              if (_dragStartedOnDeck &&
                  _centerView == PlayerCenterView.cover &&
                  v <= -queueFlickSpeed) {
                _sheet?.release(0);
                _showFace(PlayerCenterView.queue);
                return;
              }
              _sheet?.release(v);
            },
            onVerticalDragCancel: () => _sheet?.release(0),
            child: Stack(
              fit: StackFit.expand,
              children: [
                AnimatedBuilder(
                  animation: _open,
                  child: sheet,
                  builder: (context, child) {
                    final t = _open.value.clamp(0.0, 1.0);
                    if (reduce) return Opacity(opacity: t, child: child);
                    return Transform.translate(
                      offset: Offset(0, (1 - t) * height),
                      child: ClipRRect(
                        clipBehavior: t >= 1 ? Clip.none : Clip.antiAlias,
                        borderRadius: BorderRadius.vertical(
                          top: Radius.circular(28 * (1 - t)),
                        ),
                        child: child,
                      ),
                    );
                  },
                ),
                _coverLayer(
                  song.id,
                  song.thumbnailUrl,
                  player,
                  folded,
                  reduce,
                  banner,
                ),
                if (banner)
                  Positioned(
                    left: 0,
                    right: 0,
                    top: 0,
                    child: SafeArea(
                      bottom: false,
                      child: FadeTransition(
                        opacity: _open.drive(
                          CurveTween(curve: const Interval(0.15, 1.0)),
                        ),
                        child: _TopBar(
                          label: player.queueLabel,
                          onClose: _close,
                          overArt: true,
                          labelShown: _label,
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

  /// The cover is one layer above the sheet: it flies from the mini player's
  /// cover to its place on the page as the page opens, and back as it closes.
  /// While the lyrics or the queue show, it has folded up into the small cover
  /// of the header.
  Widget _coverLayer(
    String songId,
    String imageUrl,
    PlayerProvider player,
    bool faceOpen,
    bool reduce,
    bool banner,
  ) {
    return AnimatedBuilder(
      animation: Listenable.merge([_open, _deck, _foldCurve]),
      builder: (context, _) {
        final deck = _deck.value;
        if (deck == null || deck.width <= 0 || deck.height <= 0) {
          return const SizedBox.shrink();
        }
        final full = banner
            ? PlayerDeckGeometry.bannerCover(deck, _screen, 0)
            : PlayerDeckGeometry.frame(deck.size, 0).cover.shift(deck.topLeft);
        if (full.width <= 0) return const SizedBox.shrink();
        final folded = _foldCurve.value;
        final here = banner
            ? PlayerDeckGeometry.bannerCover(deck, _screen, folded)
            : PlayerDeckGeometry.frame(
                deck.size,
                folded,
              ).cover.shift(deck.topLeft);
        final t = _open.value.clamp(0.0, 1.0);
        final sheet = _sheet;
        final mini = sheet?.miniRect;
        final from = (reduce || sheet == null)
            ? here
            : (mini ?? full.shift(Offset(0, sheet.travel)));
        final rect = Rect.lerp(from, here, t)!;
        final scale = rect.width / full.width;
        final miniRadius = sheet?.miniRadius ?? PlayerDeckGeometry.coverRadius;
        // The banner has square corners across the top, and rounds off only as
        // it folds into the small header cover.
        final restRadius = banner
            ? lerpDouble(0, PlayerDeckGeometry.coverRadius, folded)!
            : PlayerDeckGeometry.coverRadius;
        final radius =
            (reduce ? restRadius : lerpDouble(miniRadius, restRadius, t)!) /
            math.max(scale, 0.01);
        return Positioned(
          left: rect.left,
          top: rect.top,
          width: full.width,
          height: full.height,
          child: AnimatedOpacity(
            opacity: reduce ? t : 1,
            duration: const Duration(milliseconds: 380),
            curve: Curves.easeOutCubic,
            child: Transform.scale(
              scale: scale,
              alignment: Alignment.topLeft,
              child: _Cover(
                key: const ValueKey('album_art_view'),
                songId: songId,
                imageUrl: imageUrl,
                side: full.width,
                radius: radius,
                shadow: banner ? 0 : t * (1 - folded),
                banner: banner,
                fade: t * (1 - folded),
                // The folded cover stays full size, whether it plays or not.
                playing: player.isPlaying || faceOpen,
                onTap: faceOpen ? _backToCover : null,
                onSkip: faceOpen
                    ? null
                    : (step) =>
                          step > 0 ? player.playNext() : player.playPrevious(),
                onSeek: faceOpen
                    ? null
                    : (direction) => player.seek(
                        CoverSeek.target(
                          player.positionListenable.value,
                          player.duration,
                          direction,
                        ),
                      ),
              ),
            ),
          ),
        );
      },
    );
  }

  /// The line being sung now, or '' between lines.
  static String _sungLine(PlayerProvider player) {
    final lines = player.lyrics;
    final i = player.activeLyricIndex;
    if (i < 0 || i >= lines.length) return '';
    return lines[i].text;
  }

  /// What fills the space between the top bar and the scrubber: the title row
  /// (under the cover, or beside the small cover) and, once folded, the lyrics.
  Widget _deckView(
    dynamic song,
    PlayerProvider player,
    LibraryProvider library,
    bool banner,
  ) {
    final liked = library.isFavorite(song.id as String);
    final downloaded = library.downloadedSongIds.contains(song.id);
    final downloading = _downloading.contains(song.id);
    final accent = context.kuro.accent;
    return LayoutBuilder(
      builder: (context, box) {
        final deck = Size(box.maxWidth, box.maxHeight);
        return _DeckReporter(
          rect: _deck,
          sheetKey: _sheetKey,
          child: AnimatedBuilder(
            animation: _foldCurve,
            builder: (context, _) {
              final p = _foldCurve.value;
              final frame = PlayerDeckGeometry.frame(deck, p, banner: banner);
              final open = _centerView != PlayerCenterView.cover;
              return Stack(
                clipBehavior: Clip.none,
                children: [
                  if (p > 0.001)
                    Positioned(
                      left: 0,
                      right: 0,
                      top: frame.panelTop,
                      bottom: 0,
                      child: IgnorePointer(
                        ignoring: !open,
                        child: FadeTransition(
                          opacity: _foldCurve.drive(
                            CurveTween(curve: const Interval(0.45, 1.0)),
                          ),
                          child: Center(
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(
                                maxWidth: PlayerDeckGeometry.contentMax + 24,
                              ),
                              child: AnimatedSwitcher(
                                duration: const Duration(milliseconds: 300),
                                child: _panelFace == PlayerCenterView.queue
                                    ? const QueuePanel(
                                        key: ValueKey('queue_panel'),
                                      )
                                    : SyncedLyricsView(
                                        key: const ValueKey('lyrics_view'),
                                        song: song,
                                        accentColor: accent,
                                        onBrowse: _onBrowse,
                                        onMenu: () => showTrackOptions(
                                          context,
                                          onOpenQueue: _openQueue,
                                        ),
                                      ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  Positioned.fromRect(
                    rect: frame.titleRow,
                    child: _TitleRow(
                      title: song.title as String,
                      artist: song.artist as String,
                      liked: liked,
                      downloaded: downloaded,
                      downloading: downloading,
                      onDownload: () => _download(song, library),
                      inset: frame.textInset,
                      textScale: frame.textScale,
                      onArtist: () => openArtistForSong(context, song),
                      onLike: () => library.toggleFavorite(song),
                      onMenu: () =>
                          showTrackOptions(context, onOpenQueue: _openQueue),
                    ),
                  ),
                ],
              );
            },
          ),
        );
      },
    );
  }
}

/// Something the controls show only now and then (the sung line, the next
/// song). It opens and closes its room smoothly when it comes or goes
/// ([shown]); with a lyrics or queue face open it keeps the room but fades
/// ([visible]), so the fold never resizes the page.
class _Extra extends StatelessWidget {
  const _Extra({
    required this.shown,
    required this.visible,
    required this.reduce,
    required this.child,
  });

  final bool shown;
  final bool visible;
  final bool reduce;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final time = reduce ? Duration.zero : const Duration(milliseconds: 280);
    return AnimatedSize(
      duration: time,
      curve: Curves.easeOutCubic,
      alignment: Alignment.topCenter,
      child: shown
          ? IgnorePointer(
              ignoring: !visible,
              child: ExcludeSemantics(
                excluding: !visible,
                child: AnimatedOpacity(
                  opacity: visible ? 1 : 0,
                  duration: time,
                  child: child,
                ),
              ),
            )
          : const SizedBox(width: double.infinity),
    );
  }
}

const List<Shadow> _artShadow = [
  Shadow(color: Color(0x99000000), blurRadius: 8),
];

/// The top of the page: a small grab bar (press it, or pull the page down, to
/// close) and, under it, where the song is playing from.
class _TopBar extends StatelessWidget {
  const _TopBar({
    required this.label,
    required this.onClose,
    this.overArt = false,
    this.labelShown,
  });

  /// When given, the words under the grab bar fade out while this is false.
  final ValueListenable<bool>? labelShown;

  final String? label;
  final VoidCallback onClose;

  /// Drawn over the Cover look's banner: white words with a soft shadow, so they
  /// read on any picture.
  final bool overArt;

  @override
  Widget build(BuildContext context) {
    final kuro = context.kuro;
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 0, 24, 6),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Semantics(
            button: true,
            label: 'Close player',
            child: ExcludeSemantics(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: onClose,
                child: SizedBox(
                  height: 28,
                  width: 96,
                  child: Center(
                    child: Container(
                      width: 40,
                      height: 5,
                      decoration: BoxDecoration(
                        color: kuro.tint(0.34),
                        borderRadius: BorderRadius.circular(3),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          ValueListenableBuilder<bool>(
            valueListenable: labelShown ?? const _Always(),
            builder: (context, shown, child) => AnimatedOpacity(
              opacity: shown ? 1 : 0,
              duration: const Duration(milliseconds: 320),
              curve: Curves.easeOut,
              child: child,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'PLAYING FROM',
                  style: TextStyle(
                    color: overArt ? kuro.ink.withOpacity(0.78) : kuro.inkMuted,
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 1.4,
                    shadows: overArt ? _artShadow : null,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  (label == null || label!.isEmpty) ? 'Your queue' : label!,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: kuro.ink,
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    shadows: overArt ? _artShadow : null,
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

/// A [ValueListenable] that is always true and never changes.
class _Always implements ValueListenable<bool> {
  const _Always();

  @override
  bool get value => true;

  @override
  void addListener(VoidCallback listener) {}

  @override
  void removeListener(VoidCallback listener) {}
}

class _SlowNetworkNote extends StatelessWidget {
  const _SlowNetworkNote({required this.onDismiss});

  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final kuro = context.kuro;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
      child: LiquidGlassBox(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
        borderRadius: 16,
        child: Row(
          children: [
            Icon(Icons.network_check_rounded, size: 18, color: kuro.accent),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                'Slow connection, adjusting playback',
                style: TextStyle(
                  color: kuro.ink,
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            IconButton(
              tooltip: 'Dismiss',
              visualDensity: VisualDensity.compact,
              icon: Icon(
                Icons.close_rounded,
                size: 18,
                color: kuro.inkSecondary,
              ),
              onPressed: onDismiss,
            ),
          ],
        ),
      ),
    );
  }
}

/// Tells the page where the deck (the middle of the page) is. The page then
/// draws the cover there, above the sheet, so it can fly in from the mini
/// player and fold up into the header.
class _DeckReporter extends StatefulWidget {
  const _DeckReporter({
    required this.rect,
    required this.sheetKey,
    required this.child,
  });

  final ValueNotifier<Rect?> rect;
  final GlobalKey sheetKey;
  final Widget child;

  @override
  State<_DeckReporter> createState() => _DeckReporterState();
}

class _DeckReporterState extends State<_DeckReporter> {
  void _report(Duration _) {
    if (!mounted) return;
    final box = context.findRenderObject();
    final sheet = widget.sheetKey.currentContext?.findRenderObject();
    if (box is! RenderBox || !box.attached || !box.hasSize || sheet == null) {
      return;
    }
    // Measured inside the sheet, so the sheet's own rise does not move it.
    final found = box.localToGlobal(Offset.zero, ancestor: sheet) & box.size;
    if (widget.rect.value != found) widget.rect.value = found;
  }

  @override
  Widget build(BuildContext context) {
    WidgetsBinding.instance.addPostFrameCallback(_report);
    return SizedBox.expand(child: widget.child);
  }
}

/// The cover, drawn at the size of the page's square and scaled by the page
/// while it flies. It eases back while paused and returns with a little spring.
/// Swiping it sideways skips: left for the next song, right for the previous.
/// Once folded into the header, a tap brings the full cover back.
class _Cover extends StatelessWidget {
  const _Cover({
    super.key,
    required this.songId,
    required this.imageUrl,
    required this.side,
    required this.radius,
    required this.shadow,
    required this.playing,
    required this.onSkip,
    this.onSeek,
    this.onTap,
    this.banner = false,
    this.fade = 0,
  });

  /// A double tap on the left or right half: -1 back, 1 forward. Null when
  /// double taps do nothing (the cover is folded).
  final ValueChanged<int>? onSeek;

  /// The Cover look: the picture fills a banner, fading out toward its lower edge
  /// and darkening a little at the top, and it does not shrink when paused.
  final bool banner;

  /// How much of that fade shows, 0 (none) to 1 (all); it eases away as the cover
  /// folds into the header, and is none while the cover is small.
  final double fade;

  final String songId;
  final String imageUrl;
  final double side;
  final double radius;

  /// 0 while the cover is small (in the mini player, or folded), 1 on the cover page.
  final double shadow;
  final bool playing;

  /// Called with +1 (next) or -1 (previous); null when swiping does nothing.
  final ValueChanged<int>? onSkip;

  /// A tap on the cover; null when it does nothing.
  final VoidCallback? onTap;

  /// How fast a sideways flick must be to skip, in logical pixels a second.
  static const flickSpeed = 300.0;

  @override
  Widget build(BuildContext context) {
    final tile = _CoverTile(side: side);
    final picture = ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: AnimatedSwitcher(
        duration: const Duration(milliseconds: 350),
        switchInCurve: Curves.easeOutCubic,
        switchOutCurve: Curves.easeInCubic,
        transitionBuilder: (child, animation) => FadeTransition(
          opacity: animation,
          child: ScaleTransition(
            scale: Tween<double>(begin: 0.94, end: 1.0).animate(animation),
            child: child,
          ),
        ),
        child: KuroImage(
          imageUrl.isNotEmpty ? imageUrl : AppConstants.defaultArtUrl,
          key: ValueKey(songId),
          width: side,
          height: side,
          placeholder: tile,
          fallback: tile,
        ),
      ),
    );
    final gesture = GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap == null
          ? null
          : () {
              KuroHaptics.tick();
              onTap!();
            },
      onHorizontalDragEnd: onSkip == null
          ? null
          : (d) {
              final v = d.primaryVelocity ?? 0;
              if (v <= -flickSpeed) onSkip!(1);
              if (v >= flickSpeed) onSkip!(-1);
            },
      child: banner
          ? SizedBox(
              key: const ValueKey('cover_banner'),
              width: side,
              height: side,
              child: _BannerFade(fade: fade, child: picture),
            )
          : AnimatedScale(
              scale: playing ? 1.0 : 0.86,
              duration: const Duration(milliseconds: 600),
              curve: const DampedSpringCurve(dampingRatio: 0.75),
              child: Container(
                width: side,
                height: side,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(radius),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withOpacity(0.34 * shadow),
                      blurRadius: 28,
                      offset: const Offset(0, 12),
                    ),
                  ],
                ),
                child: picture,
              ),
            ),
    );
    // With a face open the small cover is the way back; a screen reader needs
    // to be told, since the picture itself says nothing.
    final seek = onSeek;
    if (onTap == null) {
      return seek == null
          ? gesture
          : CoverSeekLayer(onSeek: seek, child: gesture);
    }
    return Semantics(
      button: true,
      label: 'Back to the cover',
      onTap: onTap,
      child: ExcludeSemantics(child: gesture),
    );
  }
}

/// The banner's finish: the lower part of the picture fades to nothing, so the
/// colours of the page show through, and a dark veil at the top keeps the words
/// over it readable. [fade] scales both (0 leaves the picture as it is).
class _BannerFade extends StatelessWidget {
  const _BannerFade({required this.fade, required this.child});

  final double fade;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final f = fade.clamp(0.0, 1.0);
    if (f <= 0.001) return child;
    const share = PlayerDeckGeometry.bannerFade;
    return Stack(
      fit: StackFit.expand,
      children: [
        ShaderMask(
          blendMode: BlendMode.dstIn,
          shaderCallback: (bounds) => LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            stops: const [0, 1 - share, 1],
            colors: [
              const Color(0xFFFFFFFF),
              const Color(0xFFFFFFFF),
              Color.fromRGBO(255, 255, 255, 1 - f),
            ],
          ).createShader(bounds),
          child: child,
        ),
        IgnorePointer(
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                stops: const [0, 0.22],
                colors: [
                  Color.fromRGBO(0, 0, 0, 0.42 * f),
                  const Color(0x00000000),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// What shows in the cover's place until the picture is there: a quiet tile
/// with a note.
class _CoverTile extends StatelessWidget {
  const _CoverTile({required this.side});

  final double side;

  @override
  Widget build(BuildContext context) {
    final kuro = context.kuro;
    return SizedBox(
      width: side,
      height: side,
      child: ColoredBox(
        color: kuro.tint(0.12),
        child: Center(
          child: Icon(Icons.music_note_rounded, size: 40, color: kuro.inkMuted),
        ),
      ),
    );
  }
}

/// The title in large type with the artist under it, and the heart and the menu
/// at the right. Folded into the header it is pushed right to make room for the
/// small cover and its type is a fifth smaller.
class _TitleRow extends StatelessWidget {
  const _TitleRow({
    required this.title,
    required this.artist,
    required this.liked,
    required this.downloaded,
    required this.downloading,
    required this.inset,
    required this.textScale,
    required this.onArtist,
    required this.onLike,
    required this.onDownload,
    required this.onMenu,
  });

  final String title;
  final String artist;
  final bool liked;
  final bool downloaded;
  final bool downloading;
  final double inset;
  final double textScale;
  final VoidCallback onArtist;
  final VoidCallback onLike;
  final VoidCallback onDownload;
  final VoidCallback onMenu;

  @override
  Widget build(BuildContext context) {
    final kuro = context.kuro;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        SizedBox(width: inset),
        Expanded(
          // The words are sized to the room the row has: a big text size on the
          // phone, or a font with tall lines, shrinks them a little instead of
          // running out of the row.
          child: LayoutBuilder(
            builder: (context, box) {
              final base = 20 * textScale;
              final line = MediaQuery.textScalerOf(context).scale(base) * 1.2;
              final lines = textScale > 1 ? 2 : 1;
              final room = box.maxHeight.isFinite ? box.maxHeight : 0.0;
              // Two lines of title only when there is room for them as well as
              // the artist; one otherwise.
              final titleLines = room > 0 && room < line * (lines + 1)
                  ? 1
                  : lines;
              final need = line * (titleLines + 1);
              final fit = room > 0 && need > room
                  ? (room / need).clamp(0.5, 1.0)
                  : 1.0;
              final size = base * fit;
              return Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    maxLines: titleLines,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: kuro.ink,
                      fontSize: size,
                      height: 1.2,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -0.3,
                    ),
                  ),
                  InkWell(
                    onTap: onArtist,
                    borderRadius: BorderRadius.circular(8),
                    child: Text(
                      artist,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: kuro.inkSecondary,
                        fontSize: size,
                        height: 1.2,
                        fontWeight: FontWeight.w500,
                        letterSpacing: -0.2,
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
        ),
        const SizedBox(width: 4),
        CircleGlyph(
          icon: downloaded
              ? Icons.download_done_rounded
              : downloading
              ? Icons.downloading_rounded
              : Icons.download_rounded,
          label: downloaded
              ? 'Remove download'
              : downloading
              ? 'Downloading'
              : 'Download',
          active: downloaded,
          onTap: onDownload,
        ),
        CircleGlyph(
          icon: liked ? Icons.favorite_rounded : Icons.favorite_border_rounded,
          label: liked ? 'Remove from liked' : 'Like',
          active: liked,
          onTap: onLike,
        ),
        CircleGlyph(
          icon: Icons.more_horiz_rounded,
          label: 'More',
          onTap: onMenu,
        ),
      ],
    );
  }
}
