// The artist and album pages, and the ways into them, against a fake HTTP
// client that serves the captured fixtures.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:kuro_music/models/song_model.dart';
import 'package:kuro_music/providers/library_provider.dart';
import 'package:kuro_music/providers/player_provider.dart';
import 'package:kuro_music/services/storage_service.dart';
import 'package:kuro_music/services/yt_music_next_client.dart';
import 'package:kuro_music/ui/screens/album_screen.dart';
import 'package:kuro_music/ui/artist/artist_all_songs.dart';
import 'package:kuro_music/ui/artist/popular_songs.dart';
import 'package:kuro_music/ui/screens/artist_screen.dart';
import 'package:kuro_music/ui/widgets/skeleton.dart';
import 'package:kuro_music/ui/widgets/song_quick_actions.dart';
import 'package:kuro_music/ui/widgets/song_tile.dart';

String _fixtureText(String name) => File('test/fixtures/$name').readAsStringSync();

const _page = '''
<html><script>ytcfg.set({"INNERTUBE_API_KEY":"test-key","INNERTUBE_CONTEXT_CLIENT_VERSION":"1.20260101.00.00","VISITOR_DATA":"visitor-1"});</script></html>
''';

http.Response _json(String body, [int status = 200]) =>
    http.Response.bytes(utf8.encode(body), status, headers: {'content-type': 'application/json'});

class _Fake {
  /// Browse answers wait for this when set.
  Completer<void>? gate;
  int browseStatus = 200;
  final List<String> browsed = [];

  /// Mix requests (a watch list on an artist Mix playlist) fail with this status when set.
  int? mixStatus;
  final List<Map<String, dynamic>> mixRequests = [];

  YtMusicNextClient get client => YtMusicNextClient(
        httpClient: MockClient((request) async {
          if (request.method == 'GET') return http.Response(_page, 200);
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          if (body.containsKey('browseId')) {
            browsed.add(body['browseId'] as String);
            if (gate != null) await gate!.future;
            if (browseStatus != 200) return _json('{}', browseStatus);
            final id = body['browseId'] as String;
            if (id.startsWith('MPRE')) return _json(_fixtureText('yt_browse_album.json'));
            if (id.startsWith('VL')) return _json(_fixtureText('yt_browse_playlist.json'));
            return _json(_fixtureText('yt_browse_artist_full.json'));
          }
          if ((body['playlistId'] as String?)?.startsWith('RDEM') ?? false) {
            mixRequests.add(body);
            if (mixStatus != null) return _json('{}', mixStatus!);
            return _json(_fixtureText('yt_next_radio.json'));
          }
          return _json(_fixtureText('yt_next_seed.json'));
        }),
        timeout: const Duration(seconds: 2),
        retryDelay: Duration.zero,
      );
}

SongModel _song(String id, String artist) =>
    SongModel(id: id, title: 'Song $id', artist: artist, thumbnailUrl: '', duration: const Duration(minutes: 3));

