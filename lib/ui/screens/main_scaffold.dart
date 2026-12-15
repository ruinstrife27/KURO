import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../../providers/connectivity_provider.dart';
import '../../providers/library_provider.dart';
import '../../providers/player_provider.dart';
import '../../services/apk_updater.dart';
import '../../services/download_notification_service.dart';
import '../../services/download_queue.dart';
import '../../services/offline_playlist_sync.dart';
import '../../services/storage_service.dart';
import '../../services/update_watch.dart';
import '../../services/whats_new.dart';
import '../../services/wrapped_notification_service.dart';
import '../profile/wrapped_stage.dart';
import '../profile/wrapped_story_screen.dart';
import '../settings/update_sheet.dart';
import '../settings/whats_new_sheet.dart';
import '../player/download_all.dart';
import '../../theme/app_theme.dart';
import '../../theme/kuro_colors.dart';
import '../../theme/kuro_motion.dart';
import '../../services/frame_jank_logger.dart';
import '../../services/incoming_links.dart';
import '../../services/music_link.dart';
import '../links/open_music_link.dart';
import '../nav/dock_fold_rules.dart';
import '../nav/kuro_dock.dart';
import '../widgets/liquid_glass_toast.dart';
import '../widgets/playback_feedback.dart';
import 'home_screen.dart';
import 'search_screen.dart';
import 'library_screen.dart';
import 'settings_screen.dart';

/// The app's frame: four tabs and the dock. Tabs are built the first time they
/// are opened and then kept, so switching never reloads one or loses its scroll
/// position. The dock folds as the listener scrolls down (see [DockFoldRules]).
class MainScaffold extends StatefulWidget {
  const MainScaffold({super.key});

  @override
  State<MainScaffold> createState() => _MainScaffoldState();
}

