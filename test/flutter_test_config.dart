import 'dart:async';

import 'package:kuro_music/services/off_thread.dart';
import 'package:kuro_music/ui/screens/artist_screen.dart';

/// Runs before every test file. Widget tests use a fake clock that cannot wait
/// for another isolate, so reading big responses stays in place there; the
/// off-thread path has its own test.
Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  OffThread.enabled = false;
  // Pages tinted by their cover read no colour unless a test gives one, so
  // no test downloads a picture just to read it.
  debugTintLoader = (_, _) async => null;
  await testMain();
}
