// Finding lyrics: the requests made, what is chosen from the answers, the
// listener's own choice, and that nothing is ever invented.

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:kuro_music/models/lyrics_result.dart';
import 'package:kuro_music/services/lyrics_service.dart';

List<Map<String, dynamic>> _fixture(String name) => [
      for (final item in jsonDecode(File('test/fixtures/$name').readAsStringSync()) as List) item as Map<String, dynamic>,
    ];

http.Response _json(Object body, [int status = 200]) =>
    http.Response(jsonEncode(body), status, headers: {'content-type': 'application/json; charset=utf-8'});

/// Answers searches with [listings] and `/api/get/<id>` from the same list,
/// remembering every request.
class _Lrclib {
  _Lrclib(this.listings);

  final List<Map<String, dynamic>> listings;
  final requests = <Uri>[];
  var failAll = false;

  MockClient get client => MockClient((request) async {
        requests.add(request.url);
        if (failAll) return http.Response('error', 500);
        final path = request.url.path;
        if (path == '/api/search') return _json(listings);
        if (path.startsWith('/api/get/')) {
          final id = int.tryParse(path.split('/').last);
          final found = listings.where((l) => l['id'] == id).firstOrNull;
          return found == null ? http.Response('{}', 404) : _json(found);
        }
        return http.Response('', 404);
      });

  List<Uri> get searches => [for (final u in requests) if (u.path == '/api/search') u];
}

