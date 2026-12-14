// The state behind the search page: suggestions that wait for typing to pause,
// searches that are kept, and answers that arrive too late being dropped.

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:kuro_music/models/search_results.dart';
import 'package:kuro_music/providers/search_session.dart';
import 'package:kuro_music/services/storage_service.dart';
import 'package:kuro_music/services/yt_music_next_client.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _page = '''
<html><script>ytcfg.set({"INNERTUBE_API_KEY":"test-key","INNERTUBE_CONTEXT_CLIENT_VERSION":"1.20260101.00.00","VISITOR_DATA":"visitor-1"});</script></html>
''';

String _fixture(String name) => File('test/fixtures/$name.json').readAsStringSync();

http.Response _json(String body) => http.Response.bytes(utf8.encode(body), 200, headers: {'content-type': 'application/json'});

/// A search service whose answers can be held back and made to fail.
class _Service {
  final suggested = <String>[];
  final searched = <String>[];
  final filters = <String?>[];
  final Map<String, Completer<void>> gates = {};
  bool failSearch = false;
  bool failSuggest = false;

  YtMusicNextClient makeClient() => YtMusicNextClient(
        httpClient: MockClient((request) async {
          if (request.method == 'GET') return http.Response(_page, 200);
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          if (request.url.path.endsWith('/music/get_search_suggestions')) {
            final input = body['input'] as String;
            suggested.add(input);
            await gates['suggest:$input']?.future;
            if (failSuggest) return http.Response('error', 400);
            return _json(_fixture('yt_search_suggestions'));
          }
          final query = body['query'] as String;
          searched.add(query);
          filters.add(body['params'] as String?);
          await gates['search:$query']?.future;
          if (failSearch) return http.Response('error', 400);
          final params = body['params'] as String?;
          return _json(_fixture(switch (params) {
            null => 'yt_search_all_artist',
            'EgWKAQIIAWoMEA4QChADEAQQCRAF' => 'yt_search_songs',
            _ => 'yt_search_albums',
          }));
        }),
        timeout: const Duration(seconds: 2),
        retryDelay: Duration.zero,
      );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late _Service service;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    StorageService().resetForTesting();
    service = _Service();
  });

  SearchSession makeSession() {
    final session = SearchSession(client: service.makeClient(), suggestDelay: const Duration(milliseconds: 30));
    addTearDown(session.dispose);
    return session;
  }

  Future<void> pause([int ms = 120]) => Future<void>.delayed(Duration(milliseconds: ms));

  group('keeping searches', () {
    test('a search goes first, and one that differs only in case or spacing replaces the old', () {
      expect(SearchSession.withRecent(['a', 'Arthur  Nery', 'b'], ' arthur nery '), ['arthur nery', 'a', 'b']);
    });

    test('at most five are kept, the oldest dropped', () {
      final many = [for (var i = 0; i < 5; i++) 'q$i'];
      final next = SearchSession.withRecent(many, 'new');
      expect(next, hasLength(5));
      expect(next.first, 'new');
      expect(next, isNot(contains('q4')));
    });

    test('a longer list kept earlier is cut to five when loaded', () async {
      await StorageService().saveRecentSearches([for (var i = 0; i < 12; i++) 'q$i']);
      final session = makeSession();
      await session.load();
      expect(session.recents, ['q0', 'q1', 'q2', 'q3', 'q4']);
    });
  });

  group('merging suggestions', () {
    test('kept searches that start with the letters come first, then the service\'s, without repeats', () {
      final merged = SearchSession.mergeSuggestions(
        'art',
        ['arthur nery', 'maki', 'Art Pepper'],
        ['arthur nery', 'artists 2026', 'ART PEPPER'],
      );
      expect(merged, ['arthur nery', 'Art Pepper', 'artists 2026']);
    });

    test('what is typed is not offered back as a suggestion of itself from the kept ones', () {
      expect(SearchSession.mergeSuggestions('maki', ['maki'], const []), isEmpty);
    });

    test('at most eight', () {
      final merged = SearchSession.mergeSuggestions('a', const [], [for (var i = 0; i < 20; i++) 'a$i']);
      expect(merged, hasLength(SearchSession.maxSuggestions));
    });
  });

  group('typing', () {
    test('shows matching kept searches at once and the service\'s once typing pauses', () async {
      await StorageService().saveRecentSearches(['arthur nery live']);
      final session = makeSession();
      await session.load();

      session.onInput('arthur');
      expect(session.phase, SearchPhase.typing);
      expect(session.suggestions, ['arthur nery live'], reason: 'no waiting for the network');
      expect(service.suggested, isEmpty);

      await pause();
      expect(service.suggested, ['arthur']);
      expect(session.suggestions.first, 'arthur nery live');
      expect(session.suggestions.length, greaterThan(1));
    });

    test('quick typing asks the service once, for the last letters', () async {
      final session = makeSession();
      for (final t in ['a', 'ar', 'art', 'arth']) {
        session.onInput(t);
        await pause(5);
      }
      await pause();
      expect(service.suggested, ['arth']);
    });

    test('an answer for letters since replaced is dropped', () async {
      service.gates['suggest:a'] = Completer<void>();
      final session = makeSession();
      session.onInput('a');
      await pause();
      expect(service.suggested, ['a']);

      session.onInput('ab');
      await pause();
      final fresh = List.of(session.suggestions);

      service.gates['suggest:a']!.complete();
      await pause();
      expect(session.suggestions, fresh);
    });

    test('failing to get suggestions leaves the kept ones and no error', () async {
      service.failSuggest = true;
      await StorageService().saveRecentSearches(['maki']);
      final session = makeSession();
      await session.load();
      session.onInput('ma');
      await pause();
      expect(session.suggestions, ['maki']);
      expect(session.phase, SearchPhase.typing);
    });

    test('emptying the field goes back to the kept searches', () async {
      final session = makeSession();
      session.onInput('a');
      session.onInput('  ');
      expect(session.phase, SearchPhase.idle);
      expect(session.suggestions, isEmpty);
    });
  });

  group('searching', () {
    test('runs the search, shows the results and keeps the words', () async {
      final session = makeSession();
      session.onInput('arthur nery');
      await session.submit();

      expect(session.phase, SearchPhase.done);
      expect(session.query, 'arthur nery');
      expect(session.results.isEmpty, isFalse);
      expect(session.recents, ['arthur nery']);
      expect(await StorageService().loadRecentSearches(), ['arthur nery']);
      expect(session.suggestions, isEmpty);
    });

    test('a blank search does nothing', () async {
      final session = makeSession();
      await session.submit('   ');
      expect(session.phase, SearchPhase.idle);
      expect(service.searched, isEmpty);
    });

    test('loads the kept searches from the last time', () async {
      await StorageService().saveRecentSearches(['maki', 'bini']);
      final session = makeSession();
      await session.load();
      expect(session.recents, ['maki', 'bini']);
    });

    test('a failed search says so, and trying again can succeed', () async {
      service.failSearch = true;
      final session = makeSession();
      await session.submit('arthur nery');
      expect(session.phase, SearchPhase.failed);

      service.failSearch = false;
      await session.retry();
      expect(session.phase, SearchPhase.done);
    });

    test('an answer to an older search does not replace a newer one', () async {
      service.gates['search:first'] = Completer<void>();
      final session = makeSession();
      final slow = session.submit('first');
      await pause(30);
      await session.submit('second');
      expect(session.query, 'second');

      service.gates['search:first']!.complete();
      await slow;
      expect(session.query, 'second');
      expect(session.phase, SearchPhase.done);
      expect(session.results.top, isNotNull);
    });

    test('choosing a kind searches again for it, and "All" for everything', () async {
      final session = makeSession();
      await session.submit('arthur nery');
      await session.setFilter(SearchFilter.songs);

      expect(session.filter, SearchFilter.songs);
      expect(service.filters.last, 'EgWKAQIIAWoMEA4QChADEAQQCRAF');
      expect(session.results.songs, isNotEmpty);

      await session.setFilter(SearchFilter.songs);
      expect(service.searched.length, 3, reason: 'two for All and one for songs; the same choice asks nothing');
    });

    test('choosing a kind before searching only remembers it', () async {
      final session = makeSession();
      await session.setFilter(SearchFilter.albums);
      expect(session.filter, SearchFilter.albums);
      expect(service.searched, isEmpty);
      expect(session.phase, SearchPhase.idle);
    });

    test('clear goes back to the start and drops a search still on its way', () async {
      service.gates['search:slow'] = Completer<void>();
      final session = makeSession();
      final pending = session.submit('slow');
      await pause(30);
      session.clear();
      service.gates['search:slow']!.complete();
      await pending;

      expect(session.phase, SearchPhase.idle);
      expect(session.query, isEmpty);
      expect(session.results.isEmpty, isTrue);
    });
  });

  group('the kept searches', () {
    test('one can be removed, and all can be cleared, and it is saved', () async {
      await StorageService().saveRecentSearches(['a', 'b', 'c']);
      final session = makeSession();
      await session.load();

      await session.removeRecent('b');
      expect(session.recents, ['a', 'c']);
      expect(await StorageService().loadRecentSearches(), ['a', 'c']);

      await session.clearRecents();
      expect(session.recents, isEmpty);
      expect(await StorageService().loadRecentSearches(), isEmpty);
    });
  });
}
