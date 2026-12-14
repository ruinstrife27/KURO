import '../../theme/kuro_colors.dart';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../models/onboarding_profile.dart';
import '../../providers/artists_for_you_provider.dart';
import '../../providers/connectivity_provider.dart';
import '../../providers/home_feed_provider.dart';
import '../../providers/library_provider.dart';
import '../../providers/permissions_state.dart';
import '../../providers/profile_provider.dart';
import '../../providers/settings_provider.dart';
import '../../services/artist_pick_service.dart';
import '../../services/genre_catalog.dart';
import '../../services/onboarding_rules.dart';
import '../../services/permission_service.dart';
import '../../services/storage_service.dart';
import '../onboarding/profile_step.dart';
import '../widgets/liquid_glass_toast.dart';
import '../onboarding/artist_step.dart';
import '../onboarding/building_step.dart';
import '../onboarding/genre_step.dart';
import '../onboarding/moment_step.dart';
import '../onboarding/onboarding_chrome.dart';
import '../onboarding/onboarding_finisher.dart';
import '../onboarding/permissions_step.dart';
import '../onboarding/welcome_step.dart';
import 'main_scaffold.dart';

/// The introduction: a welcome, who is listening (name, photo, banner), then
/// sounds, artists and listening moments, a page on what the app needs from the
/// phone, and a loading step that builds the first home from those picks.
/// Artists and moments can be passed; "Skip setup" jumps to the permissions
/// page with what was picked so far.
class OnboardingScreen extends StatefulWidget {
  const OnboardingScreen({
    super.key,
    this.artistService,
    this.finish,
    this.destination,
    this.minBuilding = const Duration(milliseconds: 1800),
    this.searchDebounce = const Duration(milliseconds: 450),
    this.permissionService,
    this.warmImages,
    this.profile,
    this.settings,
  });

  /// For tests; default to the app's own.
  final ProfileProvider? profile;
  final SettingsProvider? settings;

  /// For tests; defaults to the live search.
  final ArtistPickService? artistService;

  /// For tests; defaults to following the artists and loading Home.
  final OnboardingFinish? finish;

  /// Where to go when done; defaults to the app.
  final WidgetBuilder? destination;

  /// Shortest time the building step stays, so it never flashes past.
  final Duration minBuilding;
  final Duration searchDebounce;

  /// For tests; defaults to the phone's real permissions.
  final PermissionService? permissionService;

  /// Whether to start loading the artists' portraits while the first steps show;
  /// [warmByDefault] when null.
  final bool? warmImages;

  /// What [warmImages] means when not given. Tests that only pass through this
  /// screen turn it off, so they make no requests.
  @visibleForTesting
  static bool warmByDefault = true;