void main() {
  final pagsamo = _fixture('lrclib_pagsamo.json');
  final beautiful = _fixture('lrclib_beautiful_things.json');

  group('fetch', () {
    test('uses the listing of the same length, with its timed lines and its source', () async {
      final lrclib = _Lrclib(pagsamo);
      final result = await LyricsService.withClient(lrclib.client).fetch(
        trackName: 'Pagsamo',
        artistName: 'Arthur Nery',
        duration: const Duration(seconds: 354),
      );
      expect(result.synced, isTrue);
      expect(result.lines, isNotEmpty);
      expect(result.source?.duration, const Duration(seconds: 354));
      expect(result.source?.label, 'Pagsamo · Arthur Nery');
      expect(result.alternatives, isNotEmpty);
      expect(result.alternatives.first.id, result.source?.id);
    });

    test('searches under both readings of "Artist - Title", and the channel', () async {
      final lrclib = _Lrclib(beautiful);
      await LyricsService.withClient(lrclib.client).fetch(
        trackName: 'Benson Boone - Beautiful Things (Official Video)',
        artistName: '7clouds Rock',
        duration: const Duration(seconds: 193),
      );
      final pairs = [for (final u in lrclib.searches) '${u.queryParameters['track_name']}|${u.queryParameters['artist_name']}'];
      expect(pairs, containsAll(['Beautiful Things|Benson Boone', 'Benson Boone|Beautiful Things']));
      expect(lrclib.searches.any((u) => u.queryParameters.containsKey('q')), isTrue);
    });

    test('an upload by another channel still gets the real artist\'s lyrics', () async {
      final result = await LyricsService.withClient(_Lrclib(beautiful).client).fetch(
        trackName: 'Benson Boone - Beautiful Things (Official Lyric Video)',
        artistName: '7clouds Rock',
        duration: const Duration(seconds: 193),
      );
      expect(result.source?.artistName, 'Benson Boone');
      expect(result.source?.duration, const Duration(seconds: 193));
    });

    test('the listener\'s own choice wins and needs no search', () async {
      final lrclib = _Lrclib(pagsamo);
      final result = await LyricsService.withClient(lrclib.client).fetch(
        trackName: 'Pagsamo',
        artistName: 'Arthur Nery',
        duration: const Duration(seconds: 302),
        preferredId: 36359809,
      );
      expect(result.source?.id, 36359809);
      expect(lrclib.searches, isEmpty);
    });

    test('a choice that is gone falls back to the automatic pick', () async {
      final lrclib = _Lrclib(pagsamo);
      final result = await LyricsService.withClient(lrclib.client).fetch(
        trackName: 'Pagsamo',
        artistName: 'Arthur Nery',
        duration: const Duration(seconds: 302),
        preferredId: 1,
      );
      expect(result.source?.id, isNot(1));
      expect(result.lines, isNotEmpty);
    });

    test('lyrics without timings are marked as not synced', () async {
      final plainOnly = [
        {
          'id': 7,
          'trackName': 'Song',
          'artistName': 'Artist',
          'duration': 200.0,
          'instrumental': false,
          'plainLyrics': 'first\nsecond\nthird',
          'syncedLyrics': null,
        },
      ];
      final result = await LyricsService.withClient(_Lrclib(plainOnly).client).fetch(
        trackName: 'Song',
        artistName: 'Artist',
        duration: const Duration(seconds: 200),
      );
      expect(result.synced, isFalse);
      expect(result.lines.map((l) => l.text), ['first', 'second', 'third']);
    });

    test('prefers a listing with timings over one without', () async {
      final both = [
        {'id': 1, 'trackName': 'Song', 'artistName': 'Artist', 'duration': 200.0, 'plainLyrics': 'a\nb', 'syncedLyrics': null},
        {'id': 2, 'trackName': 'Song', 'artistName': 'Artist', 'duration': 203.0, 'plainLyrics': 'a\nb', 'syncedLyrics': '[00:01.00] a\n[00:02.00] b'},
      ];
      final result = await LyricsService.withClient(_Lrclib(both).client).fetch(
        trackName: 'Song',
        artistName: 'Artist',
        duration: const Duration(seconds: 200),
      );
      expect(result.source?.id, 2);
      expect(result.synced, isTrue);
    });
  });

  group('when nothing fits', () {
    test('there are no lyrics, and the close listings are offered', () async {
      final result = await LyricsService.withClient(_Lrclib(pagsamo).client).fetch(
        trackName: 'Pagsamo',
        artistName: 'Arthur Nery',
        duration: const Duration(seconds: 120),
      );
      expect(result.lines, isEmpty);
      expect(result.source, isNull);
      expect(result.alternatives, isNotEmpty);
    });

    test('a known song with no lyrics online gets none, never invented ones', () async {
      // These used to come from a hand-typed list. The real lyrics of this song
      // are different, so showing them was showing the wrong words.
      final lrclib = _Lrclib(const [])..failAll = true;
      final service = LyricsService.withClient(lrclib.client)..retryDelay = Duration.zero;
      final result = await service.fetch(
        trackName: 'Pagsamo',
        artistName: 'Arthur Nery',
        duration: const Duration(seconds: 302),
      );
      expect(result.lines, isEmpty);
      expect(await service.fetchLyrics(trackName: 'Dilaw', artistName: 'Maki'), isEmpty);
    });

    test('a search that fails once is tried again', () async {
      var calls = 0;
      final client = MockClient((request) async {
        if (request.url.path != '/api/search') return http.Response('', 404);
        calls++;
        return calls == 1 ? http.Response('busy', 503) : _json(pagsamo);
      });
      final service = LyricsService.withClient(client)..retryDelay = Duration.zero;
      final result = await service.fetch(trackName: 'Pagsamo', artistName: 'Arthur Nery', duration: const Duration(seconds: 302));
      expect(result.lines, isNotEmpty);
    });

    test('a failing service gives an empty result, not an error', () async {
      final lrclib = _Lrclib(pagsamo)..failAll = true;
      final result = await (LyricsService.withClient(lrclib.client)..retryDelay = Duration.zero).fetch(trackName: 'Pagsamo', artistName: 'Arthur Nery');
      expect(result.isEmpty, isTrue);
    });

    test('a song with nothing in common with the answers gets nothing', () async {
      final result = await LyricsService.withClient(_Lrclib(pagsamo).client).fetch(
        trackName: 'Completely Different Song',
        artistName: 'Someone Else',
        duration: const Duration(seconds: 200),
      );
      expect(result.lines, isEmpty);
    });
  });

  group('searchListings', () {
    test('lists what the typed text finds without filtering by artist', () async {
      final list = await LyricsService.withClient(_Lrclib(beautiful).client).searchListings('beautiful things');
      expect(list, isNotEmpty);
      expect(list.any((c) => c.artistName == 'NewMelody'), isTrue, reason: 'the listener decides');
      expect(list.length, lessThanOrEqualTo(20));
    });

    test('empty text searches nothing', () async {
      final lrclib = _Lrclib(beautiful);
      expect(await LyricsService.withClient(lrclib.client).searchListings('   '), isEmpty);
      expect(lrclib.requests, isEmpty);
    });
  });

  group('resultFor', () {
    test('turns a picked listing into lyrics', () {
      final c = LrcCandidate.fromJson(pagsamo.first);
      final result = LyricsService.withClient(_Lrclib(const []).client).resultFor(c, duration: const Duration(seconds: 297));
      expect(result.synced, isTrue);
      expect(result.source?.id, c.id);
      expect(result.lines, isNotEmpty);
    });
  });

  group('gaps in the song', () {
    final service = LyricsService.withClient(MockClient((_) async => http.Response('', 404)));

    test('a long wordless stretch between two sung lines is kept as an empty line', () {
      final lines = service.parseLrc('[00:05.00] one\n[00:20.00] \n[00:40.00] two');
      expect(lines.map((l) => l.text), ['one', '', 'two']);
      expect(lines[1].milliseconds, 20000);
    });

    test('a short pause is not a gap', () {
      final lines = service.parseLrc('[00:05.00] one\n[00:08.00] \n[00:10.00] two');
      expect(lines.map((l) => l.text), ['one', 'two']);
    });

    test('an empty line at the very end, or before the first words, is not a gap', () {
      final lines = service.parseLrc('[00:00.00] \n[00:05.00] one\n[00:20.00] two\n[03:00.00] ');
      expect(lines.map((l) => l.text), ['one', 'two']);
    });
  });
}
