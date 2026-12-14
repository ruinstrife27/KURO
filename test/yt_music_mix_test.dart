// YtMusicNextClient.mix(): the list behind an artist's Mix button.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:kuro_music/models/artist_profile.dart';
import 'package:kuro_music/models/track_info.dart';
import 'package:kuro_music/services/yt_music_next_client.dart';
import 'package:kuro_music/services/yt_music_next_parser.dart';

String _fixtureText(String name) => File('test/fixtures/$name').readAsStringSync();

const _page = '''
<html><script>ytcfg.set({"INNERTUBE_API_KEY":"test-key","INNERTUBE_CONTEXT_CLIENT_VERSION":"1.20260101.00.00","VISITOR_DATA":"visitor-1"});</script></html>
''';

const _seed = WatchSeed(videoId: 'vid1', playlistId: 'RDEMabc', params: 'wAEB');

YtMusicNextClient _client(String fixture, List<Map<String, dynamic>> posts, {int status = 200}) => YtMusicNextClient(
      httpClient: MockClient((request) async {
        if (request.method == 'GET') return http.Response(_page, 200);
        posts.add(jsonDecode(request.body) as Map<String, dynamic>);
        return http.Response.bytes(utf8.encode(status == 200 ? _fixtureText(fixture) : '{}'), status,
            headers: {'content-type': 'application/json'});
      }),
      timeout: const Duration(seconds: 2),
      retryDelay: Duration.zero,
    );

void main() {
  test('asks the next endpoint for exactly the Mix button\'s watch list', () async {
    final posts = <Map<String, dynamic>>[];
    final page = await _client('yt_next_radio.json', posts).mix(_seed);

    expect(posts.single['videoId'], 'vid1');
    expect(posts.single['playlistId'], 'RDEMabc');
    expect(posts.single['params'], 'wAEB');
    expect(page.songs, isNotEmpty);
    expect(page.songs.map((s) => s.id).toSet(), hasLength(page.songs.length), reason: 'no repeats');
  });

  test('leaves out the parts of the list that are not music', () async {
    final all = YtMusicNextParser.parse(jsonDecode(_fixtureText('yt_next_mixed.json')) as Map<String, dynamic>);
    final unwanted = all.songs.where((s) {
      final kind = all.info[s.id]?.kind;
      return kind == TrackKind.podcast || kind == TrackKind.userUpload;
    }).toList();
    expect(unwanted, isNotEmpty, reason: 'the fixture must contain some, or this test proves nothing');

    final page = await _client('yt_next_mixed.json', []).mix(_seed);
    final kept = page.songs.map((s) => s.id).toSet();
    for (final song in unwanted) {
      expect(kept, isNot(contains(song.id)), reason: '${song.title} is not music');
    }
    expect(page.songs, isNotEmpty);
  });

  test('a seed with no playlist or params sends only the video', () async {
    final posts = <Map<String, dynamic>>[];
    await _client('yt_next_radio.json', posts).mix(const WatchSeed(videoId: 'v'));
    expect(posts.single.containsKey('playlistId'), isFalse);
    expect(posts.single.containsKey('params'), isFalse);
  });

  test('an answer with no songs is an error', () async {
    final client = YtMusicNextClient(
      httpClient: MockClient((request) async {
        if (request.method == 'GET') return http.Response(_page, 200);
        return http.Response('{}', 200, headers: {'content-type': 'application/json'});
      }),
      timeout: const Duration(seconds: 2),
      retryDelay: Duration.zero,
    );
    await expectLater(client.mix(_seed), throwsA(isA<YtMusicNextException>()));
  });

  test('a failing request is an error', () async {
    await expectLater(_client('yt_next_radio.json', [], status: 500).mix(_seed), throwsA(isA<YtMusicNextException>()));
  });
}
