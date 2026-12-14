import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../models/album_metadata.dart';
import '../../models/song_model.dart';
import '../../models/year_wrapped.dart';
import '../../providers/library_provider.dart';
import '../../providers/player_provider.dart';
import '../../providers/profile_provider.dart';
import '../../services/artist_key.dart';
import '../../services/music_service.dart';
import '../../services/storage_service.dart';
import '../../services/wrapped_artist_resolver.dart';
import '../../services/wrapped_soundtrack.dart';
import '../../services/yt_music_next_client.dart';
import '../../theme/app_theme.dart';
import '../../theme/color_palette.dart';
import '../../theme/kuro_motion.dart';
import '../../utils/haptics.dart';
import '../brand/kuro_logo.dart';
import '../screens/artist_screen.dart';
import '../widgets/bouncing_widget.dart';
import '../widgets/liquid_glass_toast.dart';
import 'recap_screen.dart';
import 'wrapped_poster_card.dart';
import 'wrapped_slides.dart';
import 'wrapped_stage.dart';

/// Vertical editorial Year Wrapped story experience with GPU film-grain and
/// thermal wave shaders, interactive card/crate mechanics, synced chapter
/// soundtracks, and multi-variant shareable posters.
class WrappedStoryScreen extends StatefulWidget {
  const WrappedStoryScreen({
    super.key,
    this.summary,
    this.resolver,
    this.audioController,
    this.initialYear,
    this.autoAdvance = true,
    this.enableAudio,
    this.idlePromptDuration,
    this.songAlbumResolver,
    this.entranceDelay = Duration.zero,
  });

  /// Fixed summary for tests; when null, reads from [LibraryProvider].
  final YearWrappedSummary? summary;

  /// Portrait resolver override for tests.
  final WrappedArtistResolver? resolver;

  /// Soundtrack preview controller override for tests.
  final WrappedSoundtrackController? audioController;

  /// Optional year to open on; defaults to the latest available year.
  final int? initialYear;

  /// Enables live animations and stage shaders (does NOT force auto-advancing
  /// content slides; after idle, directional navigation cues appear).
  final bool autoAdvance;

  /// Enables live slide soundtrack previews. Defaults to true when reading live
  /// library data and false when a fixed test [summary] is supplied.
  final bool? enableAudio;

  /// Optional override for how long a slide stays idle before navigation cues
  /// appear. Defaults to 6s on the opening greeting slide and 10s thereafter.
  final Duration? idlePromptDuration;

  /// Optional song album lookup override for hydrating `'Single'`/`''` tracks.
  final Future<String?> Function(String videoId)? songAlbumResolver;

  /// Optional choreography delay before Slide 1's quick-load text reveals, used
  /// by [route] so text settles cleanly as the card expands to fullscreen.
  final Duration entranceDelay;

  /// Measures the global bounds of a launch banner/card widget so the route
  /// transition can expand directly from the tapped surface.
  static Rect? rectForContext(BuildContext? context) {
    if (context == null) return null;
    final renderObject = context.findRenderObject();
    if (renderObject is! RenderBox ||
        !renderObject.hasSize ||
        !renderObject.attached) {
      return null;
    }
    return renderObject.localToGlobal(Offset.zero) & renderObject.size;
  }

  /// Minimalist matte-obsidian card-to-canvas expansion route when opening
  /// Wrapped from Home, Profile, Recap, or notifications.
  static PageRoute<void> route({
    int? initialYear,
    YearWrappedSummary? summary,
    WrappedArtistResolver? resolver,
    WrappedSoundtrackController? audioController,
    bool autoAdvance = true,
    bool? enableAudio,
    Duration? idlePromptDuration,
    Future<String?> Function(String videoId)? songAlbumResolver,
    Rect? sourceRect,
    double sourceRadius = 18.0,
  }) {
    unawaited(WrappedShaderStage.warmUp());
    return PageRouteBuilder<void>(
      transitionDuration: const Duration(milliseconds: 620),
      reverseTransitionDuration: const Duration(milliseconds: 420),
      barrierColor: Colors.transparent,
      pageBuilder: (_, _, _) => WrappedStoryScreen(
        initialYear: initialYear,
        summary: summary,
        resolver: resolver,
        audioController: audioController,
        autoAdvance: autoAdvance,
        enableAudio: enableAudio,
        idlePromptDuration: idlePromptDuration,
        songAlbumResolver: songAlbumResolver,
        entranceDelay: const Duration(milliseconds: 220),
      ),
      transitionsBuilder: (context, animation, secondaryAnimation, child) {
        if (MediaQuery.maybeDisableAnimationsOf(context) ?? false) {
          return child;
        }
        return _WrappedCardExpansionTransition(
          animation: animation,
          sourceRect: sourceRect,
          sourceRadius: sourceRadius,
          child: child,
        );
      },
    );
  }

  @override
  State<WrappedStoryScreen> createState() => _WrappedStoryScreenState();
}

