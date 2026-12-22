// Opening YouTube Music links inside the app (from the phone, from the search
// field and from "Add from a link") and sharing them from the pages, against a fake HTTP client that serves
// captured responses.

import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:kuro_music/providers/library_provider.dart';
import 'package:kuro_music/providers/player_provider.dart';
import 'package:kuro_music/services/music_link.dart';
import 'package:kuro_music/services/storage_service.dart';
import 'package:kuro_music/services/yt_music_next_client.dart';
import 'package:kuro_music/services/yt_music_browse_parser.dart';
import 'package:kuro_music/ui/links/open_music_link.dart';
import 'package:kuro_music/ui/links/share_music_link.dart';
import 'package:kuro_music/ui/screens/album_screen.dart';
import 'package:kuro_music/ui/screens/artist_screen.dart';
import 'package:kuro_music/ui/screens/playlist_screen.dart';
import 'package:kuro_music/ui/screens/search_screen.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _page = '''
<html><script>ytcfg.set({"INNERTUBE_API_KEY":"test-key","INNERTUBE_CONTEXT_CLIENT_VERSION":"1.20260101.00.00","VISITOR_DATA":"visitor-1"});</script></html>
''';

String _fixture(String name) =>
    File('test/fixtures/$name.json').readAsStringSync();

http.Response _json(String body, [int status = 200]) => http.Response.bytes(
  utf8.encode(body),
  status,
  headers: {'content-type': 'application/json'},
);

/// The song in the captured "next" answer.
const _seedSongId = 'L215z9C4Zd8';

class _Fake {
  final browsed = <String>[];
  final searches = <Map<String, dynamic>>[];
  bool fail = false;

  YtMusicNextClient get client => YtMusicNextClient(
    httpClient: MockClient((request) async {
      if (request.method == 'GET') return http.Response(_page, 200);
      if (fail) return http.Response('error', 400);
      final body = jsonDecode(request.body) as Map<String, dynamic>;
      final path = request.url.path;
      if (path.endsWith('/music/get_search_suggestions')) {
        return _json(_fixture('yt_search_suggestions'));
      }
      if (path.endsWith('/browse')) {
        final id = body['browseId'] as String;
        browsed.add(id);
        if (id.startsWith('MPRE')) return _json(_fixture('yt_browse_album'));
        if (id.startsWith('VLOLAK')) {
          return _json(_fixture('yt_browse_album_playlist'));
        }
        if (id.startsWith('VL')) return _json(_fixture('yt_browse_playlist'));
        return _json(_fixture('yt_browse_artist_full'));
      }
      if (path.endsWith('/search')) {
        searches.add(body);
        return _json(_fixture('yt_search_all_artist'));
      }
      return _json(_fixture('yt_next_seed'));
    }),
    timeout: const Duration(seconds: 2),
    retryDelay: Duration.zero,
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late _Fake fake;
  late LibraryProvider library;
  late PlayerProvider player;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    StorageService().resetForTesting();
    fake = _Fake();
    YtMusicNextClient.replaceSharedForTesting(fake.client);
    debugTintLoader = (_, _) async => Colors.teal;
    library = LibraryProvider();
    player = PlayerProvider(
      hooks: PlayerTestHooks(
        loadAudio: (song, isStale, progress) async => true,
        loadStallTimeout: const Duration(hours: 1),
      ),
    );
    addTearDown(() {
      YtMusicNextClient.replaceSharedForTesting(null);
      debugTintLoader = null;
      player.dispose();
      library.dispose();
    });
  });

  Future<void> pumpApp(WidgetTester tester, Widget home) async {
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<LibraryProvider>.value(value: library),
          ChangeNotifierProvider<PlayerProvider>.value(value: player),
        ],
        child: MaterialApp(home: home),
      ),
    );
    await tester.pump();
  }

  /// A page with one button that opens [link].
  Widget opener(MusicLink link) => Scaffold(
    body: Builder(
      builder: (context) => Center(
        child: TextButton(
          onPressed: () => openMusicLink(context, link),
          child: const Text('open'),
        ),
      ),
    ),
  );

  /// Lets requests answer and toasts finish.
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> drainToasts(WidgetTester tester) async {
    await tester.pump(const Duration(seconds: 16));
    await tester.pump(const Duration(seconds: 1));
  }

  testWidgets('a playlist link opens the playlist page', (tester) async {
    await pumpApp(tester, opener(const PlaylistLink('PLabcdefghij123')));
    await tester.tap(find.text('open'));
    await settle(tester);

    expect(find.byType(RemotePlaylistScreen), findsOneWidget);
    expect(fake.browsed, contains('VLPLabcdefghij123'));
    await drainToasts(tester);
  });

  testWidgets('an album link opens the album page', (tester) async {
    await pumpApp(tester, opener(const AlbumLink('MPREb_2cAbYSqcD5J')));
    await tester.tap(find.text('open'));
    await settle(tester);

    final album = tester.widget<AlbumScreen>(find.byType(AlbumScreen));
    expect(album.browseId, 'MPREb_2cAbYSqcD5J');
    await drainToasts(tester);
  });

  testWidgets('an album track list link finds its album and opens it', (
    tester,
  ) async {
    await pumpApp(
      tester,
      opener(const PlaylistLink('OLAK5uy_mQMhzopCMj3I7LyJCy97kDZAX5r4RxPoc')),
    );
    await tester.tap(find.text('open'));
    await settle(tester);

    expect(fake.browsed.first, 'VLOLAK5uy_mQMhzopCMj3I7LyJCy97kDZAX5r4RxPoc');
    final album = tester.widget<AlbumScreen>(find.byType(AlbumScreen));
    expect(album.browseId, 'MPREb_2cAbYSqcD5J');
    expect(find.byType(RemotePlaylistScreen), findsNothing);
    await drainToasts(tester);
  });

  testWidgets('an artist link opens the artist page', (tester) async {
    await pumpApp(tester, opener(const ArtistLink('UCRI-Ds5eY70A4oeHggAFBbg')));
    await tester.tap(find.text('open'));
    await settle(tester);

    final artist = tester.widget<ArtistScreen>(find.byType(ArtistScreen));
    expect(artist.browseId, 'UCRI-Ds5eY70A4oeHggAFBbg');
    await drainToasts(tester);
  });

  testWidgets('a song link plays the song', (tester) async {
    await pumpApp(tester, opener(const SongLink(_seedSongId)));
    await tester.tap(find.text('open'));
    await settle(tester);

    expect(player.currentSong?.id, _seedSongId);
    expect(find.text('Playing'), findsOneWidget);
    await drainToasts(tester);
  });

  testWidgets('a link that cannot be looked up says so', (tester) async {
    fake.fail = true;
    await pumpApp(tester, opener(const SongLink(_seedSongId)));
    await tester.tap(find.text('open'));
    await settle(tester);

    expect(player.currentSong, isNull);
    expect(find.text('Could not open this link'), findsOneWidget);
    await drainToasts(tester);
  });

  testWidgets('a link pasted into search is opened, not searched for', (
    tester,
  ) async {
    await pumpApp(
      tester,
      SearchScreen(
        client: fake.client,
        suggestDelay: const Duration(milliseconds: 10),
      ),
    );
    await tester.enterText(
      find.byType(TextField),
      'https://music.youtube.com/playlist?list=PLabcdefghij123&si=x',
    );
    await tester.pump(const Duration(milliseconds: 50));

    expect(find.byKey(const ValueKey('search_open_link')), findsOneWidget);
    expect(find.text('Open playlist'), findsOneWidget);

    await tester.testTextInput.receiveAction(TextInputAction.search);
    await settle(tester);

    expect(fake.searches, isEmpty);
    expect(find.byType(RemotePlaylistScreen), findsOneWidget);
    await drainToasts(tester);
  });

  testWidgets('tapping the link row in search opens it', (tester) async {
    await pumpApp(
      tester,
      SearchScreen(
        client: fake.client,
        suggestDelay: const Duration(milliseconds: 10),
      ),
    );
    await tester.enterText(
      find.byType(TextField),
      'have a listen https://youtu.be/$_seedSongId',
    );
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.text('Open song'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('search_open_link')));
    await settle(tester);
    expect(player.currentSong?.id, _seedSongId);
    await drainToasts(tester);
  });

  testWidgets('Add from a link opens only once the field holds a link', (
    tester,
  ) async {
    await pumpApp(
      tester,
      Scaffold(
        body: Builder(
          builder: (context) => Center(
            child: TextButton(
              onPressed: () => showAddFromLinkDialog(context),
              child: const Text('add'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('add'));
    await tester.pumpAndSettle();

    TextButton openKey() =>
        tester.widget<TextButton>(find.widgetWithText(TextButton, 'Open'));
    expect(openKey().onPressed, isNull);

    final field = find.byKey(const ValueKey('add_from_link_field'));
    await tester.enterText(field, 'not a link');
    await tester.pump();
    expect(find.text('Not a supported music link'), findsOneWidget);
    expect(openKey().onPressed, isNull);

    await tester.enterText(
      field,
      'https://open.spotify.com/playlist/37i9dQZF1DXcBWIGoYBM5M',
    );
    await tester.pump();
    expect(find.text('Spotify playlist'), findsOneWidget);
    expect(openKey().onPressed, isNotNull);

    await tester.enterText(
      field,
      'https://music.youtube.com/playlist?list=PLabcdefghij123',
    );
    await tester.pump();
    expect(find.text('Playlist'), findsOneWidget);
    expect(openKey().onPressed, isNotNull);

    await tester.tap(find.widgetWithText(TextButton, 'Open'));
    await settle(tester);
    expect(find.byType(AddFromLinkDialog), findsNothing);
    expect(find.byType(RemotePlaylistScreen), findsOneWidget);
    await drainToasts(tester);
  });

  group('sharing', () {
    final sent = <({String text, String subject})>[];

    setUp(() {
      sent.clear();
      debugShareSender = (text, subject) async =>
          sent.add((text: text, subject: subject));
      addTearDown(() => debugShareSender = null);
    });

    test('the message is the name, who made it, then the link', () {
      const link = PlaylistLink('PLabcdefghij123');
      expect(
        shareMessage(link, title: 'Night drive', by: 'Mara'),
        'Night drive by Mara\nhttps://music.youtube.com/playlist?list=PLabcdefghij123',
      );
      expect(
        shareMessage(link, title: 'Night drive'),
        'Night drive\nhttps://music.youtube.com/playlist?list=PLabcdefghij123',
      );
      expect(shareMessage(link, title: '  '), link.url);
    });

    test('an album is shared by its track list, as YouTube Music does', () {
      final album = YtMusicBrowseParser.parseAlbum(
        jsonDecode(_fixture('yt_browse_album')) as Map<String, dynamic>,
        browseId: 'MPREb_2cAbYSqcD5J',
      )!;
      expect(album.playlistId, 'OLAK5uy_mQMhzopCMj3I7LyJCy97kDZAX5r4RxPoc');
      final link = albumShareLink(album);
      expect(link, isA<PlaylistLink>());
      expect(
        link.url,
        'https://music.youtube.com/playlist?list=OLAK5uy_mQMhzopCMj3I7LyJCy97kDZAX5r4RxPoc',
      );
      // What is shared opens as the same album again in KURO.
      expect((MusicLink.find(link.url)! as PlaylistLink).isAlbum, isTrue);
    });

    test('radios and liked songs have no link to share', () {
      expect(MusicLink.playlist('VLPLabcdefghij123'), isNotNull);
      expect(MusicLink.playlist('LM'), isNull);
      expect(MusicLink.playlist('RDAMVMdQw4w9WgXcQ'), isNull);
    });

    testWidgets('the playlist page shares its YouTube Music link', (
      tester,
    ) async {
      await pumpApp(
        tester,
        const RemotePlaylistScreen(playlistId: 'VLPLabcdefghij123', title: ''),
      );
      await settle(tester);

      await tester.tap(find.byTooltip('Share'));
      await tester.pump();
      expect(sent, hasLength(1));
      expect(
        sent.single.text,
        endsWith('\nhttps://music.youtube.com/playlist?list=PLabcdefghij123'),
      );
      expect(sent.single.subject, isNotEmpty);
      await drainToasts(tester);
    });

    testWidgets('the album page shares once the album has loaded', (
      tester,
    ) async {
      await pumpApp(
        tester,
        const AlbumScreen(browseId: 'MPREb_2cAbYSqcD5J', title: ''),
      );
      await settle(tester);

      await tester.tap(find.byTooltip('Share'));
      await tester.pump();
      expect(
        sent.single.text,
        endsWith(
          '\nhttps://music.youtube.com/playlist?list=OLAK5uy_mQMhzopCMj3I7LyJCy97kDZAX5r4RxPoc',
        ),
      );
      await drainToasts(tester);
    });

    testWidgets('the artist page shares the artist', (tester) async {
      await pumpApp(
        tester,
        const ArtistScreen(browseId: 'UCRI-Ds5eY70A4oeHggAFBbg', name: ''),
      );
      await settle(tester);

      await tester.tap(find.byTooltip('Share'));
      await tester.pump();
      expect(
        sent.single.text,
        endsWith(
          '\nhttps://music.youtube.com/channel/UCRI-Ds5eY70A4oeHggAFBbg',
        ),
      );
      await drainToasts(tester);
    });

    testWidgets('when the phone cannot share, the link is copied', (
      tester,
    ) async {
      final copied = <String>[];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'Clipboard.setData') {
            copied.add((call.arguments as Map)['text'] as String);
          }
          return null;
        },
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        ),
      );
      debugShareSender = (_, _) async => throw Exception('no share sheet');
      await pumpApp(
        tester,
        const RemotePlaylistScreen(playlistId: 'PLabcdefghij123', title: ''),
      );
      await settle(tester);

      await tester.tap(find.byTooltip('Share'));
      await settle(tester);
      expect(copied, [
        'https://music.youtube.com/playlist?list=PLabcdefghij123',
      ]);
      expect(find.text('Link copied'), findsOneWidget);
      await drainToasts(tester);
    });
  });
}
