// LoadWatchdog: stalls are reported once, progress postpones them. Real timers
// with short times; the margins are several times the timeout.
import 'package:flutter_test/flutter_test.dart';
import 'package:kuro_music/services/load_watchdog.dart';

Future<void> _wait(int ms) => Future<void>.delayed(Duration(milliseconds: ms));

void main() {
  const timeout = Duration(milliseconds: 300);

  test('reports a stall once the timeout passes with no progress', () async {
    var stalls = 0;
    LoadWatchdog(timeout: timeout, onStall: () => stalls++).start();

    await _wait(100);
    expect(stalls, 0);
    await _wait(500);
    expect(stalls, 1);
  });

  test('reports only once', () async {
    var stalls = 0;
    LoadWatchdog(timeout: timeout, onStall: () => stalls++).start();

    await _wait(1000);

    expect(stalls, 1);
  });

  test('progress postpones the stall', () async {
    var stalls = 0;
    final dog = LoadWatchdog(timeout: timeout, onStall: () => stalls++)..start();

    for (var i = 0; i < 6; i++) {
      await _wait(100);
      dog.poke();
    }
    expect(stalls, 0, reason: 'over 600 ms in, but never 300 ms without progress');

    await _wait(700);
    expect(stalls, 1);
  });

  test('finishing stops it for good', () async {
    var stalls = 0;
    final dog = LoadWatchdog(timeout: timeout, onStall: () => stalls++)..start();

    dog.finish();
    await _wait(700);
    dog.poke();
    await _wait(700);

    expect(stalls, 0);
    expect(dog.isActive, isFalse);
  });

  test('a poke after a stall does not start it again', () async {
    var stalls = 0;
    final dog = LoadWatchdog(timeout: timeout, onStall: () => stalls++)..start();
    await _wait(700);

    dog.poke();
    await _wait(700);

    expect(stalls, 1);
    expect(dog.isActive, isFalse);
  });
}
