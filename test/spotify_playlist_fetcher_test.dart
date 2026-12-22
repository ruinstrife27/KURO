import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:kuro_music/services/music_link.dart';
import 'package:kuro_music/services/spotify_playlist_fetcher.dart';

const _playlistId = '37i9dQZF1DXcBWIGoYBM5M';

String _embedHtml(Map<String, dynamic> nextData) => '''
<!DOCTYPE html>
<html>
<head><title>Spotify Embed</title></head>
<body>
<script id="__NEXT_DATA__" type="application/json">${jsonEncode(nextData)}</script>
</body>
</html>
''';

Map<String, dynamic> _buildNextData({
  required String title,
  required List<Map<String, dynamic>> trackList,
  String? token = 'anon-token-123',
  String? subtitle = 'Spotify',
}) => {
  'props': {
    'pageProps': {
      'state': {
        'settings': {
          'session': {'accessToken': ?token},
        },
        'data': {
          'entity': {
            'type': 'playlist',
            'name': title,
            'subtitle': subtitle,
            'visualIdentity': {
              'image': [
                {'url': 'https://cdn.spotify.test/64.jpg', 'maxWidth': 64},
                {'url': 'https://cdn.spotify.test/640.jpg', 'maxWidth': 640},
                {'url': 'https://cdn.spotify.test/300.jpg', 'maxWidth': 300},
              ],
            },
            'trackList': trackList,
          },
        },
      },
    },
  },
};

