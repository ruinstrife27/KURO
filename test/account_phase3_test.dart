// What the signed-in account is used for beyond the library copy: playing
// age-restricted songs as the account, the YouTube history in the picks, and
// the optional like write-back. Everything here is local: fake cookies, a fake
// HTTP client and fake sources.
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:kuro_music/models/song_model.dart';
import 'package:kuro_music/providers/account_feed_provider.dart';
import 'package:kuro_music/providers/account_options_provider.dart';
import 'package:kuro_music/providers/library_provider.dart';
import 'package:kuro_music/services/account_bridge.dart';
import 'package:kuro_music/services/music_service.dart';
import 'package:kuro_music/services/storage_service.dart';
import 'package:kuro_music/services/yt_account.dart';
import 'package:kuro_music/services/yt_music_home_parser.dart';
import 'package:kuro_music/services/yt_music_next_client.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:youtube_explode_dart/youtube_explode_dart.dart'
    show VideoUnplayableException;

import 'support/fake_account_cookies.dart';

SongModel _song(String id, {String artist = 'Aki'}) => SongModel(
  id: id,
  title: 'Song $id',
  artist: artist,
  thumbnailUrl: '',
  duration: const Duration(minutes: 3),
);

const _page = '''
<html><script>ytcfg.set({"INNERTUBE_API_KEY":"k","INNERTUBE_CONTEXT_CLIENT_VERSION":"1.1","VISITOR_DATA":"v"});</script></html>
''';

