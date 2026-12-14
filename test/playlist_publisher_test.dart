// Sharing the listener's own playlists: the copy put on their YouTube Music
// account, kept up to date before each share, and the sheet that asks how open
// the link should be. Against a fake HTTP client.

import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:kuro_music/models/playlist_model.dart';
import 'package:kuro_music/models/song_model.dart';
import 'package:kuro_music/providers/library_provider.dart';
import 'package:kuro_music/services/music_link.dart';
import 'package:kuro_music/services/playlist_publisher.dart';
import 'package:kuro_music/services/storage_service.dart';
import 'package:kuro_music/services/yt_account.dart';
import 'package:kuro_music/services/yt_account_info.dart';
import 'package:kuro_music/services/yt_music_next_client.dart';
import 'package:kuro_music/ui/links/share_music_link.dart';
import 'package:kuro_music/ui/library/playlist_feedback.dart';
import 'package:kuro_music/ui/links/share_own_playlist.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fake_account_cookies.dart';

const _page = '''
<html><script>ytcfg.set({"INNERTUBE_API_KEY":"test-key","INNERTUBE_CONTEXT_CLIENT_VERSION":"1.20260101.00.00","VISITOR_DATA":"visitor-1"});</script></html>
''';

const _auth = {'Authorization': 'SAPISIDHASH test', 'Cookie': 'SAPISID=abc'};

http.Response _json(Object body, [int status = 200]) => http.Response.bytes(
  utf8.encode(jsonEncode(body)),
  status,
  headers: {'content-type': 'application/json'},
);

/// The YouTube side: records what was asked of it.
class _YouTube {
  final requests = <({String endpoint, Map<String, dynamic> body})>[];

  /// Edits after this many succeed fail; null lets every edit through.
  int? editsBeforeFailure;
  int createStatus = 200;
  String editStatus = 'STATUS_SUCCEEDED';
  int _edits = 0;

  /// When true, a request with several moves changes nothing, as if the
  /// service did not take them one after another.
  bool ignoreBatchedMoves = false;

  /// The playlist page YouTube gives; moves are made on it.
  late final Map<String, dynamic> page =
      jsonDecode(
            File('test/fixtures/yt_browse_playlist.json').readAsStringSync(),
          )
          as Map<String, dynamic>;

  List<dynamic> get _shelf {
    final dynamic p = page;
    return p['contents']['twoColumnBrowseResultsRenderer']['secondaryContents']['sectionListRenderer']['contents'][0]['musicPlaylistShelfRenderer']['contents']
        as List;
  }

  /// The songs of [page], in order.
  List<String> get order => [
    for (final i in YtMusicNextClient.playlistItemsIn(page)) i.videoId,
  ];

  void _move(Map<String, dynamic> action) {
    int at(String setVideoId) => _shelf.indexWhere(
      (row) => jsonEncode(row).contains('"playlistSetVideoId":"$setVideoId"'),
    );
    final row = _shelf.removeAt(at(action['setVideoId'] as String));
    _shelf.insert(at(action['movedSetVideoIdSuccessor'] as String), row);
  }

  List<Map<String, dynamic>> of(String endpoint) => [
    for (final r in requests)
      if (r.endpoint == endpoint) r.body,
  ];

  YtMusicNextClient get client => YtMusicNextClient(
    httpClient: MockClient((request) async {
      if (request.method == 'GET') return http.Response(_page, 200);
      final endpoint = request.url.path.replaceFirst('/youtubei/v1/', '');
      final body = jsonDecode(request.body) as Map<String, dynamic>;
      requests.add((endpoint: endpoint, body: body));
      // Every request here is made as the signed-in listener.
      if (request.headers['Authorization']?.startsWith('SAPISIDHASH') != true) {
        return _json({}, 401);
      }
      switch (endpoint) {
        case 'playlist/create':
          if (createStatus != 200) return _json({}, createStatus);
          return _json({'playlistId': 'PLmadeByKuro01'});
        case 'browse/edit_playlist':
          final failAt = editsBeforeFailure;
          if (failAt != null && _edits >= failAt) return _json({}, 500);
          _edits++;
          final moves = [
            for (final a in body['actions'] as List)
              if ((a as Map)['action'] == 'ACTION_MOVE_VIDEO_BEFORE')
                a as Map<String, dynamic>,
          ];
          if (!(ignoreBatchedMoves && moves.length > 1)) moves.forEach(_move);
          return _json({'status': editStatus});
        case 'playlist/delete':
          return _json({});
        case 'browse':
          return _json(page);
      }
      return _json({}, 404);
    }),
    timeout: const Duration(seconds: 2),
    retryDelay: Duration.zero,
  );
}

