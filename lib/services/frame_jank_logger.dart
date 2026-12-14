import 'package:flutter/scheduler.dart';

import 'debug_log_service.dart';

/// Counts slow frames and reports a summary every few seconds to the debug
/// log, tagged with the screen the listener was on, so lag can be traced to a
/// screen without a profiler. Quiet when nothing is slow.
class JankWindow {
  JankWindow({this.slow = const Duration(milliseconds: 20), this.report = const Duration(seconds: 5)});

  /// A frame (build or raster) longer than this is slow.
  final Duration slow;

  /// How long frames are gathered before a summary.
  final Duration report;

  int _frames = 0;
  int _slowFrames = 0;
  Duration _worst = Duration.zero;
  Duration _span = Duration.zero;

  /// Adds one frame. Returns a summary when the window is full and anything was
  /// slow; the window then starts again.
  String? add({required Duration build, required Duration raster, required String screen}) {
    _frames++;
    final worst = build > raster ? build : raster;
    if (worst > slow) _slowFrames++;
    if (worst > _worst) _worst = worst;
    // Frames are at least one refresh apart; count the time they took as the span.
    _span += worst > const Duration(milliseconds: 16) ? worst : const Duration(milliseconds: 16);

    if (_span < report) return null;
    final summary = _slowFrames == 0
        ? null
        : '$screen: $_slowFrames of $_frames frames slow, worst ${_worst.inMilliseconds} ms';
    _frames = 0;
    _slowFrames = 0;
    _worst = Duration.zero;
    _span = Duration.zero;
    return summary;
  }
}

abstract final class FrameJankLogger {
  /// The screen frames are credited to; set when the tab changes.
  static String screen = 'Home';

  static bool _installed = false;
  static final JankWindow _window = JankWindow();

  static void install() {
    if (_installed) return;
    _installed = true;
    SchedulerBinding.instance.addTimingsCallback(_onTimings);
  }

  static void _onTimings(List<FrameTiming> timings) {
    for (final t in timings) {
      final summary = _window.add(build: t.buildDuration, raster: t.rasterDuration, screen: screen);
      if (summary != null) DebugLogService().info('Frames', summary);
    }
  }
}
