import 'package:flutter/services.dart';

/// One way the screen can run: a size and a refresh rate.
class DisplayModeInfo {
  const DisplayModeInfo({
    required this.id,
    required this.width,
    required this.height,
    required this.hz,
  });

  final int id;
  final int width;
  final int height;
  final double hz;

  /// The rate as a whole number: a "60 Hz" screen reports 59.94 or 60.0.
  int get rate => hz.round();

  bool sameSize(DisplayModeInfo other) =>
      width == other.width && height == other.height;
}

/// The modes a screen offers and the one it runs now.
class DisplayModes {
  const DisplayModes({required this.modes, required this.activeId});

  static const none = DisplayModes(modes: [], activeId: -1);

  final List<DisplayModeInfo> modes;
  final int activeId;

  DisplayModeInfo? get active {
    for (final m in modes) {
      if (m.id == activeId) return m;
    }
    return null;
  }
}

/// What is asked of the screen's refresh rate, and how that becomes a mode.
///
/// A setting is [auto] (the highest rate the screen offers), [system] (leave it
/// to the phone), or a number of Hz such as "120". Only modes of the same size as
/// the one running are used, so choosing a rate never changes the resolution.
abstract final class RefreshRate {
  static const auto = 'auto';
  static const system = 'system';

  /// The mode id that means "no preference" to Android.
  static const systemModeId = 0;

  /// A saved or typed value as a setting; anything unknown is [auto].
  static String normalise(String? value) {
    if (value == auto || value == system) return value!;
    final hz = int.tryParse(value ?? '');
    return hz != null && hz > 0 ? '$hz' : auto;
  }

  /// The rates the screen can run at the size it runs at now, lowest first.
  static List<int> rates(DisplayModes screen) {
    final active = screen.active;
    final found = <int>{
      for (final m in screen.modes)
        if (active == null || m.sameSize(active)) m.rate,
    };
    return found.toList()..sort();
  }

  /// The mode to ask for under [setting], or null when nothing can be asked (the
  /// screen is unknown, or has no mode at that rate).
  static int? modeFor(String setting, DisplayModes screen) {
    final wanted = normalise(setting);
    if (wanted == system) return systemModeId;
    final active = screen.active;
    final candidates = [
      for (final m in screen.modes)
        if (active == null || m.sameSize(active)) m,
    ];
    if (candidates.isEmpty) return null;
    if (wanted == auto) {
      var best = candidates.first;
      for (final m in candidates) {
        if (m.hz > best.hz) best = m;
      }
      return best.id;
    }
    final hz = int.parse(wanted);
    for (final m in candidates) {
      if (m.rate == hz) return m.id;
    }
    return null;
  }

  /// A setting in words.
  static String label(String setting) {
    final wanted = normalise(setting);
    return switch (wanted) {
      auto => 'Auto',
      system => 'System default',
      _ => '$wanted Hz',
    };
  }
}

/// The seam to the screen. The app uses [NativeDisplayPort]; tests use a fake.
abstract class DisplayPort {
  /// The modes the screen offers, or [DisplayModes.none] when they cannot be read.
  Future<DisplayModes> read();

  /// Asks for a mode; [RefreshRate.systemModeId] takes the request back.
  Future<void> prefer(int modeId);
}

/// Reads and sets the modes through `MainActivity`. Does nothing on a phone or a
/// platform that cannot do it.
class NativeDisplayPort implements DisplayPort {
  const NativeDisplayPort();

  static const _channel = MethodChannel('com.music.kuro/display');

  @override
  Future<DisplayModes> read() async {
    try {
      final raw = await _channel.invokeMapMethod<String, Object?>('modes');
      if (raw == null) return DisplayModes.none;
      final list = raw['modes'];
      if (list is! List) return DisplayModes.none;
      return DisplayModes(
        activeId: (raw['active'] as num?)?.toInt() ?? -1,
        modes: [
          for (final item in list)
            if (item is Map)
              DisplayModeInfo(
                id: (item['id'] as num).toInt(),
                width: (item['width'] as num).toInt(),
                height: (item['height'] as num).toInt(),
                hz: (item['hz'] as num).toDouble(),
              ),
        ],
      );
    } catch (_) {
      return DisplayModes.none;
    }
  }

  @override
  Future<void> prefer(int modeId) async {
    try {
      await _channel.invokeMethod<bool>('prefer', {'id': modeId});
    } catch (_) {
      // No such screen control here; the phone keeps its own choice.
    }
  }
}