void main() {
  group('SpotifyPlaylistFetcher', () {
    test('parses embed metadata, 640px cover, durations, and skips episodes', () async {
      final html = _embedHtml(
        _buildNextData(
          title: 'Midnight Drive',
          subtitle: 'Kuro Listener',
          trackList: [
            {
              'uri': 'spotify:track:track01',
              'title': 'Nightcall',
              'subtitle': 'Kavinsky,\u00A0Lovefoxxx',
              'duration': 258000,
              'isExplicit': false,
              'entityType': 'track',
            },
            {
              'uri': 'spotify:episode:ep01',
              'title': 'Podcast Intro',
              'subtitle': 'Daily Talk',
              'duration': 1800000,
              'entityType': 'episode',
            },
            {
              'uri': 'spotify:track:track02',
              'title': 'After Dark',
              'subtitle': 'Mr.Kitty',
              'duration': 259500,
              'isExplicit': true,
              'entityType': 'track',
            },
          ],
        ),
      );

      final client = MockClient((req) async {
        expect(req.url.toString(), 'https://open.spotify.com/embed/playlist/$_playlistId');
        return http.Response.bytes(
          utf8.encode(html),
          200,
          headers: {'content-type': 'text/html; charset=utf-8'},
        );
      });

      final fetcher = SpotifyPlaylistFetcher(httpClient: client);
      final data = await fetcher.fetchPlaylist(_playlistId);

      expect(data.id, _playlistId);
      expect(data.title, 'Midnight Drive');
      expect(data.owner, 'Kuro Listener');
      expect(data.thumbnailUrl, 'https://cdn.spotify.test/640.jpg');
      expect(data.truncated, isFalse);
      expect(data.tracks.length, 2);

      expect(data.tracks[0].id, 'track01');
      expect(data.tracks[0].title, 'Nightcall');
      expect(data.tracks[0].artist, 'Kavinsky, Lovefoxxx');
      expect(data.tracks[0].duration, const Duration(seconds: 258));
      expect(data.tracks[0].isExplicit, isFalse);

      expect(data.tracks[1].id, 'track02');
      expect(data.tracks[1].title, 'After Dark');
      expect(data.tracks[1].isExplicit, isTrue);
    });

    test('paginates past 100 tracks via Pathfinder v2', () async {
      final firstHundred = [
        for (var i = 1; i <= 100; i++)
          {
            'uri': 'spotify:track:t$i',
            'title': 'Song $i',
            'subtitle': 'Artist $i',
            'duration': 180000,
            'entityType': 'track',
          },
      ];

      final pathfinderPage = {
        'data': {
          'playlistV2': {
            'content': {
              'totalCount': 102,
              'items': [
                {
                  'itemV2': {
                    '__typename': 'TrackResponseWrapper',
                    'data': {
                      '__typename': 'Track',
                      'uri': 'spotify:track:t101',
                      'name': 'Song 101',
                      'artists': {
                        'items': [
                          {
                            'profile': {'name': 'Artist 101'},
                          },
                        ],
                      },
                      'albumOfTrack': {'name': 'Album 101'},
                      'duration': {'totalMilliseconds': 205000},
                      'contentRating': {'label': 'EXPLICIT'},
                    },
                  },
                },
                {
                  'itemV2': {
                    '__typename': 'TrackResponseWrapper',
                    'data': {
                      '__typename': 'Track',
                      'uri': 'spotify:track:t102',
                      'name': 'Song 102',
                      'artists': {
                        'items': [
                          {
                            'profile': {'name': 'Artist 102'},
                          },
                        ],
                      },
                      'duration': {'totalMilliseconds': 195000},
                    },
                  },
                },
              ],
            },
          },
        },
      };

      var gqlCalls = 0;
      final client = MockClient((req) async {
        if (req.url.host == 'open.spotify.com') {
          return http.Response(
            _embedHtml(_buildNextData(title: 'Big List', trackList: firstHundred)),
            200,
          );
        }
        if (req.url.toString().contains('/pathfinder/v2/query')) {
          gqlCalls++;
          expect(req.headers['Authorization'], 'Bearer anon-token-123');
          return http.Response(jsonEncode(pathfinderPage), 200);
        }
        return http.Response('unexpected', 404);
      });

      final fetcher = SpotifyPlaylistFetcher(httpClient: client);
      final data = await fetcher.fetchPlaylist(_playlistId);

      expect(gqlCalls, 1);
      expect(data.tracks.length, 102);
      expect(data.totalCount, 102);
      expect(data.truncated, isFalse);
      expect(data.tracks[100].title, 'Song 101');
      expect(data.tracks[100].album, 'Album 101');
      expect(data.tracks[100].isExplicit, isTrue);
      expect(data.tracks[101].title, 'Song 102');
    });

    test('degrades gracefully to first 100 tracks when pagination fails', () async {
      final firstHundred = [
        for (var i = 1; i <= 100; i++)
          {
            'uri': 'spotify:track:t$i',
            'title': 'Song $i',
            'subtitle': 'Artist $i',
            'duration': 180000,
            'entityType': 'track',
          },
      ];

      final client = MockClient((req) async {
        if (req.url.host == 'open.spotify.com') {
          return http.Response(
            _embedHtml(_buildNextData(title: 'Fallback List', trackList: firstHundred)),
            200,
          );
        }
        return http.Response('hash rotated', 400);
      });

      final fetcher = SpotifyPlaylistFetcher(httpClient: client);
      final data = await fetcher.fetchPlaylist(_playlistId);

      expect(data.tracks.length, 100);
      expect(data.truncated, isTrue);
    });

    test('resolves spotify.link 302 redirect and rejects non-Spotify redirects', () async {
      final okClient = MockClient.streaming((req, bodyStream) async {
        await bodyStream.drain<void>();
        if (req.url.host == 'spotify.link') {
          return http.StreamedResponse(
            const Stream.empty(),
            302,
            headers: {
              'location': 'https://open.spotify.com/playlist/$_playlistId?si=xyz',
            },
          );
        }
        return http.StreamedResponse(const Stream.empty(), 404);
      });

      final fetcher = SpotifyPlaylistFetcher(httpClient: okClient);
      final resolved = await fetcher.resolveShortLink(
        Uri.parse('https://spotify.link/AbCdEf123'),
      );
      expect(resolved, const SpotifyPlaylistLink(_playlistId));

      final unsafeClient = MockClient.streaming((req, bodyStream) async {
        await bodyStream.drain<void>();
        return http.StreamedResponse(
          const Stream.empty(),
          302,
          headers: {'location': 'https://evil.example.com/phish'},
        );
      });
      final unsafeFetcher = SpotifyPlaylistFetcher(httpClient: unsafeClient);
      expect(
        () => unsafeFetcher.resolveShortLink(
          Uri.parse('https://spotify.link/BadRedirect'),
        ),
        throwsA(isA<SpotifyFetchException>()),
      );
    });

    test('throws SpotifyFetchException on 404 or private playlist', () async {
      final notFound = SpotifyPlaylistFetcher(
        httpClient: MockClient((_) async => http.Response('', 404)),
      );
      expect(
        () => notFound.fetchPlaylist(_playlistId),
        throwsA(isA<SpotifyFetchException>()),
      );
    });
  });
}
