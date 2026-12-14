// artistProfile() and album() on the client: request shape, reuse of recent
// pages, and that failures are never kept. A fake HTTP client serves fixtures.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:kuro_music/services/yt_music_next_client.dart';

String _fixtureText(String name) => File('test/fixtures/$name').readAsStringSync();

const _page = '''
<html><script>ytcfg.set({"INNERTUBE_API_KEY":"test-key","INNERTUBE_CONTEXT_CLIENT_VERSION":"1.20260101.00.00","VISITOR_DATA":"visitor-1"});</script></html>
''';

http.Response _json(String body, [int status = 200]) =>
    http.Response.bytes(utf8.encode(body), status, headers: {'content-type': 'application/json'});

class _Fake {
  final List<Map<String, dynamic>> posts = [];

  /// Statuses for the next POSTs; 200 serves the fixture for the browse id.
  final List<int> statuses = [];

  /// Body to serve instead of a fixture, for malformed-response cases.
  String? override;

  MockClient get client => MockClient((request) async {
        if (request.method == 'GET') return http.Response(_page, 200);
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        posts.add(body);
        if (statuses.isNotEmpty) {
          final status = statuses.removeAt(0);
          if (status != 200) return _json('{}', status);
        }
        if (override != null) return _json(override!);
        final id = body['browseId'] as String;
        return _json(_fixtureText(id.startsWith('MPRE') ? 'yt_browse_album.json' : 'yt_browse_artist_full.json'));
      });
}

YtMusicNextClient _clientFor(_Fake fake) => YtMusicNextClient(
      httpClient: fake.client,
      timeout: const Duration(seconds: 2),
      retryDelay: Duration.zero,
    );

void main() {
  group('artistProfile()', () {
    test('asks the browse endpoint for the artist id and parses the page', () async {
      final fake = _Fake();
      final profile = await _clientFor(fake).artistProfile('UCRI-Ds5eY70A4oeHggAFBbg');

      expect(profile.name, 'Rex Orange County');
      expect(fake.posts.single['browseId'], 'UCRI-Ds5eY70A4oeHggAFBbg');
      expect(fake.posts.single['context']['client']['clientName'], 'WEB_REMIX');
    });

    test('a second call for the same artist reuses the first answer', () async {
      final fake = _Fake();
      final client = _clientFor(fake);
      final a = await client.artistProfile('UCa');
      final b = await client.artistProfile('UCa');

      expect(identical(a, b), isTrue);
      expect(fake.posts.length, 1);
    });

    test('simultaneous calls share one request', () async {
      final fake = _Fake();
      final client = _clientFor(fake);
      await Future.wait([client.artistProfile('UCa'), client.artistProfile('UCa')]);
      expect(fake.posts.length, 1);
    });

    test('different artists are separate requests', () async {
      final fake = _Fake();
      final client = _clientFor(fake);
      await client.artistProfile('UCa');
      await client.artistProfile('UCb');
      expect(fake.posts.length, 2);
    });

    test('a failure is reported and not remembered', () async {
      final fake = _Fake()..statuses.addAll([404]);
      final client = _clientFor(fake);

      await expectLater(client.artistProfile('UCa'), throwsA(isA<YtMusicNextException>()));
      final profile = await client.artistProfile('UCa');
      expect(profile.name, 'Rex Orange County');
      expect(fake.posts.length, 2);
    });

    test('a response without an artist header is an error', () async {
      final fake = _Fake()..override = '{"contents":{}}';
      await expectLater(_clientFor(fake).artistProfile('UCa'), throwsA(isA<YtMusicNextException>()));
    });
  });

  group('album()', () {
    test('parses the album and reuses it on a second call', () async {
      final fake = _Fake();
      final client = _clientFor(fake);

      final album = await client.album('MPREb_2cAbYSqcD5J');
      expect(album.title, 'Dream Fatigue');
      expect(album.tracks, isNotEmpty);

      await client.album('MPREb_2cAbYSqcD5J');
      expect(fake.posts.length, 1);
      expect(fake.posts.single['browseId'], 'MPREb_2cAbYSqcD5J');
    });

    test('an album and an artist with the same text key do not collide', () async {
      final fake = _Fake();
      final client = _clientFor(fake);
      await client.artistProfile('UCa');
      await client.album('MPREb_x');
      expect(fake.posts.length, 2);
    });

    test('a page with no tracks is an error', () async {
      final fake = _Fake()..override = '{"header":{"musicDetailHeaderRenderer":{"title":{"runs":[{"text":"Empty"}]}}}}';
      await expectLater(_clientFor(fake).album('MPREb_e'), throwsA(isA<YtMusicNextException>()));
    });
  });
}
