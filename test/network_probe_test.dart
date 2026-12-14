// The offline check must not call a phone offline just because its network is
// still waking up (after the screen was locked), and must say so quickly once
// the connection is back.
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kuro_music/providers/connectivity_provider.dart';
import 'package:kuro_music/services/network_probe.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('NetworkProbe', () {
    test('is online when one host answers', () async {
      final asked = <String>[];
      final ok = await NetworkProbe.canReachMusicService(
        pause: Duration.zero,
        tryHost: (host) async {
          asked.add(host);
          return host == NetworkProbe.hosts.last;
        },
      );
      expect(ok, isTrue);
      expect(asked, containsAll(NetworkProbe.hosts));
    });

    test('tries again before saying offline', () async {
      var round = 0;
      final ok = await NetworkProbe.canReachMusicService(
        pause: Duration.zero,
        attempts: 3,
        tryHost: (host) async {
          // The first two rounds (both hosts each) fail: the radio is waking.
          round++;
          return round > 4;
        },
      );
      expect(ok, isTrue);
    });

    test('is offline only when every try failed', () async {
      var asked = 0;
      final ok = await NetworkProbe.canReachMusicService(
        pause: Duration.zero,
        attempts: 3,
        tryHost: (host) async {
          asked++;
          return false;
        },
      );
      expect(ok, isFalse);
      expect(asked, 3 * NetworkProbe.hosts.length);
    });

    test('a host that hangs or throws does not stop the others', () async {
      final ok = await NetworkProbe.canReachMusicService(
        timeout: const Duration(milliseconds: 50),
        attempts: 1,
        tryHost: (host) {
          if (host == NetworkProbe.hosts.first) {
            return Future<bool>.delayed(const Duration(seconds: 5), () => true);
          }
          throw StateError('no route');
        },
      );
      expect(ok, isFalse);

      final second = await NetworkProbe.canReachMusicService(
        timeout: const Duration(milliseconds: 50),
        attempts: 1,
        tryHost: (host) async {
          if (host == NetworkProbe.hosts.first) throw StateError('no route');
          return true;
        },
      );
      expect(second, isTrue);
    });
  });

  group('ConnectivityProvider after the phone was locked', () {
    testWidgets('one failed check while online is not believed at once', (
      tester,
    ) async {
      var online = true;
      var calls = 0;
      final c = ConnectivityProvider(
        probe: () async {
          calls++;
          return online;
        },
        confirmDelays: const [Duration(seconds: 2), Duration(seconds: 4)],
        retryEvery: const Duration(seconds: 5),
      );
      addTearDown(c.dispose);
      await tester.pump();
      expect(c.isOffline, isFalse);

      // The phone is unlocked: the first look fails, the network is still waking.
      online = false;
      c.didChangeAppLifecycleState(AppLifecycleState.resumed);
      await tester.pump();
      expect(c.isOffline, isFalse, reason: 'not yet: it looks again first');

      // It comes up during the wait.
      online = true;
      await tester.pump(const Duration(seconds: 2));
      await tester.pump();
      expect(c.isOffline, isFalse);
      expect(calls, 3);
    });

    testWidgets('really offline is told after the repeats fail', (
      tester,
    ) async {
      var online = true;
      final c = ConnectivityProvider(
        probe: () async => online,
        confirmDelays: const [Duration(seconds: 2), Duration(seconds: 4)],
        retryEvery: const Duration(seconds: 5),
      );
      await tester.pump();

      online = false;
      c.didChangeAppLifecycleState(AppLifecycleState.resumed);
      await tester.pump(const Duration(seconds: 2));
      expect(c.isOffline, isFalse);
      await tester.pump(const Duration(seconds: 4));
      await tester.pump();
      expect(c.isOffline, isTrue);
      // Offline, it looks again on a timer: stop that before the test ends.
      c.dispose();
    });

    testWidgets(
      'the banner clears within seconds of the connection returning',
      (tester) async {
        var online = false;
        final c = ConnectivityProvider(
          probe: () async => online,
          confirmDelays: const [],
          retryEvery: const Duration(seconds: 5),
        );
        addTearDown(c.dispose);
        await tester.pump();
        expect(c.isOffline, isTrue);

        online = true;
        await tester.pump(const Duration(seconds: 5));
        await tester.pump();
        expect(c.isOffline, isFalse);
      },
    );

    testWidgets('coming back to the app while offline looks at once', (
      tester,
    ) async {
      var online = false;
      var calls = 0;
      final c = ConnectivityProvider(
        probe: () async {
          calls++;
          return online;
        },
        confirmDelays: const [Duration(seconds: 2)],
        retryEvery: const Duration(minutes: 5),
      );
      addTearDown(c.dispose);
      await tester.pump();
      expect(c.isOffline, isTrue);
      final before = calls;

      online = true;
      c.didChangeAppLifecycleState(AppLifecycleState.resumed);
      await tester.pump();
      expect(calls, before + 1);
      expect(c.isOffline, isFalse);
    });
  });
}
