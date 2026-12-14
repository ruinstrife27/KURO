// The screen's refresh rate: which rates a screen offers, which mode a setting
// asks for, the host that keeps the screen there, and the Settings row.

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kuro_music/providers/library_provider.dart';
import 'package:kuro_music/providers/player_provider.dart';
import 'package:kuro_music/providers/settings_provider.dart';
import 'package:kuro_music/services/refresh_rate.dart';
import 'package:kuro_music/services/storage_service.dart';
import 'package:kuro_music/theme/app_theme.dart';
import 'package:kuro_music/ui/display/refresh_rate_host.dart';
import 'package:kuro_music/ui/screens/settings_screen.dart';
import 'package:kuro_music/ui/settings/settings_widgets.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

DisplayModeInfo _mode(int id, double hz, {int w = 1080, int h = 2400}) =>
    DisplayModeInfo(id: id, width: w, height: h, hz: hz);

/// A 60/90/120/144 Hz screen that also has a sharper, 60 Hz only, size.
final _screen = DisplayModes(
  activeId: 1,
  modes: [
    _mode(1, 60),
    _mode(2, 90),
    _mode(3, 120),
    _mode(4, 143.99),
    _mode(5, 60, w: 1440, h: 3200),
  ],
);

/// Settings that have finished loading. Built in real time, so a widget test
/// can wait for the saved values.
Future<SettingsProvider> _makeSettings() async {
  final settings = SettingsProvider();
  await settings.whenReady;
  return settings;
}

class _FakePort implements DisplayPort {
  _FakePort(this.screen);

  DisplayModes screen;
  final List<int> asked = [];
  int reads = 0;

  @override
  Future<DisplayModes> read() async {
    reads++;
    return screen;
  }

  @override
  Future<void> prefer(int modeId) async => asked.add(modeId);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('RefreshRate', () {
    test('a saved value is a setting; anything else is Auto', () {
      expect(RefreshRate.normalise('auto'), 'auto');
      expect(RefreshRate.normalise('system'), 'system');
      expect(RefreshRate.normalise('120'), '120');
      expect(RefreshRate.normalise(null), 'auto');
      expect(RefreshRate.normalise(''), 'auto');
      expect(RefreshRate.normalise('fast'), 'auto');
      expect(RefreshRate.normalise('0'), 'auto');
      expect(RefreshRate.normalise('-60'), 'auto');
    });

    test('rates are those of the size the screen runs at, lowest first', () {
      expect(RefreshRate.rates(_screen), [60, 90, 120, 144]);
      // A screen that runs at the sharper size only offers what that size has.
      final sharp = DisplayModes(modes: _screen.modes, activeId: 5);
      expect(RefreshRate.rates(sharp), [60]);
      expect(RefreshRate.rates(DisplayModes.none), isEmpty);
    });

    test('Auto asks for the highest rate, a number for that rate', () {
      expect(RefreshRate.modeFor('auto', _screen), 4);
      expect(RefreshRate.modeFor('144', _screen), 4);
      expect(RefreshRate.modeFor('120', _screen), 3);
      expect(RefreshRate.modeFor('60', _screen), 1, reason: 'not the sharper 60');
    });

    test('a rate the screen does not have asks for nothing', () {
      expect(RefreshRate.modeFor('75', _screen), isNull);
      expect(RefreshRate.modeFor('auto', DisplayModes.none), isNull);
      expect(RefreshRate.modeFor('144', DisplayModes.none), isNull);
    });

    test('System default takes the request back', () {
      expect(RefreshRate.modeFor('system', _screen), RefreshRate.systemModeId);
      expect(RefreshRate.modeFor('system', DisplayModes.none), 0);
    });

    test('the size in use is kept: Auto never changes the resolution', () {
      final sharp = DisplayModes(modes: _screen.modes, activeId: 5);
      expect(RefreshRate.modeFor('auto', sharp), 5);
      expect(RefreshRate.modeFor('120', sharp), isNull);
    });

    test('words for each setting', () {
      expect(RefreshRate.label('auto'), 'Auto');
      expect(RefreshRate.label('system'), 'System default');
      expect(RefreshRate.label('144'), '144 Hz');
      expect(RefreshRate.label('junk'), 'Auto');
    });
  });

  group('NativeDisplayPort', () {
    const channel = MethodChannel('com.music.kuro/display');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

    tearDown(() => messenger.setMockMethodCallHandler(channel, null));

    test('reads the modes the phone reports', () async {
      messenger.setMockMethodCallHandler(channel, (call) async {
        expect(call.method, 'modes');
        return {
          'active': 2,
          'modes': [
            {'id': 1, 'width': 1080, 'height': 2400, 'hz': 60.0},
            {'id': 2, 'width': 1080, 'height': 2400, 'hz': 120.0},
          ],
        };
      });
      final screen = await const NativeDisplayPort().read();
      expect(screen.activeId, 2);
      expect(screen.modes.map((m) => m.rate), [60, 120]);
      expect(screen.active?.id, 2);
    });

    test('asks for a mode by id', () async {
      Object? sent;
      messenger.setMockMethodCallHandler(channel, (call) async {
        sent = call.arguments;
        return true;
      });
      await const NativeDisplayPort().prefer(3);
      expect(sent, {'id': 3});
    });

    test('a phone that cannot say, or has no such control, gives nothing', () async {
      messenger.setMockMethodCallHandler(channel, (call) async => null);
      expect((await const NativeDisplayPort().read()).modes, isEmpty);
      messenger.setMockMethodCallHandler(channel, null);
      expect((await const NativeDisplayPort().read()).modes, isEmpty);
      await const NativeDisplayPort().prefer(1); // does not throw
    });
  });

