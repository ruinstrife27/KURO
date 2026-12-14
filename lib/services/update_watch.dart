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

/// Looks for a newer KURO once the app is open, and runs the check the listener
/// asks for in About.
///
/// The look of its own accord waits [delay] so it never competes with the first
/// screen's loading, happens once an app run, and is dropped while the device
/// is offline. Nothing is shown unless a newer release is actually out: the
/// app's frame watches [found] and brings up the sheet.
class UpdateWatch {
  UpdateWatch({UpdateChecker? checker}) : _checker = checker ?? UpdateChecker();

  /// The one the app's frame and the settings use. Tests put their own here.
  static UpdateWatch shared = UpdateWatch();

  final UpdateChecker _checker;

  /// How long after the app opens the quiet look is made.
  static const delay = Duration(seconds: 5);

  /// The release worth a toast/sheet once the quiet look has found one. Cleared
  /// as soon as the toast has been shown so it does not repeat.
  final ValueNotifier<AppUpdate?> found = ValueNotifier<AppUpdate?>(null);

  /// The newer release currently known to be available (stays set when the
  /// listener taps "Later" or lets the toast pass, so Settings can show an
  /// "Update ready" badge until they install or skip it).
  final ValueNotifier<AppUpdate?> available = ValueNotifier<AppUpdate?>(null);

  Timer? _timer;
  bool _looked = false;

  /// Starts the quiet look. Later calls do nothing, so returning to the frame
  /// never asks twice.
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
      unawaited(_look(current));
    });
  }

  Future<void> _look(String current) async {
    final update = await _checker.pending(current: current);
    if (update != null) {
      available.value = update;
      found.value = update;
    }
  }

  /// The check the listener asked for: it always asks GitHub, and a release
  /// they skipped is still reported, because this time they asked for it.
  ///
  /// A repository with nothing published yet counts as up to date: GitHub was
  /// reached and there is nothing newer to install, which is not a failure.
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
          return (UpdateCheckOutcome.found, newest);
        }
        available.value = null;
        return (UpdateCheckOutcome.upToDate, newest);
    }
  }

  /// Records [update] as available for the Settings badge (e.g. after "Later").
  void noteAvailable(AppUpdate update) => available.value = update;

  /// Clears the Settings badge once [version] has been launched or skipped.
  void dismissAvailable(String version) {
    if (available.value?.version == version) {
      available.value = null;
    }
  }

  /// Not to be asked about [version] again by itself.
  Future<void> skip(String version) {
    dismissAvailable(version);
    return _checker.skip(version);
  }

  /// Forgets what was found, once the toast/sheet has shown it.
  void clear() => found.value = null;

  void stop() {
    _timer?.cancel();
    _timer = null;
  }

  @visibleForTesting
  void resetForTesting() {
    stop();
    _looked = false;
    found.value = null;
    available.value = null;
  }
}
