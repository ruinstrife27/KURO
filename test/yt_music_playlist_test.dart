// A service playlist's page: parsed from a real captured response, and the
// client's calls for it and for the tracks of a long one.

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:kuro_music/services/yt_music_next_client.dart';
import 'package:kuro_music/services/yt_music_playlist_parser.dart';

const _page = '''
<html><script>ytcfg.set({"INNERTUBE_API_KEY":"test-key","INNERTUBE_CONTEXT_CLIENT_VERSION":"1.20260101.00.00","VISITOR_DATA":"visitor-1"});</script></html>
''';

Map<String, dynamic> _fixture() =>
    jsonDecode(File('test/fixtures/yt_browse_playlist.json').readAsStringSync()) as Map<String, dynamic>;

Map<String, dynamic> _track(String id, String title) => {
      'musicResponsiveListItemRenderer': {
        'playlistItemData': {'videoId': id},
        'flexColumns': [
          {
            'musicResponsiveListItemFlexColumnRenderer': {
              'text': {
                'runs': [
                  {'text': title},
                ],
              },
            },
          },
          {
            'musicResponsiveListItemFlexColumnRenderer': {
              'text': {
                'runs': [
                  {'text': 'Somebody'},
                ],
              },
            },
          },
        ],
        'fixedColumns': [
          {
            'musicResponsiveListItemFixedColumnRenderer': {
              'text': {
                'runs': [
                  {'text': '1:02:03'},
                ],
              },
            },
          },
        ],
      },
    };

Map<String, dynamic> _more(String? token) => {
      'continuationItemRenderer': {
        'continuationEndpoint': {
          'continuationCommand': {'token': token},
        },
      },
    };

void main() {
  group('parser', () {
    final page = YtMusicPlaylistParser.parse(_fixture(), playlistId: 'PLx')!;

    test('reads the header', () {
      expect(page.playlistId, 'PLx');
      expect(page.title.toLowerCase(), contains('outsider house'));
      expect(page.thumbnailUrl, startsWith('https://'));
      expect(page.stats, contains('tracks'));
    });

    test('lists the tracks with artist, album and length', () {
      expect(page.tracks, hasLength(12));
      expect(page.tracks.every((s) => s.id.length == 11 && s.title.isNotEmpty), isTrue);
      expect(page.tracks.every((s) => s.duration > Duration.zero), isTrue);
      expect(page.tracks.map((s) => s.id).toSet(), hasLength(12));
      expect(page.hasMore, isFalse);
    });

    test('a response with no header is not a playlist', () {
      expect(YtMusicPlaylistParser.parse(const {}, playlistId: 'x'), isNull);
    });

    test('reads hours, skips rows with no video, and finds the next token', () {
      final tracks = YtMusicPlaylistParser.tracksOf([
        _track('aaaaaaaaaaa', 'One'),
        {'musicResponsiveListItemRenderer': {'flexColumns': <Object>[]}},
        _track('aaaaaaaaaaa', 'One again'),
        _more('tok'),
      ]);
      expect(tracks, hasLength(1));
      expect(tracks.single.duration, const Duration(hours: 1, minutes: 2, seconds: 3));

      final r = YtMusicPlaylistParser.parseContinuation({
        'onResponseReceivedActions': [
          {
            'appendContinuationItemsAction': {
              'continuationItems': [_track('bbbbbbbbbbb', 'Two'), _more('tok2')],
            },
          },
        ],
      });
      expect(r.tracks.single.id, 'bbbbbbbbbbb');
      expect(r.continuation, 'tok2');
      expect(YtMusicPlaylistParser.parseContinuation(const {}).tracks, isEmpty);
    });
  });

  group('client', () {
    late List<Map<String, dynamic>> asked;

    YtMusicNextClient clientWith(Map<String, dynamic> Function(Map<String, dynamic> body) answer) {
      asked = [];
      return YtMusicNextClient(
        httpClient: MockClient((request) async {
          if (request.method == 'GET') return http.Response(_page, 200);
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          asked.add(body);
          return http.Response.bytes(utf8.encode(jsonEncode(answer(body))), 200,
              headers: {'content-type': 'application/json'});
        }),
        timeout: const Duration(seconds: 2),
        retryDelay: Duration.zero,
      );
    }

    test('asks for the playlist by its VL id, with or without the prefix', () async {
      final client = clientWith((_) => _fixture());
      final a = await client.playlist('PLabc');
      expect(asked.single['browseId'], 'VLPLabc');
      expect(a.playlistId, 'PLabc');
      await client.playlist('VLPLabc');
      expect(asked, hasLength(1), reason: 'the same playlist is asked once');
    });

    test('a response with no playlist fails', () async {
      final client = clientWith((_) => <String, dynamic>{});
      expect(client.playlist('PLabc'), throwsA(isA<YtMusicNextException>()));
    });

    test('a long playlist continues until the token runs out', () async {
      final first = _fixture();
      final client = clientWith((body) {
        if (body['continuation'] == 't1') {
          return {
            'onResponseReceivedActions': [
              {
                'appendContinuationItemsAction': {
                  'continuationItems': [_track('ccccccccccc', 'Three'), _more('t2')],
                },
              },
            ],
          };
        }
        if (body['continuation'] == 't2') {
          return {
            'onResponseReceivedActions': [
              {
                'appendContinuationItemsAction': {
                  'continuationItems': [_track('ddddddddddd', 'Four')],
                },
              },
            ],
          };
        }
        // The first page, given a token for more.
        return _withToken(first, 't1');
      });

      var page = await client.playlist('PLabc');
      expect(page.hasMore, isTrue);
      final before = page.tracks.length;
      page = await client.playlistMore(page);
      expect(page.tracks.length, before + 1);
      expect(page.hasMore, isTrue);
      page = await client.playlistMore(page);
      expect(page.tracks.last.id, 'ddddddddddd');
      expect(page.hasMore, isFalse);
      expect(await client.playlistMore(page), same(page));
    });
  });
}

/// [json] with a continuation item at the end of its playlist shelf.
Map<String, dynamic> _withToken(Map<String, dynamic> json, String token) {
  final copy = jsonDecode(jsonEncode(json)) as Map<String, dynamic>;
  void walk(dynamic n) {
    if (n is Map) {
      final shelf = n['musicPlaylistShelfRenderer'];
      if (shelf is Map && shelf['contents'] is List) {
        (shelf['contents'] as List).add(_more(token));
        return;
      }
      n.values.forEach(walk);
    } else if (n is List) {
      n.forEach(walk);
    }
  }

  walk(copy);
  return copy;
}