class _WrappedStoryScreenState extends State<WrappedStoryScreen>
    with TickerProviderStateMixin, WidgetsBindingObserver {
  static const _slideDuration = Duration(seconds: 9);

  late final PageController _pageController = PageController();
  late final AnimationController _storyProgress = AnimationController(
    vsync: this,
    duration: _slideDuration,
  );
  late final AnimationController _idleController = AnimationController(
    vsync: this,
    duration: widget.idlePromptDuration ?? const Duration(seconds: 10),
  );
  late final AnimationController _auraMotion = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 18),
  );
  late final AnimationController _edgePulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1400),
  );

  final GlobalKey _posterKey = GlobalKey();
  final GlobalKey _slideShareKey = GlobalKey();
  late final WrappedArtistResolver _resolver =
      widget.resolver ?? WrappedArtistResolver();
  late final bool _ownsAudio = widget.audioController == null;
  late final WrappedSoundtrackController _soundtrack =
      widget.audioController ??
      WrappedSoundtrackController(
        enabled: widget.enableAudio ?? (widget.summary == null),
      );

  PlayerProvider? _mainPlayer;
  bool _pausedMainPlayer = false;
  bool _pausedByLifecycle = false;

  Animation<double>? _routeAnim;
  bool _portalSettled = false;
  bool _startupDispatched = false;
  bool _openingAudioDispatched = false;

  Map<WrappedSlideKind, SongModel?>? _cachedSoundtrackPlan;
  Object? _cachedSoundtrackKey;

  int _pageIndex = 0;
  int? _selectedYear;
  YearWrappedSummary? _hydrated;
  String? _hydratedKey;
  String? _loadedProfileName;
  bool _loadedProfileNameReady = false;
  String? _activeArtistKey;
  int? _selectedPeakMonth;
  bool _emphasizeNext = false;
  WrappedHorizontalNavState _horizontalNav = const WrappedHorizontalNavState();
  bool _finaleSavedPlaylist = false;
  bool _sharing = false;
  bool _capturingSlide = false;
  bool _holding = false;

  List<Color> _ambient = const [Color(0xFF1A2220), Color(0xFF090A0E)];
  String? _paletteFor;

  ThemeData? _darkTheme;
  ({Color primary, String font})? _darkThemeKey;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _selectedYear = widget.summary?.year ?? widget.initialYear;
    _idleController.addStatusListener((status) {
      if (status == AnimationStatus.completed && mounted && !_holding) {
        setState(() => _emphasizeNext = true);
        final disable = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
        if (widget.autoAdvance && !disable && !_edgePulse.isAnimating) {
          _edgePulse.repeat(reverse: true);
        }
      }
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _pauseMainPlaybackIfNeeded();
      _startOpeningAudioIfOnstage();
      if (_portalSettled) {
        _startOpeningTasks();
      }
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final route = ModalRoute.of(context);
    final routeAnim = route?.animation;
    if (!identical(routeAnim, _routeAnim)) {
      _detachRouteListeners();
      _routeAnim = routeAnim;
      final disable = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
      final hasOpeningTransition =
          route != null && route.transitionDuration > Duration.zero;
      final waitingForPortal =
          routeAnim != null &&
          hasOpeningTransition &&
          !disable &&
          (route.offstage || routeAnim.status != AnimationStatus.completed);
      if (waitingForPortal) {
        _portalSettled = false;
        routeAnim.addListener(_onRouteAnimationChanged);
        routeAnim.addStatusListener(_onRouteAnimationStatus);
      } else {
        _portalSettled = true;
      }
    }
  }

  void _detachRouteListeners() {
    _routeAnim?.removeListener(_onRouteAnimationChanged);
    _routeAnim?.removeStatusListener(_onRouteAnimationStatus);
  }

  void _ensureAuraMotionRunning() {
    if (!mounted || _pausedByLifecycle || !widget.autoAdvance) return;
    if (MediaQuery.maybeDisableAnimationsOf(context) ?? false) return;
    if (!_auraMotion.isAnimating) {
      _auraMotion.repeat();
    }
  }

  void _startOpeningAudioIfOnstage() {
    if (!mounted || _openingAudioDispatched) return;
    final offstage = ModalRoute.of(context)?.offstage ?? false;
    if (offstage) return;
    _openingAudioDispatched = true;
    _syncChapterAudio();
  }

  void _onRouteAnimationChanged() {
    if (!mounted) return;
    final offstage = ModalRoute.of(context)?.offstage ?? false;
    if (!offstage) {
      _startOpeningAudioIfOnstage();
      if ((_routeAnim?.value ?? 0.0) >= 0.15) {
        _ensureAuraMotionRunning();
      }
    }
  }

  void _onRouteAnimationStatus(AnimationStatus status) {
    if (!mounted) return;
    final offstage = ModalRoute.of(context)?.offstage ?? false;
    if (!offstage && status == AnimationStatus.completed) {
      _detachRouteListeners();
      _startOpeningTasks();
    }
  }

  void _startOpeningTasks() {
    if (!mounted || _startupDispatched) return;
    _startupDispatched = true;
    _portalSettled = true;
    _ensureAuraMotionRunning();
    if (widget.summary == null) {
      final profile = context.read<ProfileProvider?>();
      if (profile == null || !profile.loaded) {
        unawaited(_refreshProfileName());
      }
    }
    _startSlideTimer();
    _startOpeningAudioIfOnstage();
    final library = context.read<LibraryProvider?>();
    final profile = context.read<ProfileProvider?>();
    final summary = _activeSummary(library, profile);
    unawaited(_hydrateIfNeeded(summary, library));
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      if (_pausedByLifecycle) return;
      _pausedByLifecycle = true;
      unawaited(_soundtrack.pauseForLifecycle());
      _storyProgress.stop();
      _idleController.stop();
      _edgePulse.stop();
      if (_auraMotion.isAnimating) {
        _auraMotion.stop();
      }
    } else if (state == AppLifecycleState.resumed) {
      unawaited(_soundtrack.resumeFromLifecycle());
      if (_pausedByLifecycle) {
        _pausedByLifecycle = false;
        if (mounted) {
          if (_portalSettled || (_routeAnim?.value ?? 1.0) >= 0.15) {
            _ensureAuraMotionRunning();
          }
          if (_portalSettled && !_holding) {
            _startSlideTimer();
          }
          if (_portalSettled && widget.summary == null) {
            final profile = context.read<ProfileProvider?>();
            if (profile == null || !profile.loaded) {
              unawaited(_refreshProfileName());
            }
          }
        }
      }
    }
  }

  void _pauseMainPlaybackIfNeeded() {
    if (!(_soundtrack.enabled)) return;
    final player = context.read<PlayerProvider?>();
    _mainPlayer = player;
    if (player != null && player.isPlaying) {
      _pausedMainPlayer = true;
      unawaited(player.togglePlayPause());
    }
  }

  Future<void> _refreshProfileName() async {
    final name = (await StorageService().loadProfileName()).trim();
    if (!mounted) return;
    if (!_loadedProfileNameReady || _loadedProfileName != name) {
      setState(() {
        _loadedProfileName = name;
        _loadedProfileNameReady = true;
      });
    }
  }

  @override
  void dispose() {
    _detachRouteListeners();
    WidgetsBinding.instance.removeObserver(this);
    _pageController.dispose();
    _storyProgress.dispose();
    _idleController.dispose();
    _edgePulse.dispose();
    _auraMotion.dispose();
    if (_ownsAudio) {
      unawaited(_soundtrack.dispose());
    } else {
      unawaited(_soundtrack.stop());
    }
    final mainPlayer = _mainPlayer;
    if (_pausedMainPlayer && mainPlayer != null && !mainPlayer.isPlaying) {
      unawaited(mainPlayer.togglePlayPause());
    }
    super.dispose();
  }

  ThemeData _alwaysDark(BuildContext context) {
    final base = Theme.of(context);
    if (base.brightness == Brightness.dark) return base;
    final font = base.textTheme.bodyMedium?.fontFamily ?? 'Inter';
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

  YearWrappedSummary _activeSummary(
    LibraryProvider? library,
    ProfileProvider? profile,
  ) {
    YearWrappedSummary base;
    if (widget.summary != null) {
      base = _hydrated ?? widget.summary!;
    } else {
      final year =
          _selectedYear ??
          (library != null && library.wrappedYears.isNotEmpty
              ? library.wrappedYears.first
              : DateTime.now().year);
      final live = library?.wrappedForYear(year) ?? YearWrappedSummary(year: year);
      if (_hydrated != null &&
          _hydrated!.year == live.year &&
          _hydrated!.plays == live.plays) {
        base = _hydrated!;
      } else {
        base = live;
      }
    }
    if (widget.summary == null) {
      if (profile != null && profile.loaded) {
        return base.withListenerName(profile.name);
      }
      if (_loadedProfileNameReady) {
        return base.withListenerName(_loadedProfileName);
      }
    } else if (profile != null &&
        profile.loaded &&
        profile.name.trim().isNotEmpty) {
      return base.withListenerName(profile.name);
    }
    return base;
  }

  List<WrappedSlideKind> _slidesFor(
    YearWrappedSummary s,
    List<int> availableYears,
  ) {
    if (s.isEmpty) return const [];
    final hasPeakTimeline =
        s.months.any((m) => m.minutes > 0) ||
        s.peakMonths.isNotEmpty ||
        s.busiestDay != null;
    final hasAlbums = s.topAlbums.isNotEmpty;
    final hasGenres = s.topGenres.isNotEmpty;
    final hasFavoritePlaylist = s.topPlaylists.isNotEmpty;
    return [
      WrappedSlideKind.opener,
      if (s.firstSong != null) WrappedSlideKind.firstSong,
      WrappedSlideKind.minutes,
      if (s.hasRhythmData) WrappedSlideKind.rhythm,
      if (hasPeakTimeline) WrappedSlideKind.peakTimeline,
      if (s.hasPhases) WrappedSlideKind.phases,
      if (s.topSongs.isNotEmpty) WrappedSlideKind.topSongs,
      if (hasAlbums) WrappedSlideKind.albums,
      if (hasGenres) WrappedSlideKind.topGenres,
      if (hasFavoritePlaylist) WrappedSlideKind.favoritePlaylist,
      WrappedSlideKind.soundDna,
      if (s.topArtists.isNotEmpty) WrappedSlideKind.tradingCards,
      if (availableYears.length > 1) WrappedSlideKind.timeMachine,
      WrappedSlideKind.finale,
    ];
  }

  SongModel? _bestTrackForArtist(
    WrappedArtist artist,
    YearWrappedSummary summary,
    LibraryProvider? library,
  ) {
    if (artist.topSong != null && artist.topSong!.id.isNotEmpty) {
      return artist.topSong;
    }
    for (final s in summary.topSongs) {
      if (primaryArtistKey(s.song.artist) == artist.key &&
          s.song.id.isNotEmpty) {
        return s.song;
      }
    }
    if (library != null) {
      for (final s in [...library.history, ...library.favorites]) {
        if (primaryArtistKey(s.artist) == artist.key && s.id.isNotEmpty) {
          return s;
        }
      }
    }
    return summary.topSongs.isNotEmpty ? summary.topSongs.first.song : null;
  }

  SongModel? _bestTrackForAlbum(
    WrappedAlbum album,
    YearWrappedSummary summary,
    LibraryProvider? library,
  ) {
    if (album.topSong != null && album.topSong!.id.isNotEmpty) {
      return album.topSong;
    }
    final albumLower = album.title.trim().toLowerCase();
    final pools = [
      for (final s in summary.topSongs) s.song,
      if (library != null) ...library.history,
      if (library != null) ...library.favorites,
    ];
    for (final s in pools) {
      if (s.id.isNotEmpty && s.album.trim().toLowerCase() == albumLower) {
        return s;
      }
    }
    final artistKey = primaryArtistKey(album.artistName);
    if (artistKey.isNotEmpty) {
      for (final s in pools) {
        if (s.id.isNotEmpty && primaryArtistKey(s.artist) == artistKey) {
          return s;
        }
      }
    }
    return summary.topSongs.firstOrNull?.song;
  }

  Map<WrappedSlideKind, SongModel?> _buildSoundtrackPlan(
    List<WrappedSlideKind> slides,
    YearWrappedSummary summary,
    LibraryProvider? library,
  ) {
    final topPool = <SongModel>[
      for (final s in summary.topSongs)
        if (s.song.id.isNotEmpty) s.song,
    ];
    final extraPool = <SongModel>[
      for (final p in summary.peakMonths)
        if (p.topSong.id.isNotEmpty) p.topSong,
      for (final a in summary.topAlbums)
        if (a.topSong != null && a.topSong!.id.isNotEmpty) a.topSong!,
      for (final g in summary.topGenres)
        for (final s in g.songs)
          if (s.id.isNotEmpty) s,
      for (final pl in summary.topPlaylists)
        for (final s in pl.songs)
          if (s.id.isNotEmpty) s,
      if (library != null) ...[
        for (final s in library.history)
          if (s.id.isNotEmpty) s,
        for (final s in library.favorites)
          if (s.id.isNotEmpty) s,
      ],
    ];

    final plan = <WrappedSlideKind, SongModel?>{};
    final usedIds = <String>{};

    SongModel? pickSong(
      Iterable<SongModel?> candidates, {
      Set<String> avoidIds = const {},
      bool recordUsed = true,
    }) {
      SongModel? fallbackNotAvoided;
      SongModel? firstValid;
      for (final s in candidates) {
        if (s == null || s.id.isEmpty) continue;
        firstValid ??= s;
        if (avoidIds.contains(s.id)) continue;
        fallbackNotAvoided ??= s;
        if (!usedIds.contains(s.id)) {
          if (recordUsed) usedIds.add(s.id);
          return s;
        }
      }
      final chosen = fallbackNotAvoided ?? firstValid;
      if (chosen != null && recordUsed) usedIds.add(chosen.id);
      return chosen;
    }

    // 1. Reserve core anchored tracks (firstSong, phases, finale) first,
    // then peak month, countdown start, and remaining spotlight slides.
    if (slides.contains(WrappedSlideKind.firstSong) &&
        summary.firstSong != null &&
        summary.firstSong!.song.id.isNotEmpty) {
      final first = summary.firstSong!.song;
      plan[WrappedSlideKind.firstSong] = first;
      usedIds.add(first.id);
    }

    // Finale strictly uses the #1 artist's top track.
    if (slides.contains(WrappedSlideKind.finale)) {
      final finaleTrack = summary.topArtists.isNotEmpty
          ? _bestTrackForArtist(summary.topArtists.first, summary, library)
          : topPool.firstOrNull;
      plan[WrappedSlideKind.finale] = finaleTrack;
      if (finaleTrack != null && finaleTrack.id.isNotEmpty) {
        usedIds.add(finaleTrack.id);
      }
    }

    if (slides.contains(WrappedSlideKind.phases) && summary.sprintSong != null) {
      final sprint = summary.sprintSong!.song;
      if (sprint.id.isNotEmpty) {
        plan[WrappedSlideKind.phases] = sprint;
        usedIds.add(sprint.id);
      }
    }

    if (summary.peakMonths.isNotEmpty &&
        slides.contains(WrappedSlideKind.peakTimeline)) {
      WrappedPeakMonth? chosenPeak;
      if (_selectedPeakMonth != null) {
        for (final p in summary.peakMonths) {
          if (p.month.month == _selectedPeakMonth) {
            chosenPeak = p;
            break;
          }
        }
      }
      chosenPeak ??= summary.peakMonths.first;
      final peak = chosenPeak.topSong;
      if (peak.id.isNotEmpty) {
        plan[WrappedSlideKind.peakTimeline] = peak;
        usedIds.add(peak.id);
      }
    }

    if (slides.contains(WrappedSlideKind.topSongs) && topPool.isNotEmpty) {
      final startIdx = math.min(5, topPool.length) - 1;
      final countdownStart = topPool[startIdx];
      plan[WrappedSlideKind.topSongs] = countdownStart;
      usedIds.add(countdownStart.id);
    }

    if (slides.contains(WrappedSlideKind.albums) &&
        summary.topAlbums.isNotEmpty) {
      final albumTrack = _bestTrackForAlbum(
        summary.topAlbums.first,
        summary,
        library,
      );
      plan[WrappedSlideKind.albums] = albumTrack;
      if (albumTrack != null && albumTrack.id.isNotEmpty) {
        usedIds.add(albumTrack.id);
      }
    }

    if (slides.contains(WrappedSlideKind.topGenres) &&
        summary.topGenres.isNotEmpty) {
      final genreSongs = summary.topGenres.first.songs;
      plan[WrappedSlideKind.topGenres] = pickSong([
        ...genreSongs,
        ...topPool.skip(1),
      ]);
    }

    if (slides.contains(WrappedSlideKind.favoritePlaylist) &&
        summary.topPlaylists.isNotEmpty) {
      final plSongs = summary.topPlaylists.first.songs;
      plan[WrappedSlideKind.favoritePlaylist] = pickSong([
        ...plSongs,
        ...topPool.skip(1),
      ]);
    }

    if (slides.contains(WrappedSlideKind.tradingCards) &&
        summary.topArtists.isNotEmpty) {
      var chosen = summary.topArtists.first;
      if (_activeArtistKey != null) {
        for (final a in summary.topArtists) {
          if (a.key == _activeArtistKey) {
            chosen = a;
            break;
          }
        }
      }
      final artistTrack = _bestTrackForArtist(chosen, summary, library);
      plan[WrappedSlideKind.tradingCards] = artistTrack;
      if (artistTrack != null && artistTrack.id.isNotEmpty) {
        usedIds.add(artistTrack.id);
      }
    }

    // 2. Opener + text / stat slides: distinct deep cuts (#6-#20 + library)
    // avoiding #1, firstSong on opener, and already-used or adjacent tracks.
    final deepCutPool = <SongModel>[
      ...topPool.skip(5),
      ...extraPool,
      ...topPool.skip(1).toList().reversed,
      if (topPool.isNotEmpty) topPool.first,
    ];
    final topOneId = topPool.firstOrNull?.id;
    final firstSongId = summary.firstSong?.song.id;
    bool isInstantlyReady(SongModel s) =>
        (library?.downloadedSongIds.contains(s.id) ?? false) ||
        StorageService().hasKnownCachedAudio(s.id) ||
        MusicService().hasCachedStream(s.id);

    for (var i = 0; i < slides.length; i++) {
      final kind = slides[i];
      if (plan.containsKey(kind)) continue;
      final prevId = i > 0 ? plan[slides[i - 1]]?.id : null;
      final nextId = i + 1 < slides.length ? plan[slides[i + 1]]?.id : null;
      final avoidIds = {
        ?prevId,
        ?nextId,
        if (topOneId != null && topOneId.isNotEmpty) topOneId,
        if (kind == WrappedSlideKind.opener &&
            firstSongId != null &&
            firstSongId.isNotEmpty)
          firstSongId,
      };
      // Prefer downloaded or cached tracks on Slide 1 so the opener begins
      // playing immediately without blocking on a cold stream lookup.
      final candidates = kind == WrappedSlideKind.opener
          ? <SongModel>[
              for (final s in deepCutPool)
                if (!usedIds.contains(s.id) &&
                    !avoidIds.contains(s.id) &&
                    isInstantlyReady(s))
                  s,
              ...deepCutPool,
            ]
          : deepCutPool;
      plan[kind] = pickSong(candidates, avoidIds: avoidIds);
    }

    return plan;
  }

  Map<WrappedSlideKind, SongModel?> _soundtrackPlanFor(
    List<WrappedSlideKind> slides,
    YearWrappedSummary summary,
    LibraryProvider? library,
  ) {
    final key = (
      summary: summary,
      slidesCount: slides.length,
      peakMonth: _selectedPeakMonth,
      artistKey: _activeArtistKey,
      historyLen: library?.history.length ?? 0,
      favLen: library?.favorites.length ?? 0,
      downloadedLen: library?.downloadedSongIds.length ?? 0,
    );
    if (_cachedSoundtrackPlan != null && _cachedSoundtrackKey == key) {
      return _cachedSoundtrackPlan!;
    }
    final plan = _buildSoundtrackPlan(slides, summary, library);
    _cachedSoundtrackKey = key;
    _cachedSoundtrackPlan = plan;
    return plan;
  }

  void _syncChapterAudio() {
    final library = context.read<LibraryProvider?>();
    final profile = context.read<ProfileProvider?>();
    final summary = _activeSummary(library, profile);
    final years = widget.summary != null
        ? <int>[widget.summary!.year]
        : (library?.wrappedYears ?? <int>[summary.year]);
    final slides = _slidesFor(summary, years);
    if (slides.isEmpty || _pageIndex >= slides.length) return;
    final kind = slides[_pageIndex];
    final plan = _soundtrackPlanFor(slides, summary, library);
    final track = plan[kind];
    if (track != null) {
      unawaited(_soundtrack.playTrack(track));
    }
    if (_pageIndex + 1 < slides.length) {
      final upcoming = plan[slides[_pageIndex + 1]];
      if (upcoming != null && upcoming.id != track?.id) {
        _soundtrack.preloadChorus(upcoming);
      }
    }
  }

  String _hydrationKeyFor(YearWrappedSummary summary) =>
      '${summary.year}:${summary.plays}:${summary.topArtists.length}';

  Future<void> _hydrateIfNeeded(
    YearWrappedSummary summary,
    LibraryProvider? library,
  ) async {
    if (summary.isEmpty) return;
    final key = _hydrationKeyFor(summary);
    if (_hydratedKey == key) return;
    _hydratedKey = key;

    var updated = summary;
    if (library != null && widget.summary == null) {
      final knownAlbums = <String, String>{};
      void collectAlbums(Iterable<SongModel> songs) {
        for (final s in songs) {
          final clean = AlbumMetadata.cleanTitle(s.album);
          if (clean != null) knownAlbums.putIfAbsent(s.id, () => clean);
        }
      }

      collectAlbums(library.favorites);
      for (final p in library.playlists) {
        collectAlbums(p.songs);
      }
      collectAlbums(library.history);
      final localRepaired = await library.repairSongAlbums(knownAlbums);
      if (!mounted) return;
      if (localRepaired) {
        updated = library.wrappedForYear(summary.year);
      }

      if (widget.resolver == null || widget.songAlbumResolver != null) {
        final missingIds = [
          for (final item in updated.topSongs.take(8))
            if (!AlbumMetadata.isRealTitle(item.song.album) &&
                item.song.id.isNotEmpty)
              item.song.id,
        ];
        if (missingIds.isNotEmpty) {
          final fetched = <String, String>{};
          Future<void> lookupOne(String id) async {
            try {
              final rawAlbum = widget.songAlbumResolver != null
                  ? await widget.songAlbumResolver!(id)
                  : (await YtMusicNextClient.shared
                            .song(id)
                            .timeout(const Duration(seconds: 4)))
                        ?.album;
              final clean = AlbumMetadata.cleanTitle(rawAlbum);
              if (clean != null) fetched[id] = clean;
            } catch (_) {}
          }

          for (var i = 0; i < missingIds.length; i += 4) {
            await Future.wait([
              for (final id in missingIds.skip(i).take(4)) lookupOne(id),
            ]);
          }
          if (!mounted) return;
          if (fetched.isNotEmpty) {
            final repaired = await library.repairSongAlbums(fetched);
            if (!mounted) return;
            if (repaired) {
              updated = library.wrappedForYear(updated.year);
            }
          }
        }
      }
    }

    final librarySongs = library == null
        ? const <SongModel>[]
        : <SongModel>[...library.history, ...library.favorites];
    updated = updated.withFallbackArtistArtwork(librarySongs);

    if (widget.summary == null || widget.resolver != null) {
      final portraits = await _resolver.resolveForNames(
        [for (final a in summary.topArtists) a.name],
        followed: library?.followedArtists ?? const [],
        knownBrowseIds: {
          for (final a in summary.topArtists)
            if (a.browseId != null && a.browseId!.isNotEmpty)
              a.key: a.browseId!,
        },
      );
      if (!mounted) return;
      if (portraits.isNotEmpty) {
        library?.rememberArtistPortraits(portraits);
        updated = updated
            .withArtistPortraits(portraits)
            .withFallbackArtistArtwork(librarySongs);
      }
    }
    if (!identical(updated, summary) && mounted) {
      setState(() => _hydrated = updated);
    }
    unawaited(_loadAmbient(updated));
  }

  Future<void> _loadAmbient(YearWrappedSummary summary) async {
    final imageUrl =
        summary.topArtists.firstOrNull?.displayImageUrl ??
        summary.topSongs.firstOrNull?.song.thumbnailUrl;
    if (imageUrl == null || imageUrl.isEmpty || imageUrl == _paletteFor) {
      return;
    }
    _paletteFor = imageUrl;
    final colors = await DynamicPalette.getGradientColors(
      imageUrl,
      isLight: false,
    );
    if (mounted && _paletteFor == imageUrl && colors.length >= 2) {
      setState(() => _ambient = colors);
    }
  }

  void _onUserInteraction() {
    if (_emphasizeNext && mounted) {
      setState(() => _emphasizeNext = false);
    }
    _edgePulse.stop();
    _restartIdlePrompt();
  }

  void _updateHorizontalNav(int slideIndex, WrappedHorizontalNavState nav) {
    if (!mounted || slideIndex != _pageIndex) return;
    setState(() => _horizontalNav = nav);
  }

  Duration _idleDurationFor(WrappedSlideKind kind) =>
      widget.idlePromptDuration ??
      (kind == WrappedSlideKind.opener
          ? const Duration(seconds: 6)
          : const Duration(seconds: 10));

  void _restartIdlePrompt() {
    final disable = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (!_portalSettled ||
        !widget.autoAdvance ||
        disable ||
        _holding ||
        _pausedByLifecycle) {
      _idleController.stop();
      _edgePulse.stop();
      return;
    }
    final library = context.read<LibraryProvider?>();
    final profile = context.read<ProfileProvider?>();
    final summary = _activeSummary(library, profile);
    final years = widget.summary != null
        ? <int>[widget.summary!.year]
        : (library?.wrappedYears ?? <int>[summary.year]);
    final slides = _slidesFor(summary, years);
    if (slides.isEmpty) {
      _idleController.stop();
      _edgePulse.stop();
      return;
    }
    final kind = slides[_pageIndex.clamp(0, slides.length - 1)];
    final canIdle = _pageIndex < slides.length - 1 || _horizontalNav.hasAny;
    if (!canIdle) {
      _idleController.stop();
      _edgePulse.stop();
      return;
    }
    _idleController.duration = _idleDurationFor(kind);
    _idleController.forward(from: 0);
  }

  void _startSlideTimer() {
    if (_emphasizeNext && mounted) {
      setState(() => _emphasizeNext = false);
    }
    _edgePulse.stop();
    if (!widget.autoAdvance || _holding) {
      _idleController.stop();
      return;
    }
    final disable = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (disable) {
      _storyProgress.value = 1;
      _idleController.stop();
      return;
    }
    final library = context.read<LibraryProvider?>();
    final profile = context.read<ProfileProvider?>();
    final summary = _activeSummary(library, profile);
    final years = widget.summary != null
        ? <int>[widget.summary!.year]
        : (library?.wrappedYears ?? <int>[summary.year]);
    final slides = _slidesFor(summary, years);
    if (slides.isEmpty) {
      _storyProgress.value = 1;
      _idleController.stop();
      return;
    }
    final kind = slides[_pageIndex.clamp(0, slides.length - 1)];
    if (_pageIndex >= slides.length - 1) {
      _storyProgress.value = 1;
      _restartIdlePrompt();
      return;
    }
    // Keep subtle progress fill without ever auto-advancing content slides;
    // instead reveal directional idle cues once idle triggers.
    _storyProgress.forward(from: 0);
    _idleController.duration = _idleDurationFor(kind);
    _idleController.forward(from: 0);
  }

  void _markPortalSettled() {
    if (_startupDispatched) return;
    _detachRouteListeners();
    _startupDispatched = true;
    _portalSettled = true;
    _ensureAuraMotionRunning();
  }

  void _goToPage(int index) {
    _markPortalSettled();
    final library = context.read<LibraryProvider?>();
    final profile = context.read<ProfileProvider?>();
    final summary = _activeSummary(library, profile);
    final years = widget.summary != null
        ? <int>[widget.summary!.year]
        : (library?.wrappedYears ?? <int>[summary.year]);
    final slides = _slidesFor(summary, years);
    if (slides.isEmpty) return;
    final target = index.clamp(0, slides.length - 1);
    setState(() {
      _pageIndex = target;
      _emphasizeNext = false;
      _horizontalNav = const WrappedHorizontalNavState();
      if (slides[target] != WrappedSlideKind.tradingCards) {
        _activeArtistKey = null;
      }
    });
    _pageController.animateToPage(
      target,
      duration: const Duration(milliseconds: 260),
      curve: const Cubic(0.3, 0.7, 0.3, 1.0),
    );
    _startSlideTimer();
    _syncChapterAudio();
  }

  void _jumpToYear(int year) {
    KuroHaptics.tick();
    setState(() {
      _selectedYear = year;
      _hydrated = null;
      _hydratedKey = null;
      _selectedPeakMonth = null;
      _activeArtistKey = null;
      _horizontalNav = const WrappedHorizontalNavState();
      _pageIndex = 0;
    });
    _pageController.jumpToPage(0);
    _startSlideTimer();
    _syncChapterAudio();
  }

  void _openArtistPage(
    WrappedArtist artist,
    YearWrappedSummary summary,
    LibraryProvider? library,
  ) {
    final browseId = artist.browseId;
    if (browseId != null && browseId.isNotEmpty) {
      openArtist(
        context,
        browseId: browseId,
        name: artist.name,
        imageUrl: artist.displayImageUrl,
      );
      return;
    }
    SongModel? match;
    for (final s in summary.topSongs) {
      if (primaryArtistKey(s.song.artist) == artist.key &&
          s.song.id.isNotEmpty) {
        match = s.song;
        break;
      }
    }
    if (match == null && library != null) {
      for (final s in [...library.history, ...library.favorites]) {
        if (primaryArtistKey(s.artist) == artist.key && s.id.isNotEmpty) {
          match = s;
          break;
        }
      }
    }
    if (match != null) {
      openArtistForSong(context, match);
      return;
    }
    LiquidGlassToast.show(
      context,
      message: artist.name,
      subtitle: 'Artist page unavailable offline',
    );
  }

  Future<void> _savePlaylist(
    YearWrappedSummary summary,
    LibraryProvider? library,
  ) async {
    if (library == null || summary.topSongs.isEmpty) return;
    final result = await library.saveWrappedPlaylist(
      year: summary.year,
      isRolling: summary.isRolling,
      songs: [for (final s in summary.topSongs) s.song],
    );
    if (!mounted) return;
    LiquidGlassToast.show(
      context,
      message: result.created ? 'Saved to Your Library' : 'Already in Library',
      subtitle: summary.isRolling
          ? 'Your Top Songs'
          : 'Your Top Songs ${summary.year}',
    );
  }

  void _playQueueInKuro(SongModel song, YearWrappedSummary summary) {
    _pausedMainPlayer = false;
    unawaited(_soundtrack.stop());
    final player = context.read<PlayerProvider?>();
    if (player == null) return;
    unawaited(
      player.playSong(
        song,
        newQueue: [for (final s in summary.topSongs) s.song],
        label: '${summary.year} Wrapped',
      ),
    );
  }

  bool _isShareableChapter(WrappedSlideKind kind) => switch (kind) {
    WrappedSlideKind.firstSong ||
    WrappedSlideKind.minutes ||
    WrappedSlideKind.rhythm ||
    WrappedSlideKind.phases ||
    WrappedSlideKind.topSongs ||
    WrappedSlideKind.soundDna ||
    WrappedSlideKind.tradingCards => true,
    _ => false,
  };

  String _shareTextForChapter(
    WrappedSlideKind kind,
    YearWrappedSummary summary,
  ) {
    final prefix = summary.isRolling
        ? 'My Year in KURO'
        : 'My ${summary.year} KURO Wrapped';
    return switch (kind) {
      WrappedSlideKind.firstSong => '$prefix — First Listen',
      WrappedSlideKind.minutes => '$prefix — Listening Time',
      WrappedSlideKind.rhythm => '$prefix — Day in Sound',
      WrappedSlideKind.phases => '$prefix — How My Year Moved',
      WrappedSlideKind.topSongs => '$prefix — Top Songs',
      WrappedSlideKind.soundDna => '$prefix — Sound DNA',
      WrappedSlideKind.tradingCards => '$prefix — Top Artists',
      _ => prefix,
    };
  }

  Future<void> _shareActiveSlide(
    WrappedSlideKind kind,
    YearWrappedSummary summary,
  ) async {
    if (_sharing) return;
    KuroHaptics.tick();
    _storyProgress.stop();
    setState(() {
      _sharing = true;
      _capturingSlide = true;
    });
    var ok = false;
    try {
      await WidgetsBinding.instance.endOfFrame;
      if (!mounted) return;
      ok = await shareWrappedPoster(
        _slideShareKey,
        year: summary.year,
        isRolling: summary.isRolling,
        fileTag: kind.name,
        shareText: _shareTextForChapter(kind, summary),
      );
    } finally {
      if (mounted) {
        setState(() {
          _capturingSlide = false;
          _sharing = false;
        });
        _startSlideTimer();
      }
    }
    if (!mounted) return;
    if (!ok) {
      LiquidGlassToast.show(
        context,
        message: 'Could not share slide',
        subtitle: 'Please try again',
      );
    }
  }

  Future<void> _shareCard(YearWrappedSummary summary) async {
    setState(() => _sharing = true);
    final ok = await shareWrappedPoster(
      _posterKey,
      year: summary.year,
      isRolling: summary.isRolling,
    );
    if (!mounted) return;
    setState(() => _sharing = false);
    if (!ok) {
      LiquidGlassToast.show(
        context,
        message: 'Could not share poster',
        subtitle: 'Please try again',
      );
    }
  }

  Future<void> _openBreakdown(YearWrappedSummary summary) async {
    _storyProgress.stop();
    await Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => RecapScreen(wrapped: summary)),
    );
    if (mounted) _startSlideTimer();
  }

  @override
  Widget build(BuildContext context) {
    final library = context.watch<LibraryProvider?>();
    final profile = context.watch<ProfileProvider?>();
    final summary = _activeSummary(library, profile);
    if (_portalSettled &&
        !summary.isEmpty &&
        _hydratedKey != _hydrationKeyFor(summary)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_hydrateIfNeeded(summary, library));
      });
    }

    final dark = _alwaysDark(context);
    final years = widget.summary != null
        ? <int>[widget.summary!.year]
        : (library?.wrappedYears ?? <int>[summary.year]);
    final slides = _slidesFor(summary, years);
    final soundtrackPlan = summary.isEmpty
        ? const <WrappedSlideKind, SongModel?>{}
        : _soundtrackPlanFor(slides, summary, library);
    final currentKind = slides.isEmpty
        ? WrappedSlideKind.opener
        : slides[_pageIndex.clamp(0, slides.length - 1)];
    final basePalette = paletteForWrappedChapter(currentKind);
    final chapterPalette = basePalette.tintedWith(
      _ambient.first,
      basePalette.accent,
    );
    final accent = chapterPalette.accent;

    return Theme(
      data: dark,
      child: Scaffold(
        backgroundColor: const Color(0xFF08080D),
        body: summary.isEmpty
            ? Stack(
                fit: StackFit.expand,
                children: [
                  WrappedShaderStage(
                    palette: chapterPalette,
                    phaseIndex: _pageIndex,
                    motion: _auraMotion,
                  ),
                  SafeArea(
                    child: _WrappedEmptyState(
                      onClose: () => Navigator.of(context).pop(),
                    ),
                  ),
                ],
              )
            : Listener(
                behavior: HitTestBehavior.translucent,
                onPointerDown: (_) => _onUserInteraction(),
                child: GestureDetector(
                  excludeFromSemantics: true,
                  behavior: HitTestBehavior.translucent,
                  onLongPressStart: (_) {
                    _holding = true;
                    _storyProgress.stop();
                    _idleController.stop();
                  },
                  onLongPressEnd: (_) {
                    _holding = false;
                    if (widget.autoAdvance && _pageIndex < slides.length - 1) {
                      _startSlideTimer();
                    }
                  },
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      RepaintBoundary(
                        key: _slideShareKey,
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            WrappedShaderStage(
                              palette: chapterPalette,
                              phaseIndex: _pageIndex,
                              motion: _auraMotion,
                            ),
                            SafeArea(
                              child: Padding(
                                padding: const EdgeInsets.only(top: 56),
                                child: PageView.builder(
                                  controller: _pageController,
                                  scrollDirection: Axis.vertical,
                                  itemCount: slides.length,
                                  onPageChanged: (idx) {
                                    KuroHaptics.tick();
                                    _markPortalSettled();
                                    setState(() {
                                      _pageIndex = idx;
                                      _emphasizeNext = false;
                                      _horizontalNav =
                                          const WrappedHorizontalNavState();
                                      if (slides[idx] !=
                                          WrappedSlideKind.tradingCards) {
                                        _activeArtistKey = null;
                                      }
                                    });
                                    _startSlideTimer();
                                    _syncChapterAudio();
                                  },
                                  itemBuilder: (context, i) => _buildChapter(
                                    slides[i],
                                    i,
                                    summary,
                                    years,
                                    accent,
                                    library,
                                    soundtrackPlan: soundtrackPlan,
                                  ),
                                ),
                              ),
                            ),
                            if (_capturingSlide)
                              Positioned(
                                left: 0,
                                right: 0,
                                bottom: 22,
                                child: IgnorePointer(
                                  child: SafeArea(
                                    top: false,
                                    child: Column(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        KuroLogo(
                                          height: 15,
                                          color: Colors.white.withValues(
                                            alpha: 0.92,
                                          ),
                                          dotColor: accent,
                                        ),
                                        const SizedBox(height: 5),
                                        Text(
                                          summary.isRolling
                                              ? 'MY YEAR IN SOUND'
                                              : '${summary.year} WRAPPED',
                                          style: TextStyle(
                                            color: Colors.white.withValues(
                                              alpha: 0.66,
                                            ),
                                            fontSize: 10,
                                            fontWeight: FontWeight.w800,
                                            letterSpacing: 1.8,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                      SafeArea(
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            // Left/right idle chevrons when the active slide
                            // has horizontally adjacent sub-pages.
                            if (_horizontalNav.hasAny)
                              _HorizontalIdleChevrons(
                                nav: _horizontalNav,
                                visible: _emphasizeNext,
                                pulse: _edgePulse,
                                accent: accent,
                                onInteracted: _onUserInteraction,
                              ),

                            // Top HUD: KURO logo, track pill, Share (contextual),
                            // Mute button, Exit button
                            Positioned(
                              top: 6,
                              left: 12,
                              right: 12,
                              child: _StoryTopBar(
                                summary: summary,
                                soundtrack: _soundtrack,
                                accent: accent,
                                animateBars: widget.autoAdvance,
                                onShare: _isShareableChapter(currentKind)
                                    ? () => unawaited(
                                        _shareActiveSlide(
                                          currentKind,
                                          summary,
                                        ),
                                      )
                                    : null,
                                onClose: () => Navigator.of(context).pop(),
                              ),
                            ),

                            // Bottom HUD: Downward-arrow Next cue + minimalist
                            // single loading progress bar along the bottom edge.
                            Positioned(
                              left: 16,
                              right: 16,
                              bottom: 12,
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Row(
                                    crossAxisAlignment: CrossAxisAlignment.end,
                                    children: [
                                      if (_pageIndex + 1 < slides.length)
                                        _NextDownArrowCue(
                                          accent: accent,
                                          emphasized: _emphasizeNext,
                                          pulse: _edgePulse,
                                          onTap: () {
                                            KuroHaptics.tick();
                                            _goToPage(_pageIndex + 1);
                                          },
                                        ),
                                      const Spacer(),
                                      if (years.length > 1 &&
                                          currentKind !=
                                              WrappedSlideKind.timeMachine)
                                        _YearChipMenu(
                                          years: years,
                                          selected: summary.year,
                                          accent: accent,
                                          onSelect: _jumpToYear,
                                        ),
                                    ],
                                  ),
                                  const SizedBox(height: 10),
                                  _MinimalStoryProgressBar(
                                    pageIndex: _pageIndex,
                                    slideCount: slides.length,
                                  ),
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

  Widget _buildChapter(
    WrappedSlideKind kind,
    int index,
    YearWrappedSummary summary,
    List<int> years,
    Color accent,
    LibraryProvider? library, {
    Map<WrappedSlideKind, SongModel?> soundtrackPlan = const {},
  }) {
    final instant = !widget.autoAdvance;
    return switch (kind) {
      WrappedSlideKind.opener => WrappedOpenerChapter(
        summary: summary,
        accent: accent,
        instantReveal: instant,
        showIdlePrompt: _pageIndex == index && _emphasizeNext,
        entranceDelay: widget.entranceDelay,
      ),
      WrappedSlideKind.firstSong => WrappedFirstSongChapter(
        firstSong: summary.firstSong!,
        year: summary.year,
        accent: accent,
        instantReveal: instant,
        onPlaySong: (s) => unawaited(_soundtrack.playTrack(s, forceRestart: true)),
      ),
      WrappedSlideKind.minutes => WrappedMinutesChapter(
        summary: summary,
        accent: accent,
        instantReveal: instant,
      ),
      WrappedSlideKind.rhythm => WrappedRhythmChapter(
        summary: summary,
        accent: accent,
        instantReveal: instant,
      ),
      WrappedSlideKind.peakTimeline => WrappedPeakTimelineChapter(
        summary: summary,
        accent: accent,
        instantReveal: instant,
        initialMonth: _selectedPeakMonth,
        onSelectedMonthChanged: (mo) {
          setState(() => _selectedPeakMonth = mo);
        },
        onPreviewSong: (s) =>
            unawaited(_soundtrack.playTrack(s, forceRestart: true)),
      ),
      WrappedSlideKind.phases => ValueListenableBuilder<SongModel?>(
        valueListenable: _soundtrack.currentTrack,
        builder: (context, playingSong, _) => WrappedPhasesChapter(
          summary: summary,
          accent: accent,
          instantReveal: instant,
          playingSongId: playingSong?.id,
          onPreviewSong: (s) =>
              unawaited(_soundtrack.playTrack(s, forceRestart: true)),
        ),
      ),
      WrappedSlideKind.topSongs => ValueListenableBuilder<SongModel?>(
        valueListenable: _soundtrack.currentTrack,
        builder: (context, playingSong, _) => WrappedTopSongsChapter(
          summary: summary,
          accent: accent,
          instantReveal: instant,
          playingSongId: playingSong?.id,
          onPreviewSong: (s) => unawaited(_soundtrack.playTrack(s)),
          onPlayAll: () =>
              _playQueueInKuro(summary.topSongs.first.song, summary),
          onSavePlaylist: () => _savePlaylist(summary, library),
          onHorizontalNavChanged: (nav) => _updateHorizontalNav(index, nav),
        ),
      ),
      WrappedSlideKind.albums => WrappedAlbumsChapter(
        summary: summary,
        accent: accent,
        instantReveal: instant,
        fallbackSongs: library == null
            ? const []
            : [...library.history, ...library.favorites],
        onPreviewSong: (s) =>
            unawaited(_soundtrack.playTrack(s, forceRestart: true)),
        onHorizontalNavChanged: (nav) => _updateHorizontalNav(index, nav),
      ),
      WrappedSlideKind.topGenres => WrappedTopGenresChapter(
        summary: summary,
        accent: accent,
        instantReveal: instant,
        onPreviewSong: (s) =>
            unawaited(_soundtrack.playTrack(s, forceRestart: true)),
      ),
      WrappedSlideKind.favoritePlaylist => ValueListenableBuilder<SongModel?>(
        valueListenable: _soundtrack.currentTrack,
        builder: (context, playingSong, _) => WrappedFavoritePlaylistChapter(
          summary: summary,
          accent: accent,
          instantReveal: instant,
          playingSongId: playingSong?.id,
          onPreviewSong: (s) =>
              unawaited(_soundtrack.playTrack(s, forceRestart: true)),
        ),
      ),
      WrappedSlideKind.soundDna => WrappedSoundDnaChapter(
        summary: summary,
        accent: accent,
        instantReveal: instant,
      ),
      WrappedSlideKind.tradingCards => WrappedTradingCardsChapter(
        artists: summary.topArtists,
        year: summary.year,
        accent: accent,
        instantReveal: instant,
        onActiveArtistChanged: (artist) {
          _activeArtistKey = artist.key;
          final song = _bestTrackForArtist(artist, summary, library);
          if (song != null) {
            unawaited(_soundtrack.playTrack(song));
          }
        },
        onTapArtist: (a) => _openArtistPage(a, summary, library),
        onHorizontalNavChanged: (nav) => _updateHorizontalNav(index, nav),
      ),
      WrappedSlideKind.timeMachine => WrappedTimeMachineChapter(
        summary: summary,
        years: years,
        summaryForYear: (y) =>
            library?.wrappedForYear(y) ?? summary,
        accent: accent,
        instantReveal: instant,
        onJumpYear: _jumpToYear,
      ),
      WrappedSlideKind.finale => WrappedFinaleChapter(
        summary: summary,
        posterKey: _posterKey,
        ambientTop: _ambient.first,
        ambientBottom: _ambient.last,
        accent: accent,
        instantReveal: instant,
        sharing: _sharing,
        onShare: () => unawaited(_shareCard(summary)),
        onOpenBreakdown: () => unawaited(_openBreakdown(summary)),
        onReplay: () => _goToPage(0),
        savedPlaylist: _finaleSavedPlaylist,
        onSavePlaylist: library == null
            ? null
            : () async {
                await _savePlaylist(summary, library);
                if (mounted) {
                  setState(() => _finaleSavedPlaylist = true);
                }
              },
        onHorizontalNavChanged: (nav) => _updateHorizontalNav(index, nav),
      ),
    };
  }
}

class _StoryTopBar extends StatelessWidget {
  const _StoryTopBar({
    required this.summary,
    required this.soundtrack,
    required this.accent,
    required this.animateBars,
    required this.onClose,
    this.onShare,
  });

  final YearWrappedSummary summary;
  final WrappedSoundtrackController soundtrack;
  final Color accent;
  final bool animateBars;
  final VoidCallback onClose;
  final VoidCallback? onShare;

  @override
  Widget build(BuildContext context) {
    return MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1.12,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6),
        child: Row(
          children: [
            Semantics(
              label: 'KURO',
              child: KuroLogo(
                height: 12.5,
                color: Colors.white,
                dotColor: accent,
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: ValueListenableBuilder<SongModel?>(
                valueListenable: soundtrack.currentTrack,
                builder: (context, track, _) {
                  if (track == null) return const SizedBox.shrink();
                  return ValueListenableBuilder<bool>(
                    valueListenable: soundtrack.playing,
                    builder: (context, isPlaying, _) => Align(
                      alignment: Alignment.centerLeft,
                      child: Semantics(
                        button: true,
                        label: isPlaying
                            ? 'Pause soundtrack'
                            : 'Play soundtrack',
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: () {
                            KuroHaptics.tick();
                            unawaited(soundtrack.togglePlayPause());
                          },
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 10),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                WrappedEqualizerBars(
                                  active: isPlaying,
                                  animate: animateBars,
                                  color: accent,
                                  size: 11,
                                ),
                                const SizedBox(width: 6),
                                Flexible(
                                  child: Text(
                                    track.title,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: Colors.white.withOpacity(0.92),
                                      fontSize: 11,
                                      fontWeight: FontWeight.w700,
                                      shadows:
                                          WrappedChapterPalette.headerShadows,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
            const SizedBox(width: 4),
            if (onShare != null) ...[
              _HudTextControl(
                key: const ValueKey('wrapped_hud_share'),
                label: 'SHARE',
                semanticLabel: 'Share this slide',
                color: Colors.white,
                onTap: onShare!,
              ),
              const SizedBox(width: 2),
            ],
            ValueListenableBuilder<bool>(
              valueListenable: soundtrack.muted,
              builder: (context, muted, _) => _HudTextControl(
                label: muted ? 'MUTED' : 'AUDIO',
                semanticLabel:
                    muted ? 'Unmute Wrapped audio' : 'Mute Wrapped audio',
                color: muted ? Colors.white54 : accent,
                onTap: () {
                  KuroHaptics.tick();
                  unawaited(soundtrack.toggleMute());
                },
              ),
            ),
            const SizedBox(width: 2),
            _HudTextControl(
              label: 'EXIT',
              semanticLabel: 'Close Wrapped',
              color: Colors.white,
              onTap: onClose,
            ),
          ],
        ),
      ),
    );
  }
}

class _HudTextControl extends StatelessWidget {
  const _HudTextControl({
    super.key,
    required this.label,
    required this.semanticLabel,
    required this.color,
    required this.onTap,
  });

  final String label;
  final String semanticLabel;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: semanticLabel,
      excludeSemantics: true,
      child: BouncingWidget(
        onTap: onTap,
        scaleFactor: 0.94,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minWidth: 44, minHeight: 48),
          child: Center(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Text(
                label,
                maxLines: 1,
                style: TextStyle(
                  color: color,
                  fontSize: 10,
                  fontWeight: FontWeight.w900,
                  letterSpacing: 0.7,
                  shadows: WrappedChapterPalette.headerShadows,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _WrappedCardExpansionTransition extends StatelessWidget {
  const _WrappedCardExpansionTransition({
    required this.animation,
    required this.sourceRect,
    required this.sourceRadius,
    required this.child,
  });

  final Animation<double> animation;
  final Rect? sourceRect;
  final double sourceRadius;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: animation,
      builder: (context, inner) {
        final rawT = animation.value.clamp(0.0, 1.0);
        if (rawT >= 0.999) {
          return inner!;
        }
        return LayoutBuilder(
          builder: (context, constraints) {
            final size = constraints.biggest;
            if (size.isEmpty) return inner!;
            final fullRect = Offset.zero & size;
            final startRect =
                sourceRect ??
                Rect.fromCenter(
                  center: fullRect.center,
                  width: (size.width * 0.86).clamp(180.0, size.width),
                  height: 176.0.clamp(120.0, size.height * 0.5),
                );
            final isReverse = animation.status == AnimationStatus.reverse;

            late final Rect currentRect;
            late final double radius;
            late final double scrimOpacity;
            late final double contentOpacity;
            late final double contentScale;
            late final double rimAlpha;

            if (isReverse) {
              final t = Curves.easeInOutCubic.transform(rawT);
              currentRect = Rect.lerp(startRect, fullRect, t)!;
              radius = ui.lerpDouble(sourceRadius, 0.0, t)!;
              scrimOpacity = Curves.easeOut.transform(rawT) * 0.65;
              contentOpacity = Curves.easeInCubic.transform(
                ((rawT - 0.25) / 0.75).clamp(0.0, 1.0),
              );
              contentScale = ui.lerpDouble(0.95, 1.0, t)!;
              rimAlpha = math.sin(t * math.pi).clamp(0.0, 1.0) * 0.12;
            } else {
              final expandT = KuroMotion.pushCurve.transform(rawT);
              currentRect = Rect.lerp(startRect, fullRect, expandT)!;
              radius = ui.lerpDouble(sourceRadius, 0.0, expandT)!;
              scrimOpacity =
                  Curves.easeOut.transform((rawT / 0.55).clamp(0.0, 1.0)) *
                  0.72;
              final revealLinear = ((rawT - 0.16) / 0.66).clamp(0.0, 1.0);
              contentOpacity = Curves.easeOutCubic.transform(revealLinear);
              contentScale = ui.lerpDouble(0.96, 1.0, contentOpacity)!;
              rimAlpha = (1.0 - expandT) * 0.14;
            }

            return Stack(
              fit: StackFit.expand,
              children: [
                if (scrimOpacity > 0.005)
                  IgnorePointer(
                    child: ColoredBox(
                      color: const Color(
                        0xFF050507,
                      ).withValues(alpha: scrimOpacity),
                    ),
                  ),
                Positioned.fromRect(
                  rect: currentRect,
                  child: DecoratedBox(
                    key: const ValueKey('wrapped_card_expansion'),
                    decoration: BoxDecoration(
                      color: const Color(0xFF0B0A0C),
                      borderRadius: BorderRadius.circular(radius),
                      border: rimAlpha > 0.005 && radius > 0.5
                          ? Border.all(
                              color: Colors.white.withValues(alpha: rimAlpha),
                              width: 0.85,
                            )
                          : null,
                    ),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(radius),
                      child: Opacity(
                        opacity: contentOpacity,
                        child: OverflowBox(
                          minWidth: size.width,
                          maxWidth: size.width,
                          minHeight: size.height,
                          maxHeight: size.height,
                          alignment: Alignment.center,
                          child: Transform.scale(
                            scale: contentScale,
                            alignment: Alignment.center,
                            child: inner,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            );
          },
        );
      },
      child: child,
    );
  }
}

class _NextDownArrowCue extends StatelessWidget {
  const _NextDownArrowCue({
    required this.accent,
    required this.emphasized,
    required this.pulse,
    required this.onTap,
  });

  final Color accent;
  final bool emphasized;
  final Animation<double> pulse;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final baseOpacity = emphasized ? 1.0 : 0.72;
    return Semantics(
      button: true,
      label: 'Next',
      child: BouncingWidget(
        key: const ValueKey('wrapped_next_chapter'),
        onTap: onTap,
        scaleFactor: 0.94,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
          child: AnimatedOpacity(
            key: ValueKey(
              emphasized ? 'wrapped_next_emphasized' : 'wrapped_next_idle',
            ),
            duration: const Duration(milliseconds: 300),
            curve: Curves.easeOutCubic,
            opacity: baseOpacity,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Text(
                  'Next',
                  style: TextStyle(
                    color: emphasized ? accent : Colors.white60,
                    fontSize: 10.5,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.2,
                  ),
                ),
                const SizedBox(height: 4),
                AnimatedBuilder(
                  animation: pulse,
                  builder: (context, child) {
                    final nudge = emphasized ? pulse.value * 3.5 : 0.0;
                    return Transform.translate(
                      offset: Offset(0, nudge),
                      child: child,
                    );
                  },
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 320),
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: emphasized
                          ? accent.withOpacity(0.92)
                          : Colors.black.withOpacity(0.45),
                      border: Border.all(
                        color: emphasized
                            ? Colors.white.withOpacity(0.55)
                            : Colors.white.withOpacity(0.16),
                        width: 1.0,
                      ),
                      boxShadow: emphasized
                          ? [
                              BoxShadow(
                                color: accent.withOpacity(0.45),
                                blurRadius: 16,
                                spreadRadius: 1,
                              ),
                            ]
                          : null,
                    ),
                    child: CustomPaint(
                      painter: WrappedGestureArrowPainter(
                        direction: AxisDirection.down,
                        color: emphasized
                            ? WrappedChapterPalette.contrastingInkOn(accent)
                            : Colors.white.withOpacity(0.84),
                        strokeWidth: 2.0,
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
}

class _HorizontalIdleChevrons extends StatelessWidget {
  const _HorizontalIdleChevrons({
    required this.nav,
    required this.visible,
    required this.pulse,
    required this.accent,
    required this.onInteracted,
  });

  final WrappedHorizontalNavState nav;
  final bool visible;
  final Animation<double> pulse;
  final Color accent;
  final VoidCallback onInteracted;

  Widget _edgeButton(AxisDirection dir, VoidCallback? onTap) => Positioned(
    top: 0,
    bottom: 64,
    left: dir == AxisDirection.left ? 10 : null,
    right: dir == AxisDirection.right ? 10 : null,
    child: Center(
      child: Semantics(
        button: true,
        label: dir == AxisDirection.left ? 'Previous card' : 'Next card',
        child: IgnorePointer(
          ignoring: !visible,
          child: AnimatedOpacity(
            duration: const Duration(milliseconds: 300),
            opacity: visible ? 1.0 : 0.0,
            child: GestureDetector(
              onTap: () {
                onInteracted();
                onTap?.call();
              },
              child: ConstrainedBox(
                constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                child: Center(
                  child: AnimatedBuilder(
                    animation: pulse,
                    builder: (context, child) {
                      final dx = visible
                          ? (dir == AxisDirection.left
                                ? -pulse.value * 3.0
                                : pulse.value * 3.0)
                          : 0.0;
                      return Transform.translate(
                        offset: Offset(dx, 0),
                        child: child,
                      );
                    },
                    child: Container(
                      key: ValueKey(
                        dir == AxisDirection.left
                            ? 'wrapped_idle_chevron_left'
                            : 'wrapped_idle_chevron_right',
                      ),
                      width: 36,
                      height: 36,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: Colors.black.withOpacity(0.56),
                        border: Border.all(
                          color: accent.withOpacity(0.65),
                          width: 1.0,
                        ),
                      ),
                      child: CustomPaint(
                        painter: WrappedGestureArrowPainter(
                          direction: dir,
                          color: Colors.white,
                          strokeWidth: 2.0,
                          withStem: false,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        if (nav.hasPrev) _edgeButton(AxisDirection.left, nav.onPrev),
        if (nav.hasNext) _edgeButton(AxisDirection.right, nav.onNext),
      ],
    );
  }
}

class _MinimalStoryProgressBar extends StatelessWidget {
  const _MinimalStoryProgressBar({
    required this.pageIndex,
    required this.slideCount,
  });

  final int pageIndex;
  final int slideCount;

  @override
  Widget build(BuildContext context) {
    final total = slideCount > 0 ? slideCount : 1;
    final fill = ((pageIndex + 1) / total).clamp(0.06, 1.0);

    return ClipRRect(
      key: const ValueKey('wrapped_minimal_progress_bar'),
      borderRadius: BorderRadius.circular(2),
      child: SizedBox(
        height: 3,
        child: Stack(
          fit: StackFit.expand,
          children: [
            ColoredBox(color: Colors.white.withOpacity(0.18)),
            AnimatedFractionallySizedBox(
              duration: const Duration(milliseconds: 280),
              curve: Curves.easeOutCubic,
              alignment: Alignment.centerLeft,
              widthFactor: fill,
              child: const ColoredBox(color: Colors.white),
            ),
          ],
        ),
      ),
    );
  }
}

class _YearChipMenu extends StatelessWidget {
  const _YearChipMenu({
    required this.years,
    required this.selected,
    required this.accent,
    required this.onSelect,
  });

  final List<int> years;
  final int selected;
  final Color accent;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) {
    return PopupMenuButton<int>(
      color: const Color(0xFF17181F),
      onSelected: onSelect,
      itemBuilder: (context) => [
        for (final y in years)
          PopupMenuItem<int>(
            value: y,
            child: Text(
              '$y',
              style: TextStyle(
                color: y == selected ? accent : Colors.white,
                fontWeight: y == selected ? FontWeight.w800 : FontWeight.w600,
              ),
            ),
          ),
      ],
      child: ConstrainedBox(
        constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
        child: Center(
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
            decoration: BoxDecoration(
              color: Colors.black.withOpacity(0.45),
              borderRadius: BorderRadius.circular(999),
            ),
            child: Text(
              '$selected',
              style: TextStyle(
                color: accent,
                fontSize: 12,
                fontWeight: FontWeight.w900,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _WrappedEmptyState extends StatelessWidget {
  const _WrappedEmptyState({required this.onClose});

  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 12, 12, 0),
          child: Row(
            children: [
              const KuroLogo(height: 12.5, color: Colors.white),
              const Spacer(),
              _HudTextControl(
                label: 'EXIT',
                semanticLabel: 'Close',
                color: Colors.white,
                onTap: onClose,
              ),
            ],
          ),
        ),
        const Expanded(
          child: Center(
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: 32),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    '00',
                    style: TextStyle(
                      color: Color(0xFF6AF688),
                      fontSize: 54,
                      height: 0.9,
                      fontWeight: FontWeight.w900,
                      letterSpacing: -2.4,
                    ),
                  ),
                  SizedBox(height: 14),
                  Text(
                    'Your Wrapped is warming up',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 20,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  SizedBox(height: 8),
                  Text(
                    'Listen for a few days and your top artists, songs, and year story will show here.',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: Colors.white60,
                      fontSize: 14.5,
                      height: 1.4,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}