  group('SettingsProvider.refreshRate', () {
    setUp(() {
      SharedPreferences.setMockInitialValues({});
      StorageService().resetForTesting();
    });

    test('is Auto until chosen, and keeps the choice', () async {
      final first = SettingsProvider();
      await first.whenReady;
      addTearDown(first.dispose);
      expect(first.refreshRate, 'auto');
      await first.setRefreshRate('120');
      expect(first.refreshRate, '120');

      StorageService().resetForTesting();
      final second = SettingsProvider();
      await second.whenReady;
      addTearDown(second.dispose);
      expect(second.refreshRate, '120');
    });

    test('a saved value that makes no sense is Auto', () async {
      SharedPreferences.setMockInitialValues({'kuro_refresh_rate': 'warp'});
      StorageService().resetForTesting();
      final settings = SettingsProvider();
      await settings.whenReady;
      addTearDown(settings.dispose);
      expect(settings.refreshRate, 'auto');
    });

    test('the rates the screen offers are told once and kept', () async {
      final settings = SettingsProvider();
      await settings.whenReady;
      addTearDown(settings.dispose);
      var told = 0;
      settings.addListener(() => told++);
      settings.setSupportedRefreshRates([60, 120]);
      settings.setSupportedRefreshRates([60, 120]);
      expect(settings.supportedRefreshRates, [60, 120]);
      expect(told, 1, reason: 'the same list is not told again');
    });
  });

  group('RefreshRateHost', () {
    late SettingsProvider settings;

    setUp(() {
      SharedPreferences.setMockInitialValues({});
      StorageService().resetForTesting();
    });

    Future<void> pump(WidgetTester tester, _FakePort port) async {
      settings = (await tester.runAsync(_makeSettings))!;
      addTearDown(settings.dispose);
      await tester.pumpWidget(
        ChangeNotifierProvider<SettingsProvider>.value(
          value: settings,
          child: MaterialApp(
            builder: (context, child) =>
                RefreshRateHost(port: port, child: child!),
            home: const Scaffold(body: Text('home')),
          ),
        ),
      );
      await tester.pump();
      await tester.pump();
    }

    testWidgets('asks for the highest rate at start, and tells the settings', (
      tester,
    ) async {
      final port = _FakePort(_screen);
      await pump(tester, port);
      expect(port.asked, [4]);
      expect(settings.supportedRefreshRates, [60, 90, 120, 144]);
    });

    testWidgets('a new choice is asked for at once', (tester) async {
      final port = _FakePort(_screen);
      await pump(tester, port);
      await tester.runAsync(() => settings.setRefreshRate('90'));
      await tester.pump();
      await tester.pump();
      expect(port.asked, [4, 2]);
      await tester.runAsync(() => settings.setRefreshRate('system'));
      await tester.pump();
      await tester.pump();
      expect(port.asked, [4, 2, 0]);
    });

    testWidgets('asks again when the app comes back to the front', (
      tester,
    ) async {
      final port = _FakePort(_screen);
      await pump(tester, port);
      expect(port.reads, 1);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      await tester.pump();
      expect(port.reads, 2);
      expect(port.asked, [4, 4]);
    });

    testWidgets('a screen that cannot be read is left alone', (tester) async {
      final port = _FakePort(DisplayModes.none);
      await pump(tester, port);
      expect(port.asked, isEmpty);
      expect(settings.supportedRefreshRates, isEmpty);
      expect(find.text('home'), findsOneWidget);
    });
  });

  group('Settings > Appearance > Refresh rate', () {
    Future<SettingsProvider> open(WidgetTester tester, List<int> rates) async {
      SharedPreferences.setMockInitialValues({});
      StorageService().resetForTesting();
      final settings = (await tester.runAsync(_makeSettings))!;
      settings.setSupportedRefreshRates(rates);
      final player = PlayerProvider();
      final library = LibraryProvider();
      addTearDown(() {
        settings.dispose();
        player.dispose();
        library.dispose();
      });
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<SettingsProvider>.value(value: settings),
            ChangeNotifierProvider<PlayerProvider>.value(value: player),
            ChangeNotifierProvider<LibraryProvider>.value(value: library),
          ],
          child: MaterialApp(
            theme: AppTheme.darkTheme,
            home: const SettingsScreen(),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(find.text('Appearance').first);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      return settings;
    }

    testWidgets('the row shows the choice and offers every rate', (
      tester,
    ) async {
      final settings = await open(tester, [60, 90, 120, 144]);
      expect(find.text('Refresh rate'), findsOneWidget);
      expect(
        find.descendant(
          of: find.widgetWithText(SettingsRow, 'Refresh rate'),
          matching: find.text('Auto'),
        ),
        findsOneWidget,
      );

      await tester.tap(find.text('Refresh rate'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      for (final label in [
        'Auto',
        '60 Hz',
        '90 Hz',
        '120 Hz',
        '144 Hz',
        'System default',
      ]) {
        expect(
          find.descendant(
            of: find.byType(SettingsChoicePage<String>),
            matching: find.text(label),
          ),
          findsOneWidget,
          reason: label,
        );
      }
      expect(find.textContaining('highest the screen offers (144 Hz)'), findsOneWidget);

      await tester.tap(find.text('144 Hz'));
      await tester.pump();
      expect(settings.refreshRate, '144');
    });

    testWidgets('a screen with one rate says nothing changes', (tester) async {
      await open(tester, [60]);
      await tester.tap(find.text('Refresh rate'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.textContaining('one refresh rate'), findsOneWidget);
      expect(find.text('60 Hz'), findsOneWidget);
    });

    testWidgets('a search for "144" or "smooth" finds it', (tester) async {
      await open(tester, [60, 144]);
      await tester.binding.handlePopRoute();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.enterText(find.byType(TextField), 'smooth');
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('Refresh rate'), findsWidgets);
    });
  });
}