  @override
  State<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends State<OnboardingScreen> {
  final _pages = PageController();
  late final ArtistPickService _artistService = widget.artistService ?? ArtistPickService();
  late final PermissionsState _permissions = PermissionsState(service: widget.permissionService);

  late final ProfileProvider _profileProvider = widget.profile ?? context.read<ProfileProvider>();
  late final SettingsProvider _settings = widget.settings ?? context.read<SettingsProvider>();
  late final TextEditingController _name = TextEditingController(text: _profileProvider.name);
  late bool _wifiOnly = _settings.wifiOnlyDownloads;

  OnboardingStep _step = OnboardingStep.welcome;
  final Set<String> _genres = {};
  final Map<String, ArtistChoice> _artists = {};
  final Set<String> _moments = {};
  String _phase = 'Saving what you picked';
  bool _finishing = false;

  @override
  void initState() {
    super.initState();
    unawaited(_permissions.refresh());
    // The artists' faces start loading now, while the first steps are read.
    if (widget.warmImages ?? OnboardingScreen.warmByDefault) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) warmPortraits(context, _artistService);
      });
    }
  }

  @override
  void dispose() {
    _pages.dispose();
    _name.dispose();
    _permissions.dispose();
    super.dispose();
  }

  void _toggleGenre(GenreOption genre) {
    setState(() {
      if (!_genres.remove(genre.name)) _genres.add(genre.name);
    });
  }

  void _toggleArtist(ArtistChoice artist) {
    setState(() {
      if (_artists.remove(artist.key) == null) _artists[artist.key] = artist;
    });
  }

  void _toggleMoment(ListeningMoment moment) {
    setState(() {
      if (!_moments.remove(moment.id)) _moments.add(moment.id);
    });
  }

  bool get _canContinue => OnboardingRules.canContinue(_step, genres: _genres.length, artists: _artists.length);

  void _goTo(OnboardingStep step) {
    setState(() => _step = step);
    _pages.animateToPage(step.index, duration: const Duration(milliseconds: 420), curve: Curves.easeOutCubic);
  }

  void _next() {
    if (!_canContinue || _finishing) return;
    if (_step == OnboardingStep.permissions) {
      unawaited(_allowThenFinish());
    } else {
      _goTo(OnboardingStep.values[_step.index + 1]);
    }
  }

  /// Passes the current step without what it asked for.
  void _skipStep() => _goTo(OnboardingStep.values[_step.index + 1]);

  void _setWifiOnly(bool on) {
    setState(() => _wifiOnly = on);
    unawaited(_settings.setWifiOnlyDownloads(on));
  }

  void _photosFailed() {
    if (!mounted) return;
    LiquidGlassToast.show(
      context,
      message: 'Could not open your photos',
      subtitle: 'Check that KURO may read photos, then try again',
      icon: Icons.photo_library_outlined,
    );
  }

  /// Skips the rest of the questions, but not the permissions page: it is the
  /// one place the listener is told what the app needs.
  void _skipSetup() => _goTo(OnboardingStep.permissions);

  /// Asks for notifications; once the listener has answered the dialog, builds
  /// the home. When asking can no longer help, opens the phone's settings and
  /// stays, so the listener can come back and carry on.
  Future<void> _allowThenFinish() async {
    final toSettings = _permissions.needsSettings;
    await _permissions.allowNotifications();
    if (toSettings || !mounted) return;
    unawaited(_finish());
  }

  void _back() {
    if (_step.index == 0 || _step == OnboardingStep.building) return;
    _goTo(OnboardingStep.values[_step.index - 1]);
  }

  OnboardingProfile get _profile => OnboardingProfile(
        genres: _genres.toList(),
        moods: OnboardingRules.moodsFor(_moments),
        artists: [for (final a in _artists.values) a.name],
      );

  /// Saves the picks, follows the artists, loads the first feed from them and
  /// opens the app. Never leaves the listener stuck: whatever fails, Home opens.
  Future<void> _finish() async {
    if (_finishing) return;
    _finishing = true;
    // Providers are read now, before any await.
    final run = widget.finish ?? _liveFinish();
    final profile = _profile;
    final choices = _artists.values.toList();
    final started = DateTime.now();
    // The name may still be on its way from the keyboard.
    unawaited(_profileProvider.setName(_name.text));

    setState(() => _step = OnboardingStep.building);
    unawaited(_pages.animateToPage(OnboardingStep.building.index, duration: const Duration(milliseconds: 420), curve: Curves.easeOutCubic));

    final storage = StorageService();
    try {
      await storage.saveOnboardingProfile(profile);
      await storage.setFirstLaunchCompleted();
      await run(profile, choices, (phase) {
        if (mounted) setState(() => _phase = phase);
      });
    } catch (_) {
      // Home opens with what it has.
    }

    final shown = DateTime.now().difference(started);
    if (shown < widget.minBuilding) await Future<void>.delayed(widget.minBuilding - shown);
    if (!mounted) return;

    Navigator.of(context).pushReplacement(
      PageRouteBuilder(
        transitionDuration: const Duration(milliseconds: 600),
        pageBuilder: (context, animation, secondaryAnimation) => widget.destination?.call(context) ?? const MainScaffold(),
        transitionsBuilder: (context, animation, secondaryAnimation, child) =>
            FadeTransition(opacity: CurvedAnimation(parent: animation, curve: Curves.easeInOut), child: child),
      ),
    );
  }

  OnboardingFinish _liveFinish() => OnboardingFinisher.live(
        library: context.read<LibraryProvider>(),
        connectivity: context.read<ConnectivityProvider>(),
        feed: context.read<HomeFeedProvider>(),
        artists: context.read<ArtistsForYouProvider>(),
        service: _artistService,
      );

  String get _primaryLabel {
    switch (_step) {
      case OnboardingStep.welcome:
        return 'Get started';
      case OnboardingStep.profile:
        return 'Continue';
      case OnboardingStep.genres:
        final missing = OnboardingRules.missing(_step, genres: _genres.length, artists: _artists.length);
        return missing == 0 ? 'Continue' : (missing == 1 ? 'Pick 1 more' : 'Pick $missing more');
      case OnboardingStep.artists:
        return _artists.isEmpty ? 'Continue' : 'Continue · ${_artists.length} picked';
      case OnboardingStep.permissions:
        if (_permissions.notificationsOn) return 'Build my home';
        return _permissions.needsSettings ? 'Open settings' : 'Allow notifications';
      case OnboardingStep.moments:
      case OnboardingStep.building:
        return 'Continue';
    }
  }

  /// The quiet button under the main one, or null when there is none.
  (String, VoidCallback)? get _quiet {
    switch (_step) {
      case OnboardingStep.welcome:
        return null;
      case OnboardingStep.profile:
        return _name.text.trim().isEmpty ? ('Skip', _skipStep) : null;
      case OnboardingStep.genres:
        return ('Skip setup', _skipSetup);
      case OnboardingStep.artists:
        return _artists.isEmpty ? ('Skip', _skipStep) : null;
      case OnboardingStep.moments:
        return _moments.isEmpty ? ('Skip', _skipStep) : null;
      case OnboardingStep.permissions:
        return _permissions.notificationsOn ? null : ('Not now', () => unawaited(_finish()));
      case OnboardingStep.building:
        return null;
    }
  }

  Widget _bottomBar() {
    return ListenableBuilder(
      listenable: Listenable.merge([_permissions, _name]),
      builder: (context, _) {
        final quiet = _quiet;
        return OnboardingBottomBar(
          label: _primaryLabel,
          // Rests until the step has what it needs.
          onPrimary: _canContinue && !_permissions.busy ? _next : null,
          onBack: _step.index > 0 ? _back : null,
          quietLabel: quiet?.$1,
          onQuiet: quiet?.$2,
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final building = _step == OnboardingStep.building;

    return PopScope(
      // Back steps back through the introduction, and does nothing while building.
      canPop: _step == OnboardingStep.welcome,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _back();
      },
      child: Scaffold(
        backgroundColor: context.kuro.background,
        body: OnboardingBackdrop(
          child: SafeArea(
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(24, 18, 24, 10),
                  child: OnboardingProgress(step: _step),
                ),
                Expanded(
                  child: PageView(
                    controller: _pages,
                    physics: const NeverScrollableScrollPhysics(),
                    children: [
                      const WelcomeStep(),
                      ProfileStep(
                        profile: _profileProvider,
                        nameController: _name,
                        wifiOnly: _wifiOnly,
                        onWifiOnly: _setWifiOnly,
                        onPickFailed: _photosFailed,
                      ),
                      GenreStep(selected: _genres, onToggle: _toggleGenre),
                      ArtistStep(
                        service: _artistService,
                        genres: _genres.toList(),
                        selected: _artists,
                        onToggle: _toggleArtist,
                        debounce: widget.searchDebounce,
                      ),
                      MomentStep(selected: _moments, onToggle: _toggleMoment),
                      PermissionsStep(state: _permissions),
                      BuildingStep(phase: _phase),
                    ],
                  ),
                ),
                if (!building) _bottomBar(),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
