// The quiet look for a newer build (when it asks, when it keeps quiet) and the
// check the listener asks for in About.
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:kuro_music/services/storage_service.dart';
import 'package:kuro_music/services/update_checker.dart';
import 'package:kuro_music/services/update_watch.dart';

const _tag = 'v1.1.0';

http.Response _release({String tag = _tag}) => http.Response.bytes(
  utf8.encode(
    jsonEncode({
      'tag_name': tag,
      'name': 'KURO $tag',
      'body': 'Faster start',
      'draft': false,
      'prerelease': false,
      'html_url': 'https://github.com/ruinstrife27/KURO/releases/tag/$tag',
    }),
  ),
  200,
  headers: {'content-type': 'application/json'},
);

/// A watch whose checker answers from [handler], counting the requests made.
class _Fake {
  _Fake(this.handler);

  final Future<http.Response> Function(http.Request request) handler;

  int calls = 0;

  late final UpdateWatch watch = UpdateWatch(
    checker: UpdateChecker.withClient(
      MockClient((request) {
        calls++;
        return handler(request);
      }),
    ),
  );
}

/// Long enough for the look's wait and its request to finish.
Future<void> _settle() =>
    Future<void>.delayed(const Duration(milliseconds: 80));

const _soon = Duration(milliseconds: 5);

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    StorageService().resetForTesting();
  });

  group('the quiet look', () {
    test('reports a newer release a moment after the app opens', () async {
      final fake = _Fake((_) async => _release());
      fake.watch.start(current: '1.0.0', isOffline: () => false, wait: _soon);
      expect(fake.watch.found.value, isNull, reason: 'it waits first');

      await _settle();
      expect(fake.watch.found.value?.version, '1.1.0');
    });

    test('keeps quiet when this build is the newest', () async {
      final fake = _Fake((_) async => _release(tag: 'v1.0.0'));
      fake.watch.start(current: '1.0.0', isOffline: () => false, wait: _soon);
      await _settle();
      expect(fake.watch.found.value, isNull);
    });

    test('does not ask at all while the device is offline', () async {
      final fake = _Fake((_) async => _release());
      fake.watch.start(current: '1.0.0', isOffline: () => true, wait: _soon);
      await _settle();
      expect(fake.calls, 0);
      expect(fake.watch.found.value, isNull);
    });

    test('asks once an app run, however often it is started', () async {
      final fake = _Fake((_) async => _release());
      fake.watch.start(current: '1.0.0', isOffline: () => false, wait: _soon);
      fake.watch.start(current: '1.0.0', isOffline: () => false, wait: _soon);
      await _settle();
      expect(fake.calls, 1);
    });

    test('a stopped watch never asks', () async {
      final fake = _Fake((_) async => _release());
      fake.watch.start(current: '1.0.0', isOffline: () => false, wait: _soon);
      fake.watch.stop();
      await _settle();
      expect(fake.calls, 0);
      expect(fake.watch.found.value, isNull);
    });

    test('cold launch checks immediately even if checked a minute ago', () async {
      await StorageService().saveLastUpdateCheck(DateTime.now());
      final fake = _Fake((_) async => _release());
      fake.watch.start(current: '1.0.0', isOffline: () => false, wait: _soon);
      await _settle();

      expect(fake.calls, 1);
      expect(fake.watch.found.value?.version, '1.1.0');
      expect(fake.watch.available.value?.version, '1.1.0');
    });

    test('checkIfDue respects 15-minute cooldown while refreshSilently checks immediately once per version', () async {
      await StorageService().saveLastUpdateCheck(DateTime.now());
      final fake = _Fake((_) async => _release());

      await fake.watch.checkIfDue(current: '1.0.0', isOffline: () => false);
      expect(fake.calls, 0, reason: 'still inside 15-minute resume cooldown');

      await fake.watch.refreshSilently(
        current: '1.0.0',
        isOffline: () => false,
      );
      expect(fake.calls, 1);
      expect(fake.watch.found.value?.version, '1.1.0');
      expect(fake.watch.available.value?.version, '1.1.0');

      // User dismissed modal (Later): subsequent pull-to-refresh keeps banner
      // available without re-popping the modal for the same version.
      fake.watch.clear();
      await fake.watch.refreshSilently(
        current: '1.0.0',
        isOffline: () => false,
      );
      expect(fake.calls, 2);
      expect(fake.watch.found.value, isNull);
      expect(fake.watch.available.value?.version, '1.1.0');
    });
  });

  group('the check asked for in About', () {
    test('finds a newer release', () async {
      final fake = _Fake((_) async => _release());
      final (outcome, update) = await fake.watch.checkNow(current: '1.0.0');
      expect(outcome, UpdateCheckOutcome.found);
      expect(update?.version, '1.1.0');
    });

    test('says so when this build is the newest', () async {
      final fake = _Fake((_) async => _release(tag: 'v1.0.0'));
      final (outcome, _) = await fake.watch.checkNow(current: '1.0.0');
      expect(outcome, UpdateCheckOutcome.upToDate);
    });

    test('no release published yet is up to date, not a failure', () async {
      final fake = _Fake(
        (_) async => http.Response('{"message":"Not Found"}', 404),
      );
      final (outcome, update) = await fake.watch.checkNow(current: '1.0.0');
      expect(outcome, UpdateCheckOutcome.upToDate);
      expect(update, isNull);
    });

    test('says so when GitHub cannot be reached', () async {
      final fake = _Fake((_) async => http.Response('nope', 503));
      final (outcome, update) = await fake.watch.checkNow(current: '1.0.0');
      expect(outcome, UpdateCheckOutcome.failed);
      expect(update, isNull);
    });

    test(
      'reports a release the listener skipped, because they asked',
      () async {
        final fake = _Fake((_) async => _release());
        await fake.watch.skip('1.1.0');

        // The quiet look holds its tongue about it...
        fake.watch.start(current: '1.0.0', isOffline: () => false, wait: _soon);
        await _settle();
        expect(fake.watch.found.value, isNull);

        // ...but a check they asked for still reports it.
        final (outcome, update) = await fake.watch.checkNow(current: '1.0.0');
        expect(outcome, UpdateCheckOutcome.found);
        expect(update?.version, '1.1.0');
      },
    );
  });
}
