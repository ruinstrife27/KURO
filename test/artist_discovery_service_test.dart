// ArtistDiscoveryService against a fake HTTP client serving the fixtures:
// what it asks for, what it saves, and how it behaves when the network fails.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:kuro_music/models/artist_hit.dart';
import 'package:kuro_music/models/artist_suggestion.dart';
import 'package:kuro_music/models/followed_artist.dart';
import 'package:kuro_music/models/song_model.dart';
import 'package:kuro_music/services/artist_discovery_service.dart';
import 'package:kuro_music/services/priority_artists.dart';
import 'package:kuro_music/services/storage_service.dart';
import 'package:kuro_music/services/yt_music_next_client.dart';

String _fixtureText(String name) =>
    File('test/fixtures/$name').readAsStringSync();

const _page = '''
<html><script>ytcfg.set({"INNERTUBE_API_KEY":"test-key","INNERTUBE_CONTEXT_CLIENT_VERSION":"1.20260101.00.00","VISITOR_DATA":"visitor-1"});</script></html>
''';

http.Response _json(String body, [int status = 200]) => http.Response.bytes(
  utf8.encode(body),
  status,
  headers: {'content-type': 'application/json'},
);

SongModel _song(String id, String artist) => SongModel(
  id: id,
  title: 'Song $id',
  artist: artist,
  thumbnailUrl: '',
  duration: const Duration(minutes: 3),
);

class _Fake {
  final List<Map<String, dynamic>> posts = [];

  /// Browse ids that answer with an error.
  final Set<String> failing = {};
  bool offline = false;

  int get seedLookups => posts.where((p) => p.containsKey('videoId')).length;
  int get artistFetches => posts.where((p) => p.containsKey('browseId')).length;

  MockClient get client => MockClient((request) async {
    if (offline) throw const SocketException('offline');
    if (request.method == 'GET') return http.Response(_page, 200);
    final body = jsonDecode(request.body) as Map<String, dynamic>;
    posts.add(body);
    if (body.containsKey('browseId')) {
      if (failing.contains(body['browseId'])) return _json('{}', 404);
      return _json(_fixtureText('yt_browse_artist_full.json'));
    }
    return _json(_fixtureText('yt_next_seed.json'));
  });
}

/// A new service (and so a new client with an empty page cache) on shared
/// storage, as after an app restart.
ArtistDiscoveryService _service(
  _Fake fake, {
  DateTime Function()? clock,
  List<PriorityArtist> priority = const [],
  Future<List<SongModel>> Function(String query)? search,
  Future<List<ArtistHit>> Function(String query)? artistSearch,
}) => ArtistDiscoveryService(
  client: YtMusicNextClient(
    httpClient: fake.client,
    timeout: const Duration(seconds: 2),
    retryDelay: Duration.zero,
  ),
  clock: clock,
  priority: priority,
  search: search ?? (_) async => const [],
  artistSearch: artistSearch ?? (_) async => const [],
);

