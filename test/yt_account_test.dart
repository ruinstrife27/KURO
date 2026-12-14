// Signing in with a Google account for YouTube Music: the cookie and hash
// helpers, the sign-in state, the personal home it unlocks, and the rule that
// the sign-in headers are sent with that one request and no other.
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:kuro_music/models/song_model.dart';
import 'package:kuro_music/providers/account_feed_provider.dart';
import 'package:kuro_music/services/yt_account.dart';
import 'package:kuro_music/services/yt_music_home_parser.dart';
import 'package:kuro_music/services/yt_music_next_client.dart';

import 'support/fake_account_cookies.dart';

const _page =
    '<html><script>ytcfg.set({"INNERTUBE_API_KEY":"k","INNERTUBE_CONTEXT_CLIENT_VERSION":"1.2","VISITOR_DATA":"v"});</script></html>';

SongModel _song(String id) => SongModel(
  id: id,
  title: 'Song $id',
  artist: 'Artist',
  thumbnailUrl: '',
  duration: const Duration(minutes: 3),
);

Map<String, Object?> _listItem(String id, String title, List<String> sub) => {
  'musicResponsiveListItemRenderer': {
    'flexColumns': [
      {
        'musicResponsiveListItemFlexColumnRenderer': {
          'text': {
            'runs': [
              {
                'text': title,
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
              for (final s in sub) {'text': s},
            ],
          },
        },
      },
    ],
  },
};

Map<String, Object?> _card(String id, String title, List<String> sub) => {
  'musicTwoRowItemRenderer': {
    'title': {
      'runs': [
        {'text': title},
      ],
    },
    'subtitle': {
      'runs': [
        for (final s in sub) {'text': s},
      ],
    },
    'navigationEndpoint': {
      'watchEndpoint': {'videoId': id},
    },
  },
};

void main() {
  group('cookies and the hash', () {
    test('reads a cookie by its exact name', () {
      const header = 'SID=1; SAPISID=abc; __Secure-3PAPISID=zzz; HSID=h';
      expect(YtAuth.cookie(header, 'SAPISID'), 'abc');
      expect(YtAuth.cookie(header, 'PISID'), isNull);
      expect(YtAuth.cookie('', 'SAPISID'), isNull);
      expect(YtAuth.cookie('SAPISID=', 'SAPISID'), isNull);
    });

    test('SAPISID is used, and the secure copy when it is missing', () {
      expect(YtAuth.sapisid('SAPISID=abc; __Secure-3PAPISID=zzz'), 'abc');
      expect(YtAuth.sapisid('__Secure-3PAPISID=zzz'), 'zzz');
      expect(YtAuth.sapisid('__Secure-1PAPISID=one'), 'one');
      expect(YtAuth.sapisid('SID=1'), isNull);
    });

    test(
      'the hash is the seconds, then the sha1 of seconds, id and origin',
      () {
        final at = DateTime.fromMillisecondsSinceEpoch(1700000000 * 1000);
        expect(
          YtAuth.sapisidHash('abc', at),
          'SAPISIDHASH 1700000000_2f3ec011e870f3fbd0238c090c2062c208cead32',
        );
      },
    );

    test('headers need a sign-in cookie', () {
      final at = DateTime.fromMillisecondsSinceEpoch(1700000000 * 1000);
      expect(YtAuth.headers(null, at), isNull);
      expect(YtAuth.headers('', at), isNull);
      expect(YtAuth.headers('SID=1', at), isNull);

      final headers = YtAuth.headers('SAPISID=abc; SID=1', at)!;
      expect(headers['Cookie'], 'SAPISID=abc; SID=1');
      expect(headers['Authorization'], startsWith('SAPISIDHASH 1700000000_'));
      expect(headers['X-Goog-AuthUser'], '0');
      expect(headers['X-Origin'], 'https://music.youtube.com');
    });
  });

  group('the sign-in state', () {
    test('follows the cookies, and signing out clears them', () async {
      final cookies = FakeAccountCookies();
      final account = YtAccountProvider(cookies: cookies);
      addTearDown(account.dispose);
      var notified = 0;
      account.addListener(() => notified++);

      await account.refresh();
      expect(account.signedIn, isFalse);
      expect(account.checked, isTrue);
      expect(await account.authHeaders(), isNull);

      cookies.value = FakeAccountCookies.signedIn;
      await account.refresh();
      expect(account.signedIn, isTrue);
      expect(await account.authHeaders(), isNotNull);

      await account.signOut();
      expect(account.signedIn, isFalse);
      expect(cookies.value, isNull);
      expect(notified, greaterThanOrEqualTo(3));
    });

    test('cookies without a sign-in do not count', () async {
      final account = YtAccountProvider(
        cookies: FakeAccountCookies(value: 'NID=1; CONSENT=yes'),
      );
      addTearDown(account.dispose);
      await account.refresh();
      expect(account.signedIn, isFalse);
    });
  });

  group('reading the home page', () {
    test('finds song rows and cards in any shelf, once each', () {
      final json = {
        'contents': [
          {
            'shelf': [
              _listItem('a', 'Alpha', ['Artist One', ' • ', 'Album']),
              _card('b', 'Bravo', ['Song', ' • ', 'Artist Two']),
              _card('a', 'Alpha again', ['Artist One']),
              // An album card has no video to play.
              {
                'musicTwoRowItemRenderer': {
                  'title': {
                    'runs': [
                      {'text': 'An album'},
                    ],
                  },
                  'navigationEndpoint': {
                    'browseEndpoint': {'browseId': 'MPRE1'},
                  },
                },
              },
            ],
          },
        ],
      };
      final songs = YtMusicHomeParser.songs(json);
      expect(songs.map((s) => s.id), ['a', 'b']);
      expect(songs[0].artist, 'Artist One');
      expect(
        songs[1].artist,
        'Artist Two',
        reason: 'the kind of item is not the artist',
      );
      expect(songs[1].thumbnailUrl, contains('ytimg.com/vi/b'));
    });

    test('keeps at most a screenful and survives odd shapes', () {
      final many = [
        for (var i = 0; i < 60; i++) _card('id$i', 'T$i', ['Artist']),
      ];
      expect(
        YtMusicHomeParser.songs(many),
        hasLength(YtMusicHomeParser.maxSongs),
      );
      expect(YtMusicHomeParser.songs(null), isEmpty);
      expect(YtMusicHomeParser.songs('text'), isEmpty);
      expect(
        YtMusicHomeParser.songs({
          'a': [1, null, {}],
        }),
        isEmpty,
      );
    });
  });

  group('personalHome()', () {
    test('sends the sign-in headers to the home page only', () async {
      final seen = <http.BaseRequest>[];
      final bodies = <Map<String, dynamic>>[];
      final client = YtMusicNextClient(
        httpClient: MockClient((request) async {
          seen.add(request);
          if (request.method == 'GET') return http.Response(_page, 200);
          bodies.add(jsonDecode(request.body) as Map<String, dynamic>);
          return http.Response.bytes(
            utf8.encode(
              jsonEncode({
                'contents': [
                  _card('x1', 'Xray', ['Song', ' • ', 'Yankee']),
                ],
              }),
            ),
            200,
            headers: {'content-type': 'application/json'},
          );
        }),
        timeout: const Duration(seconds: 2),
        retryDelay: Duration.zero,
      );

      final shelves = await client.personalHome({
        'Cookie': 'SAPISID=abc',
        'Authorization': 'SAPISIDHASH 1_x',
      });

      expect(shelves.single.songs.map((s) => s.id), ['x1']);
      expect(bodies.single['browseId'], 'FEmusic_home');
      final post = seen.firstWhere((r) => r.method == 'POST');
      expect(post.headers['Authorization'], 'SAPISIDHASH 1_x');
      expect(post.headers['Cookie'], 'SAPISID=abc');
      final get = seen.firstWhere((r) => r.method == 'GET');
      expect(get.headers.containsKey('Authorization'), isFalse);
      expect(get.headers.containsKey('Cookie'), isFalse);

      // An ordinary call afterwards carries no sign-in.
      await client.artist('UC1').then<void>((_) {}, onError: (Object _) {});
      final later = seen.where((r) => r.method == 'POST').last;
      expect(later.headers.containsKey('Authorization'), isFalse);
      expect(later.headers.containsKey('Cookie'), isFalse);
    });
  });

  group('the personal home row', () {
    late FakeAccountCookies cookies;
    late YtAccountProvider account;
    var loads = 0;
    var fail = false;

    AccountFeedProvider makeFeed() => AccountFeedProvider(
      loader: (_) async {
        loads++;
        if (fail) throw StateError('offline');
        return [
          AccountShelf(title: 'Quick picks', songs: [_song('p1'), _song('p2')]),
        ];
      },
    );

    setUp(() {
      loads = 0;
      fail = false;
      cookies = FakeAccountCookies();
      account = YtAccountProvider(cookies: cookies);
      addTearDown(account.dispose);
    });

    test('stays empty and loads nothing while signed out', () async {
      final feed = makeFeed();
      addTearDown(feed.dispose);
      feed.sync(account);
      await pumpEventQueue();
      expect(feed.songs, isEmpty);
      expect(loads, 0);
    });

    test('loads once on sign-in, and empties on sign-out', () async {
      final feed = makeFeed();
      addTearDown(feed.dispose);
      cookies.value = FakeAccountCookies.signedIn;
      await account.refresh();

      feed.sync(account);
      feed.sync(account);
      await pumpEventQueue();
      expect(feed.songs.map((s) => s.id), ['p1', 'p2']);
      expect(loads, 1, reason: 'syncing again does not ask again');

      await account.signOut();
      feed.sync(account);
      expect(feed.songs, isEmpty);
    });

    test('a failed load leaves the row empty and does not throw', () async {
      fail = true;
      final feed = makeFeed();
      addTearDown(feed.dispose);
      cookies.value = FakeAccountCookies.signedIn;
      await account.refresh();
      feed.sync(account);
      await pumpEventQueue();
      expect(feed.songs, isEmpty);
      expect(feed.loading, isFalse);
    });
  });
}