const _rexId = 'UCRI-Ds5eY70A4oeHggAFBbg';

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

  /// A tall screen, so every section is built without scrolling.
  void tallScreen(WidgetTester tester, {double height = 3200}) {
    tester.view.physicalSize = Size(800, height);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  }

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
  }

  ArtistScreen artistPage() => ArtistScreen(
        browseId: _rexId,
        name: 'Rex Orange County',
        client: fake.client,
        tintLoader: (_, _) async => Colors.teal,
      );

  Future<void> settle(WidgetTester tester) async {
    await tester.pump();
    // Long enough for the page transition (about 800 ms on this platform).
    await tester.pump(const Duration(milliseconds: 1000));
    // A page that has finished leaving is removed on the next frame.
    await tester.pump();
  }

  group('artist page', () {
    testWidgets('shows the name and placeholders at once, then the whole page', (tester) async {
      tallScreen(tester);
      fake.gate = Completer<void>();
      await pumpApp(tester, artistPage());
      await tester.pump();

      expect(find.text('Rex Orange County'), findsWidgets, reason: 'the header shows before anything loads');
      expect(find.byType(SkeletonBlock), findsWidgets);
      expect(find.text('Popular'), findsNothing);

      fake.gate!.complete();
      await settle(tester);

      expect(find.byType(SkeletonBlock), findsNothing);
      expect(find.text('59.3M monthly audience'), findsOneWidget, reason: 'in the header');
      expect(find.text('Popular'), findsOneWidget);
      expect(find.text('All Songs'), findsOneWidget);
      expect(find.text('Hannah Montana'), findsWidgets);
      expect(find.text('4.6M plays'), findsOneWidget);
      expect(find.descendant(of: find.byType(PopularSongs), matching: find.text('1')), findsOneWidget);
      expect(find.descendant(of: find.byType(PopularSongs), matching: find.text('5')), findsOneWidget);
      expect(find.descendant(of: find.byType(ArtistAllSongs), matching: find.text('1')), findsOneWidget);
      expect(find.descendant(of: find.byType(ArtistAllSongs), matching: find.text('10')), findsNothing, reason: 'inside scrollable container');
      expect(find.descendant(of: find.byType(ArtistAllSongs), matching: find.text('11')), findsNothing);
      expect(find.text('Albums'), findsOneWidget);
      expect(find.text('Dream Fatigue'), findsOneWidget);
      expect(find.text('Album · 2026'), findsOneWidget);
      expect(find.text('Singles & EPs'), findsOneWidget);
      expect(find.text('Single · 2026'), findsWidgets);
      expect(find.text('About'), findsOneWidget);
      expect(find.text('940,340,779'), findsOneWidget, reason: 'total views as a stat');
      expect(find.text('Fans might also like'), findsOneWidget);
      expect(find.text('The Walters'), findsOneWidget);
    });

    testWidgets('a failure shows a retry that works', (tester) async {
      tallScreen(tester);
      fake.browseStatus = 404;
      await pumpApp(tester, artistPage());
      await settle(tester);
      expect(find.text('Could not load this artist'), findsOneWidget);
      expect(find.text('Popular'), findsNothing);

      fake.browseStatus = 200;
      await tester.tap(find.text('Try again'));
      await settle(tester);
      expect(find.text('Popular'), findsOneWidget);
    });

    testWidgets('follow toggles, shows the state, and is remembered by the library', (tester) async {
      tallScreen(tester);
      await pumpApp(tester, artistPage());
      await settle(tester);

      expect(find.text('Follow'), findsOneWidget);
      await tester.tap(find.text('Follow'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Following'), findsOneWidget);
      expect(library.isFollowing(_rexId), isTrue);

      await tester.tap(find.text('Following'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Follow'), findsOneWidget);
      expect(library.isFollowing(_rexId), isFalse);
    });

    testWidgets('play queues the popular songs under the artist\'s name', (tester) async {
      tallScreen(tester);
      await pumpApp(tester, artistPage());
      await settle(tester);

      await tester.tap(find.byTooltip('Play'));
      await tester.pump();
      await tester.pump();

      expect(player.currentSong?.id, 'FMs5j-EWd58');
      expect(player.queueLabel, 'Rex Orange County');
      expect(player.queue.length, greaterThanOrEqualTo(5));
    });

    testWidgets('Start radio plays the Mix from the page Mix button', (tester) async {
      tallScreen(tester);
      await pumpApp(tester, artistPage());
      await settle(tester);

      await tester.tap(find.byTooltip('Start radio'));
      for (var i = 0; i < 12; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }

      expect(fake.mixRequests, hasLength(1));
      expect(fake.mixRequests.single['playlistId'], 'RDEMsxVn31Hu0jgNXSwZWJ8QRw');
      expect(fake.mixRequests.single['videoId'], 'r9oaudbo8A0');
      expect(fake.mixRequests.single['params'], 'wAEB');
      expect(player.queueLabel, 'Rex Orange County Mix');
      expect(player.queue.length, greaterThan(5));
      expect(player.currentSong?.id, player.queue.first.id);
    });

    testWidgets('Start radio falls back to a radio from the top song when the Mix cannot load', (tester) async {
      tallScreen(tester);
      fake.mixStatus = 500;
      await pumpApp(tester, artistPage());
      await settle(tester);

      await tester.tap(find.byTooltip('Start radio'));
      for (var i = 0; i < 12; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }

      expect(player.currentSong?.id, 'FMs5j-EWd58', reason: 'the top song');
      expect(player.queueLabel, isNull);
    });

    testWidgets('tapping a popular song plays from that row and queues all songs', (tester) async {
      tallScreen(tester);
      await pumpApp(tester, artistPage());
      await settle(tester);

      // The song in Popular (a single of the same name is the latest release).
      final second = find.descendant(of: find.byType(PopularSongs), matching: find.text('Hannah Montana'));
      await tester.tap(second);
      await tester.pump();
      await tester.pump();
      expect(player.currentSong, isNotNull);
      expect(player.queueLabel, 'Rex Orange County');
      expect(player.queue.length, greaterThan(10), reason: 'includes all songs in queue');
    });

    testWidgets('a release from this year gets the latest-release banner', (tester) async {
      tallScreen(tester);
      await pumpApp(tester, artistPage());
      await settle(tester);
      expect(find.text('LATEST RELEASE'), DateTime.now().year == 2026 ? findsOneWidget : findsNothing);
    });

    testWidgets('tapping a song in All Songs plays that song and includes all songs in the queue', (tester) async {
      tallScreen(tester);
      await pumpApp(tester, artistPage());
      await settle(tester);

      // Tap song from All Songs section
      final allSongsSection = find.byType(ArtistAllSongs);
      expect(allSongsSection, findsOneWidget);
      final firstInAll = find.descendant(of: allSongsSection, matching: find.byType(InkWell)).first;
      await tester.tap(firstInAll);
      await tester.pump();
      await tester.pump();

      expect(player.currentSong, isNotNull);
      expect(player.queueLabel, 'Rex Orange County');
      expect(player.queue.length, greaterThan(10), reason: 'queue includes popular and all songs');
    });

    testWidgets('scrolling triggers lazy loading to reveal more songs in All Songs', (tester) async {
      tallScreen(tester);

      await pumpApp(tester, artistPage());
      await settle(tester);

      expect(find.descendant(of: find.byType(ArtistAllSongs), matching: find.text('1')), findsOneWidget);
      expect(find.descendant(of: find.byType(ArtistAllSongs), matching: find.text('12')), findsNothing);

      // Scroll down inside the All Songs container
      final allSongsScrollable = find.descendant(
        of: find.byType(ArtistAllSongs),
        matching: find.byType(Scrollable),
      );
      await tester.drag(allSongsScrollable, const Offset(0, -800));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      // After scroll, lazy loading triggers expanding visible count to include remaining songs
      expect(find.descendant(of: find.byType(ArtistAllSongs), matching: find.text('12')), findsOneWidget);
    });

    testWidgets('an album opens its page; its artist link goes back to this page', (tester) async {
      tallScreen(tester);
      await pumpApp(tester, artistPage());
      await settle(tester);

      await tester.tap(find.text('Dream Fatigue'));
      await settle(tester);
      expect(find.byType(AlbumScreen), findsOneWidget);
      expect(find.text('Penelope'), findsOneWidget);
      expect(find.text('Album · 2026 · 12 songs · 39 min'), findsOneWidget);

      await tester.tap(find.text('Rex Orange County').last);
      await settle(tester);
      expect(find.byType(AlbumScreen), findsNothing);
      expect(find.byType(ArtistScreen), findsOneWidget, reason: 'went back, did not stack another copy');
    });

    testWidgets('a similar artist opens on top, and back returns', (tester) async {
      tallScreen(tester);
      await pumpApp(tester, artistPage());
      await settle(tester);

      await tester.tap(find.text('The Walters'));
      await settle(tester);
      expect(find.byType(ArtistScreen, skipOffstage: false), findsNWidgets(2));
      expect(fake.browsed, contains('UCWXnGZRSAZJQ7JV7id5fufg'));

      await tester.tap(find.byTooltip('Back'));
      await settle(tester);
      expect(find.byType(ArtistScreen), findsOneWidget);
    });

    testWidgets('can be found from one of the artist\'s songs', (tester) async {
      tallScreen(tester);
      await pumpApp(
        tester,
        ArtistScreen(songId: 'any', name: 'Rex Orange County', client: fake.client, tintLoader: (_, _) async => null),
      );
      await settle(tester);
      expect(find.text('Popular'), findsOneWidget);
    });

    testWidgets('the About text can be expanded', (tester) async {
      tallScreen(tester);
      await pumpApp(tester, artistPage());
      await settle(tester);

      expect(find.text('More'), findsOneWidget);
      await tester.tap(find.text('More'));
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('Less'), findsOneWidget);
    });

    testWidgets('fits a narrow phone without overflowing', (tester) async {
      tester.view.physicalSize = const Size(360, 3200);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await pumpApp(tester, artistPage());
      await settle(tester);
      await tester.tap(find.text('Follow'));
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('Popular'), findsOneWidget);
      expect(find.text('Following'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('scrolling collapses the header: big name out, bar title in, back stays', (tester) async {
      tallScreen(tester, height: 900);
      await pumpApp(tester, artistPage());
      await settle(tester);

      double opacityOfNameWidgets() {
        final values = tester
            .widgetList<Opacity>(find.ancestor(of: find.text('Rex Orange County'), matching: find.byType(Opacity)))
            .map((o) => o.opacity)
            .toList();
        return values.isEmpty ? -1 : values.reduce((a, b) => a > b ? a : b);
      }

      expect(find.byTooltip('Back'), findsOneWidget);
      await tester.drag(find.byType(CustomScrollView), const Offset(0, -900));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      expect(find.byTooltip('Back'), findsOneWidget);
      final shown = tester
          .widgetList<Opacity>(find.ancestor(of: find.text('Rex Orange County'), matching: find.byType(Opacity)))
          .map((o) => o.opacity)
          .toList();
      expect(shown, contains(1.0), reason: 'the bar title');
      expect(shown, contains(0.0), reason: 'the big name has faded out');
      expect(opacityOfNameWidgets(), 1.0);
    });
  });

  group('album page', () {
    AlbumScreen albumPage() => AlbumScreen(
          browseId: 'MPREb_2cAbYSqcD5J',
          title: 'Dream Fatigue',
          artistName: 'Rex Orange County',
          client: fake.client,
          tintLoader: (_, _) async => Colors.indigo,
        );

    testWidgets('shows the title at once, then the tracks with durations', (tester) async {
      tallScreen(tester);
      fake.gate = Completer<void>();
      await pumpApp(tester, albumPage());
      await tester.pump();
      expect(find.text('Dream Fatigue'), findsWidgets);
      expect(find.byType(SkeletonBlock), findsWidgets);

      fake.gate!.complete();
      await settle(tester);
      expect(find.byType(SkeletonBlock), findsNothing);
      expect(find.text('Penelope'), findsOneWidget);
      expect(find.text('2:54'), findsOneWidget);
      expect(find.text('Play'), findsOneWidget);
      expect(find.text('Shuffle'), findsOneWidget);
    });

    testWidgets('Play queues the album under its title, from the first track', (tester) async {
      tallScreen(tester);
      await pumpApp(tester, albumPage());
      await settle(tester);

      await tester.tap(find.text('Play'));
      await tester.pump();
      await tester.pump();
      expect(player.currentSong?.title, 'Penelope');
      expect(player.queueLabel, 'Dream Fatigue');
    });

    testWidgets('a failure shows a retry', (tester) async {
      tallScreen(tester);
      fake.browseStatus = 404;
      await pumpApp(tester, albumPage());
      await settle(tester);
      expect(find.text('Could not load the tracks'), findsOneWidget);

      fake.browseStatus = 200;
      await tester.tap(find.text('Try again'));
      await settle(tester);
      expect(find.text('Penelope'), findsOneWidget);
    });
  });

  group('ways into the artist page', () {
    Future<void> openSheet(WidgetTester tester, {bool showPlay = true, bool showGoToArtist = true}) async {
      await pumpApp(
        tester,
        Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showSongQuickActions(
                context,
                _song('s1', 'Rex Orange County, Someone Else'),
                showPlay: showPlay,
                showGoToArtist: showGoToArtist,
              ),
              child: const Text('open sheet'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open sheet'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 1000));
    }

    testWidgets('the quick-actions sheet offers Go to artist and opens the first credited artist', (tester) async {
      tallScreen(tester);
      await openSheet(tester);
      expect(find.text('Go to artist'), findsOneWidget);
      expect(find.text('Play now'), findsOneWidget);

      await tester.tap(find.text('Go to artist'));
      await settle(tester);
      expect(find.byType(ArtistScreen), findsOneWidget);
      expect(find.text('Popular'), findsOneWidget, reason: 'the artist was found from the song and loaded');
    });

    testWidgets('the sheet can leave out Play now and Go to artist', (tester) async {
      tallScreen(tester);
      await openSheet(tester, showPlay: false, showGoToArtist: false);
      expect(find.text('Go to artist'), findsNothing);
      expect(find.text('Play now'), findsNothing);
      expect(find.text('Add to queue'), findsOneWidget);
    });

    testWidgets('a song row\'s menu has Go to artist', (tester) async {
      tallScreen(tester);
      await pumpApp(tester, Scaffold(body: SongTile(song: _song('s1', 'Rex Orange County'))));
      await tester.tap(find.byIcon(Icons.more_vert));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 1000));
      // The test font is far wider than the real one, so the menu's rows
      // overflow here (and only here); nothing else may go wrong.
      final problem = tester.takeException();
      expect(problem == null || problem.toString().contains('overflowed'), isTrue, reason: '$problem');
      await tester.tap(find.text('Go to artist'));
      await settle(tester);
      expect(find.byType(ArtistScreen), findsOneWidget);
    });
  });
}
