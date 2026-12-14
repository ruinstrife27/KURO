import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:provider/provider.dart';

import '../../providers/settings_provider.dart';
import '../../services/refresh_rate.dart';

/// Keeps the screen's refresh rate where the listener asked for it (Settings >
/// Appearance > Refresh rate). It reads the rates the screen offers once and
/// tells the settings, asks for the chosen mode whenever the choice changes, and
/// asks again when the app comes back to the front, where some phones forget it.
class RefreshRateHost extends StatefulWidget {
  const RefreshRateHost({
    super.key,
    required this.child,
    this.port = const NativeDisplayPort(),
  });

  final Widget child;
  final DisplayPort port;

  @override
  State<RefreshRateHost> createState() => _RefreshRateHostState();
}

class _RefreshRateHostState extends State<RefreshRateHost>
    with WidgetsBindingObserver {
  DisplayModes _screen = DisplayModes.none;
  String _wanted = RefreshRate.auto;
  late final SettingsProvider _settings;

  @override
  void initState() {
    super.initState();
    _settings = context.read<SettingsProvider>();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_readScreen());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(_readScreen());
  }

  Future<void> _readScreen() async {
    final screen = await widget.port.read();
    if (!mounted) return;
    _screen = screen;
    _settings.setSupportedRefreshRates(RefreshRate.rates(screen));
    await _apply();
  }

  Future<void> _apply() async {
    final mode = RefreshRate.modeFor(_wanted, _screen);
    if (mode == null) return;
    await widget.port.prefer(mode);
  }

  @override
  Widget build(BuildContext context) {
    final setting = context.select<SettingsProvider, String>(
      (s) => s.refreshRate,
    );
    if (setting != _wanted) {
      _wanted = setting;
      scheduleMicrotask(() {
        if (mounted) unawaited(_apply());
      });
    }
    return widget.child;
  }
}