/// A video id for song [n]: eleven characters, as the service's are.
String _vid(int n) => 'vid${n.toString().padLeft(8, '0')}';

SongModel _song(String id, {String title = 'Song', String artist = 'Band'}) =>
    SongModel(
      id: id,
      title: title,
      artist: artist,
      thumbnailUrl: '',
      duration: const Duration(minutes: 3),
    );

PlaylistModel _playlist(List<String> ids, {String title = 'Road trip'}) =>
    PlaylistModel(
      id: 'local-1',
      title: title,
      songs: [for (final id in ids) _song(id)],
    );

/// The listener's YouTube Music account, signed in as Mara or signed out.
Future<YtAccountProvider> _account({required bool signedIn}) async {
  final a = YtAccountProvider(
    cookies: FakeAccountCookies(
      value: signedIn ? FakeAccountCookies.signedIn : null,
    ),
    observeLifecycle: false,
    infoLoader: (_) async => const YtAccountInfo(name: 'Mara'),
  );
  await a.refresh();
  if (signedIn) await a.loadInfo();
  return a;
}

List<String> _added(Map<String, dynamic> edit) => [
  for (final a in edit['actions'] as List)
    if ((a as Map)['action'] == 'ACTION_ADD_VIDEO') a['addedVideoId'] as String,
];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late _YouTube youtube;
  late PlaylistPublisher publisher;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    youtube = _YouTube();
    publisher = PlaylistPublisher(client: youtube.client);
  });

  group('PlaylistPublisher', () {
    test(
      'a first share makes an unlisted copy and fills it 50 at a time',
      () async {
        final ids = [for (var i = 0; i < 120; i++) _vid(i)];
        final progress = <(int, int)>[];
        final link = await publisher.publish(
          _playlist(ids),
          auth: _auth,
          onProgress: (done, total) => progress.add((done, total)),
        );

        expect(link, const PlaylistLink('PLmadeByKuro01'));
        final create = youtube.of('playlist/create').single;
        expect(create['title'], 'Road trip');
        expect(create['privacyStatus'], 'UNLISTED');
        expect(create['videoIds'], ids.take(50).toList());

        final edits = youtube.of('browse/edit_playlist');
        expect(
          edits.map((e) => e['playlistId']),
          everyElement('PLmadeByKuro01'),
        );
        expect(edits.map(_added).toList(), [
          ids.sublist(50, 100),
          ids.sublist(100),
        ]);
        expect(progress.last, (120, 120));

        final kept = await publisher.publishedFor('local-1');
        expect(kept!.youtubeId, 'PLmadeByKuro01');
        expect(kept.songIds, ids);
        expect(kept.privacy, SharedPrivacy.unlisted);
      },
    );

    test('a public copy is asked for as public', () async {
      await publisher.publish(
        _playlist([_vid(1)]),
        auth: _auth,
        privacy: SharedPrivacy.public,
      );
      expect(youtube.of('playlist/create').single['privacyStatus'], 'PUBLIC');
      expect(youtube.of('browse/edit_playlist'), isEmpty);
    });

    test('songs only on the phone and repeats are left out', () {
      expect(
        PlaylistPublisher.songIdsOf(
          _playlist([_vid(1), 'local_file_7', _vid(2), _vid(1)]),
        ),
        [_vid(1), _vid(2)],
      );
    });

    test(
      'sharing again with nothing changed asks nothing of YouTube',
      () async {
        await publisher.publish(_playlist([_vid(1), _vid(2)]), auth: _auth);
        youtube.requests.clear();

        final link = await publisher.publish(
          _playlist([_vid(1), _vid(2)]),
          auth: _auth,
        );
        expect(link.id, 'PLmadeByKuro01');
        expect(youtube.requests, isEmpty);
      },
    );

    test(
      'later shares add new songs, take out removed ones, and rename',
      () async {
        // The songs of the captured playlist, which YouTube "holds".
        const held = ['4PNeOwiSEb0', 'N6IaHiLN34c', 'Sd-aaneMCHg'];
        await publisher.publish(_playlist(held), auth: _auth);
        youtube.requests.clear();

        await publisher.publish(
          _playlist(['4PNeOwiSEb0', 'Sd-aaneMCHg', _vid(9)], title: 'Summer'),
          auth: _auth,
        );

        expect(youtube.of('browse').single['browseId'], 'VLPLmadeByKuro01');
        final edits = youtube.of('browse/edit_playlist');
        expect(edits.first['actions'], [
          {
            'action': 'ACTION_REMOVE_VIDEO',
            'setVideoId': '289F4A46DF0A30D2',
            'removedVideoId': 'N6IaHiLN34c',
          },
        ]);
        expect(edits[1]['actions'], [
          {'action': 'ACTION_SET_PLAYLIST_NAME', 'playlistName': 'Summer'},
        ]);
        expect(_added(edits.last), [_vid(9)]);
        expect(youtube.of('playlist/create'), isEmpty);

        final kept = await publisher.publishedFor('local-1');
        expect(kept!.songIds, ['4PNeOwiSEb0', 'Sd-aaneMCHg', _vid(9)]);
        expect(kept.title, 'Summer');
      },
    );

    test(
      'a fill cut short keeps what was sent and finishes next time',
      () async {
        final ids = [for (var i = 0; i < 120; i++) _vid(i)];
        youtube.editsBeforeFailure = 1;
        await expectLater(
          publisher.publish(_playlist(ids), auth: _auth),
          throwsA(isA<YtMusicNextException>()),
        );
        expect(
          (await publisher.publishedFor('local-1'))!.songIds,
          ids.take(100).toList(),
        );

        youtube
          ..editsBeforeFailure = null
          ..requests.clear();
        await publisher.publish(_playlist(ids), auth: _auth);
        expect(youtube.of('playlist/create'), isEmpty);
        expect(
          youtube.of('browse/edit_playlist').map(_added).single,
          ids.sublist(100),
        );
      },
    );

    test('making the copy is not tried twice', () async {
      youtube.createStatus = 503;
      await expectLater(
        publisher.publish(_playlist([_vid(1)]), auth: _auth),
        throwsA(isA<YtMusicNextException>()),
      );
      expect(youtube.of('playlist/create'), hasLength(1));
      expect(await publisher.publishedFor('local-1'), isNull);
    });

    test('an edit YouTube says failed is an error', () async {
      youtube.editStatus = 'STATUS_FAILED';
      await expectLater(
        publisher.publish(
          _playlist([for (var i = 0; i < 60; i++) _vid(i)]),
          auth: _auth,
        ),
        throwsA(isA<YtMusicNextException>()),
      );
    });

    test('stopping deletes the copy on YouTube and forgets it', () async {
      await publisher.publish(_playlist([_vid(1)]), auth: _auth);
      await publisher.unpublish('local-1', _auth);
      expect(
        youtube.of('playlist/delete').single['playlistId'],
        'PLmadeByKuro01',
      );
      expect(await publisher.publishedFor('local-1'), isNull);
    });

    test('a new order is sent as moves, as few as it takes', () async {
      final held = youtube.order;
      await publisher.publish(_playlist(held), auth: _auth);
      youtube.requests.clear();

      // The last song moved to the top.
      final wanted = [held.last, ...held.take(held.length - 1)];
      await publisher.publish(_playlist(wanted), auth: _auth);

      final edits = youtube.of('browse/edit_playlist');
      expect(edits.single['actions'], hasLength(1));
      expect(
        (edits.single['actions'] as List).single['action'],
        'ACTION_MOVE_VIDEO_BEFORE',
      );
      expect(youtube.order, wanted);
      // Read once to work out the moves, once to check they all landed.
      expect(youtube.of('browse'), hasLength(2));
      expect((await publisher.publishedFor('local-1'))!.songIds, wanted);
    });

    test(
      'moves the service did not take in one go are sent one by one',
      () async {
        final held = youtube.order;
        await publisher.publish(_playlist(held), auth: _auth);
        youtube
          ..ignoreBatchedMoves = true
          ..requests.clear();

        final wanted = held.reversed.toList();
        await publisher.publish(_playlist(wanted), auth: _auth);

        final edits = youtube.of('browse/edit_playlist');
        expect((edits.first['actions'] as List), hasLength(held.length - 1));
        expect(
          edits.skip(1).map((e) => (e['actions'] as List).length),
          everyElement(1),
        );
        expect(youtube.order, wanted);
      },
    );

    test('a song added in the middle is put in its place', () async {
      final held = youtube.order.take(3).toList();
      await publisher.publish(_playlist(held), auth: _auth);
      final changes = PlaylistChanges.between(
        (await publisher.publishedFor('local-1'))!,
        [held[0], youtube.order[5], held[1], held[2]],
        'Road trip',
      );
      expect(changes.added, [youtube.order[5]]);
      expect(changes.reordered, isTrue);
      expect(
        PlaylistChanges.between((await publisher.publishedFor('local-1'))!, [
          ...held,
          youtube.order[5],
        ], 'Road trip').reordered,
        isFalse,
      );
    });

    test('the places of songs are read from a playlist page', () {
      final raw = jsonDecode(
        File('test/fixtures/yt_browse_playlist.json').readAsStringSync(),
      );
      final items = YtMusicNextClient.playlistItemsIn(raw);
      expect(items.first.videoId, '4PNeOwiSEb0');
      expect(items.first.setVideoId, '56B44F6D10557CC6');
    });
  });

  test('a playlist as text is its name, then a numbered song list', () {
    final text = playlistAsText(
      PlaylistModel(
        id: 'p',
        title: 'Road trip',
        songs: [
          _song(_vid(1), title: 'Low', artist: 'SZA'),
          _song(_vid(2), title: 'Intro', artist: ''),
        ],
      ),
    );
    expect(text, 'Road trip\n\n1. Low - SZA\n2. Intro');
  });

  group('the Share key on your own playlist', () {
    final sent = <String>[];

    setUp(() {
      sent.clear();
      debugShareSender = (text, _) async => sent.add(text);
      addTearDown(() => debugShareSender = null);
    });

    const account = _account;

    Future<void> pump(
      WidgetTester tester,
      YtAccountProvider account,
      PlaylistModel playlist,
    ) async {
      await tester.pumpWidget(
        ChangeNotifierProvider<YtAccountProvider>.value(
          value: account,
          child: MaterialApp(
            home: Scaffold(
              body: Builder(
                builder: (context) => Center(
                  child: TextButton(
                    onPressed: () => shareOwnPlaylist(
                      context,
                      playlist,
                      publisher: publisher,
                    ),
                    child: const Text('share'),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }

    Future<void> drain(WidgetTester tester) async {
      await tester.pump(const Duration(minutes: 3));
      await tester.pump(const Duration(seconds: 1));
    }

    testWidgets('signed out, it offers a sign-in or the song list as text', (
      tester,
    ) async {
      final signedOut = await tester.runAsync(() => account(signedIn: false));
      await pump(tester, signedOut!, _playlist([_vid(1)]));
      await tester.tap(find.text('share'));
      await tester.pumpAndSettle();

      expect(find.text('Sign in to YouTube Music'), findsOneWidget);
      expect(find.text('Unlisted'), findsNothing);

      await tester.tap(find.text('Share as text'));
      await tester.pumpAndSettle();
      expect(sent.single, startsWith('Road trip\n\n1. Song - Band'));
      expect(youtube.requests, isEmpty);
    });

    testWidgets('signed in, the first share asks how open, Unlisted first', (
      tester,
    ) async {
      final signedIn = await tester.runAsync(() => account(signedIn: true));
      await pump(tester, signedIn!, _playlist([_vid(1), _vid(2)]));
      await tester.tap(find.text('share'));
      await tester.pumpAndSettle();

      final unlisted = tester.widget<Semantics>(
        find
            .descendant(
              of: find.byKey(const ValueKey('share_unlisted')),
              matching: find.byType(Semantics),
            )
            .first,
      );
      expect(unlisted.properties.selected, isTrue);

      await tester.tap(find.text('Public'));
      await tester.pump();
      await tester.runAsync(() async {
        await tester.tap(find.text('Share link'));
        for (var i = 0; i < 500 && sent.isEmpty; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 20));
          await tester.pump(const Duration(milliseconds: 20));
        }
      });

      expect(youtube.of('playlist/create').single['privacyStatus'], 'PUBLIC');
      expect(
        sent.single,
        'Road trip by Mara\nhttps://music.youtube.com/playlist?list=PLmadeByKuro01',
      );
      await drain(tester);
    });

    testWidgets('once shared, the key shares again without asking', (
      tester,
    ) async {
      final signedIn = await tester.runAsync(() async {
        await publisher.publish(_playlist([_vid(1)]), auth: _auth);
        return account(signedIn: true);
      });
      youtube.requests.clear();
      await pump(tester, signedIn!, _playlist([_vid(1)]));

      await tester.runAsync(() async {
        await tester.tap(find.text('share'));
        for (var i = 0; i < 500 && sent.isEmpty; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 20));
          await tester.pump(const Duration(milliseconds: 20));
        }
      });
      expect(find.text('Unlisted'), findsNothing);
      expect(sent.single, endsWith('list=PLmadeByKuro01'));
      expect(youtube.requests, isEmpty);
      await drain(tester);
    });

    testWidgets('an empty playlist says to add songs first', (tester) async {
      final signedIn = await tester.runAsync(() => account(signedIn: true));
      await pump(tester, signedIn!, _playlist(const []));
      await tester.tap(find.text('share'));
      await tester.pump();
      expect(find.text('Add songs first'), findsOneWidget);
      await drain(tester);
    });
  });

  group('deleting a playlist that was shared', () {
    late LibraryProvider library;
    late PlaylistModel playlist;

    /// Signs in (or not), puts a playlist in the library and, when [shared],
    /// records its copy on YouTube.
    Future<YtAccountProvider> setUpLibrary(
      WidgetTester tester, {
      bool shared = true,
      bool signedIn = true,
    }) async {
      final account = await tester.runAsync(() async {
        StorageService().resetForTesting();
        library = LibraryProvider();
        await pumpEventQueue(times: 40);
        final id = await library.importPlaylist(
          title: 'Road trip',
          songs: [_song(_vid(1))],
        );
        playlist = library.playlists.firstWhere((p) => p.id == id);
        if (shared) {
          await const PublishedPlaylistStore().put(
            id,
            PublishedPlaylist(
              youtubeId: 'PLmadeByKuro01',
              privacy: SharedPrivacy.unlisted,
              title: 'Road trip',
              songIds: [_vid(1)],
            ),
          );
        }
        return _account(signedIn: signedIn);
      });
      addTearDown(library.dispose);
      await tester.pumpWidget(
        ChangeNotifierProvider<YtAccountProvider>.value(
          value: account!,
          child: MaterialApp(
            home: Scaffold(
              body: Builder(
                builder: (context) => Center(
                  child: TextButton(
                    onPressed: () => deleteOwnPlaylist(
                      context,
                      library,
                      playlist,
                      publisher: publisher,
                    ),
                    child: const Text('delete'),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      return account;
    }

    bool inLibrary() => library.playlists.any((p) => p.id == playlist.id);

    /// Lets the wait for Undo pass, then the request to YouTube finish.
    Future<void> pastUndo(WidgetTester tester) async {
      await tester.pump(playlistUndoTime + const Duration(seconds: 2));
      await tester.runAsync(() async {
        for (var i = 0; i < 100; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 20));
        }
      });
      await tester.pump();
    }

    testWidgets('it asks, and can delete the link too once Undo has passed', (
      tester,
    ) async {
      await setUpLibrary(tester);
      await tester.tap(find.text('delete'));
      await tester.pumpAndSettle();
      expect(find.textContaining('is shared as a link'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('delete_with_link')));
      await tester.pump();
      await tester.pump();
      expect(inLibrary(), isFalse);
      expect(find.text('Playlist deleted'), findsOneWidget);
      // Not yet: Undo is still offered.
      expect(youtube.of('playlist/delete'), isEmpty);

      await pastUndo(tester);
      expect(
        youtube.of('playlist/delete').single['playlistId'],
        'PLmadeByKuro01',
      );
      expect(
        await tester.runAsync(() => publisher.publishedFor(playlist.id)),
        isNull,
      );
    });

    testWidgets('Undo brings it back and leaves the link alone', (
      tester,
    ) async {
      await setUpLibrary(tester);
      await tester.tap(find.text('delete'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('delete_with_link')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      await tester.tap(find.text('Undo'));
      await tester.pump();
      expect(inLibrary(), isTrue);

      await pastUndo(tester);
      expect(youtube.of('playlist/delete'), isEmpty);
      expect(
        await tester.runAsync(() => publisher.publishedFor(playlist.id)),
        isNotNull,
      );
    });

    testWidgets('keeping the link deletes only the playlist', (tester) async {
      await setUpLibrary(tester);
      await tester.tap(find.text('delete'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('delete_keep_link')));
      await tester.pump();
      await tester.pump();
      expect(inLibrary(), isFalse);

      await pastUndo(tester);
      expect(youtube.requests, isEmpty);
    });

    testWidgets('Cancel keeps everything', (tester) async {
      await setUpLibrary(tester);
      await tester.tap(find.text('delete'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(inLibrary(), isTrue);
      expect(find.text('Playlist deleted'), findsNothing);
    });

    testWidgets('a playlist never shared is deleted without asking', (
      tester,
    ) async {
      await setUpLibrary(tester, shared: false);
      await tester.tap(find.text('delete'));
      await tester.pump();
      await tester.pump();
      expect(find.textContaining('is shared as a link'), findsNothing);
      expect(inLibrary(), isFalse);
      await pastUndo(tester);
    });

    testWidgets('signed out, there is nothing to ask', (tester) async {
      await setUpLibrary(tester, signedIn: false);
      await tester.tap(find.text('delete'));
      await tester.pump();
      await tester.pump();
      expect(find.textContaining('is shared as a link'), findsNothing);
      expect(inLibrary(), isFalse);
      await pastUndo(tester);
      expect(youtube.requests, isEmpty);
    });
  });
}
