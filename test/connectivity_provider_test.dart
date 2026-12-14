import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:kuro_music/providers/connectivity_provider.dart';

void main() {
  test('starts online, so no banner flashes before the first check', () {
    final c = ConnectivityProvider(probe: () => Completer<bool>().future);
    addTearDown(c.dispose);
    expect(c.isOffline, isFalse);
  });

  test('goes offline when the probe fails, and back when it recovers', () async {
    var online = false;
    final c = ConnectivityProvider(probe: () async => online);
    addTearDown(c.dispose);
    var notified = 0;
    c.addListener(() => notified++);

    await pumpEventQueue();
    expect(c.isOffline, isTrue);
    expect(notified, 1);

    online = true;
    expect(await c.check(), isTrue);
    expect(c.isOffline, isFalse);
    expect(notified, 2);
  });

  test('does not notify when nothing changed', () async {
    final c = ConnectivityProvider(probe: () async => true);
    addTearDown(c.dispose);
    var notified = 0;
    c.addListener(() => notified++);
    await pumpEventQueue();
    await c.check();
    expect(notified, 0);
  });

  test('a probe that throws counts as offline', () async {
    final c = ConnectivityProvider(probe: () async => throw StateError('no network'));
    addTearDown(c.dispose);
    await pumpEventQueue();
    expect(c.isOffline, isTrue);
  });

  test('overlapping checks share one probe', () async {
    var calls = 0;
    final gate = Completer<bool>();
    final c = ConnectivityProvider(probe: () {
      calls++;
      return gate.future;
    });
    addTearDown(c.dispose);
    final a = c.check();
    final b = c.check();
    gate.complete(true);
    await Future.wait([a, b]);
    expect(calls, 1);
  });

  testWidgets('checks again every interval, and stops after dispose', (tester) async {
    var calls = 0;
    final c = ConnectivityProvider(
      probe: () async {
        calls++;
        return true;
      },
      interval: const Duration(seconds: 30),
    );
    await tester.pump();
    expect(calls, 1);
    await tester.pump(const Duration(seconds: 61));
    expect(calls, 3);
    c.dispose();
    await tester.pump(const Duration(minutes: 5));
    expect(calls, 3);
  });
}
