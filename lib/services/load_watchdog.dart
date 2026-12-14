import 'dart:async';

/// Detects a track load that has stopped making progress.
///
/// Arm it with [start], call [poke] whenever something moves forward (a lookup
/// finished, the player changed state, more audio was buffered), and call
/// [finish] once audio is ready. If [timeout] passes with no poke, [onStall]
/// runs once. A slow load that keeps advancing is never cut off.
class LoadWatchdog {
  LoadWatchdog({required this.timeout, required this.onStall});

  final Duration timeout;
  final void Function() onStall;

  Timer? _timer;
  bool _done = false;

  /// False once the watchdog has finished or fired.
  bool get isActive => !_done;

  void start() => _arm();

  /// Restarts the countdown. Does nothing after [finish] or a stall.
  void poke() {
    if (!_done) _arm();
  }

  /// Stops for good: the load succeeded or was abandoned.
  void finish() {
    _done = true;
    _timer?.cancel();
    _timer = null;
  }

  void _arm() {
    _timer?.cancel();
    _timer = Timer(timeout, () {
      if (_done) return;
      _done = true;
      _timer = null;
      onStall();
    });
  }
}
