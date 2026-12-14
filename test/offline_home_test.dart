// The offline Home: the downloads in a short card (with a page for all), and
// the playlists that are fully downloaded as collage tiles.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:kuro_music/models/playlist_model.dart';
import 'package:kuro_music/models/song_model.dart';
import 'package:kuro_music/providers/library_provider.dart';
import 'package:kuro_music/providers/player_provider.dart';
import 'package:kuro_music/services/storage_service.dart';
import 'package:kuro_music/ui/home/offline_sections.dart';
import 'package:kuro_music/ui/screens/downloaded_songs_screen.dart';
import 'package:kuro_music/ui/widgets/song_tile.dart';

SongModel _song(String id, {String cover = ''}) => SongModel(
  id: id,
  title: 'Song $id',
  artist: 'Artist',
  thumbnailUrl: cover,
  duration: const Duration(minutes: 3),
);

PlaylistModel _playlist(String id, List<SongModel> songs) =>
    PlaylistModel(id: id, title: 'List $id', songs: songs);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('playablePlaylists', () {
    final a = _song('a'), b = _song('b'), c = _song('c');

    test('keeps only playlists whose songs are all downloaded', () {
      final full = _playlist('full', [a, b]);
      final partial = _playlist('partial', [a, c]);
      final result = playablePlaylists([full, partial], {'a', 'b'});
      expect(result.map((p) => p.id), ['full']);
    });

    test('leaves out an empty playlist', () {
      expect(playablePlaylists([_playlist('e', [])], {'a'}), isEmpty);
    });

    test('nothing downloaded means no playlists', () {
      expect(
        playablePlaylists([
          _playlist('p', [a]),
        ], <String>{}),
        isEmpty,
      );
    });
  });

  test('the grid is two rows high, so columns are half the playlists', () {
    expect(
      [for (var n = 1; n <= 7; n++) playlistColumns(n)],
      [1, 1, 2, 2, 3, 3, 4],
    );
  });

  group('PlaylistCollage.coversOf', () {
    test('takes up to four different covers in song order', () {
      final p = _playlist('p', [
        _song('1', cover: 'u1'),
        _song('2', cover: 'u1'),
        _song('3', cover: 'u2'),
        _song('4', cover: ''),
        _song('5', cover: 'u3'),
        _song('6', cover: 'u4'),
        _song('7', cover: 'u5'),
      ]);
      expect(PlaylistCollage.coversOf(p), ['u1', 'u2', 'u3', 'u4']);
    });
  });

  group('offline sections', () {
    late LibraryProvider library;
    late PlayerProvider player;

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      StorageService().resetForTesting();
      library = LibraryProvider();
      await pumpEventQueue();
      player = PlayerProvider();
      addTearDown(() {
        player.dispose();
        library.dispose();
      });
    });

    Future<void> pump(WidgetTester tester, Widget child) async {
      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<LibraryProvider>.value(value: library),
            ChangeNotifierProvider<PlayerProvider>.value(value: player),
          ],
          child: MaterialApp(
            home: Scaffold(body: SingleChildScrollView(child: child)),
          ),
        ),
      );
      await tester.pump();
    }

    Future<void> download(WidgetTester tester, List<SongModel> songs) =>
        tester.runAsync(() async {
          for (final s in songs) {
            await library.markDownloaded(s);
          }
        });

    testWidgets('shows only a few songs and a Show all button', (tester) async {
      await pump(tester, const OfflineSections());
      await download(tester, [for (var i = 1; i <= 7; i++) _song('d$i')]);
      await tester.pump();

      expect(find.text('Downloads · 7'), findsOneWidget);
      expect(find.byType(SongTile), findsNWidgets(offlinePreviewCount));
      expect(find.text('Show all 7 songs'), findsOneWidget);
    });

    testWidgets('a short list has no Show all button', (tester) async {
      await pump(tester, const OfflineSections());
      await download(tester, [_song('d1'), _song('d2')]);
      await tester.pump();

      expect(find.text('Downloads · 2'), findsOneWidget);
      expect(find.textContaining('Show all'), findsNothing);
    });

    testWidgets('Show all opens the full list of downloads', (tester) async {
      await pump(tester, const OfflineSections());
      await download(tester, [for (var i = 1; i <= 6; i++) _song('d$i')]);
      await tester.pump();

      await tester.tap(find.text('Show all 6 songs'));
      await tester.pumpAndSettle();
      expect(find.byType(DownloadedSongsScreen), findsOneWidget);
      expect(find.text('Song d6'), findsOneWidget);
    });

    testWidgets('lists only playlists that are fully downloaded', (
      tester,
    ) async {
      final a = _song('a'), b = _song('b'), c = _song('c');
      await tester.runAsync(() async {
        final full = await library.createPlaylist('Road trip');
        await library.addSongToPlaylist(full, a);
        await library.addSongToPlaylist(full, b);
        final partial = await library.createPlaylist('Half done');
        await library.addSongToPlaylist(partial, a);
        await library.addSongToPlaylist(partial, c);
        await library.createPlaylist('Empty one');
      });
      await download(tester, [a, b]);
      await pump(tester, const OfflineSections());

      expect(find.text('Playlists'), findsOneWidget);
      expect(find.text('Road trip'), findsOneWidget);
      expect(find.text('2 songs'), findsOneWidget);
      expect(find.text('Half done'), findsNothing);
      expect(find.text('Empty one'), findsNothing);
    });

    testWidgets('a playlist drops out once one of its songs is removed from '
        'the phone', (tester) async {
      final a = _song('a'), b = _song('b');
      await tester.runAsync(() async {
        final id = await library.createPlaylist('Mix');
        await library.addSongToPlaylist(id, a);
        await library.addSongToPlaylist(id, b);
      });
      await download(tester, [a]);
      await pump(tester, const OfflineSections());
      expect(find.text('Mix'), findsNothing);

      await download(tester, [b]);
      await tester.pump();
      expect(find.text('Mix'), findsOneWidget);
    });

    Future<void> makeLists(WidgetTester tester, int n) =>
        tester.runAsync(() async {
          for (var i = 1; i <= n; i++) {
            final id = await library.createPlaylist('Mix $i');
            await library.addSongToPlaylist(id, _song('s$i'));
          }
        });

    testWidgets('Home shows every playlist with songs, downloaded or not', (
      tester,
    ) async {
      await makeLists(tester, 2);
      await tester.runAsync(() => library.createPlaylist('Empty'));
      await pump(tester, const HomePlaylistsSection());

      expect(find.text('Your playlists'), findsOneWidget);
      expect(find.text('Mix 1'), findsOneWidget);
      expect(find.text('Mix 2'), findsOneWidget);
      expect(find.text('Empty'), findsNothing);
    });

    testWidgets('Home shows nothing without a playlist', (tester) async {
      await pump(tester, const HomePlaylistsSection());
      expect(find.text('Your playlists'), findsNothing);
    });

    testWidgets('three playlists sit in one line', (tester) async {
      await makeLists(tester, 3);
      await pump(tester, const HomePlaylistsSection());

      final y = [
        for (var i = 1; i <= 3; i++) tester.getTopLeft(find.text('Mix $i')).dy,
      ];
      expect(y[1], y[0]);
      expect(y[2], y[0]);
      expect(
        tester.getTopLeft(find.text('Mix 2')).dx,
        greaterThan(tester.getTopLeft(find.text('Mix 1')).dx),
      );
    });

    testWidgets('four playlists fill a grid two across and two down', (
      tester,
    ) async {
      await makeLists(tester, 4);
      await pump(tester, const HomePlaylistsSection());

      Offset at(int i) => tester.getTopLeft(find.text('Mix $i'));
      // Each column runs top to bottom.
      expect(at(2).dx, at(1).dx);
      expect(at(2).dy, greaterThan(at(1).dy));
      expect(at(3).dx, greaterThan(at(1).dx));
      expect(at(3).dy, at(1).dy);
      expect(at(4).dy, at(2).dy);
    });

    testWidgets('more playlists page sideways and the card stays as tall', (
      tester,
    ) async {
      await makeLists(tester, 5);
      await pump(tester, const HomePlaylistsSection());
      final fiveHigh = tester.getSize(find.byType(OfflineCard)).height;

      await tester.runAsync(() async {
        for (var i = 6; i <= 12; i++) {
          final id = await library.createPlaylist('Mix $i');
          await library.addSongToPlaylist(id, _song('s$i'));
        }
      });
      await tester.pump();
      expect(tester.getSize(find.byType(OfflineCard)).height, fiveHigh);

      final grid = find.byKey(const ValueKey('playlist_grid'));
      await tester.drag(grid, const Offset(-600, 0));
      await tester.pumpAndSettle();
      expect(find.text('Mix 5'), findsOneWidget);
      expect(
        find.text('Mix 1'),
        findsNothing,
        reason: 'the first page is gone',
      );
    });

    testWidgets('exactly four playlists show as one 2 x 2 page with no dots', (
      tester,
    ) async {
      await makeLists(tester, 4);
      await pump(tester, const HomePlaylistsSection());
      expect(find.byKey(const ValueKey('playlist_dots')), findsNothing);
      for (var i = 1; i <= 4; i++) {
        expect(find.text('Mix $i'), findsOneWidget);
      }
    });

    testWidgets('a dot for every page of four, the one in view is longer', (
      tester,
    ) async {
      await makeLists(tester, 9);
      await pump(tester, const HomePlaylistsSection());
      expect(playlistPages(9), 3);
      for (var i = 0; i < 3; i++) {
        expect(find.byKey(ValueKey('playlist_dot_$i')), findsOneWidget);
      }
      double width(int i) =>
          tester.getSize(find.byKey(ValueKey('playlist_dot_$i'))).width;
      await tester.pumpAndSettle();
      expect(width(0), greaterThan(width(1)));

      await tester.drag(
        find.byKey(const ValueKey('playlist_grid')),
        const Offset(-600, 0),
      );
      await tester.pumpAndSettle();
      expect(width(1), greaterThan(width(0)));
      expect(find.text('Mix 5'), findsOneWidget);
    });

    testWidgets('the four tiles fill the card and no part of a fifth shows', (
      tester,
    ) async {
      await makeLists(tester, 6);
      await pump(tester, const HomePlaylistsSection());
      final card = tester.getRect(find.byType(OfflineCard));
      final left = tester.getTopLeft(find.text('Mix 1')).dx;
      final right = tester.getTopLeft(find.text('Mix 3')).dx;
      expect(left, greaterThanOrEqualTo(card.left + 16));
      expect(
        right,
        greaterThan(left + 100),
        reason: 'two columns side by side',
      );
      // Page two's first tile is off screen, not peeking in from the edge.
      expect(find.text('Mix 5').hitTestable(), findsNothing);
    });

    testWidgets('playlistPages counts pages of four', (tester) async {
      expect(
        [
          for (final n in [1, 4, 5, 8, 9]) playlistPages(n),
        ],
        [1, 1, 2, 2, 3],
      );
    });

    testWidgets('nothing downloaded shows nothing', (tester) async {
      await pump(tester, const OfflineSections());
      expect(find.text('Playlists'), findsNothing);
      expect(find.textContaining('Downloads'), findsNothing);
    });
  });
}
