// The quick-then-thorough lookup used for stream manifests.
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:kuro_music/services/stream_fetch.dart';

void main() {
  test('a quick answer is used and the thorough way never runs', () async {
    var fullRuns = 0;
    final result = await fastThenFull<String>(
      fast: () async => 'quick',
      full: () async {
        fullRuns++;
        return 'full';
      },
    );
    expect(result, 'quick');
    expect(fullRuns, 0);
  });

  test('when the quick way fails the thorough way answers', () async {
    final result = await fastThenFull<String>(
      fast: () async => throw StateError('no watch page'),
      full: () async => 'full',
    );
    expect(result, 'full');
  });

  test('when the quick way is too slow the thorough way answers', () async {
    final never = Completer<String>();
    final result = await fastThenFull<String>(
      fast: () => never.future,
      full: () async => 'full',
      fastLimit: const Duration(milliseconds: 30),
    );
    expect(result, 'full');
  });

  test(
    'a final error is passed on at once, without the thorough way',
    () async {
      var fullRuns = 0;
      await expectLater(
        fastThenFull<String>(
          fast: () async => throw ArgumentError('refused'),
          full: () async {
            fullRuns++;
            return 'full';
          },
          isFinal: (e) => e is ArgumentError,
        ),
        throwsArgumentError,
      );
      expect(fullRuns, 0);
    },
  );

  test('an error from the thorough way is the result', () async {
    await expectLater(
      fastThenFull<String>(
        fast: () async => throw StateError('quick failed'),
        full: () async => throw const FormatException('full failed'),
      ),
      throwsFormatException,
    );
  });
}
