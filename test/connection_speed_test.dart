// Slow-connection detection: how a delay is classed, how the probe measures
// it, and how the connectivity state believes it (a slow reading is checked
// twice, offline is never "slow", and nothing here ever blocks streaming).
import 'package:flutter_test/flutter_test.dart';
import 'package:kuro_music/providers/connectivity_provider.dart';
import 'package:kuro_music/services/connection_speed.dart';
import 'package:kuro_music/services/network_probe.dart';

void main() {
  group('the classes', () {
    test(
      'a quick connection is good, a slow one slow, a very slow one weak',
      () {
        expect(
          ConnectionSpeed.of(const Duration(milliseconds: 80)),
          ConnectionSpeed.good,
        );
        expect(
          ConnectionSpeed.of(const Duration(milliseconds: 1199)),
          ConnectionSpeed.good,
        );
        expect(
          ConnectionSpeed.of(const Duration(milliseconds: 1200)),
          ConnectionSpeed.slow,
        );
        expect(
          ConnectionSpeed.of(const Duration(milliseconds: 3499)),
          ConnectionSpeed.slow,
        );
        expect(
          ConnectionSpeed.of(const Duration(milliseconds: 3500)),
          ConnectionSpeed.weak,
        );
        expect(
          ConnectionSpeed.of(const Duration(seconds: 9)),
          ConnectionSpeed.weak,
        );
      },
    );

    test('a connection that never opened is offline, not a speed', () {
      expect(ConnectionSpeed.of(null), ConnectionSpeed.good);
    });
  });

  group('measuring', () {
    test(
      'is the time to the quickest host, and null when none opens',
      () async {
        final quick = await NetworkProbe.measureLatency(
          tryHost: (host) async {
            if (host == NetworkProbe.hosts.first) {
              await Future<void>.delayed(const Duration(milliseconds: 150));
            }
            return host != NetworkProbe.hosts.first;
          },
        );
        expect(quick, isNotNull);
        expect(quick!, lessThan(const Duration(milliseconds: 150)));

        final none = await NetworkProbe.measureLatency(
          tryHost: (_) async => false,
        );
        expect(none, isNull);

        final broken = await NetworkProbe.measureLatency(
          tryHost: (_) async => throw StateError('no route'),
        );
        expect(broken, isNull, reason: 'never throws');
      },
    );

    test('gives up after the timeout', () async {
      final slow = await NetworkProbe.measureLatency(
        timeout: const Duration(milliseconds: 60),
        tryHost: (_) =>
            Future<bool>.delayed(const Duration(seconds: 5), () => true),
      );
      expect(slow, isNull);
    });
  });

  group('the connectivity state', () {
    late List<Duration?> readings;
    var online = true;
    var asked = 0;

    ConnectivityProvider make() {
      final provider = ConnectivityProvider(
        probe: () async => online,
        latencyProbe: () async {
          asked++;
          return readings.isEmpty ? Duration.zero : readings.removeAt(0);
        },
        observeLifecycle: false,
      );
      addTearDown(provider.dispose);
      return provider;
    }

    setUp(() {
      online = true;
      asked = 0;
      readings = [];
    });

    test('starts good and stays good on quick answers', () async {
      readings = [const Duration(milliseconds: 100)];
      final c = make();
      await c.check();
      expect(c.speed, ConnectionSpeed.good);
      expect(c.isSlow, isFalse);
    });

    test(
      'two slow answers make it slow, and it is still online so it can stream',
      () async {
        // The check made on creation is not given a reading to look at.
        final c = make();
        await c.check();
        readings = [
          const Duration(milliseconds: 2000),
          const Duration(milliseconds: 2500),
        ];
        var told = 0;
        c.addListener(() => told++);
        await c.check();
        expect(c.speed, ConnectionSpeed.slow);
        expect(c.isSlow, isTrue);
        expect(c.isOffline, isFalse, reason: 'slow is not offline');
        expect(told, 1);
      },
    );

    test('one slow blip followed by a good answer says nothing', () async {
      final c = make();
      await c.check();
      readings = [
        const Duration(milliseconds: 2000),
        const Duration(milliseconds: 150),
      ];
      await c.check();
      expect(c.speed, ConnectionSpeed.good);
    });

    test(
      'very slow answers are weak, and a good one clears it at once',
      () async {
        final c = make();
        await c.check();
        readings = [const Duration(seconds: 5), const Duration(seconds: 4)];
        await c.check();
        expect(c.speed, ConnectionSpeed.weak);

        readings = [const Duration(milliseconds: 90)];
        await c.check();
        expect(c.speed, ConnectionSpeed.good);
      },
    );

    test(
      'offline is never reported as slow, and nothing is measured',
      () async {
        online = false;
        final c = make();
        await c.check();
        expect(c.isOffline, isTrue);
        expect(c.speed, ConnectionSpeed.good);
        expect(c.isSlow, isFalse);
        expect(asked, 0);
      },
    );

    test('a probe that fails to measure leaves the speed alone', () async {
      final c = ConnectivityProvider(
        probe: () async => true,
        latencyProbe: () async => throw StateError('boom'),
        observeLifecycle: false,
      );
      addTearDown(c.dispose);
      await c.check();
      expect(c.speed, ConnectionSpeed.good);
    });

    test('with its own probe and no speed probe, it never measures', () async {
      final c = ConnectivityProvider(
        probe: () async => true,
        observeLifecycle: false,
      );
      addTearDown(c.dispose);
      await c.check();
      expect(c.speed, ConnectionSpeed.good);
    });
  });
}