class _MainScaffoldState extends State<MainScaffold>
    with TickerProviderStateMixin, WidgetsBindingObserver {
  int _currentIndex = 0;
  static const _tabNames = ['Home', 'Search', 'Library', 'Settings'];
  final List<int> _tabHistory = [0];
  DateTime? _lastBackPressTime;

  final DockFoldRules _rules = DockFoldRules();

  /// 0 = dock open, 1 = folded.
  late final AnimationController _fold = AnimationController(
    vsync: this,
    duration: KuroMotion.fold,
    reverseDuration: KuroMotion.unfold,
  );

  /// A short fade when a tab is shown, so switching is not a hard cut.
  late final AnimationController _tabFade = AnimationController(
    vsync: this,
    duration: KuroMotion.base,
    value: 1,
  );

  /// Tabs opened so far; the rest are not built until first visited.
  final Set<int> _visited = {0};

  late final List<Widget Function()> _builders = [
    () => const HomeScreen(),
    () => const SearchScreen(),
    () => const LibraryScreen(),
    () => const SettingsScreen(),
  ];
  final Map<int, Widget> _built = {};

  Widget _tab(int index) {
    if (!_visited.contains(index)) return const SizedBox.shrink();
    return _built.putIfAbsent(index, () => _builders[index]());
  }

  StreamSubscription<DownloadSummary>? _downloadsDone;
  StreamSubscription<int>? _removedForLimit;
  LibraryProvider? _observedLibrary;
  bool _checkedWrappedNotification = false;
  bool _showingUpdateSheet = false;
  late final WrappedNotificationCoordinator _wrappedCoordinator =
      WrappedNotificationCoordinator();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    DownloadNotificationService.instance.onOpenWrappedRequested =
        _openWrappedYear;
    // The app was started by a tap on the download or Wrapped notification.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final wrappedYear =
          DownloadNotificationService.instance.takeLaunchedWrappedYear();
      if (mounted && wrappedYear != null) {
        _openWrappedYear(wrappedYear);
      } else if (mounted &&
          DownloadNotificationService.instance.takeLaunchedFromNotification()) {
        openDownloads(context);
      }
      // Links tapped or shared to KURO open from here on, the one that
      // started the app first.
      if (mounted) unawaited(IncomingLinks.instance.attach(_openLink));
      // A build just installed says what it brought, once.
      if (mounted) unawaited(_showWhatsNew());
      if (mounted) _attachWrappedNotificationCheck();
      if (mounted) unawaited(WrappedShaderStage.warmUp());
      if (mounted) unawaited(StorageService().warmLocalCacheIndex());
    });
    // Says in the app how a run of downloads ended; the notification does it
    // outside the app.
    _downloadsDone = DownloadQueue.shared.finished.listen((summary) {
      if (!mounted) return;
      if (WidgetsBinding.instance.lifecycleState !=
          AppLifecycleState.resumed) {
        return;
      }
      showDownloadSummaryToast(context, summary);
    });
    // KURO is side-loaded, so a newer build is looked for here: a few seconds
    // in, once an app run, and never while offline.
    final connectivity = context.read<ConnectivityProvider?>();
    UpdateWatch.shared.found.addListener(_updateFound);
    unawaited(_maybeStartUpdateWatch(connectivity));
    OfflinePlaylistSync.lowSpace.addListener(_lowSpaceChanged);
    _removedForLimit = OfflinePlaylistSync.shared?.removedForLimit.listen((n) {
      if (!mounted ||
          WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) {
        return;
      }
      LiquidGlassToast.show(
        context,
        message: n == 1
            ? 'Removed 1 least played download'
            : 'Removed $n least played downloads',
        subtitle: 'Your storage limit was reached',
        icon: Icons.delete_sweep_rounded,
      );
    });
  }

  Future<void> _maybeStartUpdateWatch(
    ConnectivityProvider? connectivity,
  ) async {
    if (!await StorageService().getAutoUpdateCheck()) return;
    if (!mounted) return;
    UpdateWatch.shared.start(
      current: kuroVersion,
      isOffline: () => connectivity?.isOffline ?? false,
    );
  }

  Future<void> _maybeResumeUpdateWatch(
    ConnectivityProvider? connectivity,
  ) async {
    if (!await StorageService().getAutoUpdateCheck()) return;
    if (!mounted) return;
    await UpdateWatch.shared.checkIfDue(
      current: kuroVersion,
      isOffline: () => connectivity?.isOffline ?? false,
    );
  }

  void _openWrappedYear(int year) {
    if (!mounted) return;
    Navigator.of(context).push(
      WrappedStoryScreen.route(initialYear: year),
    );
  }

  void _attachWrappedNotificationCheck() {
    final library = context.read<LibraryProvider?>();
    if (library == null) return;
    if (!library.isLoading) {
      _checkedWrappedNotification = true;
      unawaited(_wrappedCoordinator.maybeNotify(library));
      return;
    }
    _observedLibrary = library;
    library.addListener(_onLibraryReadyForWrapped);
  }

  void _onLibraryReadyForWrapped() {
    final lib = _observedLibrary;
    if (lib == null || lib.isLoading || _checkedWrappedNotification) return;
    _checkedWrappedNotification = true;
    lib.removeListener(_onLibraryReadyForWrapped);
    _observedLibrary = null;
    unawaited(_wrappedCoordinator.maybeNotify(lib));
  }

  /// A link the phone handed the app; null when the shared text held none.
  void _openLink(MusicLink? link) {
    if (!mounted) return;
    if (link == null) {
      showNotAMusicLink(context);
      return;
    }
    unawaited(openMusicLink(context, link));
  }

  /// The release the listener went to fetch (or sideloaded directly) is now
  /// the build that runs: show its own words about what changed, this once.
  Future<void> _showWhatsNew() async {
    unawaited(ApkUpdater.shared.cleanStaleApks(currentVersion: kuroVersion));
    final offline = context.read<ConnectivityProvider?>()?.isOffline ?? false;
    final notes = await WhatsNew().takeFull(
      current: kuroVersion,
      allowRemoteFallback: !offline,
    );
    if (notes == null || !mounted) return;
    await showWhatsNewSheet(context, version: kuroVersion, notes: notes);
  }

  /// A newer release is out: bring up the Update Sheet modal once on Home so
  /// the listener sees it right away without digging into Settings. If they
  /// tap "Later", the persistent Home banner and Settings badge remain visible.
  void _updateFound() {
    final update = UpdateWatch.shared.found.value;
    if (update == null || !mounted) return;
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    if (lifecycle != null && lifecycle != AppLifecycleState.resumed) {
      return;
    }
    UpdateWatch.shared.clear();
    if (_showingUpdateSheet) return;
    _showingUpdateSheet = true;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) {
        _showingUpdateSheet = false;
        return;
      }
      try {
        await showUpdateSheet(context, update: update, current: kuroVersion);
      } finally {
        _showingUpdateSheet = false;
      }
    });
  }

  /// A Keep-offline sync was held back for lack of room: say so, once.
  void _lowSpaceChanged() {
    final notice = OfflinePlaylistSync.lowSpace.value;
    if (notice == null || !mounted) return;
    if (WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) {
      return;
    }
    LiquidGlassToast.show(
      context,
      message: notice.message,
      subtitle: notice.detail,
      icon: Icons.sd_storage_rounded,
      duration: const Duration(seconds: 5),
      actionLabel: 'Downloads',
      onAction: () => openDownloads(context),
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Back in the app (maybe on Wi-Fi now): fetch what playlists kept offline
    // are still missing.
    if (state == AppLifecycleState.resumed) {
      unawaited(OfflinePlaylistSync.shared?.sync());
      final connectivity = context.read<ConnectivityProvider?>();
      unawaited(_maybeResumeUpdateWatch(connectivity));
    } else if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      unawaited(context.read<PlayerProvider?>()?.flushPlaybackState());
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    if (DownloadNotificationService.instance.onOpenWrappedRequested ==
        _openWrappedYear) {
      DownloadNotificationService.instance.onOpenWrappedRequested = null;
    }
    _observedLibrary?.removeListener(_onLibraryReadyForWrapped);
    _observedLibrary = null;
    IncomingLinks.instance.detach(_openLink);
    UpdateWatch.shared.found.removeListener(_updateFound);
    UpdateWatch.shared.stop();
    OfflinePlaylistSync.lowSpace.removeListener(_lowSpaceChanged);
    _downloadsDone?.cancel();
    _removedForLimit?.cancel();
    _fold.dispose();
    _tabFade.dispose();
    super.dispose();
  }

  void _setFolded(bool folded) {
    if (folded) {
      if (_fold.status != AnimationStatus.forward && _fold.value < 1) {
        _fold.forward();
      }
    } else {
      if (_fold.status != AnimationStatus.reverse && _fold.value > 0) {
        _fold.reverse();
      }
    }
  }

  void _unfold() {
    _rules.reset();
    _setFolded(false);
  }

  void _showTab(int index) {
    setState(() {
      _currentIndex = index;
      _visited.add(index);
    });
    FrameJankLogger.screen = _tabNames[index];
    _unfold();
    _tabFade.forward(from: 0.55);
  }

  void _selectTab(int index) {
    if (_currentIndex == index) return;
    _tabHistory.add(index);
    _showTab(index);
  }

  bool _onScroll(ScrollNotification n) {
    if (n is ScrollUpdateNotification && n.metrics.axis == Axis.vertical) {
      // The dock folds to make room for the mini player, so only with a song.
      final hasSong = context.read<PlayerProvider>().currentSong != null;
      final folded = _rules.update(
        pixels: n.metrics.pixels,
        delta: n.scrollDelta ?? 0,
        enabled: hasSong,
      );
      _setFolded(folded);
    }
    return false;
  }

  void _onBack() {
    // 1. If tab history has previous tabs, unwind the breadcrumb stack
    if (_tabHistory.length > 1) {
      _tabHistory.removeLast();
      _showTab(_tabHistory.last);
      return;
    }

    // 2. If not on Home (tab 0), jump back to Home
    if (_currentIndex != 0) {
      _tabHistory
        ..clear()
        ..add(0);
      _showTab(0);
      return;
    }

    // 3. User is on Home: Double-tap back within 2 seconds to safely exit
    final now = DateTime.now();
    if (_lastBackPressTime == null ||
        now.difference(_lastBackPressTime!) > const Duration(seconds: 2)) {
      _lastBackPressTime = now;
      LiquidGlassToast.show(
        context,
        message: 'Press back again to exit',
        icon: Icons.exit_to_app_rounded,
      );
    } else {
      SystemNavigator.pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.viewPaddingOf(context).bottom;

    // The song went away while the dock was folded: open it again.
    final hasSong = context.select<PlayerProvider, bool>(
      (p) => p.currentSong != null,
    );
    if (!hasSong &&
        _fold.value > 0 &&
        _fold.status != AnimationStatus.reverse) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _unfold();
      });
    }

    final isLight = Theme.of(context).brightness == Brightness.light;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: AppTheme.overlayStyleFor(
        isLight: isLight,
        surface: context.kuro.surface,
      ),
      child: PlaybackFeedback(
        child: PopScope(
          canPop: false,
          onPopInvokedWithResult: (didPop, result) {
            if (!didPop) _onBack();
          },
          child: Scaffold(
            backgroundColor: context.kuro.background,
            body: NotificationListener<ScrollNotification>(
              onNotification: _onScroll,
              child: Stack(
                children: [
                  FadeTransition(
                    opacity: _tabFade,
                    child: IndexedStack(
                      index: _currentIndex,
                      sizing: StackFit.expand,
                      children: [
                        for (var i = 0; i < _builders.length; i++) _tab(i),
                      ],
                    ),
                  ),
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 0,
                    child: Padding(
                      padding: EdgeInsets.only(bottom: bottomInset + 12),
                      child: KuroDock(
                        currentIndex: _currentIndex,
                        onTabSelected: _selectTab,
                        fold: _fold,
                        onUnfold: _unfold,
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
  }
}
