import '../widgets/kuro_loader.dart';
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../providers/app_bootstrap.dart';
import '../../providers/artists_for_you_provider.dart';
import '../../providers/connectivity_provider.dart';
import '../../providers/home_feed_provider.dart';
import '../../providers/library_provider.dart';
import '../../providers/player_provider.dart';
import '../../services/storage_service.dart';
import '../../theme/kuro_colors.dart';
import '../../theme/kuro_motion.dart';
import '../brand/kuro_logo.dart';
import '../profile/wrapped_stage.dart';
import '../splash/splash_timeline.dart';
import 'main_scaffold.dart';
import 'onboarding_screen.dart';

/// The opening: the KURO logo on a plain background. The letters fade in, then
/// the dot pulses once. A loader appears only if loading takes noticeably long.
class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key});

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: SplashTimeline.duration,
  );

  Timer? _timer;
  Timer? _loaderTimer;
  bool _navigated = false;

  /// The logo animation has had its time (or was skipped).
  bool _shown = false;

  /// What Home needs has loaded, or the time limit passed.
  bool _loaded = false;
  bool _isFirstLaunch = false;

  /// Loading is taking long enough to say so.
  bool _showLoader = false;

  @override
  void initState() {
    super.initState();
    unawaited(WrappedShaderStage.warmUp());
    _initSplashFlow();
  }

  /// Starts loading at once and lets the opening play meanwhile. The app opens
  /// when both are done: the listener never sees Home fill in.
  void _initSplashFlow() async {
    final storage = StorageService();
    final splashEnabled = await storage.getSplashScreenEnabled();
    _isFirstLaunch = await storage.isFirstLaunch();
    if (!mounted) return;

    if (_isFirstLaunch) {
      // Nothing to load yet: the onboarding collects what the first load needs.
      _loaded = true;
    } else {
      unawaited(_boot());
      _loaderTimer = Timer(SplashTimeline.loaderDelay, () {
        if (mounted && !_loaded) setState(() => _showLoader = true);
      });
    }

    if (splashEnabled) {
      unawaited(_controller.forward());
      _timer = Timer(SplashTimeline.minimum, () {
        _shown = true;
        _maybeProceed();
      });
    } else {
      // Turned off in settings: no animation, straight to the finished logo.
      _controller.value = 1;
      _shown = true;
      _maybeProceed();
    }
  }

  Future<void> _boot() async {
    await AppBootstrap.run(
      library: context.read<LibraryProvider>(),
      connectivity: context.read<ConnectivityProvider>(),
      feed: context.read<HomeFeedProvider>(),
      artists: context.read<ArtistsForYouProvider>(),
      player: context.read<PlayerProvider?>(),
    );
    _loaded = true;
    if (mounted) _maybeProceed();
  }

  void _maybeProceed() {
    if (_shown && _loaded) _proceedToApp();
  }

  void _proceedToApp() async {
    if (_navigated || !mounted) return;
    _navigated = true;
    _timer?.cancel();
    _loaderTimer?.cancel();

    // Notifications are asked for on the introduction's permissions page, and
    // can be changed in Settings; a dialog over the splash would come first.

    final targetScreen = _isFirstLaunch
        ? const OnboardingScreen()
        : const MainScaffold();

    Navigator.of(context).pushReplacement(
      PageRouteBuilder(
        transitionDuration: KuroMotion.slow,
        pageBuilder: (context, animation, secondaryAnimation) => targetScreen,
        transitionsBuilder: (context, animation, secondaryAnimation, child) {
          return FadeTransition(
            opacity: CurvedAnimation(
              parent: animation,
              curve: KuroMotion.standard,
            ),
            child: child,
          );
        },
      ),
    );
  }

  @override
  void dispose() {
    _timer?.cancel();
    _loaderTimer?.cancel();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final kuro = context.kuro;
    final width = MediaQuery.sizeOf(context).width;
    // The logo takes about half the width, never more than a comfortable size.
    final logoHeight = (width * 0.52 / KuroLogo.aspect).clamp(36.0, 84.0);

    return Scaffold(
      backgroundColor: kuro.background,
      body: GestureDetector(
        behavior: HitTestBehavior.opaque,
        // A tap ends the opening early; the load is still waited for.
        onTap: () {
          _controller.value = 1;
          _shown = true;
          _maybeProceed();
        },
        child: Stack(
          fit: StackFit.expand,
          children: [
            Center(
              child: AnimatedBuilder(
                animation: _controller,
                builder: (context, _) {
                  final t = _controller.value;
                  return Transform.translate(
                    offset: Offset(0, 8 * SplashTimeline.lift(t)),
                    child: KuroLogo(
                      height: logoHeight,
                      lettersOpacity: SplashTimeline.letters(t),
                      dotScale: SplashTimeline.dot(t),
                    ),
                  );
                },
              ),
            ),
            Positioned(
              left: 0,
              right: 0,
              bottom: 72,
              child: AnimatedOpacity(
                opacity: _showLoader ? 1 : 0,
                duration: KuroMotion.base,
                child: _showLoader
                    ? const KuroLoader(size: 34)
                    : const SizedBox.shrink(),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