/// A history page in the layout YouTube Music uses: one shelf per day.
String _historyPage(Map<String, List<String>> days) {
  Map<String, dynamic> row(String id) => {
    'musicResponsiveListItemRenderer': {
      'flexColumns': [
        {
          'musicResponsiveListItemFlexColumnRenderer': {
            'text': {
              'runs': [
                {
                  'text': 'Song $id',
                  'navigationEndpoint': {
                    'watchEndpoint': {'videoId': id},
                  },
                },
              ],
            },
          },
        },
        {
          'musicResponsiveListItemFlexColumnRenderer': {
            'text': {
              'runs': [
                {'text': 'Aki'},
              ],
            },
          },
        },
      ],
    },
  };
  return jsonEncode({
    'contents': {
      'sections': [
        for (final e in days.entries)
          {
            'musicShelfRenderer': {
              'title': {
                'runs': [
                  {'text': e.key},
                ],
              },
              'contents': [for (final id in e.value) row(id)],
            },
          },
      ],
    },
  });
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    StorageService().resetForTesting();
  });

  group('sign-in headers for another site', () {
    final now = DateTime.utc(2026, 1, 1);

    test('the hash is made for the site it is sent to', () {
      final music = YtAuth.headers('SAPISID=abc', now);
      final player = YtAuth.headers(
        'SAPISID=abc',
        now,
        origin: 'https://www.youtube.com',
      );
      expect(music!['X-Origin'], YtAuth.origin);
      expect(player!['X-Origin'], 'https://www.youtube.com');
      expect(player['Authorization'], isNot(music['Authorization']));
      expect(player['Authorization'], startsWith('SAPISIDHASH '));
    });

    test('YtAccountProvider hands out headers for either site', () async {
      final account = YtAccountProvider(
        cookies: FakeAccountCookies(value: FakeAccountCookies.signedIn),
        observeLifecycle: false,
        clock: () => now,
      );
      addTearDown(account.dispose);
      final player = await account.authHeaders(
        origin: AccountBridge.playerOrigin,
      );
      expect(player!['X-Origin'], AccountBridge.playerOrigin);
    });
  });

  group('MusicService with an age-restricted song and an account', () {
    late MusicService service;

    VideoUnplayableException ageCheck() => VideoUnplayableException(
      "Video 'orig' is unplayable.\nReason: Sign in to confirm your age",
    );

    setUp(() => service = MusicService.testable());

    test(
      'the account opens the song itself, no other upload is searched',
      () async {
        var searched = false;
        service.directResolveForTesting = (id) async => throw ageCheck();
        service.accountResolveForTesting = (id) async => ['https://stream/$id'];
        service.alternateSearchForTesting = (q) async {
          searched = true;
          return [];
        };

        final urls = await service.resolveAudioStreamCandidates(
          'orig',
          title: 'Song',
          artist: 'Aki',
        );

        expect(urls, ['https://stream/orig']);
        expect(searched, isFalse);
        expect(service.alternateOf('orig'), isNull);
        expect(service.failureFor('orig'), isNull, reason: 'it plays now');
      },
    );

    test(
      'when the account cannot open it either, the other upload is tried',
      () async {
        service.directResolveForTesting = (id) async {
          if (id == 'orig') throw ageCheck();
          return ['https://stream/$id'];
        };
        service.accountResolveForTesting = (id) async =>
            throw StateError('refused');
        service.alternateSearchForTesting = (q) async => [
          _song(
            'vis',
            artist: 'Aki',
          ).copyWith(title: 'Song (Official Visualizer)'),
        ];

        final urls = await service.resolveAudioStreamCandidates(
          'orig',
          title: 'Song',
          artist: 'Aki',
          duration: const Duration(minutes: 3),
        );

        expect(urls, ['https://stream/vis']);
        expect(service.alternateOf('orig')?.id, 'vis');
      },
    );

    test('signed out (no headers) the account is never asked', () async {
      var asked = false;
      service.directResolveForTesting = (id) async => throw ageCheck();
      service.accountHeaders = () async {
        asked = true;
        return null;
      };
      service.alternateSearchForTesting = (q) async => [];

      final urls = await service.resolveAudioStreamCandidates(
        'orig',
        title: 'Song',
        artist: 'Aki',
      );

      expect(asked, isTrue, reason: 'the headers are looked for');
      expect(urls, isEmpty);
      expect(service.failureFor('orig'), isNotNull);
    });

    test(
      'a song that is merely unavailable does not use the account',
      () async {
        var used = false;
        service.directResolveForTesting = (id) async =>
            throw VideoUnplayableException(
              "Video 'orig' is unplayable.\nReason: Video unavailable",
            );
        service.accountResolveForTesting = (id) async {
          used = true;
          return ['https://stream/$id'];
        };
        service.alternateSearchForTesting = (q) async => [];

        await service.resolveAudioStreamCandidates('orig', title: 'Song');
        expect(used, isFalse);
      },
    );
  });

  group('AccountOptions', () {
    test(
      'reading is on, sending likes is off, until the listener says',
      () async {
        final options = AccountOptions();
        addTearDown(options.dispose);
        await Future<void>.delayed(const Duration(milliseconds: 20));
        expect(options.ageWithAccount, isTrue);
        expect(options.useHistory, isTrue);
        expect(options.sendLikes, isFalse);
      },
    );

    test('a choice is kept for next time', () async {
      final first = AccountOptions();
      await Future<void>.delayed(const Duration(milliseconds: 20));
      await first.setSendLikes(true);
      await first.setUseHistory(false);
      first.dispose();

      final second = AccountOptions();
      addTearDown(second.dispose);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(second.sendLikes, isTrue);
      expect(second.useHistory, isFalse);
      expect(second.ageWithAccount, isTrue);
    });
  });

  group('liking a song', () {
    late LibraryProvider library;

    setUp(() async {
      library = LibraryProvider();
      await library.loadLibraryData();
      addTearDown(library.dispose);
    });

    test('tells the app, for a like and for an un-like', () async {
      final seen = <String>[];
      library.onFavoriteChanged = (song, liked) =>
          seen.add('${song.id}:$liked');
      await library.toggleFavorite(_song('a'));
      await library.toggleFavorite(_song('a'));
      expect(seen, ['a:true', 'a:false']);
    });

    test('songs copied in from YouTube are not sent back', () async {
      final seen = <String>[];
      library.onFavoriteChanged = (song, liked) => seen.add(song.id);
      await library.importYoutube(
        songs: [_song('a'), _song('b')],
        playlists: const [],
      );
      expect(seen, isEmpty);
    });
  });

  group('AccountBridge', () {
    late FakeAccountCookies cookies;
    late YtAccountProvider account;
    late AccountOptions options;
    late LibraryProvider library;
    late List<http.Request> posts;
    late int failuresLeft;
    late AccountBridge bridge;

    setUp(() async {
      cookies = FakeAccountCookies(value: FakeAccountCookies.signedIn);
      account = YtAccountProvider(cookies: cookies, observeLifecycle: false);
      await account.refresh();
      options = AccountOptions();
      await Future<void>.delayed(const Duration(milliseconds: 20));
      library = LibraryProvider();
      await library.loadLibraryData();
      posts = [];
      failuresLeft = 0;
      final client = YtMusicNextClient(
        retryDelay: Duration.zero,
        httpClient: MockClient((request) async {
          if (request.method == 'GET') return http.Response(_page, 200);
          posts.add(request);
          if (failuresLeft > 0) {
            failuresLeft--;
            return http.Response('{}', 400);
          }
          return http.Response('{"responseContext":{}}', 200);
        }),
      );
      bridge = AccountBridge(
        client: client,
        music: MusicService.testable(),
        retryAfter: Duration.zero,
      )..bind(account, options, library);
      addTearDown(() {
        account.dispose();
        options.dispose();
        library.dispose();
      });
    });

    test('does nothing while sending likes is off', () async {
      await bridge.sendLike(_song('a'), true);
      expect(posts, isEmpty);
    });

    test('likes on YouTube once the listener switched it on', () async {
      await options.setSendLikes(true);
      await bridge.sendLike(_song('a'), true);
      expect(posts, hasLength(1));
      expect(posts.single.url.path, endsWith('/like/like'));
      expect(jsonDecode(posts.single.body)['target'], {'videoId': 'a'});
      expect(posts.single.headers['Authorization'], startsWith('SAPISIDHASH '));
      expect(bridge.sent, 1);
    });

    test('an un-like removes the like', () async {
      await options.setSendLikes(true);
      await bridge.sendLike(_song('a'), false);
      expect(posts.single.url.path, endsWith('/like/removelike'));
    });

    test('a like in the library is passed on through the hook', () async {
      await options.setSendLikes(true);
      await library.toggleFavorite(_song('z'));
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(posts.map((p) => p.url.path.split('/').last), ['like']);
    });

    test('nothing is sent while signed out', () async {
      await options.setSendLikes(true);
      await account.signOut();
      await bridge.sendLike(_song('a'), true);
      expect(posts, isEmpty);
    });

    test('one failure is tried again; two are logged, not thrown', () async {
      await options.setSendLikes(true);
      failuresLeft = 1;
      await bridge.sendLike(_song('a'), true);
      expect(bridge.sent, 1, reason: 'the second try went through');

      posts.clear();
      failuresLeft = 99;
      await bridge.sendLike(_song('b'), true);
      expect(bridge.lastError, isNotNull);
    });

    test('the player headers need an account and the switch', () async {
      expect(
        (await bridge.playerHeaders())!['X-Origin'],
        AccountBridge.playerOrigin,
      );
      await options.setAgeWithAccount(false);
      expect(await bridge.playerHeaders(), isNull);
      await options.setAgeWithAccount(true);
      await account.signOut();
      expect(await bridge.playerHeaders(), isNull);
    });
  });

  group('history', () {
    test(
      'the client reads the days as one list, newest first, no repeats',
      () async {
        final bodies = <Map<String, dynamic>>[];
        final client = YtMusicNextClient(
          httpClient: MockClient((request) async {
            if (request.method == 'GET') return http.Response(_page, 200);
            bodies.add(jsonDecode(request.body) as Map<String, dynamic>);
            return http.Response.bytes(
              utf8.encode(
                _historyPage({
                  'Today': ['a', 'b'],
                  'Yesterday': ['b', 'c'],
                }),
              ),
              200,
            );
          }),
        );
        final songs = await client.history({'Authorization': 'x'});
        expect(songs.map((s) => s.id), ['a', 'b', 'c']);
        expect(bodies.single['browseId'], 'FEmusic_history');
      },
    );

    test('the home parser keeps the day titles apart', () {
      final shelves = YtMusicHomeParser.shelves(
        jsonDecode(
          _historyPage({
            'Today': ['a'],
            'Yesterday': ['c'],
          }),
        ),
      );
      expect(shelves.map((s) => s.title), ['Today', 'Yesterday']);
    });

    Future<YtAccountProvider> signedIn() async {
      final account = YtAccountProvider(
        cookies: FakeAccountCookies(value: FakeAccountCookies.signedIn),
        observeLifecycle: false,
      );
      await account.refresh();
      addTearDown(account.dispose);
      return account;
    }

    test('Home gets a row of what was played, when allowed', () async {
      final account = await signedIn();
      final feed = AccountFeedProvider(
        loader: (_) async => [
          AccountShelf(title: 'Quick picks', songs: [_song('q')]),
        ],
        historyLoader: (_) async => [_song('h1'), _song('h2')],
      );
      addTearDown(feed.dispose);
      feed.sync(account);
      await Future<void>.delayed(const Duration(milliseconds: 30));

      expect(feed.shelves.map((s) => s.title), [
        'Quick picks',
        'Recently played on YouTube',
      ]);
      expect(feed.history.map((s) => s.id), ['h1', 'h2']);
      expect(feed.historyStatus, '2 songs');
    });

    test(
      'switching it off hides it and forgets it; on brings it back',
      () async {
        final account = await signedIn();
        var reads = 0;
        final feed = AccountFeedProvider(
          loader: (_) async => const [],
          historyLoader: (_) async {
            reads++;
            return [_song('h1')];
          },
        );
        addTearDown(feed.dispose);
        feed.sync(account);
        await Future<void>.delayed(const Duration(milliseconds: 30));
        expect(feed.history, isNotEmpty);

        feed.sync(account, useHistory: false);
        expect(feed.history, isEmpty);
        expect(feed.shelves, isEmpty);

        feed.sync(account);
        await Future<void>.delayed(const Duration(milliseconds: 30));
        expect(feed.history.map((s) => s.id), ['h1']);
        expect(reads, 2);
      },
    );

    test('with history off it is not even asked for', () async {
      final account = await signedIn();
      var reads = 0;
      final feed = AccountFeedProvider(
        loader: (_) async => const [],
        historyLoader: (_) async {
          reads++;
          return [_song('h1')];
        },
      );
      addTearDown(feed.dispose);
      feed.sync(account, useHistory: false);
      await Future<void>.delayed(const Duration(milliseconds: 30));
      expect(reads, 0);
      expect(feed.history, isEmpty);
    });

    test('signing out empties it', () async {
      final account = await signedIn();
      final feed = AccountFeedProvider(
        loader: (_) async => const [],
        historyLoader: (_) async => [_song('h1')],
      );
      addTearDown(feed.dispose);
      feed.sync(account);
      await Future<void>.delayed(const Duration(milliseconds: 30));
      await account.signOut();
      feed.sync(account);
      expect(feed.history, isEmpty);
      expect(feed.shelves, isEmpty);
    });

    test('a failed history read leaves the rest alone and says why', () async {
      final account = await signedIn();
      final feed = AccountFeedProvider(
        loader: (_) async => [
          AccountShelf(title: 'Quick picks', songs: [_song('q')]),
        ],
        historyLoader: (_) async => throw StateError('nope'),
      );
      addTearDown(feed.dispose);
      feed.sync(account);
      await Future<void>.delayed(const Duration(milliseconds: 30));
      expect(feed.shelves.map((s) => s.title), ['Quick picks']);
      expect(feed.historyStatus, startsWith('Failed'));
    });
  });
}
