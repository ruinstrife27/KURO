// Playlist, album and artist pages: the four-cover collage, the length in
// words, find and sort inside a playlist, smart shuffle, the listener's top
// songs by an artist and the latest-release banner.
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kuro_music/models/artist_profile.dart';
import 'package:kuro_music/models/play_counts.dart';
import 'package:kuro_music/models/playlist_model.dart';
import 'package:kuro_music/models/song_model.dart';
import 'package:kuro_music/providers/library_provider.dart';
import 'package:kuro_music/providers/player_provider.dart';
import 'package:kuro_music/services/storage_service.dart';
import 'package:kuro_music/theme/app_theme.dart';
import 'package:kuro_music/ui/artist/latest_release.dart';
import 'package:kuro_music/ui/artist/your_top_songs.dart';
import 'package:kuro_music/ui/library/playlist_collage.dart';
import 'package:kuro_music/ui/library/playlist_view.dart';
import 'package:kuro_music/ui/library/smart_shuffle.dart';
import 'package:kuro_music/ui/screens/playlist_detail_screen.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

SongModel song(
  String id, {
  String? title,
  String artist = 'Artist',
  String cover = '',
  int seconds = 200,
}) => SongModel(
  id: id,
  title: title ?? 'Song $id',
  artist: artist,
  thumbnailUrl: cover,
  duration: Duration(seconds: seconds),
);

PlaylistModel list(List<SongModel> songs, {String? thumb}) => PlaylistModel(
  id: 'p',
  title: 'Road trip',
  songs: songs,
  thumbnailUrl: thumb,
);

AlbumSummary release(String title, ReleaseKind kind, int? year) => AlbumSummary(
  browseId: 'MPRE$title',
  title: title,
  kind: kind,
  thumbnailUrl: '',
  year: year,
);

List<String> ids(List<SongModel> songs) => [for (final s in songs) s.id];

