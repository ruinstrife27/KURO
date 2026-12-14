// Client tests: request shape, radio follow-up, paging, config caching and
// error handling. A fake HTTP client serves the trimmed fixtures; nothing here
// touches the network.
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

http.Response _json(String body, [int status = 200]) => http.Response.bytes(
      utf8.encode(body),
      status,
      headers: {'content-type': 'application/json'},
    );

class _Fake {
  _Fake({this.pageStatus = 200, this.pageBody = _page, List<int>? nextStatuses})
      : nextStatuses = nextStatuses ?? [];

  int pageStatus;
  String pageBody;

  /// Statuses to answer the next POSTs with before serving fixtures normally.
  final List<int> nextStatuses;

  final List<Map<String, dynamic>> posts = [];
  final List<Uri> postUris = [];
  final List<Map<String, String>> postHeaders = [];
  int pageFetches = 0;

  /// Fixture used for the seed request; tests can swap it.
  String seedFixture = _fixtureText('yt_next_seed.json');

  MockClient get client => MockClient((request) async {
        if (request.method == 'GET') {
          pageFetches++;
          return http.Response(pageBody, pageStatus);
        }
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        posts.add(body);
        postUris.add(request.url);
        postHeaders.add(request.headers);
        if (nextStatuses.isNotEmpty) {
          final status = nextStatuses.removeAt(0);
          if (status != 200) return _json('{}', status);
        }
        if (body.containsKey('continuation')) return _json(_fixtureText('yt_next_continuation.json'));
        if (body.containsKey('playlistId')) return _json(_fixtureText('yt_next_radio.json'));
        return _json(seedFixture);
      });
}

YtMusicNextClient _clientFor(_Fake fake) => YtMusicNextClient(
      httpClient: fake.client,
      timeout: const Duration(seconds: 2),
      retryDelay: Duration.zero,
    );

void main() {
  group('radio()', () {
    test('asks for the seed alone, then follows the radio link', () async {
      final fake = _Fake();
      final page = await _clientFor(fake).radio('L215z9C4Zd8');

      expect(fake.posts, hasLength(2));
      expect(fake.posts[0].keys.toSet(), {'context', 'videoId'});
      expect(fake.posts[0]['videoId'], 'L215z9C4Zd8');
      expect(fake.posts[1]['playlistId'], isA<String>());
      expect(fake.posts[1]['params'], isA<String>());

      expect(page.songs, hasLength(6), reason: 'seed appears once even though both pages list it');
      expect(page.songs.first.id, 'L215z9C4Zd8');
      expect(page.songs.map((s) => s.id).toSet(), hasLength(6));
      expect(page.continuation, isNotNull);
      expect(page.info.keys.toSet(), page.songs.map((s) => s.id).toSet(), reason: 'every song keeps its info');
    });

    test('identifies as the web client using the config read from the page', () async {
      final fake = _Fake();
      await _clientFor(fake).radio('L215z9C4Zd8');

      final client = (fake.posts.first['context'] as Map)['client'] as Map;
      expect(client['clientName'], 'WEB_REMIX');
      expect(client['clientVersion'], '1.20260101.00.00');
      expect(client['visitorData'], 'visitor-1');
      expect(fake.postUris.first.queryParameters['key'], 'test-key');
      expect(fake.postHeaders.first['X-Goog-Visitor-Id'], 'visitor-1');
    });

    test('returns just the seed page when there is no radio link', () async {
      final fake = _Fake();
      final seed = jsonDecode(fake.seedFixture) as Map<String, dynamic>;
      final contents = (seed['contents'] as Map)['singleColumnMusicWatchNextResultsRenderer']['tabbedRenderer']
          ['watchNextTabbedResultsRenderer']['tabs'][0]['tabRenderer']['content']['musicQueueRenderer']['content']
          ['playlistPanelRenderer']['contents'] as List;
      contents.removeWhere((item) => (item as Map).containsKey('automixPreviewVideoRenderer'));
      fake.seedFixture = jsonEncode(seed);

      final page = await _clientFor(fake).radio('L215z9C4Zd8');

      expect(fake.posts, hasLength(1));
      expect(page.songs, hasLength(1));
      expect(page.continuation, isNull);
    });
  });

  group('continuation()', () {
    test('sends only the token and returns the next songs', () async {
      final fake = _Fake();
      final page = await _clientFor(fake).continuation('tok-123');

      expect(fake.posts.single['continuation'], 'tok-123');
      expect(fake.posts.single.containsKey('videoId'), isFalse);
      expect(page.songs, hasLength(4));
      expect(page.continuation, isNotNull);
      expect(page.info, hasLength(4));
    });
  });

  group('config', () {
    test('is read from the page once and reused', () async {
      final fake = _Fake();
      final client = _clientFor(fake);
      await client.radio('a');
      await client.continuation('t');
      expect(fake.pageFetches, 1);
    });

    test('a page without the web client config is an error', () async {
      final fake = _Fake(pageBody: '<html>nothing useful</html>');
      await expectLater(_clientFor(fake).radio('a'), throwsA(isA<YtMusicNextException>()));
      expect(fake.posts, isEmpty);
    });

    test('an unreachable page is an error and is retried on the next call', () async {
      final fake = _Fake(pageStatus: 503);
      final client = _clientFor(fake);
      await expectLater(client.radio('a'), throwsA(isA<YtMusicNextException>()));

      fake.pageStatus = 200;
      expect((await client.radio('a')).songs, isNotEmpty);
      expect(fake.pageFetches, 2);
    });

    test('is read again after the service rejects it', () async {
      final fake = _Fake(nextStatuses: [403]);
      final client = _clientFor(fake);
      await expectLater(client.radio('a'), throwsA(isA<YtMusicNextException>()));
      expect(fake.pageFetches, 1);

      final page = await client.radio('a');
      expect(page.songs, isNotEmpty);
      expect(fake.pageFetches, 2);
    });
  });

  group('errors', () {
    test('a server error is retried once', () async {
      final fake = _Fake(nextStatuses: [500]);
      final page = await _clientFor(fake).radio('a');
      expect(page.songs, isNotEmpty);
      expect(fake.posts.length, 3, reason: 'failed seed call, seed again, then the radio call');
    });

    test('a server error that keeps happening is reported', () async {
      final fake = _Fake(nextStatuses: [500, 500]);
      await expectLater(_clientFor(fake).radio('a'), throwsA(isA<YtMusicNextException>()));
    });

    test('exception text never contains the API key', () async {
      final fake = _Fake(nextStatuses: [500, 500]);
      try {
        await _clientFor(fake).radio('a');
        fail('expected an exception');
      } on YtMusicNextException catch (e) {
        expect(e.toString(), isNot(contains('test-key')));
      }
    });

    test('a network failure is wrapped without the request URL', () async {
      final client = YtMusicNextClient(
        httpClient: MockClient((request) async {
          if (request.method == 'GET') return http.Response(_page, 200);
          throw http.ClientException('connection reset', request.url);
        }),
        retryDelay: Duration.zero,
      );
      try {
        await client.radio('a');
        fail('expected an exception');
      } on YtMusicNextException catch (e) {
        expect(e.toString(), isNot(contains('test-key')));
        expect(e.toString(), contains('network error'));
      }
    });

    test('a non-JSON answer is reported', () async {
      final client = YtMusicNextClient(
        httpClient: MockClient((request) async {
          if (request.method == 'GET') return http.Response(_page, 200);
          return http.Response('<html>not json</html>', 200);
        }),
        retryDelay: Duration.zero,
      );
      await expectLater(client.radio('a'), throwsA(isA<YtMusicNextException>()));
    });
  });
}
