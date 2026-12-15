import 'dart:async';

import 'package:flutter/foundation.dart';

import '../models/app_update.dart';
import 'update_checker.dart';
import 'update_rules.dart';

/// What a check the listener asked for found.
enum UpdateCheckOutcome {
  /// A newer release is out.
  found,

  /// This build is the newest one published.
  upToDate,

  /// GitHub could not be reached, or its answer could not be read.
  failed,
}

/// Looks for a newer KURO once the app opens, on foreground resume when due,
/// on Home pull-to-refresh, and whenever the listener asks in Settings.
class UpdateWatch {
  UpdateWatch({UpdateChecker? checker}) : _checker = checker ?? UpdateChecker();

  /// The one the app's frame, Home, and Settings share. Tests put their own here.
  static UpdateWatch shared = UpdateWatch();

  final UpdateChecker _checker;

  /// Underlying GitHub Releases checker so "What's new" shares test overrides.
  UpdateChecker get checker => _checker;

  /// How long after the app opens the initial look runs, so the first frame
  /// settles smoothly before querying GitHub.
  static const delay = Duration(milliseconds: 2500);

  /// Emits when a newly discovered release should open the Update Sheet modal
  /// automatically on Home (at most once per version per app session).
  final ValueNotifier<AppUpdate?> found = ValueNotifier<AppUpdate?>(null);

  /// The newer release currently known to be available. Stays set when the
  /// listener taps "Later" so Home and Settings show an "Update available"
  /// banner/badge until they install or skip it.
  final ValueNotifier<AppUpdate?> available = ValueNotifier<AppUpdate?>(null);

  Timer? _timer;
  bool _looked = false;
  bool _checking = false;
  String? _promptedVersion;

  /// Starts the startup look once per app run. Checks GitHub immediately after
  /// [wait] regardless of the 15-minute resume window (still respecting any
  /// version the listener explicitly skipped).
  void start({
    required String current,
    required bool Function() isOffline,
    Duration wait = delay,
  }) {
    if (_looked) return;
    _looked = true;
    _timer = Timer(wait, () {
      _timer = null;
      if (isOffline()) return;
      unawaited(_look(current, force: true));
    });
  }

  /// Checks on foreground resume when at least [UpdateRules.checkEvery] (15m)
  /// has passed since the last check.
  Future<void> checkIfDue({
    required String current,
    required bool Function() isOffline,
  }) async {
    if (isOffline()) return;
    await _look(current, force: false);
  }

  /// Checks immediately (e.g. when pulling to refresh Home), bypassing the
  /// 15-minute cooldown while still staying quiet for a skipped version.
  Future<void> refreshSilently({
    required String current,
    required bool Function() isOffline,
  }) async {
    if (isOffline()) return;
    await _look(current, force: true);
  }

  Future<void> _look(String current, {required bool force}) async {
    if (_checking) return;
    _checking = true;
    try {
      final update = await _checker.pending(current: current, force: force);
      if (update != null) {
        available.value = update;
        if (_promptedVersion != update.version) {
          _promptedVersion = update.version;
          found.value = update;
        }
      }
    } finally {
      _checking = false;
    }
  }

  /// The check the listener asked for in Settings: always queries GitHub, and
  /// still reports a previously skipped release because they asked directly.
  Future<(UpdateCheckOutcome, AppUpdate?)> checkNow({
    required String current,
  }) async {
    final (outcome, newest) = await _checker.latest();
    switch (outcome) {
      case LatestOutcome.unreachable:
        return (UpdateCheckOutcome.failed, null);
      case LatestOutcome.none:
        available.value = null;
        return (UpdateCheckOutcome.upToDate, null);
      case LatestOutcome.found:
        if (UpdateRules.isNewer(newest!.version, current)) {
          available.value = newest;
          _promptedVersion = newest.version;
          return (UpdateCheckOutcome.found, newest);
        }
        available.value = null;
        return (UpdateCheckOutcome.upToDate, newest);
    }
  }

  /// Records [update] as available for the Home banner & Settings badge.
  void noteAvailable(AppUpdate update) => available.value = update;

  /// Clears the Home banner & Settings badge once [version] is installed or skipped.
  void dismissAvailable(String version) {
    if (available.value?.version == version) {
      available.value = null;
    }
  }

  /// Silences automatic prompts and Home banners for [version].
  Future<void> skip(String version) {
    dismissAvailable(version);
    return _checker.skip(version);
  }

  /// Clears the one-shot modal trigger once shown.
  void clear() => found.value = null;

  void stop() {
    _timer?.cancel();
    _timer = null;
  }

  @visibleForTesting
  void resetForTesting() {
    stop();
    _looked = false;
    _checking = false;
    _promptedVersion = null;
    found.value = null;
    available.value = null;
  }
}
