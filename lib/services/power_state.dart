import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Whether the phone is plugged in.
class PowerState {
  const PowerState._();

  static const MethodChannel _channel = MethodChannel('com.music.kuro/power');

  /// Tests set this to say whether the phone is charging.
  @visibleForTesting
  static Future<bool?> Function()? override;

  /// True while charging, false on battery, null when the phone cannot say
  /// (other platforms, tests). Callers treat null as "go ahead": not knowing is
  /// no reason to hold a download back.
  static Future<bool?> charging() async {
    final fake = override;
    if (fake != null) return fake();
    if (kIsWeb) return null;
    try {
      return await _channel.invokeMethod<bool>('charging');
    } catch (_) {
      return null;
    }
  }
}
