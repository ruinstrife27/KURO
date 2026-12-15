import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Holds the phone screen awake while synced lyrics are open and playing.
class ScreenWakeService {
  ScreenWakeService._();

  static const MethodChannel _channel = MethodChannel('com.music.kuro/display');

  static final Set<Object> _holders = <Object>{};
  static bool _keptOn = false;

  /// Current wake flag sent to the window.
  static bool get isKeptOn => _keptOn;

  /// Test hook replacing the platform channel call.
  @visibleForTesting
  static Future<void> Function(bool enabled)? debugHandler;

  @visibleForTesting
  static void resetForTesting() {
    _holders.clear();
    _keptOn = false;
    debugHandler = null;
  }

  /// Acquires or releases [owner]'s wake request and updates the window flag
  /// whenever the aggregate state changes.
  static Future<void> update(Object owner, {required bool keepOn}) async {
    if (keepOn) {
      _holders.add(owner);
    } else {
      _holders.remove(owner);
    }
    await _sync();
  }

  /// Releases any wake request held by [owner].
  static Future<void> release(Object owner) async {
    if (_holders.remove(owner)) {
      await _sync();
    }
  }

  static Future<void> _sync() async {
    final desired = _holders.isNotEmpty;
    if (_keptOn == desired) return;
    _keptOn = desired;
    final handler = debugHandler;
    if (handler != null) {
      await handler(desired);
      return;
    }
    try {
      await _channel.invokeMethod<bool>('keepOn', {'enabled': desired});
    } on MissingPluginException {
      // Non-Android / widget test host without channel mock.
    } on PlatformException {
      // Ignore window flag errors if activity is detaching.
    }
  }
}
