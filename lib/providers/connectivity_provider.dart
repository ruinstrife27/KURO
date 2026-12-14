import 'dart:async';

import 'package:flutter/widgets.dart';

import '../services/connection_speed.dart';
import '../services/network_probe.dart';

/// Whether the music service can be reached, for screens that adapt when the
/// device is offline. It checks once at start, on [check], when the app comes
/// back to the front (a phone that was locked has just woken its network), and
/// (when an [interval] is given) again at that interval.
///
/// Saying "offline" is costly (the banner, a hidden feed), so a background
/// check that fails while the app is online is repeated after [confirmDelays]
/// before it is believed. While offline it looks again every [retryEvery] (when
/// given), so
/// the banner goes away within seconds of the connection returning, not at the
/// next slow tick.
class ConnectivityProvider extends ChangeNotifier with WidgetsBindingObserver {
  ConnectivityProvider({
    Future<bool> Function()? probe,
    Duration? interval,
    this.confirmDelays = const [Duration(seconds: 2), Duration(seconds: 4)],
    this.retryEvery,
    bool observeLifecycle = true,
    Future<Duration?> Function()? latencyProbe,
  }) : _probe = probe ?? NetworkProbe.canReachMusicService,
       // A test that supplies its own probe gets no speed checks unless it
       // asks for them.
       _latency = latencyProbe ?? (probe == null ? NetworkProbe.measureLatency : null),
       _interval = interval {
    unawaited(check());
    if (interval != null) {
      _timer = Timer.periodic(interval, (_) => unawaited(_gentleCheck()));
    }
    if (observeLifecycle) _watchLifecycle();
  }

  final Future<bool> Function() _probe;
  final Future<Duration?> Function()? _latency;
  final Duration? _interval;

  /// Waits before each repeat of a failed background check, while online.
  final List<Duration> confirmDelays;

  /// How often to look again while offline; null for never (the app sets it).
  final Duration? retryEvery;

  Timer? _timer;
  Timer? _recovery;
  bool _offline = false;
  ConnectionSpeed _speed = ConnectionSpeed.good;
  bool _disposed = false;
  bool _checking = false;
  bool _watching = false;

  /// True once a check found no connection. Starts false, so a slow first
  /// check never flashes an offline banner.
  bool get isOffline => _offline;

  /// How good the connection is while online. A slow reading is checked a
  /// second time before it is believed, so one bad moment never shows a
  /// notice; a good reading is believed at once. Always [ConnectionSpeed.good]
  /// while offline.
  ConnectionSpeed get speed => _offline ? ConnectionSpeed.good : _speed;

  /// Slow or weak, but online: streaming still works.
  bool get isSlow => !_offline && _speed != ConnectionSpeed.good;

  Duration? get interval => _interval;

  void _watchLifecycle() {
    try {
      WidgetsBinding.instance.addObserver(this);
      _watching = true;
    } catch (_) {
      // No binding yet (a plain unit test): nothing to watch.
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(_gentleCheck());
  }

  Future<bool> _ask() async {
    try {
      return await _probe();
    } catch (_) {
      return false;
    }
  }

  /// Checks now. Returns true when online. Overlapping calls share one probe.
  Future<bool> check() async {
    if (_checking) return !_offline;
    _checking = true;
    final online = await _ask();
    _checking = false;
    _settle(online);
    if (online) await _measureSpeed();
    return online;
  }

  /// Looks at how quickly the service answers and updates [speed].
  Future<void> _measureSpeed() async {
    final measure = _latency;
    if (measure == null || _disposed) return;
    Future<ConnectionSpeed> read() async {
      try {
        // A connection that would not open at all is not a speed.
        return ConnectionSpeed.of(await measure());
      } catch (_) {
        return ConnectionSpeed.good;
      }
    }

    var reading = await read();
    // One slow answer proves little: look once more at once, and believe the
    // better of the two.
    if (reading != ConnectionSpeed.good && !_disposed) {
      final again = await read();
      if (again.index < reading.index) reading = again;
    }
    if (_disposed || reading == _speed) return;
    _speed = reading;
    notifyListeners();
  }

  /// A check that does not trust one failure while the app thinks it is online.
  Future<bool> _gentleCheck() async {
    if (_checking) return !_offline;
    _checking = true;
    var online = await _ask();
    for (final wait in confirmDelays) {
      if (online || _offline || _disposed) break;
      await Future<void>.delayed(wait);
      if (_disposed) break;
      online = await _ask();
    }
    _checking = false;
    _settle(online);
    if (online) await _measureSpeed();
    return online;
  }

  void _settle(bool online) {
    if (_disposed) return;
    if (_offline == online) {
      _offline = !online;
      notifyListeners();
    }
    _recovery?.cancel();
    _recovery = null;
    final again = retryEvery;
    if (_offline && again != null) {
      _recovery = Timer(again, () => unawaited(check()));
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _timer?.cancel();
    _recovery?.cancel();
    if (_watching) WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }
}
