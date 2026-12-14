// What a sign-in leaves behind and shows: who is signed in (name, handle,
// picture), the Google session that tells the sign-in page to finish with
// YouTube, the rows of the personal home, and the sign-in addresses.
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:kuro_music/models/song_model.dart';
import 'package:kuro_music/providers/account_feed_provider.dart';
import 'package:kuro_music/services/yt_account.dart';
import 'package:kuro_music/services/yt_account_info.dart';
import 'package:kuro_music/services/yt_music_home_parser.dart';
import 'package:kuro_music/services/yt_music_next_client.dart';
import 'package:kuro_music/ui/account/yt_sign_in_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fake_account_cookies.dart';

const _page =
    '<html><script>ytcfg.set({"INNERTUBE_API_KEY":"k","INNERTUBE_CONTEXT_CLIENT_VERSION":"1.2","VISITOR_DATA":"v"});</script></html>';

/// The shape of the account menu answer, trimmed to what matters.
Map<String, Object?> _menu({
  String name = 'Rina Santos',
  String? handle = '@rina',
  String photo = '//yt3.example/photo=s88',
}) => {
  'actions': [
    {
      'openPopupAction': {
        'popup': {
          'multiPageMenuRenderer': {
            'header': {
              'activeAccountHeaderRenderer': {
                'accountName': {'simpleText': name},
                'channelHandle': ?(handle == null
                    ? null
                    : {'simpleText': handle}),
                'accountPhoto': {
                  'thumbnails': [
                    {'url': '//yt3.example/small'},
                    {'url': photo},
                  ],
                },
              },
            },
          },
        },
      },
    },
  ],
};

Map<String, Object?> _song(String id, String title) => {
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
              {'text': 'Some Artist'},
            ],
          },
        },
      },
    ],
  },
};

