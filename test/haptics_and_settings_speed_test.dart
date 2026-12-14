// Haptics reach the phone's vibrator, and changing a setting moves at once
// without rebuilding the app's whole theme.

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kuro_music/providers/settings_provider.dart';
import 'package:kuro_music/services/storage_service.dart';
import 'package:kuro_music/utils/haptics.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('KuroHaptics', () {
    tearDown(() {
      KuroHaptics.enabled = true;
      KuroHaptics.spy = null;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(KuroHaptics.channel, null);
    });

    test('each call plays its own strength, and nothing when switched off', () {
      final played = <HapticKind>[];
      KuroHaptics.spy = played.add;
      KuroHaptics.tick();
      KuroHaptics.light();
      KuroHaptics.medium();
      expect(played, [HapticKind.tick, HapticKind.light, HapticKind.medium]);

      played.clear();
      KuroHaptics.enabled = false;
      KuroHaptics.tick();
      KuroHaptics.medium();
      expect(played, isEmpty);
    });

    test('on Android the phone\'s vibrator is asked, by name', () async {
      final asked = <String>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(KuroHaptics.channel, (call) async {
            asked.add('${call.method}:${call.arguments}');
            return true;
          });
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);

      KuroHaptics.tick();
      KuroHaptics.light();
      KuroHaptics.medium();
      await Future<void>.delayed(Duration.zero);
      expect(asked, ['play:tick', 'play:light', 'play:medium']);
    });

    test(
      'a phone with no vibrator falls back to the system feedback',
      () async {
        final system = <String>[];
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(
              KuroHaptics.channel,
              (call) async => false,
            );
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(SystemChannels.platform, (call) async {
              if (call.method == 'HapticFeedback.vibrate') {
                system.add('${call.arguments}');
              }
              return null;
            });
        addTearDown(
          () => TestDefaultBinaryMessengerBinding
              .instance
              .defaultBinaryMessenger
              .setMockMethodCallHandler(SystemChannels.platform, null),
        );
        debugDefaultTargetPlatformOverride = TargetPlatform.android;
        addTearDown(() => debugDefaultTargetPlatformOverride = null);

        KuroHaptics.light();
        await Future<void>.delayed(Duration.zero);
        expect(system, ['HapticFeedbackType.lightImpact']);
      },
    );

    test('demo plays all three strengths', () async {
      final played = <HapticKind>[];
      KuroHaptics.spy = played.add;
      await KuroHaptics.demo();
      expect(played, HapticKind.values);
    });
  });

  group('settings', () {
    late SettingsProvider settings;

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      StorageService().resetForTesting();
      settings = SettingsProvider();
      await settings.whenReady;
    });

    test('a change tells the screen before the saving is done', () async {
      var told = 0;
      settings.addListener(() => told++);
      final saving = settings.setPlayerLook('simple');
      expect(told, 1, reason: 'told at once, not after the disk write');
      expect(settings.playerLook, 'simple');
      await saving;
    });

    test(
      'the app theme is made from the look, not from every setting',
      () async {
        var rebuilds = 0;
        // The same selector main.dart builds the theme from.
        (ThemeModeOption, AccentColorOption, String) pick(SettingsProvider s) =>
            (s.currentThemeMode, s.currentAccentColor, s.fontFamily);

        final tester = _Watcher(settings, pick, () => rebuilds++);
        await settings.setPlayerLook('simple');
        await settings.setHapticsEnabled(false);
        await settings.setDockSize('compact');
        expect(tester.changes, 0, reason: 'none of these is part of the theme');

        await settings.setAccentColor(1);
        expect(tester.changes, 1);
        await settings.setThemeMode(1);
        expect(tester.changes, 2);
        await settings.setFontFamily('Inter');
        expect(tester.changes, 3);
        tester.dispose();
      },
    );
  });
}

/// Counts how often a Selector over [pick] would rebuild.
class _Watcher {
  _Watcher(this.settings, this.pick, this.onChange) {
    _last = pick(settings);
    settings.addListener(_check);
  }

  final SettingsProvider settings;
  final (ThemeModeOption, AccentColorOption, String) Function(SettingsProvider)
  pick;
  final VoidCallback onChange;
  late (ThemeModeOption, AccentColorOption, String) _last;
  int changes = 0;

  void _check() {
    final now = pick(settings);
    if (now != _last) {
      _last = now;
      changes++;
      onChange();
    }
  }

  void dispose() => settings.removeListener(_check);
}
