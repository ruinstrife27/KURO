// The update check: how version names compare, when a check and a prompt are
// due, and what the checker makes of GitHub's answer (including the answers it
// must refuse — drafts, pre-releases, rubbish and failures).
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:kuro_music/models/app_update.dart';
import 'package:kuro_music/services/storage_service.dart';
import 'package:kuro_music/services/update_checker.dart';
import 'package:kuro_music/services/update_rules.dart';

Map<String, dynamic> _release({
  String tag = 'v1.1.0',
  String name = 'KURO 1.1.0',
  String body = 'What changed',
  bool draft = false,
  bool prerelease = false,
  List<Map<String, dynamic>>? assets,
}) => {
  'tag_name': tag,
  'name': name,
  'body': body,
  'draft': draft,
  'prerelease': prerelease,
  'html_url': 'https://github.com/ruinstrife27/KURO/releases/tag/$tag',
  'published_at': '2026-11-20T10:00:00Z',
  'assets':
      assets ??
      [
        {
          'name': 'kuro-1.1.0.apk',
          'size': 25794969,
          'browser_download_url':
              'https://github.com/ruinstrife27/KURO/releases/download/$tag/kuro-1.1.0.apk',
        },
      ],
};

http.Response _json(Object body, [int status = 200]) => http.Response.bytes(
  utf8.encode(body is String ? body : jsonEncode(body)),
  status,
  headers: {'content-type': 'application/json'},
);

