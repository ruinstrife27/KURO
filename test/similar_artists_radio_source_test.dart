// SimilarArtistsRadioSource and MergedRadioSource. The source talks to a real
// YtMusicNextClient backed by a fake HTTP client that serves our fixtures.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:kuro_music/models/radio_page.dart';
import 'package:kuro_music/models/song_model.dart';
import 'package:kuro_music/models/track_info.dart';
import 'package:kuro_music/services/merged_radio_source.dart';
import 'package:kuro_music/services/radio_queue_source.dart';
import 'package:kuro_music/services/similar_artists_radio_source.dart';
import 'package:kuro_music/services/yt_music_next_client.dart';

String _fixtureText(String name) => File('test/fixtures/$name').readAsStringSync();

const _page = '''
<html><script>ytcfg.set({"INNERTUBE_API_KEY":"test-key","INNERTUBE_CONTEXT_CLIENT_VERSION":"1.20260101.00.00","VISITOR_DATA":"visitor-1"});</script></html>
''';

http.Response _json(String body, [int status = 200]) =>
    http.Response.bytes(utf8.encode(body), status, headers: {'content-type': 'application/json'});

const _topSongIds = ['FMs5j-EWd58', 'R5HO5PwmH4Y', 'MMvlxSupSVE', '7-j67kB_MzM', 'GtVxI5E0JHE'];

/// Serves the seed page for `next` and, for `browse`, the artist fixture with
/// song ids made unique per requested artist.
class _Fake {
  final List<String> browsed = [];
  final Set<String> failing = {};
  int nextCalls = 0;

  YtMusicNextClient client() => YtMusicNextClient(
        httpClient: MockClient((request) async {
          if (request.method == 'GET') return http.Response(_page, 200);
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          if (request.url.path.endsWith('/next')) {
            nextCalls++;
            return _json(_fixtureText('yt_next_seed.json'));
          }
          final id = body['browseId'] as String;
          browsed.add(id);
          if (failing.contains(id)) return _json('{}', 404);
          var text = _fixtureText('yt_browse_artist.json');
          for (final song in _topSongIds) {
            text = text.replaceAll(song, '$song~$id');
          }
          return _json(text);
        }),
        retryDelay: Duration.zero,
        timeout: const Duration(seconds: 2),
      );
}

SongModel _song(String id) => SongModel(
      id: id,
      title: 'Song $id',
      artist: 'Artist $id',
      thumbnailUrl: '',
      duration: const Duration(minutes: 3),
    );

List<String> _ids(RadioPage page) => page.songs.map((s) => s.id).toList();

class _Scripted implements RadioQueueSource {
  _Scripted({this.first = const [], this.pages = const [], this.failInitial = false, this.delay});

  final List<SongModel> first;
  final List<List<SongModel>> pages;
  final bool failInitial;
  final Duration? delay;
  int pageCalls = 0;

  @override
  bool get hasNext => pageCalls < pages.length;

  @override
  Future<RadioPage> initial(SongModel seed) async {
    if (delay != null) await Future<void>.delayed(delay!);
    if (failInitial) throw StateError('boom');
    return RadioPage(songs: first, info: {for (final s in first) s.id: const TrackInfo(kind: TrackKind.officialAudio)});
  }

  @override
  Future<RadioPage> nextPage() async => RadioPage(songs: pages[pageCalls++]);
}

