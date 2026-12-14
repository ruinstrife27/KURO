import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// What the phone is connected through right now.
enum NetworkKind { wifi, cellular, none, unknown }

/// What to do before a download starts, from the setting and the connection.
enum DownloadGate {
  /// Go ahead.
  go,

  /// Wi-Fi only is on and the phone is on mobile data: wait.
  waitForWifi,

  /// Wi-Fi only is off but the phone is on mobile data: ask first.
  askCellular,
}

/// Asks the phone how it is connected, so "Wi-Fi only" settings can be kept.
/// Where that cannot be known (not Android, no answer) the answer is
/// [NetworkKind.unknown], and callers must then allow the action.
class NetworkType {
  const NetworkType._();

  static const MethodChannel _channel = MethodChannel('com.music.kuro/network');

  /// Replaces the phone's answer. For tests.
  @visibleForTesting
  static Future<NetworkKind> Function()? override;

  static Future<NetworkKind> current() async {
    final fake = override;
    if (fake != null) return fake();
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) {
      return NetworkKind.unknown;
    }
    try {
      return parse(await _channel.invokeMethod<String>('kind'));
    } catch (_) {
      return NetworkKind.unknown;
    }
  }

  /// The word the phone sends, as a kind.
  static NetworkKind parse(String? word) => switch (word) {
    'wifi' => NetworkKind.wifi,
    'cellular' => NetworkKind.cellular,
    'none' => NetworkKind.none,
    _ => NetworkKind.unknown,
  };
}
