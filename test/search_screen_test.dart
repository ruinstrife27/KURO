// The search page and the playlist page it opens, against a fake HTTP client
// that serves captured responses.

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:kuro_music/providers/library_provider.dart';
import 'package:kuro_music/providers/player_provider.dart';
import 'package:kuro_music/services/storage_service.dart';
import 'package:kuro_music/services/yt_music_next_client.dart';
import 'package:kuro_music/ui/glass/glass_kit.dart';
import 'package:kuro_music/ui/screens/artist_screen.dart';
import 'package:kuro_music/ui/screens/playlist_screen.dart';
import 'package:kuro_music/ui/screens/search_screen.dart';
import 'package:kuro_music/ui/search/search_rows.dart';
import 'package:kuro_music/ui/widgets/kuro_glass_surface.dart';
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

class _Fake {
  final searches = <Map<String, dynamic>>[];
  final browsed = <String>[];
  bool failBrowse = false;

  /// Playlist answers wait for this when set.
  Completer<void>? gate;

  YtMusicNextClient get client => YtMusicNextClient(
    httpClient: MockClient((request) async {
      if (request.method == 'GET') return http.Response(_page, 200);
      final body = jsonDecode(request.body) as Map<String, dynamic>;
      if (request.url.path.endsWith('/music/get_search_suggestions')) {
        return _json(_fixture('yt_search_suggestions'));
      }
      if (request.url.path.endsWith('/browse')) {
        browsed.add(body['browseId'] as String);
        if (gate != null) await gate!.future;
        if (failBrowse) return http.Response('error', 400);
        return _json(_fixture('yt_browse_playlist'));
      }
      searches.add(body);
      final params = body['params'] as String?;
      return _json(
        _fixture(switch (params) {
          null =>
            (body['query'] as String).contains('playlist')
                ? 'yt_search_all_playlist'
                : 'yt_search_all_artist',
          'EgWKAQIIAWoMEA4QChADEAQQCRAF' => 'yt_search_songs',
          'EgWKAQIQAWoMEA4QChADEAQQCRAF' => 'yt_search_videos',
          'EgWKAQIYAWoMEA4QChADEAQQCRAF' => 'yt_search_albums',
          'EgWKAQIgAWoMEA4QChADEAQQCRAF' => 'yt_search_artists',
          _ => 'yt_search_playlists',
        }),
      );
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

  void tallScreen(WidgetTester tester, {double height = 4200}) {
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
    await tester.pump();
  }

  Widget searchScreen() => SearchScreen(
    client: fake.client,
    suggestDelay: const Duration(milliseconds: 10),
  );

  Future<void> search(WidgetTester tester, String text) async {
    await tester.enterText(find.byType(TextField), text);
    await tester.pump(const Duration(milliseconds: 50));
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
  }

  Future<void> settle(WidgetTester tester) async {
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 1000));
    await tester.pump();
  }

  group('before searching', () {
    testWidgets('lists the kept searches, which can be tapped or removed', (
      tester,
    ) async {
      tallScreen(tester);
      await StorageService().saveRecentSearches(['Maki', 'Dionela']);
      await pumpApp(tester, searchScreen());
      await tester.pump(const Duration(milliseconds: 50));

      expect(find.text('Recent'), findsOneWidget);
      expect(find.text('Maki'), findsOneWidget);
      expect(find.text('Dionela'), findsOneWidget);

      await tester.tap(find.byTooltip('Remove "Maki"'));
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.text('Maki'), findsNothing);
      expect(await StorageService().loadRecentSearches(), ['Dionela']);

      await tester.tap(find.text('Dionela'));
      await tester.pump(const Duration(milliseconds: 100));
      expect(fake.searches.any((s) => s['query'] == 'Dionela'), isTrue);
    });

    testWidgets(
      'has a big title, which gives its room back once you start typing',
      (tester) async {
        tallScreen(tester);
        await pumpApp(tester, searchScreen());
        await tester.pump(const Duration(milliseconds: 50));
        expect(find.text('Search'), findsOneWidget);
        expect(find.text('Find something'), findsNothing);

        await tester.enterText(find.byType(TextField), 'a');
        await tester.pump(const Duration(milliseconds: 100));
        await tester.pump(const Duration(milliseconds: 400));
        expect(find.text('Search'), findsNothing);
      },
    );

    testWidgets(
      'keeps the searches as flat rows, even a very long one on a narrow phone',
      (tester) async {
        tester.view.physicalSize = const Size(360, 780);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        const long =
            'a very long search that somebody typed once and never meant to keep for good';
        await StorageService().saveRecentSearches([long, 'Maki']);
        await pumpApp(tester, searchScreen());
        await tester.pump(const Duration(milliseconds: 50));

        expect(find.byKey(const ValueKey('recent:Maki')), findsOneWidget);
        final pill = tester.getSize(find.byKey(const ValueKey('recent:$long')));
        expect(
          pill.width,
          lessThanOrEqualTo(360),
          reason: "a long search is cut with dots, not pushed off screen",
        );
        expect(
          pill.height,
          greaterThanOrEqualTo(48),
          reason: 'tall enough to touch',
        );
        expect(
          find.descendant(
            of: find.byKey(const ValueKey('recent:Maki')),
            matching: find.byIcon(Icons.history_rounded),
          ),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets('shows no made-up searches when none were kept', (
      tester,
    ) async {
      await pumpApp(tester, searchScreen());
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.text('Recent'), findsNothing);
      expect(find.text('Maki'), findsNothing);
    });
  });

  group('typing', () {
    testWidgets('offers suggestions, and choosing one searches for it', (
      tester,
    ) async {
      tallScreen(tester);
      await pumpApp(tester, searchScreen());

      await tester.enterText(find.byType(TextField), 'arth');
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump();

      final suggestion = find.byWidgetPredicate(
        (w) =>
            w.key is ValueKey &&
            (w.key as ValueKey).value.toString().startsWith('suggestion:'),
      );
      expect(suggestion, findsWidgets);

      final first = (tester.widget(suggestion.first).key as ValueKey).value
          .toString()
          .substring('suggestion:'.length);
      await tester.tap(suggestion.first);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(fake.searches.any((s) => s['query'] == first), isTrue);
      expect(await StorageService().loadRecentSearches(), [first]);
    });
  });

  group('results', () {
    testWidgets(
      'an artist search shows the top result and songs, artists, albums and playlists',
      (tester) async {
        tallScreen(tester);
        await pumpApp(tester, searchScreen());
        await search(tester, 'arthur nery');

        expect(find.byType(TopResultCard), findsOneWidget);
        expect(find.text('ARTIST'), findsOneWidget);
        expect(find.text('Songs'), findsWidgets);
        expect(find.text('Artists'), findsWidgets);
        expect(find.text('Albums'), findsWidgets);
        expect(find.text('Playlists'), findsWidgets);
        expect(find.byType(SongResultRow), findsWidgets);
        expect(find.byType(ArtistStrip), findsOneWidget);
      },
    );

    testWidgets(
      'is flat: the kinds are plain words, the best match has no card, Cancel leaves the search',
      (tester) async {
        tallScreen(tester);
        await pumpApp(tester, searchScreen());
        expect(
          find.text('Cancel'),
          findsNothing,
          reason: 'nothing to leave yet',
        );
        await search(tester, 'arthur nery');

        expect(
          find.byType(GlassChip),
          findsNothing,
          reason: 'the kinds are text, not chips',
        );
        expect(
          find.descendant(
            of: find.byType(TopResultCard),
            matching: find.byType(KuroGlassSurface),
          ),
          findsNothing,
        );
        expect(find.text('Cancel'), findsOneWidget);

        await tester.tap(find.text('Cancel'));
        await tester.pump(const Duration(milliseconds: 100));
        await tester.pump(const Duration(milliseconds: 400));
        expect(find.byType(TopResultCard), findsNothing);
        expect(
          find.text('Search'),
          findsOneWidget,
          reason: 'back to the start with the big title',
        );
        expect(
          tester.widget<TextField>(find.byType(TextField)).controller!.text,
          isEmpty,
        );
      },
    );

    testWidgets('a song row keeps its length and its whole title in view', (
      tester,
    ) async {
      tallScreen(tester);
      await pumpApp(tester, searchScreen());
      await search(tester, 'arthur nery');
      await tester.tap(find.text('Songs').last);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(
        find.text('3:27'),
        findsWidgets,
        reason: 'the length of TAKE ALL THE LOVE',
      );
      final title = tester.widget<Text>(find.text('TAKE ALL THE LOVE').first);
      expect(
        title.maxLines,
        2,
        reason: 'a long title wraps instead of being cut at a few letters',
      );
      expect(
        find.byIcon(Icons.favorite_border_rounded),
        findsNothing,
        reason: 'only the menu sits beside the text',
      );
    });

    testWidgets('each kind of result has its own list', (tester) async {
      tallScreen(tester);
      await pumpApp(tester, searchScreen());
      await search(tester, 'arthur nery');

      Future<void> choose(String label) async {
        await tester.tap(find.widgetWithText(Semantics, label).first);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));
      }

      await choose('Videos');
      expect(find.byType(VideoResultRow), findsWidgets);
      await choose('Artists');
      expect(find.byType(ArtistResultRow), findsWidgets);
      await choose('Albums');
      expect(find.byType(AlbumResultRow), findsWidgets);
      await choose('Playlists');
      expect(find.byType(PlaylistResultRow), findsWidgets);
    });

    testWidgets('a playlist search finds playlists', (tester) async {
      tallScreen(tester);
      await pumpApp(tester, searchScreen());
      await search(tester, 'outsider house 2026 playlist');

      expect(find.text('PLAYLIST'), findsOneWidget, reason: 'the top result');
      expect(find.byType(CoverStrip), findsWidgets);
      expect(
        find.textContaining('Outsider House 2026', findRichText: true),
        findsWidgets,
      );
    });

    testWidgets(
      'a search that cannot be made says so and offers to try again',
      (tester) async {
        await pumpApp(
          tester,
          SearchScreen(
            client: YtMusicNextClient(
              httpClient: MockClient((r) async => http.Response('x', 500)),
              timeout: const Duration(seconds: 1),
              retryDelay: Duration.zero,
            ),
          ),
        );
        await search(tester, 'arthur nery');
        expect(find.text('Search is not reachable'), findsOneWidget);
        expect(find.text('Try again'), findsOneWidget);
      },
    );
  });