void main() {
  group('version names', () {
    test('reads the numbers out of the names GitHub tags carry', () {
      expect(UpdateRules.parse('v1.2.3'), [1, 2, 3]);
      expect(UpdateRules.parse('1.2.3'), [1, 2, 3]);
      expect(UpdateRules.parse('1.0.0+7'), [1, 0, 0]);
      expect(UpdateRules.parse('1.1.0-beta'), [1, 1, 0]);
      expect(UpdateRules.parse('nightly'), isEmpty);
    });

    test('compares part by part, not as text', () {
      expect(UpdateRules.isNewer('1.10.0', '1.9.0'), isTrue);
      expect(UpdateRules.isNewer('v1.0.1', '1.0.0'), isTrue);
      expect(UpdateRules.isNewer('2.0.0', '1.9.9'), isTrue);
      expect(UpdateRules.isNewer('1.0.0', '1.0.0'), isFalse);
      expect(UpdateRules.isNewer('0.9.0', '1.0.0'), isFalse);
    });

    test('a missing part counts as zero, so 1.1 and 1.1.0 are the same', () {
      expect(UpdateRules.compare('1.1', '1.1.0'), 0);
      expect(UpdateRules.isNewer('1.1', '1.1.0'), isFalse);
    });

    test('a tag with no numbers is never newer', () {
      expect(UpdateRules.isNewer('nightly', '1.0.0'), isFalse);
    });
  });

  group('when to check', () {
    final now = DateTime(2026, 11, 22, 9);

    test('asks when it never has', () {
      expect(UpdateRules.shouldCheck(lastCheck: null, now: now), isTrue);
    });

    test('waits out the 15-minute resume cooldown after a check', () {
      expect(
        UpdateRules.shouldCheck(
          lastCheck: now.subtract(const Duration(minutes: 14)),
          now: now,
        ),
        isFalse,
      );
      expect(
        UpdateRules.shouldCheck(
          lastCheck: now.subtract(const Duration(minutes: 16)),
          now: now,
        ),
        isTrue,
      );
    });

    test('a clock moved back does not lock the check out', () {
      expect(
        UpdateRules.shouldCheck(
          lastCheck: now.add(const Duration(days: 30)),
          now: now,
        ),
        isTrue,
      );
    });
  });

  group('when to prompt', () {
    test('only for a newer version', () {
      expect(
        UpdateRules.shouldPrompt(latest: '1.1.0', current: '1.0.0'),
        isTrue,
      );
      expect(
        UpdateRules.shouldPrompt(latest: '1.0.0', current: '1.0.0'),
        isFalse,
      );
    });

    test('a skipped version is silenced, a later one is not', () {
      expect(
        UpdateRules.shouldPrompt(
          latest: '1.1.0',
          current: '1.0.0',
          skipped: '1.1.0',
        ),
        isFalse,
      );
      expect(
        UpdateRules.shouldPrompt(
          latest: '1.2.0',
          current: '1.0.0',
          skipped: '1.1.0',
        ),
        isTrue,
      );
    });
  });

  group('release notes', () {
    test('drops blank lines, reads headings as lines and caps the length', () {
      final text = UpdateRules.summarise(
        '# Highlights\r\n\r\n- Faster start\n\n- Fewer stalls\n',
        maxLines: 2,
      );
      expect(text, 'Highlights\n- Faster start');
    });

    test('parses headings, bullets, bold/code spans, and unwraps links', () {
      final blocks = UpdateRules.parseNotes(
        '## What changed\n'
        '- **Faster** stream lookup via `WEB_REMIX`\n'
        '* Read the [guide](https://example.com/guide)\n'
        '---\n'
        'Plain closing note.',
      );
      expect(blocks, hasLength(4));
      expect(blocks[0].kind, ReleaseNoteKind.heading);
      expect(blocks[0].plainText, 'What changed');
      expect(blocks[1].kind, ReleaseNoteKind.bullet);
      expect(blocks[1].plainText, 'Faster stream lookup via WEB_REMIX');
      expect(blocks[1].spans.first.bold, isTrue);
      expect(blocks[1].spans.last.bold, isTrue);
      expect(blocks[2].kind, ReleaseNoteKind.bullet);
      expect(blocks[2].plainText, 'Read the guide');
      expect(blocks[3].kind, ReleaseNoteKind.paragraph);
      expect(blocks[3].plainText, 'Plain closing note.');
    });

    test('extracts distinct release subtitle and formats date and APK size', () {
      expect(
        UpdateRules.distinctTitle(title: 'KURO 1.1.0', version: '1.1.0'),
        isNull,
      );
      expect(
        UpdateRules.distinctTitle(title: 'v1.1.0', version: '1.1.0'),
        isNull,
      );
      expect(
        UpdateRules.distinctTitle(
          title: 'KURO v1.2.0 — Liquid Streaming',
          version: '1.2.0',
        ),
        'Liquid Streaming',
      );
      expect(UpdateRules.formatSize(25794969), '24.6 MB');
      expect(UpdateRules.formatSize(512000), '500 KB');
      expect(UpdateRules.formatDate(DateTime(2026, 11, 20)), 'Nov 20, 2026');
    });
  });

  group('reading a release', () {
    test('takes the version without the v, the notes, the APK and its size', () {
      final update = AppUpdate.fromMap(_release())!;
      expect(update.version, '1.1.0');
      expect(update.title, 'KURO 1.1.0');
      expect(update.notes, 'What changed');
      expect(update.apkUrl, endsWith('kuro-1.1.0.apk'));
      expect(update.apkSizeBytes, 25794969);
      expect(update.publishedAt, isNotNull);
    });

    test('leaves the APK empty when only other files are attached', () {
      final update = AppUpdate.fromMap(
        _release(
          assets: [
            {
              'name': 'checksums.txt',
              'browser_download_url': 'https://example.com/checksums.txt',
            },
          ],
        ),
      )!;
      expect(update.apkUrl, isNull);
      expect(update.pageUrl, isNotEmpty);
    });

    test('refuses a release with no tag or no page', () {
      expect(AppUpdate.fromMap(_release(tag: '')), isNull);
      expect(AppUpdate.fromMap({'tag_name': 'v1.1.0', 'html_url': ''}), isNull);
    });
  });

  group('fetching', () {
    test('reads the newest release', () async {
      final checker = UpdateChecker.withClient(
        MockClient((request) async {
          expect(request.url, UpdateChecker.latestUri);
          return _json(_release());
        }),
      );
      final (outcome, update) = await checker.latest();
      expect(outcome, LatestOutcome.found);
      expect(update?.version, '1.1.0');
    });

    test('a draft or a pre-release is nothing to install', () async {
      final draft = UpdateChecker.withClient(
        MockClient((_) async => _json(_release(draft: true))),
      );
      final early = UpdateChecker.withClient(
        MockClient((_) async => _json(_release(prerelease: true))),
      );
      expect((await draft.latest()).$1, LatestOutcome.none);
      expect((await early.latest()).$1, LatestOutcome.none);
    });

    test('a repository with no releases answered, it did not fail', () async {
      final empty = UpdateChecker.withClient(
        MockClient((_) async => _json({'message': 'Not Found'}, 404)),
      );
      final (outcome, update) = await empty.latest();
      expect(outcome, LatestOutcome.none);
      expect(update, isNull);
    });

    test('an answer that cannot be read or reached is a failure', () async {
      final rubbish = UpdateChecker.withClient(
        MockClient((_) async => _json('not json at all')),
      );
      final broken = UpdateChecker.withClient(
        MockClient((_) async => throw http.ClientException('offline')),
      );
      final refused = UpdateChecker.withClient(
        MockClient((_) async => _json({'message': 'rate limited'}, 403)),
      );
      expect((await rubbish.latest()).$1, LatestOutcome.unreachable);
      expect((await broken.latest()).$1, LatestOutcome.unreachable);
      expect((await refused.latest()).$1, LatestOutcome.unreachable);
    });
  });

  group('the check the app makes by itself', () {
    setUp(() {
      SharedPreferences.setMockInitialValues({});
      StorageService().resetForTesting();
    });

    test('brings back a newer release and remembers the check', () async {
      var calls = 0;
      final checker = UpdateChecker.withClient(
        MockClient((_) async {
          calls++;
          return _json(_release());
        }),
      );
      final at = DateTime(2026, 11, 22, 9);

      final update = await checker.pending(current: '1.0.0', now: at);
      expect(update?.version, '1.1.0');
      expect(await StorageService().loadLastUpdateCheck(), at);

      // Within the 15-minute resume cooldown, passive checks leave GitHub alone...
      expect(
        await checker.pending(
          current: '1.0.0',
          now: at.add(const Duration(minutes: 5)),
        ),
        isNull,
      );
      expect(calls, 1);

      // ...unless force is true (cold launch or Home pull-to-refresh).
      final forced = await checker.pending(
        current: '1.0.0',
        now: at.add(const Duration(minutes: 5)),
        force: true,
      );
      expect(forced?.version, '1.1.0');
      expect(calls, 2);
    });

    test('a repository with nothing published still counts as a check', () async {
      var calls = 0;
      final checker = UpdateChecker.withClient(
        MockClient((_) async {
          calls++;
          return _json({'message': 'Not Found'}, 404);
        }),
      );
      final at = DateTime(2026, 11, 22, 9);

      expect(await checker.pending(current: '1.0.0', now: at), isNull);
      expect(await StorageService().loadLastUpdateCheck(), at);
      expect(
        await checker.pending(
          current: '1.0.0',
          now: at.add(const Duration(minutes: 5)),
        ),
        isNull,
      );
      expect(calls, 1, reason: 'GitHub answered, so it is not asked again');
    });

    test('says nothing when the running version is the newest', () async {
      final checker = UpdateChecker.withClient(
        MockClient((_) async => _json(_release(tag: 'v1.0.0'))),
      );
      expect(await checker.pending(current: '1.0.0'), isNull);
    });

    test('stays quiet about a version the listener skipped', () async {
      final checker = UpdateChecker.withClient(
        MockClient((_) async => _json(_release())),
      );
      await checker.skip('1.1.0');
      expect(await checker.pending(current: '1.0.0'), isNull);
    });

    test(
      'a failed check is not stamped, so the next launch asks again',
      () async {
        var calls = 0;
        final checker = UpdateChecker.withClient(
          MockClient((_) async {
            calls++;
            return _json({'message': 'Bad gateway'}, 502);
          }),
        );
        expect(await checker.pending(current: '1.0.0'), isNull);
        expect(await StorageService().loadLastUpdateCheck(), isNull);
        expect(await checker.pending(current: '1.0.0'), isNull);
        expect(calls, 2);
      },
    );

    test('forTag checks v-prefixed tag first and falls back to bare tag', () async {
      final seenPaths = <String>[];
      final checker = UpdateChecker.withClient(
        MockClient((req) async {
          seenPaths.add(req.url.path);
          if (req.url.path.endsWith('/tags/v1.2.0')) {
            return _json({'message': 'Not Found'}, 404);
          }
          if (req.url.path.endsWith('/tags/1.2.0')) {
            return _json(_release(tag: '1.2.0', body: '- Direct install notes'));
          }
          return _json({'message': 'Not Found'}, 404);
        }),
      );
      final (outcome, rel) = await checker.forTag('1.2.0');
      expect(outcome, LatestOutcome.found);
      expect(rel?.version, '1.2.0');
      expect(rel?.notes, '- Direct install notes');
      expect(seenPaths, [
        '/repos/ruinstrife27/KURO/releases/tags/v1.2.0',
        '/repos/ruinstrife27/KURO/releases/tags/1.2.0',
      ]);
    });
  });
}