final _history = [
  _song('r1', 'Rex Orange County'),
  _song('r2', 'Rex Orange County'),
];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    StorageService().resetForTesting();
  });

  test('needs listening history: with none it asks for nothing', () async {
    final fake = _Fake();
    final out = await _service(
      fake,
    ).load(favorites: const [], history: const []);
    expect(out, isEmpty);
    expect(fake.posts, isEmpty);
  });

  test(
    'suggests the artists similar to the listener\'s, with the reason',
    () async {
      final fake = _Fake();
      final out = await _service(
        fake,
      ).load(favorites: const [], history: _history);

      expect(out, isNotEmpty);
      expect(out.map((s) => s.name), contains('The Walters'));
      expect(out.every((s) => s.becauseOf == 'Rex Orange County'), isTrue);
      expect(out.every((s) => s.browseId.startsWith('UC')), isTrue);
      final walters = out.firstWhere((s) => s.name == 'The Walters');
      expect(walters.audience, '68.1M monthly audience');
      expect(walters.thumbnailUrl, startsWith('https://'));
    },
  );

  test('does not suggest artists the listener already loves', () async {
    final fake = _Fake();
    final loved = [for (var i = 0; i < 6; i++) _song('w$i', 'The Walters')];
    final out = await _service(
      fake,
    ).load(favorites: const [], history: [..._history, ...loved]);
    expect(out.map((s) => s.name), isNot(contains('The Walters')));
  });

  group('withoutKnown', () {
    final list = [
      for (final n in ['The Walters', 'Beach Fossils', 'Boy Pablo'])
        ArtistSuggestion(name: n, browseId: 'UC_$n', becauseOf: 'Rex Orange County'),
    ];
    List<ArtistSuggestion> filter({List<SongModel> favorites = const [], List<SongModel> history = const [], List<FollowedArtist> followed = const []}) =>
        ArtistDiscoveryService().withoutKnown(list, favorites: favorites, history: history, followed: followed);

    test('keeps everything for a listener who has not met them', () {
      expect(filter(history: _history), same(list));
    });

    test('drops an artist played three times, and keeps one played twice', () {
      final out = filter(history: [for (var i = 0; i < 3; i++) _song('w$i', 'The Walters'), for (var i = 0; i < 2; i++) _song('b$i', 'Beach Fossils')]);
      expect(out.map((s) => s.name), ['Beach Fossils', 'Boy Pablo']);
    });

    test('drops an artist favourited enough, or followed', () {
      final favourite = filter(favorites: [for (var i = 0; i < 2; i++) _song('f$i', 'Boy Pablo')]);
      expect(favourite.map((s) => s.name), ['The Walters', 'Beach Fossils']);
      final followed = filter(followed: [const FollowedArtist(browseId: 'UC_The Walters', name: 'The Walters')]);
      expect(followed.map((s) => s.name), ['Beach Fossils', 'Boy Pablo']);
    });

    test('an empty list stays empty', () {
      expect(ArtistDiscoveryService().withoutKnown(const [], favorites: const [], history: _history), isEmpty);
    });
  });

  test('saves the list and the artist page it found', () async {
    final fake = _Fake();
    await _service(fake).load(favorites: const [], history: _history);

    final saved = (await StorageService().loadArtistSuggestions())!;
    expect(saved.items, isNotEmpty);
    expect(saved.signature, 'rex orange county');
    expect(
      (await StorageService().loadArtistIds())['rex orange county'],
      startsWith('UC'),
    );
  });

  test(
    'reuses the saved list while it is fresh and the taste is the same',
    () async {
      final fake = _Fake();
      final first = await _service(
        fake,
      ).load(favorites: const [], history: _history);
      final requests = fake.posts.length;

      final again = await _service(
        fake,
      ).load(favorites: const [], history: _history);
      expect(
        fake.posts.length,
        requests,
        reason: 'a fresh install of the service asked for nothing',
      );
      expect(again.map((s) => s.browseId), first.map((s) => s.browseId));
    },
  );

  test('fetches again after the list has expired', () async {
    final fake = _Fake();
    var now = DateTime(2026, 1, 1, 12);
    await _service(
      fake,
      clock: () => now,
    ).load(favorites: const [], history: _history);
    final requests = fake.posts.length;

    now = now.add(ArtistDiscoveryService.cacheTtl + const Duration(minutes: 1));
    await _service(
      fake,
      clock: () => now,
    ).load(favorites: const [], history: _history);
    expect(fake.posts.length, greaterThan(requests));
  });

  test('fetches again when the listener\'s top artists change', () async {
    final fake = _Fake();
    await _service(fake).load(favorites: const [], history: _history);
    final requests = fake.posts.length;

    final changed = [
      ..._history,
      _song('x1', 'Someone New'),
      _song('x2', 'Someone New'),
    ];
    await _service(fake).load(favorites: const [], history: changed);
    expect(fake.posts.length, greaterThan(requests));
  });

  test(
    'force fetches again, and the artist page id is not looked up twice',
    () async {
      final fake = _Fake();
      await _service(fake).load(favorites: const [], history: _history);
      expect(fake.seedLookups, 1);
      final fetches = fake.artistFetches;

      await _service(
        fake,
      ).load(favorites: const [], history: _history, force: true);
      expect(fake.artistFetches, greaterThan(fetches));
      expect(
        fake.seedLookups,
        1,
        reason: 'the artist id was saved the first time',
      );
    },
  );

  test('offline: the saved list is returned however old', () async {
    final fake = _Fake();
    var now = DateTime(2026, 1, 1);
    final first = await _service(
      fake,
      clock: () => now,
    ).load(favorites: const [], history: _history);

    fake.offline = true;
    now = now.add(const Duration(days: 30));
    final out = await _service(
      fake,
      clock: () => now,
    ).load(favorites: const [], history: _history);
    expect(out.map((s) => s.browseId), first.map((s) => s.browseId));
  });

  test(
    'offline with nothing saved gives an empty list, not an error',
    () async {
      final fake = _Fake()..offline = true;
      final out = await _service(
        fake,
      ).load(favorites: const [], history: _history);
      expect(out, isEmpty);
    },
  );

  test('one artist failing does not stop the others', () async {
    final fake = _Fake()..failing.add('UC_B');
    await StorageService().saveArtistIds({
      'rex orange county': 'UC_A',
      'band b': 'UC_B',
    });
    final history = [..._history, _song('b1', 'Band B'), _song('b2', 'Band B')];

    final out = await _service(
      fake,
    ).load(favorites: const [], history: history);
    expect(out, isNotEmpty);
    expect(out.every((s) => s.becauseOf == 'Rex Orange County'), isTrue);
  });

  test('a song uploaded by a fan channel does not seed suggestions', () async {
    final fake = _Fake();
    final history = [
      ..._history,
      _song('u1', '7clouds'),
      _song('u2', '7clouds'),
    ];

    final out = await _service(
      fake,
    ).load(favorites: const [], history: history);
    expect(out, isNotEmpty);
    expect(out.every((s) => s.becauseOf == 'Rex Orange County'), isTrue);
    final ids = await StorageService().loadArtistIds();
    expect(
      ids.containsKey('7clouds'),
      isFalse,
      reason: 'a page that is not theirs is not remembered',
    );
    expect(ids.containsKey('rex orange county'), isTrue);
  });

  test('only fan-channel songs give no suggestions', () async {
    final fake = _Fake();
    final out = await _service(fake).load(
      favorites: const [],
      history: [_song('u1', '7clouds'), _song('u2', '7clouds')],
    );
    expect(out, isEmpty);
  });

  test(
    'a followed artist seeds suggestions with no listening at all, using their known page',
    () async {
      final fake = _Fake();
      final out = await _service(fake).load(
        favorites: const [],
        history: const [],
        followed: const [
          FollowedArtist(browseId: 'UC_REX', name: 'Rex Orange County'),
        ],
      );

      expect(out, isNotEmpty);
      expect(out.every((s) => s.becauseOf == 'Rex Orange County'), isTrue);
      expect(fake.seedLookups, 0, reason: 'the page id is already known');
      expect(fake.posts.single['browseId'], 'UC_REX');
    },
  );

  test('a followed artist is not suggested', () async {
    final fake = _Fake();
    final out = await _service(fake).load(
      favorites: const [],
      history: _history,
      followed: const [FollowedArtist(browseId: 'UC_W', name: 'The Walters')],
    );
    expect(out, isNotEmpty);
    expect(out.map((s) => s.name), isNot(contains('The Walters')));
  });

  test('tasteSignature changes when an artist is followed or unfollowed', () {
    const rex = FollowedArtist(browseId: 'UC_REX', name: 'Rex Orange County');
    const air = FollowedArtist(browseId: 'UC_AIR', name: 'Air');
    String sig(List<FollowedArtist> f) => ArtistDiscoveryService.tasteSignature(
      favorites: const [],
      history: _history,
      followed: f,
    );
    expect(sig(const [air]), isNot(sig(const [])));
    expect(sig(const [rex]), sig(const []), reason: 'already a top artist');
    expect(sig(const [air, rex]), sig(const [rex, air]));
  });

  test('tasteSignature changes only with the top artists', () {
    String sig(List<SongModel> h) =>
        ArtistDiscoveryService.tasteSignature(favorites: const [], history: h);
    final base = sig(_history);
    expect(
      sig([_song('r3', 'Rex Orange County'), ..._history]),
      base,
      reason: 'another play of the same artist',
    );
    expect(
      sig([..._history, _song('x1', 'Other'), _song('x2', 'Other')]),
      isNot(base),
    );
    expect(sig(const []), '');
  });

  group('priority artists', () {
    // The artist page the fake serves is Rex Orange County's.
    const rex = PriorityArtist('Rex Orange County', PriorityTier.named);
    const walters = PriorityArtist('The Walters', PriorityTier.trending);
    var searches = <String>[];

    Future<List<SongModel>> search(String query) async {
      searches.add(query);
      if (query == 'Rex Orange County') {
        return [_song('p1', 'Rex Orange County')];
      }
      if (query == 'The Walters') return [_song('p2', 'The Walters')];
      return const [];
    }

    setUp(() => searches = []);

    test(
      'a listener with no history gets the priority artists, with their audience',
      () async {
        final fake = _Fake();
        final out = await _service(
          fake,
          priority: const [rex],
          search: search,
        ).load(favorites: const [], history: const []);

        expect(out.map((s) => s.name), ['Rex Orange County']);
        expect(out.single.becauseOf, isEmpty);
        expect(out.single.reason, out.single.audience);
        expect(out.single.audience, endsWith('monthly listeners'));
        expect(out.single.browseId, startsWith('UC'));
      },
    );

    test('builds each card once: the next load asks for nothing', () async {
      final fake = _Fake();
      await _service(
        fake,
        priority: const [rex],
        search: search,
      ).load(favorites: const [], history: const []);
      final requests = fake.posts.length;
      final searched = searches.length;

      final again = await _service(
        fake,
        priority: const [rex],
        search: search,
      ).load(favorites: const [], history: const []);
      expect(again.map((s) => s.name), ['Rex Orange County']);
      expect(fake.posts.length, requests);
      expect(searches.length, searched);
    });

    test('builds them again after a week', () async {
      final fake = _Fake();
      var now = DateTime(2026, 3, 1);
      await _service(
        fake,
        clock: () => now,
        priority: const [rex],
        search: search,
      ).load(favorites: const [], history: const []);
      final requests = fake.posts.length;

      now = now.add(
        ArtistDiscoveryService.priorityTtl + const Duration(minutes: 1),
      );
      // The artist id is remembered, so only the page is fetched again.
      await StorageService().saveArtistIds({});
      await _service(
        fake,
        clock: () => now,
        priority: const [rex],
        search: search,
      ).load(favorites: const [], history: const []);
      expect(fake.posts.length, greaterThan(requests));
    });

    test('an artist whose page belongs to someone else is left out', () async {
      final fake = _Fake();
      final out = await _service(
        fake,
        priority: const [walters],
        search: search,
      ).load(favorites: const [], history: const []);
      expect(out, isEmpty);
    });

    test(
      'an artist the search cannot find is left out, the others stay',
      () async {
        final fake = _Fake();
        const ghost = PriorityArtist('Nobody Here', PriorityTier.named);
        final out = await _service(
          fake,
          priority: const [ghost, rex],
          search: search,
        ).load(favorites: const [], history: const []);
        expect(out.map((s) => s.name), ['Rex Orange County']);
      },
    );

    test(
      'offline with nothing saved gives an empty row, not an error',
      () async {
        final fake = _Fake()..offline = true;
        final out = await _service(
          fake,
          priority: const [rex],
          search: search,
        ).load(favorites: const [], history: const []);
        expect(out, isEmpty);
      },
    );

    test('an artist the listener already follows is not offered back', () async {
      final fake = _Fake();
      final out = await _service(fake, priority: const [rex], search: search)
          .load(
            favorites: const [],
            history: const [],
            followed: const [
              FollowedArtist(browseId: 'UC_REX', name: 'Rex Orange County'),
            ],
          );
      // They are a seed now, so similar artists come, but never the artist themselves.
      expect(out.map((s) => s.name), isNot(contains('Rex Orange County')));
    });

    test(
      'with plenty of history of their own there are none, and nothing is searched',
      () async {
        final fake = _Fake();
        final plenty = [
          for (var i = 0; i < 70; i++) _song('r$i', 'Rex Orange County'),
        ];
        final out = await _service(
          fake,
          priority: const [walters],
          search: search,
        ).load(favorites: const [], history: plenty);
        expect(out, isNotEmpty);
        expect(out.every((s) => s.becauseOf == 'Rex Orange County'), isTrue);
        expect(searches, isEmpty);
      },
    );

    test(
      'the signature changes as the boost fades, and only when priority artists are on',
      () {
        final service = _service(_Fake(), priority: const [rex]);
        String sig(int plays) => service.signatureFor(
          favorites: const [],
          history: [
            for (var i = 0; i < plays; i++) _song('r$i', 'Rex Orange County'),
          ],
        );
        expect(sig(2), isNot(sig(30)));
        expect(sig(30), isNot(sig(70)));
        expect(sig(2), sig(5), reason: 'same step of the fade');

        final off = _service(_Fake());
        expect(
          off.signatureFor(favorites: const [], history: _history),
          ArtistDiscoveryService.tasteSignature(
            favorites: const [],
            history: _history,
          ),
        );
      },
    );

    test(
      'finds the artist page with the artist search, with no song search at all',
      () async {
        final fake = _Fake();
        final out = await _service(
          fake,
          priority: const [rex],
          search: search,
          artistSearch: (q) async => [
            const ArtistHit(name: 'Rex Orange', browseId: 'UC_wrong'),
            const ArtistHit(
              name: 'Rex Orange County',
              browseId: 'UC_rex',
              audience: '3M monthly audience',
            ),
          ],
        ).load(favorites: const [], history: const []);
        expect(out.map((s) => s.name), ['Rex Orange County']);
        expect(searches, isEmpty, reason: 'the artist search was enough');
      },
    );

    test(
      'falls back to a song search when the artist search finds nobody, or fails',
      () async {
        final none = await _service(
          _Fake(),
          priority: const [rex],
          search: search,
        ).load(favorites: const [], history: const []);
        expect(none.map((s) => s.name), ['Rex Orange County']);
        expect(searches, ['Rex Orange County']);

        searches = [];
        SharedPreferences.setMockInitialValues({});
        StorageService().resetForTesting();
        final failed = await _service(
          _Fake(),
          priority: const [rex],
          search: search,
          artistSearch: (_) async => throw StateError('offline'),
        ).load(favorites: const [], history: const []);
        expect(failed.map((s) => s.name), ['Rex Orange County']);
      },
    );
  });
}