  group('playlist page', () {
    Widget playlistPage() => RemotePlaylistScreen(
      playlistId: 'PLabc',
      title: 'Outsider House 2026',
      owner: 'Somebody',
      client: fake.client,
      tintLoader: (_, _) async => Colors.teal,
    );

    testWidgets('shows the title at once, then the tracks with their lengths', (
      tester,
    ) async {
      tallScreen(tester);
      fake.gate = Completer<void>();
      await pumpApp(tester, playlistPage());
      expect(find.text('Outsider House 2026'), findsWidgets);
      expect(find.text('Somebody'), findsOneWidget);
      expect(find.text('Play'), findsNothing);

      fake.gate!.complete();
      await settle(tester);

      expect(fake.browsed, ['VLPLabc']);
      expect(find.text('Play'), findsOneWidget);
      expect(find.text('Shuffle'), findsOneWidget);
      expect(find.byTooltip('Download all'), findsOneWidget);
      expect(find.byTooltip('Save to library'), findsOneWidget);
      expect(find.byTooltip('More'), findsWidgets);
    });

    testWidgets(
      'playing starts the first track with the playlist as the queue',
      (tester) async {
        tallScreen(tester);
        await pumpApp(tester, playlistPage());
        await settle(tester);

        await tester.tap(find.text('Play'));
        await tester.pump();
        expect(player.queue.length, greaterThan(5));
        expect(player.currentSong, isNotNull);
      },
    );

    testWidgets('download button on remote playlist is clickable', (
      tester,
    ) async {
      tallScreen(tester);
      await pumpApp(tester, playlistPage());
      await settle(tester);

      expect(find.byTooltip('Download all'), findsOneWidget);
      await tester.tap(find.byTooltip('Download all'));
      await tester.pump();
    });

    testWidgets('saving keeps a copy in the library with its tracks', (
      tester,
    ) async {
      tallScreen(tester);
      await pumpApp(tester, playlistPage());
      await settle(tester);

      await tester.tap(find.byTooltip('Save to library'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      expect(library.playlists, hasLength(1));
      final saved = library.playlists.single;
      expect(saved.songs.length, greaterThan(5));
      expect(saved.title, isNotEmpty);
      expect(
        saved.songs.map((s) => s.id).toSet(),
        hasLength(saved.songs.length),
      );
      await tester.pump(const Duration(seconds: 4));
    });

    testWidgets('a playlist that cannot be loaded offers another try', (
      tester,
    ) async {
      fake.failBrowse = true;
      await pumpApp(tester, playlistPage());
      await settle(tester);
      expect(find.text('Could not load this playlist'), findsOneWidget);

      fake.failBrowse = false;
      await tester.tap(find.text('Try again'));
      await settle(tester);
      expect(find.text('Could not load this playlist'), findsNothing);
      expect(find.text('Play'), findsOneWidget);
    });

    testWidgets(
      'opening a playlist hit from a search result goes to its page',
      (tester) async {
        tallScreen(tester);
        await pumpApp(tester, searchScreen());
        await search(tester, 'outsider house 2026 playlist');
        await tester.tap(find.text('PLAYLIST'));
        await settle(tester);

        expect(find.byType(RemotePlaylistScreen), findsOneWidget);
        expect(fake.browsed.single, startsWith('VL'));
      },
    );
  });
}