void main() {
  group('the cover', () {
    test('its own picture first', () {
      expect(
        PlaylistCollage.covers(list([song('a', cover: 'x')], thumb: 'own')),
        ['own'],
      );
    });

    test('four different song covers make a square', () {
      final songs = [
        song('a', cover: '1'),
        song('b', cover: '1'),
        song('c', cover: '2'),
        song('d'),
        song('e', cover: '3'),
        song('f', cover: '4'),
        song('g', cover: '5'),
      ];
      expect(PlaylistCollage.covers(list(songs)), ['1', '2', '3', '4']);
    });

    test('fewer than four: the first song cover, or none', () {
      expect(
        PlaylistCollage.covers(
          list([song('a', cover: '1'), song('b', cover: '2')]),
        ),
        ['1'],
      );
      expect(PlaylistCollage.covers(list([song('a')])), isEmpty);
    });
  });

  group('the length in words', () {
    test('minutes, then hours', () {
      expect(PlaylistLength.words(Duration.zero), '0 min');
      expect(PlaylistLength.words(const Duration(seconds: 20)), '1 min');
      expect(PlaylistLength.words(const Duration(minutes: 48)), '48 min');
      expect(PlaylistLength.words(const Duration(minutes: 120)), '2 hr');
      expect(
        PlaylistLength.words(const Duration(hours: 2, minutes: 4)),
        '2 hr 4 min',
      );
    });

    test('with the count', () {
      expect(PlaylistLength.summary(list(const [])), '0 songs');
      expect(
        PlaylistLength.summary(list([song('a', seconds: 180)])),
        '1 song · 3 min',
      );
      expect(
        PlaylistLength.summary(
          list([for (var i = 0; i < 20; i++) song('$i', seconds: 240)]),
        ),
        '20 songs · 1 hr 20 min',
      );
    });
  });

  group('find and sort', () {
    final songs = [
      song('1', title: 'Zebra', artist: 'Bee', seconds: 300),
      song('2', title: 'apple', artist: 'Cee', seconds: 100),
      song('3', title: 'Mango', artist: 'Ace', seconds: 200),
      song('4', title: 'Éclair', artist: 'Bee', seconds: 100),
    ];

    test('your order is kept unless another is chosen', () {
      expect(ids(PlaylistView.apply(songs)), ['1', '2', '3', '4']);
    });

    test('by title, artist or length, ties in your order', () {
      expect(ids(PlaylistView.apply(songs, sort: PlaylistSort.title)), [
        '2',
        '4',
        '3',
        '1',
      ]);
      // One artist's songs by title.
      expect(ids(PlaylistView.apply(songs, sort: PlaylistSort.artist)), [
        '3',
        '4',
        '1',
        '2',
      ]);
      expect(ids(PlaylistView.apply(songs, sort: PlaylistSort.length)), [
        '2',
        '4',
        '3',
        '1',
      ]);
    });

    test('find matches the title or the artist, accents ignored', () {
      expect(ids(PlaylistView.apply(songs, query: 'bee')), ['1', '4']);
      expect(ids(PlaylistView.apply(songs, query: 'eclair')), ['4']);
      expect(
        ids(PlaylistView.apply(songs, query: 'bee', sort: PlaylistSort.title)),
        ['4', '1'],
      );
      expect(PlaylistView.apply(songs, query: 'nothing'), isEmpty);
    });
  });

  group('smart shuffle', () {
    final own = [for (var i = 0; i < 9; i++) song('own$i')];
    final extra = [for (var i = 0; i < 10; i++) song('new$i')];

    test('one suggestion after every three songs', () {
      final mixed = SmartShuffle.mix(own, extra, math.Random(1));
      expect(mixed.length, 12);
      for (final at in [3, 7, 11]) {
        expect(mixed[at].id, startsWith('new'), reason: 'slot $at');
      }
      expect(SmartShuffle.suggestedIn(mixed, own), 3);
      expect(ids(mixed).where((id) => id.startsWith('own')).toSet().length, 9);
    });

    test('a suggestion already in the playlist or twice is left out', () {
      final mixed = SmartShuffle.mix(own, [
        own.first,
        song('new0'),
        song('new0'),
        song('new1'),
      ], math.Random(2));
      expect(SmartShuffle.suggestedIn(mixed, own), 2);
      expect(ids(mixed).toSet().length, mixed.length);
    });

    test('a short playlist still gets one; none found leaves it alone', () {
      final two = [song('a'), song('b')];
      expect(SmartShuffle.mix(two, extra, math.Random(3)).length, 3);
      expect(SmartShuffle.mix(two, const [], math.Random(3)).length, 2);
    });

    test('two songs of the playlist are the seeds', () {
      final seeds = SmartShuffle.seeds(own, math.Random(4));
      expect(seeds.length, 2);
      expect(seeds.toSet().length, 2);
      expect(own, containsAll(seeds));
    });
  });

  group('your top songs by an artist', () {
    final tallies = [
      PlayTally(song('a', artist: 'Arthur Nery'), 3),
      PlayTally(song('b', artist: 'Zack Tabudlo, Arthur Nery'), 7),
      PlayTally(song('c', artist: 'Arthur Nery'), 1),
      PlayTally(song('d', artist: 'Arthur Nerys Band'), 9),
      PlayTally(song('e', artist: 'Other'), 20),
    ];

    test('most played first, twice at least, whole name only', () {
      expect(
        [for (final t in YourTopSongs.pick(tallies, 'Arthur Nery')) t.song.id],
        ['b', 'a'],
      );
      expect(YourTopSongs.pick(tallies, ''), isEmpty);
      expect(YourTopSongs.playsText(1), 'You played it once');
      expect(YourTopSongs.playsText(7), 'You played it 7 times');
    });
  });

  group('latest release', () {
    test('only one from this year; singles first', () {
      final singles = [
        release('S1', ReleaseKind.single, 2026),
        release('S2', ReleaseKind.single, 2025),
      ];
      final albums = [release('A1', ReleaseKind.album, 2026)];
      expect(LatestReleaseBanner.pick(singles, albums, 2026)!.title, 'S1');
      expect(LatestReleaseBanner.pick(const [], albums, 2026)!.title, 'A1');
      expect(LatestReleaseBanner.pick(singles, albums, 2027), isNull);
      expect(
        LatestReleaseBanner.pick(
          [release('X', ReleaseKind.ep, null)],
          const [],
          2026,
        ),
        isNull,
      );
    });
  });

  group('on the pages', () {
    late LibraryProvider library;
    late PlayerProvider player;

    setUp(() async {
      SharedPreferences.setMockInitialValues({'kuro_smart_radio': false});
      StorageService().resetForTesting();
      library = LibraryProvider();
      await pumpEventQueue(times: 40);
      player = PlayerProvider(
        hooks: PlayerTestHooks(
          loadAudio: (song, isStale, progress) async => true,
          loadStallTimeout: const Duration(hours: 1),
        ),
      );
      addTearDown(() {
        player.dispose();
        library.dispose();
      });
    });

    Future<void> pumpWith(WidgetTester tester, Widget home) async {
      tester.view.physicalSize = const Size(800, 1800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<PlayerProvider>.value(value: player),
            ChangeNotifierProvider<LibraryProvider>.value(value: library),
          ],
          child: MaterialApp(theme: AppTheme.darkTheme, home: home),
        ),
      );
      await tester.pump();
    }

    Future<PlaylistModel> makeList(WidgetTester tester) async {
      late String id;
      await tester.runAsync(() async {
        id = await library.createPlaylist('Road trip');
        for (final s in [
          song('1', title: 'Zebra', artist: 'Bee', cover: 'c1'),
          song('2', title: 'Apple', artist: 'Cee', cover: 'c2'),
          song('3', title: 'Mango', artist: 'Ace', cover: 'c3'),
          song('4', title: 'Kiwi', artist: 'Bee', cover: 'c4'),
        ]) {
          await library.addSongToPlaylist(id, s);
        }
      });
      return library.playlists.firstWhere((p) => p.id == id);
    }

    double rowY(WidgetTester tester, String title) =>
        tester.getTopLeft(find.text(title)).dy;

    testWidgets('the header: collage, length in words', (tester) async {
      final playlist = await makeList(tester);
      await pumpWith(tester, PlaylistDetailScreen(playlist: playlist));
      expect(find.byKey(const ValueKey('playlist_collage')), findsOneWidget);
      expect(find.text('4 songs · 13 min'), findsOneWidget);
      expect(find.byTooltip('Smart shuffle'), findsOneWidget);
      // Your own playlist can be shared, beside the menu at the top.
      expect(find.byTooltip('Share'), findsOneWidget);
      expect(find.byTooltip('More'), findsOneWidget);
    });

    testWidgets('find and sort inside the playlist', (tester) async {
      final playlist = await makeList(tester);
      await pumpWith(tester, PlaylistDetailScreen(playlist: playlist));

      await tester.tap(find.byTooltip('Sort'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Title'));
      await tester.pumpAndSettle();
      expect(rowY(tester, 'Apple'), lessThan(rowY(tester, 'Kiwi')));
      expect(rowY(tester, 'Mango'), lessThan(rowY(tester, 'Zebra')));
      expect(find.byTooltip('Sorted by title'), findsOneWidget);
      expect(
        [for (final s in library.playlists.first.songs) s.id],
        ['1', '2', '3', '4'],
        reason: 'the saved order stays the listener\'s',
      );

      await tester.tap(find.byTooltip('Find in playlist'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('playlist_find_field')),
        'bee',
      );
      await tester.pump();
      expect(find.text('Zebra'), findsOneWidget);
      expect(find.text('Kiwi'), findsOneWidget);
      expect(find.text('Apple'), findsNothing);

      await tester.enterText(
        find.byKey(const ValueKey('playlist_find_field')),
        'zzz',
      );
      await tester.pump();
      expect(find.text('No songs here match "zzz"'), findsOneWidget);

      // Editing shows every song in the saved order.
      await tester.tap(find.text('Edit'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('playlist_find_field')), findsNothing);
      expect(rowY(tester, 'Zebra'), lessThan(rowY(tester, 'Apple')));
    });

    testWidgets('smart shuffle plays the mix; with nothing found, a shuffle', (
      tester,
    ) async {
      final playlist = await makeList(tester);
      await pumpWith(tester, const SizedBox());
      final context = tester.element(find.byType(SizedBox));

      await tester.runAsync(
        () => playSmartShuffle(
          context,
          playlist,
          random: math.Random(5),
          radio: (id) async => [song(id), song('x$id', title: 'Suggested $id')],
        ),
      );
      await tester.pump();
      expect(player.queue.length, 5);
      expect(
        player.queue.where((s) => s.id.startsWith('x')).length,
        1,
        reason: 'four songs leave room for one',
      );
      expect(player.isShuffle, isFalse, reason: 'the mix keeps its order');
      expect(player.queueLabel, 'Road trip · Smart shuffle');

      await tester.runAsync(
        () => playSmartShuffle(
          context,
          playlist,
          random: math.Random(6),
          radio: (_) async => throw StateError('offline'),
        ),
      );
      await tester.pump();
      expect(find.text('Shuffled without suggestions'), findsOneWidget);
      expect(player.queue.length, 4);
      expect(player.isShuffle, isTrue);
      await tester.pump(const Duration(seconds: 6));
    });

    testWidgets('your top songs show with their plays', (tester) async {
      await tester.runAsync(() async {
        await library.loadLibraryData();
        for (var i = 0; i < 3; i++) {
          await library.addToHistory(
            song('a', title: 'Pagsamo', artist: 'Arthur Nery'),
          );
        }
        await library.addToHistory(
          song('b', title: 'Once', artist: 'Arthur Nery'),
        );
      });
      await pumpWith(
        tester,
        const Scaffold(
          body: SingleChildScrollView(
            child: YourTopSongs(artistName: 'Arthur Nery'),
          ),
        ),
      );
      expect(find.text('Your top songs'), findsOneWidget);
      expect(find.text('Pagsamo'), findsOneWidget);
      expect(find.text('You played it 3 times'), findsOneWidget);
      expect(find.text('Once'), findsNothing, reason: 'played only once');
    });

    testWidgets('the latest-release banner opens the release', (tester) async {
      final opened = <String>[];
      final profile = ArtistProfile(
        browseId: 'UC1',
        name: 'Arthur Nery',
        description: '',
        topSongs: const [],
        topSongInfo: const {},
        plays: const {},
        albums: const [],
        singles: [release('Isa Lang', ReleaseKind.single, 2026)],
        similar: const [],
      );
      await pumpWith(
        tester,
        Scaffold(
          body: LatestReleaseBanner(
            profile: profile,
            now: DateTime(2026, 11, 15),
            onOpen: (r) => opened.add(r.title),
          ),
        ),
      );
      expect(find.text('LATEST RELEASE'), findsOneWidget);
      expect(find.text('Single · 2026'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('latest_release')));
      await tester.pumpAndSettle();
      expect(opened, ['Isa Lang']);

      await pumpWith(
        tester,
        Scaffold(
          body: LatestReleaseBanner(
            profile: profile,
            now: DateTime(2027, 1, 2),
            onOpen: (_) {},
          ),
        ),
      );
      expect(find.text('LATEST RELEASE'), findsNothing);
    });
  });
}
