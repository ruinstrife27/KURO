// The search calls of the YouTube Music client: which request each kind of
// search makes, how the answers are combined, and what happens on failure.

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:kuro_music/models/search_results.dart';
import 'package:kuro_music/services/yt_music_next_client.dart';

const _page = '''
<html><script>ytcfg.set({"INNERTUBE_API_KEY":"test-key","INNERTUBE_CONTEXT_CLIENT_VERSION":"1.20260101.00.00","VISITOR_DATA":"visitor-1"});</script></html>
''';

String _fixture(String name) => File('test/fixtures/$name.json').readAsStringSync();

http.Response _json(String body, [int status = 200]) =>
    http.Response.bytes(utf8.encode(body), status, headers: {'content-type': 'application/json'});

/// Answers each search by its filter with a real captured response.
class _Service {
  final searches = <Map<String, dynamic>>[];
  final suggestions = <String>[];
  final failing = <String>{}; // filter names (or "none") that answer with an error

  static const _byFilter = {
    'EgWKAQIIAWoMEA4QChADEAQQCRAF': 'yt_search_songs',
    'EgWKAQIQAWoMEA4QChADEAQQCRAF': 'yt_search_videos',
    'EgWKAQIYAWoMEA4QChADEAQQCRAF': 'yt_search_albums',
    'EgWKAQIgAWoMEA4QChADEAQQCRAF': 'yt_search_artists',
    'EgeKAQQoAEABagwQDhAKEAMQBBAJEAU=': 'yt_search_playlists',
    'EgeKAQQoADgBagwQDhAKEAMQBBAJEAU=': 'yt_search_playlists',
  };

  MockClient get client => MockClient((request) async {
        if (request.method == 'GET') return http.Response(_page, 200);
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        if (request.url.path.endsWith('/music/get_search_suggestions')) {
          suggestions.add(body['input'] as String);
          return _json(_fixture('yt_search_suggestions'));
        }
        searches.add(body);
        final params = body['params'] as String?;
        if (failing.contains(params ?? 'none')) return http.Response('error', 400);
        final name = params == null ? 'yt_search_all_artist' : _byFilter[params];
        return name == null ? http.Response('', 404) : _json(_fixture(name));
      });

  YtMusicNextClient makeClient() => YtMusicNextClient(
        httpClient: client,
        timeout: const Duration(seconds: 2),
        retryDelay: Duration.zero,
      );
}

void main() {
  test('"All" asks for the mixed answer and for songs, and keeps the songs that name their artist', () async {
    final service = _Service();
    final r = await service.makeClient().search('arthur nery');

    expect(service.searches, hasLength(2));
    expect({for (final s in service.searches) s['params']}, {null, 'EgWKAQIIAWoMEA4QChADEAQQCRAF'});
    expect(r.top, isNotNull);
    expect(r.artists, isNotEmpty);
    expect(r.songs, hasLength(20), reason: 'the songs answer, with artist and album');
    expect(r.songs.first.album, 'TAKE ALL THE LOVE');
  });

  test('"All" still answers when the songs part fails', () async {
    final service = _Service()..failing.add('EgWKAQIIAWoMEA4QChADEAQQCRAF');
    final r = await service.makeClient().search('arthur nery');
    expect(r.top, isNotNull);
    expect(r.songs, isNotEmpty, reason: 'the songs of the mixed answer');
  });

  test('"All" fails when the mixed answer fails', () async {
    final service = _Service()..failing.add('none');
    expect(service.makeClient().search('arthur nery'), throwsA(isA<YtMusicNextException>()));
  });

  test('each kind of result asks for its own filter', () async {
    final service = _Service();
    final client = service.makeClient();
    final songs = await client.search('q', filter: SearchFilter.songs);
    final videos = await client.search('q', filter: SearchFilter.videos);
    final albums = await client.search('q', filter: SearchFilter.albums);
    expect(songs.songs, isNotEmpty);
    expect(videos.videos, isNotEmpty);
    expect(albums.albums, isNotEmpty);
    expect(service.searches.map((s) => s['params']), [
      'EgWKAQIIAWoMEA4QChADEAQQCRAF',
      'EgWKAQIQAWoMEA4QChADEAQQCRAF',
      'EgWKAQIYAWoMEA4QChADEAQQCRAF',
    ]);
  });

  test('playlists combine community and featured ones without repeats', () async {
    final service = _Service();
    final r = await service.makeClient().search('outsider house 2026 playlist', filter: SearchFilter.playlists);
    expect(service.searches, hasLength(2));
    expect(r.playlists, hasLength(20), reason: 'the same list twice adds nothing new');
    expect({for (final p in r.playlists) p.playlistId}, hasLength(20));
  });

  test('playlists still answer when the featured part fails', () async {
    final service = _Service()..failing.add('EgeKAQQoADgBagwQDhAKEAMQBBAJEAU=');
    final r = await service.makeClient().search('outsider house', filter: SearchFilter.playlists);
    expect(r.playlists, isNotEmpty);
  });

  test('the same search is asked once, however often it is repeated', () async {
    final service = _Service();
    final client = service.makeClient();
    await client.search('Arthur Nery', filter: SearchFilter.songs);
    await client.search('  arthur nery ', filter: SearchFilter.songs);
    expect(service.searches, hasLength(1));
  });

  test('a failed search is not kept, so the next try asks again', () async {
    final service = _Service()..failing.add('EgWKAQIYAWoMEA4QChADEAQQCRAF');
    final client = service.makeClient();
    await expectLater(client.search('q', filter: SearchFilter.albums), throwsA(isA<YtMusicNextException>()));
    service.failing.clear();
    expect((await client.search('q', filter: SearchFilter.albums)).albums, isNotEmpty);
  });

  test('an empty search asks nothing', () async {
    final service = _Service();
    expect((await service.makeClient().search('   ')).isEmpty, isTrue);
    expect(service.searches, isEmpty);
  });

  test('suggestions come back as text for the typed letters', () async {
    final service = _Service();
    final list = await service.makeClient().searchSuggestions(' arth ');
    expect(service.suggestions, ['arth']);
    expect(list, isNotEmpty);
    expect(await service.makeClient().searchSuggestions(''), isEmpty);
  });
}