Map<String, Object?> _carousel(
  String title,
  List<Map<String, Object?>> items,
) => {
  'musicCarouselShelfRenderer': {
    'header': {
      'musicCarouselShelfBasicHeaderRenderer': {
        'title': {
          'runs': [
            {'text': title},
          ],
        },
      },
    },
    'contents': items,
  },
};

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('YtAccountInfo.fromAccountMenu', () {
    test('finds the name, handle and picture wherever the header is', () {
      final info = YtAccountInfo.fromAccountMenu(_menu())!;
      expect(info.name, 'Rina Santos');
      expect(info.handle, '@rina');
      expect(
        info.photoUrl,
        'https://yt3.example/photo=s88',
        reason: 'the last (largest) picture, with a scheme',
      );
    });

    test('works without a handle, and reads text made of runs', () {
      final info = YtAccountInfo.fromAccountMenu({
        'activeAccountHeaderRenderer': {
          'accountName': {
            'runs': [
              {'text': 'Rina '},
              {'text': 'Santos'},
            ],
          },
        },
      })!;
      expect(info.name, 'Rina Santos');
      expect(info.handle, isNull);
      expect(info.photoUrl, isNull);
    });

    test('is null when the answer has no account in it', () {
      expect(YtAccountInfo.fromAccountMenu(null), isNull);
      expect(YtAccountInfo.fromAccountMenu({'actions': []}), isNull);
      expect(
        YtAccountInfo.fromAccountMenu({'activeAccountHeaderRenderer': {}}),
        isNull,
      );
    });

    test('survives being saved and read back', () {
      const info = YtAccountInfo(
        name: 'A',
        handle: '@a',
        photoUrl: 'https://x/y',
      );
      final back = YtAccountInfo.fromJson(
        jsonDecode(jsonEncode(info.toJson())) as Map<String, Object?>,
      );
      expect(back, info);
      expect(YtAccountInfo.fromJson({'name': ''}), isNull);
    });
  });

  group('the signed-in account', () {
    late FakeAccountCookies cookies;
    var asked = 0;

    YtAccountProvider make({
      Future<YtAccountInfo?> Function(Map<String, String>)? loader,
    }) {
      final provider = YtAccountProvider(
        cookies: cookies,
        observeLifecycle: false,
        infoLoader:
            loader ??
            (headers) async {
              asked++;
              return const YtAccountInfo(name: 'Rina Santos', handle: '@rina');
            },
      );
      addTearDown(provider.dispose);
      return provider;
    }

    setUp(() {
      asked = 0;
      cookies = FakeAccountCookies();
    });

    test('nobody is asked who is signed in while signed out', () async {
      final account = make();
      await account.refresh();
      expect(account.signedIn, isFalse);
      expect(account.info, isNull);
      expect(asked, 0);
    });

    test('signing in asks once and keeps the name', () async {
      final account = make();
      cookies.value = FakeAccountCookies.signedIn;
      await account.refresh();
      expect(account.signedIn, isTrue);
      expect(account.info?.name, 'Rina Santos');
      expect(account.info?.handle, '@rina');
      await account.refresh();
      expect(asked, 1, reason: 'looking again does not ask again');
    });

    test(
      'the name is remembered for the next time, before anyone is asked',
      () async {
        cookies.value = FakeAccountCookies.signedIn;
        await make().refresh();

        var asksAgain = 0;
        final next = make(
          loader: (_) async {
            asksAgain++;
            return null;
          },
        );
        await next.refresh();
        expect(next.info?.name, 'Rina Santos', reason: 'read from storage');
        expect(asksAgain, 0);
      },
    );

    test(
      'a failed question leaves the account signed in, without a name',
      () async {
        final account = make(loader: (_) async => throw StateError('offline'));
        cookies.value = FakeAccountCookies.signedIn;
        await account.refresh();
        expect(account.signedIn, isTrue);
        expect(account.info, isNull);
      },
    );

    test('signing out forgets the name, here and on disk', () async {
      final account = make();
      cookies.value = FakeAccountCookies.signedIn;
      await account.refresh();
      await account.signOut();
      expect(account.info, isNull);
      expect(
        (await SharedPreferences.getInstance()).getString(
          'kuro_yt_account_info',
        ),
        isNull,
      );
    });

    test('a session that ended elsewhere also forgets the name', () async {
      final account = make();
      cookies.value = FakeAccountCookies.signedIn;
      await account.refresh();
      cookies.value = null;
      await account.refresh();
      expect(account.signedIn, isFalse);
      expect(account.info, isNull);
    });

    test(
      'Google signed in but YouTube not yet: the page must finish the job',
      () async {
        final account = make();
        cookies.google = 'SID=1; HSID=2';
        await account.refresh();
        expect(account.googleSession, isTrue);
        expect(account.signedIn, isFalse);
        expect(account.needsYoutubeSession, isTrue);

        cookies.value = FakeAccountCookies.signedIn;
        await account.refresh();
        expect(account.needsYoutubeSession, isFalse);
      },
    );

    test(
      'only the names of the cookies are kept for the debug screen',
      () async {
        final account = make();
        cookies.value = 'SAPISID=secret1; SID=secret2';
        await account.refresh();
        expect(account.cookieNames, ['SAPISID', 'SID']);
        expect(account.cookieNames.join(), isNot(contains('secret')));
      },
    );
  });

  group('YtAuth.names', () {
    test('lists names only', () {
      expect(YtAuth.names('a=1; b=2;c=3'), ['a', 'b', 'c']);
      expect(YtAuth.names(null), isEmpty);
      expect(YtAuth.names(''), isEmpty);
    });
  });

  group('the sign-in addresses', () {
    test(
      'Google continues through the YouTube sign-in address to YouTube Music',
      () {
        final start = Uri.parse(YtSignInScreen.startUrl);
        expect(start.host, 'accounts.google.com');
        final next = Uri.parse(start.queryParameters['continue']!);
        expect(next.host, 'www.youtube.com');
        expect(next.path, '/signin');
        expect(next.queryParameters['action_handle_signin'], 'true');
        expect(next.queryParameters['next'], 'https://music.youtube.com/');
      },
    );

    test('the hand-off address is the same YouTube sign-in address', () {
      final handoff = Uri.parse(YtSignInScreen.handoffUrl);
      expect(handoff.host, 'www.youtube.com');
      expect(handoff.queryParameters['action_handle_signin'], 'true');
      expect(handoff.queryParameters['next'], 'https://music.youtube.com/');
    });
  });

  group('accountInfo()', () {
    test(
      'asks the account menu with the sign-in headers and reads the answer',
      () async {
        http.Request? seen;
        final client = YtMusicNextClient(
          httpClient: MockClient((request) async {
            if (request.method == 'GET') return http.Response(_page, 200);
            seen = request;
            return http.Response.bytes(
              utf8.encode(jsonEncode(_menu())),
              200,
              headers: {'content-type': 'application/json'},
            );
          }),
          timeout: const Duration(seconds: 2),
          retryDelay: Duration.zero,
        );
        final info = await client.accountInfo({
          'Cookie': 'SAPISID=abc',
          'Authorization': 'SAPISIDHASH 1_x',
        });
        expect(info?.name, 'Rina Santos');
        expect(seen!.url.path, endsWith('/account/account_menu'));
        expect(seen!.headers['Authorization'], 'SAPISIDHASH 1_x');
      },
    );
  });

  group('YtMusicHomeParser.shelves', () {
    test('keeps each row under its own title, in order', () {
      final shelves = YtMusicHomeParser.shelves({
        'contents': [
          _carousel('Quick picks', [_song('a', 'Alpha'), _song('b', 'Bravo')]),
          _carousel('Listen again', [_song('c', 'Charlie')]),
        ],
      });
      expect(shelves.map((s) => s.title), ['Quick picks', 'Listen again']);
      expect(shelves[0].songs.map((s) => s.id), ['a', 'b']);
      expect(shelves[1].songs.map((s) => s.id), ['c']);
    });

    test('the "Listen together" row is left out, and does not eat songs', () {
      final shelves = YtMusicHomeParser.shelves({
        'contents': [
          _carousel('Listen together', [_song('a', 'Alpha')]),
          _carousel('Quick picks', [_song('a', 'Alpha'), _song('b', 'Bravo')]),
        ],
      });
      expect(shelves.map((s) => s.title), ['Quick picks']);
      expect(shelves.single.songs.map((s) => s.id), ['a', 'b']);
      expect(YtMusicHomeParser.isHidden('LISTEN TOGETHER'), isTrue);
      expect(YtMusicHomeParser.isHidden('Listen again'), isFalse);
    });

    test('a song already shown in an earlier row is not repeated', () {
      final shelves = YtMusicHomeParser.shelves({
        'contents': [
          _carousel('One', [_song('a', 'Alpha')]),
          _carousel('Two', [_song('a', 'Alpha'), _song('b', 'Bravo')]),
        ],
      });
      expect(shelves[1].songs.map((s) => s.id), ['b']);
    });

    test('a row with nothing playable in it is left out', () {
      final shelves = YtMusicHomeParser.shelves({
        'contents': [
          _carousel('Albums', [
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
          ]),
          _carousel('Songs', [_song('a', 'Alpha')]),
        ],
      });
      expect(shelves.map((s) => s.title), ['Songs']);
    });

    test('songs without a recognisable row come back as one row', () {
      final shelves = YtMusicHomeParser.shelves({
        'x': [_song('a', 'Alpha')],
      });
      expect(shelves, hasLength(1));
      expect(shelves.single.title, 'From your YouTube Music');
    });

    test('caps the number of rows and of songs in a row', () {
      final many = {
        'contents': [
          for (var i = 0; i < 12; i++)
            _carousel('Row $i', [
              for (var j = 0; j < 30; j++) _song('s${i}_$j', 'T$i-$j'),
            ]),
        ],
      };
      final shelves = YtMusicHomeParser.shelves(many);
      expect(shelves, hasLength(YtMusicHomeParser.maxShelves));
      expect(shelves.first.songs, hasLength(YtMusicHomeParser.maxPerShelf));
    });

    test('nothing at all is no rows', () {
      expect(YtMusicHomeParser.shelves(null), isEmpty);
      expect(YtMusicHomeParser.shelves({'a': 1}), isEmpty);
    });
  });

  group('the feed provider', () {
    SongModel song(String id) => SongModel(
      id: id,
      title: id,
      artist: 'A',
      thumbnailUrl: '',
      duration: Duration.zero,
    );

    test('says what the last load found, for the debug screen', () async {
      final cookies = FakeAccountCookies(value: FakeAccountCookies.signedIn);
      final account = YtAccountProvider(
        cookies: cookies,
        observeLifecycle: false,
      );
      addTearDown(account.dispose);
      await account.refresh();

      final feed = AccountFeedProvider(
        loader: (_) async => [
          AccountShelf(title: 'One', songs: [song('a'), song('b')]),
          AccountShelf(title: 'Two', songs: [song('c')]),
        ],
      );
      addTearDown(feed.dispose);
      expect(feed.status, 'Not loaded');
      await feed.refresh(account);
      expect(feed.status, '2 rows, 3 songs');
      expect(feed.songs.map((s) => s.id), ['a', 'b', 'c']);
    });

    test(
      'says so when YouTube Music returns nothing, and when it fails',
      () async {
        final cookies = FakeAccountCookies(value: FakeAccountCookies.signedIn);
        final account = YtAccountProvider(
          cookies: cookies,
          observeLifecycle: false,
        );
        addTearDown(account.dispose);
        await account.refresh();

        final empty = AccountFeedProvider(loader: (_) async => const []);
        addTearDown(empty.dispose);
        await empty.refresh(account);
        expect(empty.status, 'YouTube Music returned no songs');

        final broken = AccountFeedProvider(
          loader: (_) async => throw StateError('HTTP 403'),
        );
        addTearDown(broken.dispose);
        await broken.refresh(account);
        expect(broken.status, contains('HTTP 403'));
      },
    );
  });
}
