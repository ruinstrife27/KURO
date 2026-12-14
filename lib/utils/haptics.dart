import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// The small taps the app gives under the finger. One switch (Settings > Player
/// > Haptics) turns them all off.
///
/// On Android the phone's own vibrator is driven directly, with the tick, click
/// and heavy-click effects the phone ships. The system "touch feedback" calls
/// Flutter offers are faint on many phones and silent when that phone setting is
/// off, so they are only the fall-back (other platforms, or no vibrator).
abstract final class KuroHaptics {
  /// Off turns every call below into nothing. Settings flips it.
  static bool enabled = true;

  /// The channel to the Android side (`MainActivity`).
  static const MethodChannel channel = MethodChannel('com.music.kuro/haptics');

  /// Tests set this to see what was played instead of vibrating.
  @visibleForTesting
  static void Function(HapticKind kind)? spy;

  /// A toggle changed, a face changed, a scrub ended.
  static void tick() => _play(HapticKind.tick);

  /// Skipping, or a sheet settling after a drag.
  static void light() => _play(HapticKind.light);

  /// Play and pause.
  static void medium() => _play(HapticKind.medium);

  /// Plays all three in turn, so the listener can feel them (Settings).
  static Future<void> demo() async {
    for (final kind in HapticKind.values) {
      _play(kind);
      await Future<void>.delayed(const Duration(milliseconds: 380));
    }
  }

  static void _play(HapticKind kind) {
    if (!enabled) return;
    final seen = spy;
    if (seen != null) {
      seen(kind);
      return;
    }
    if (defaultTargetPlatform == TargetPlatform.android) {
      _viaPhone(kind);
    } else {
      _viaSystem(kind);
    }
  }

  static Future<void> _viaPhone(HapticKind kind) async {
    try {
      final played = await channel.invokeMethod<bool>('play', kind.name);
      if (played == true) return;
    } catch (_) {
      // No native side (a test, an older build): use the system call below.
    }
    _viaSystem(kind);
  }

  static void _viaSystem(HapticKind kind) {
    switch (kind) {
      case HapticKind.tick:
        HapticFeedback.selectionClick();
      case HapticKind.light:
        HapticFeedback.lightImpact();
      case HapticKind.medium:
        HapticFeedback.mediumImpact();
    }
  }
}

/// How strong a tap is.
enum HapticKind { tick, light, medium }