void main() {
  final seed = _song('L215z9C4Zd8');

  group('SimilarArtistsRadioSource', () {
    test('looks up the seed artist, then three similar artists at a time', () async {
      final fake = _Fake();
      final source = SimilarArtistsRadioSource(client: fake.client());

      final page = await source.initial(seed);

      // The seed (Maki, in the seed fixture) first, then the first three similar artists.
      expect(fake.browsed, hasLength(4));
      expect(fake.browsed.first, 'UCp0zAalXFeo-0D3geSpHMfA');
      expect(fake.browsed.skip(1), unorderedEquals(['UCLfioty2y1VetcE5pDSHcAQ', 'UCIb-nmLcR30bEdFQ-T5Cb-A', 'UCC1TOSYNYXw1xrwNRxW46dg']));
      expect(page.songs, hasLength(15), reason: '3 artists x 5 top songs');
      expect(source.hasNext, isTrue);
    });

    test('alternates artists song by song', () async {
      final source = SimilarArtistsRadioSource(client: _Fake().client());

      final page = await source.initial(seed);
      final firstThree = page.songs.take(3).map((s) => s.id.split('~').last).toSet();

      expect(firstThree, hasLength(3), reason: 'the first three songs come from three different artists');
    });

    test('pages through the rest and then has no more', () async {
      final fake = _Fake();
      final source = SimilarArtistsRadioSource(client: fake.client());
      await source.initial(seed);

      var pages = 0;
      var songs = 0;
      while (source.hasNext) {
        songs += (await source.nextPage()).songs.length;
        pages++;
      }

      expect(pages, 3, reason: '10 similar artists, 3 + 3 + 3 + 1 with the first group already served');
      expect(songs, 35);
      expect((await source.nextPage()).isEmpty, isTrue);
    });

    test('songs carry their info and an unknown length', () async {
      final source = SimilarArtistsRadioSource(client: _Fake().client());
      final page = await source.initial(seed);

      for (final song in page.songs) {
        final info = page.infoFor(song.id)!;
        expect(info.kind, TrackKind.officialAudio);
        expect(info.durationKnown, isFalse);
        expect(song.duration, Duration.zero);
      }
    });

    test('an artist whose page fails is skipped, the others still count', () async {
      final fake = _Fake()..failing.add('UCIb-nmLcR30bEdFQ-T5Cb-A');
      final source = SimilarArtistsRadioSource(client: fake.client());

      final page = await source.initial(seed);

      expect(page.songs, hasLength(10));
    });

    test('reuses the seed answer rather than asking for it twice', () async {
      final fake = _Fake();
      final client = fake.client();
      await client.radio(seed.id);
      final callsAfterRadio = fake.nextCalls;

      await SimilarArtistsRadioSource(client: client).initial(seed);

      expect(fake.nextCalls, callsAfterRadio, reason: 'the seed lookup came from the cache');
    });

    test('is empty when the seed has no artist page', () async {
      final client = YtMusicNextClient(
        httpClient: MockClient((request) async {
          if (request.method == 'GET') return http.Response(_page, 200);
          return _json('{}');
        }),
        retryDelay: Duration.zero,
      );
      final source = SimilarArtistsRadioSource(client: client);

      expect((await source.initial(seed)).isEmpty, isTrue);
      expect(source.hasNext, isFalse);
    });

    test('a new initial call starts over', () async {
      final fake = _Fake();
      final source = SimilarArtistsRadioSource(client: fake.client());
      await source.initial(seed);
      await source.nextPage();

      final again = await source.initial(seed);

      expect(again.songs, hasLength(15));
    });
  });

  group('MergedRadioSource', () {
    test('alternates the two sources and keeps each one\'s order', () async {
      final merged = MergedRadioSource(
        primary: _Scripted(first: [_song('a1'), _song('a2'), _song('a3')]),
        secondary: _Scripted(first: [_song('b1'), _song('b2')]),
      );

      expect(_ids(await merged.initial(seed)), ['a1', 'b1', 'a2', 'b2', 'a3']);
    });

    test('lists a song offered by both once, with the primary\'s facts', () async {
      final merged = MergedRadioSource(
        primary: _Scripted(first: [_song('x'), _song('a')]),
        secondary: _Scripted(first: [_song('x'), _song('b')]),
      );

      final page = await merged.initial(seed);

      expect(_ids(page), ['x', 'a', 'b']);
    });

    test('a failing secondary does not stop the primary', () async {
      final merged = MergedRadioSource(
        primary: _Scripted(first: [_song('a')]),
        secondary: _Scripted(failInitial: true),
      );
      expect(_ids(await merged.initial(seed)), ['a']);
    });

    test('a failing primary still gives the secondary\'s songs', () async {
      final merged = MergedRadioSource(
        primary: _Scripted(failInitial: true),
        secondary: _Scripted(first: [_song('b')]),
      );
      expect(_ids(await merged.initial(seed)), ['b']);
    });

    test('a slow secondary is dropped after its time limit', () async {
      final merged = MergedRadioSource(
        primary: _Scripted(first: [_song('a')]),
        secondary: _Scripted(first: [_song('b')], delay: const Duration(milliseconds: 300)),
        secondaryTimeout: const Duration(milliseconds: 50),
      );

      final sw = Stopwatch()..start();
      final page = await merged.initial(seed);

      expect(_ids(page), ['a']);
      expect(sw.elapsedMilliseconds, lessThan(250));
    });

    test('both failing gives an empty page', () async {
      final merged = MergedRadioSource(
        primary: _Scripted(failInitial: true),
        secondary: _Scripted(failInitial: true),
      );
      expect((await merged.initial(seed)).isEmpty, isTrue);
    });

    test('pages from whichever sources still have more', () async {
      final primary = _Scripted(first: [_song('a1')], pages: [[_song('a2')], [_song('a3')]]);
      final secondary = _Scripted(first: [_song('b1')], pages: [[_song('b2')]]);
      final merged = MergedRadioSource(primary: primary, secondary: secondary);
      await merged.initial(seed);

      expect(merged.hasNext, isTrue);
      expect(_ids(await merged.nextPage()), ['a2', 'b2']);
      expect(_ids(await merged.nextPage()), ['a3']);
      expect(merged.hasNext, isFalse);
    });
  });
}
