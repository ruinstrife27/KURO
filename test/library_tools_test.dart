// The Library's tools: orders for each tab, a grid of playlists, pinned
// playlists, choosing several songs at once, and swiping a song row.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kuro_music/models/playlist_model.dart';
import 'package:kuro_music/models/song_model.dart';
import 'package:kuro_music/providers/library_provider.dart';
import 'package:kuro_music/providers/player_provider.dart';
import 'package:kuro_music/services/library_sort.dart';
import 'package:kuro_music/services/storage_service.dart';
import 'package:kuro_music/theme/app_theme.dart';
import 'package:kuro_music/ui/library/song_selection.dart';
import 'package:kuro_music/ui/screens/library_screen.dart';
import 'package:kuro_music/ui/widgets/song_tile.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

SongModel _song(String id, {String? title, String artist = 'Artist'}) =>
    SongModel(
      id: id,
      title: title ?? 'Song $id',
      artist: artist,
      thumbnailUrl: '',
      duration: const Duration(seconds: 200),
    );

PlaylistModel _playlist(String id, String title, int songs) => PlaylistModel(
  id: id,
  title: title,
  songs: [for (var i = 0; i < songs; i++) _song('$id$i')],
);

void main() {
  group('LibrarySort.songs', () {
    final list = [
      _song('1', title: 'beta', artist: 'Zed'),
      _song('2', title: 'Alpha', artist: 'abba'),
      _song('3', title: 'alpha', artist: 'Mid'),
    ];

    test('recently added keeps the order given', () {
      expect(LibrarySort.songs(list, SongSort.recent).map((s) => s.id), [
        '1',
        '2',
        '3',
      ]);
    });

    test('by title ignores case and keeps ties in the order given', () {
      expect(LibrarySort.songs(list, SongSort.title).map((s) => s.id), [
        '2',
        '3',
        '1',
      ]);
    });

    test('by artist ignores case, then by title', () {
      expect(LibrarySort.songs(list, SongSort.artist).map((s) => s.id), [
        '2',
        '3',
        '1',
      ]);
    });

    test('most played first, ties in the order given', () {
      final plays = {'3': 5, '1': 2};
      expect(
        LibrarySort.songs(
          list,
          SongSort.mostPlayed,
          plays: (id) => plays[id] ?? 0,
        ).map((s) => s.id),
        ['3', '1', '2'],
      );
    });

    test('does not change the list it was given', () {
      LibrarySort.songs(list, SongSort.title);
      expect(list.map((s) => s.id), ['1', '2', '3']);
    });
  });

  group('LibrarySort.playlists', () {
    // Kept oldest first, as the library stores them.
    final stored = [
      _playlist('a', 'Gym', 1),
      _playlist('b', 'chill', 3),
      _playlist('c', 'Focus', 3),
    ];

    test('recently added is newest first', () {
      expect(
        LibrarySort.playlists(stored, PlaylistSort.recent).map((p) => p.id),
        ['c', 'b', 'a'],
      );
    });

    test('by name and by size', () {
      expect(
        LibrarySort.playlists(stored, PlaylistSort.title).map((p) => p.id),
        ['b', 'c', 'a'],
      );
      // Same size: the newer one first.
      expect(
        LibrarySort.playlists(stored, PlaylistSort.size).map((p) => p.id),
        ['c', 'b', 'a'],
      );
    });

    test('pinned ones come first, each group in the chosen order', () {
      expect(
        LibrarySort.playlists(
          stored,
          PlaylistSort.title,
          pinned: {'a', 'c'},
        ).map((p) => p.id),
        ['c', 'a', 'b'],
      );
    });
  });

  group('LibraryView', () {
    test('goes to a map and back', () {
      const view = LibraryView(
        playlists: PlaylistSort.size,
        favorites: SongSort.artist,
        downloads: SongSort.mostPlayed,
        playlistGrid: true,
      );
      expect(LibraryView.fromMap(view.toMap()), view);
    });

    test('unknown or missing words fall back to the defaults', () {
      expect(
        LibraryView.fromMap({'playlists': 'nope', 'favorites': 3}),
        const LibraryView(),
      );
    });
  });

  group('SongSelection', () {
    test('toggles songs, and Select all chooses all or none', () {
      final s = SongSelection();
      addTearDown(s.dispose);
      expect(s.active, isFalse);
      s.toggle('a');
      expect(s.active, isTrue);
      s.toggle('a');
      expect(s.active, isFalse);

      s.toggle('b');
      s.toggleAll(['a', 'b', 'c']);
      expect(s.ids, {'a', 'b', 'c'});
      s.toggleAll(['a', 'b', 'c']);
      expect(s.active, isFalse);
    });

    test('gives the chosen songs in the list order', () {
      final s = SongSelection()
        ..toggle('3')
        ..toggle('1');
      addTearDown(s.dispose);
      expect(
        s.pickFrom([_song('1'), _song('2'), _song('3')]).map((x) => x.id),
        ['1', '3'],
      );
    });
  });

  group('with the library', () {
    late LibraryProvider library;
    late PlayerProvider player;

    setUp(() async {
      SharedPreferences.setMockInitialValues({'kuro_smart_radio': false});
      StorageService().resetForTesting();
      library = LibraryProvider();
      player = PlayerProvider(
        hooks: PlayerTestHooks(
          loadAudio: (s, i, p) async => true,
          loadStallTimeout: const Duration(hours: 1),
        ),
      );
      await pumpEventQueue(times: 40);
    });

    tearDown(() {
      player.dispose();
      library.dispose();
    });

    group('the provider', () {
      test('unlikes several at once and puts them back in place', () async {
        for (final id in ['a', 'b', 'c', 'd']) {
          await library.toggleFavorite(_song(id));
        }
        final before = library.favorites.map((s) => s.id).toList();
        final removed = library.removeFavorites([before[1], before[3]]);
        expect(removed.length, 2);
        expect(library.favorites.map((s) => s.id), [before[0], before[2]]);

        await library.restoreFavorites(removed);
        expect(library.favorites.map((s) => s.id), before);
        // Twice makes no copies.
        await library.restoreFavorites(removed);
        expect(library.favorites.length, 4);
      });

      test('takes songs from a playlist at once, and Undo restores', () async {
        final id = await library.createPlaylist('Gym');
        await library.addSongsToPlaylist(id, [
          _song('a'),
          _song('b'),
          _song('c'),
        ]);
        final removed = library.takeSongsFromPlaylist(id, ['a', 'c']);
        // Gone before anything is awaited, so a swiped row can leave.
        expect(library.playlists.single.songs.map((s) => s.id), ['b']);
        await library.restoreSongs(removed);
        expect(library.playlists.single.songs.map((s) => s.id), [
          'a',
          'b',
          'c',
        ]);
      });

      test('a removed download can be undone until its files go', () async {
        await library.markDownloaded(_song('a'));
        await library.markDownloaded(_song('b'));
        final removal = library.removeDownloadsWithUndo([
          'a',
        ], delay: const Duration(hours: 1));
        expect(library.downloadedSongIds, {'b'});
        expect(removal.pending, isTrue);

        library.undoDownloadRemoval(removal);
        expect(library.downloadedSongIds, {'a', 'b'});
        expect(removal.done, isTrue);
      });

      test('a removed download is gone for good after the wait', () async {
        await library.markDownloaded(_song('a'));
        final removal = library.removeDownloadsWithUndo([
          'a',
        ], delay: const Duration(milliseconds: 10));
        await Future<void>.delayed(const Duration(milliseconds: 60));
        await pumpEventQueue(times: 40);
        expect(removal.done, isTrue);
        library.undoDownloadRemoval(removal);
        expect(library.downloadedSongIds, isEmpty);
      });

      test(
        'pins are kept across restarts and forget deleted playlists',
        () async {
          final a = await library.createPlaylist('A');
          final b = await library.createPlaylist('B');
          await library.togglePin(a);
          await library.togglePin(b);
          expect(library.pinnedPlaylistIds, {a, b});

          await library.deletePlaylist(b);
          expect(library.pinnedPlaylistIds, {a});

          final again = LibraryProvider();
          addTearDown(again.dispose);
          await pumpEventQueue(times: 40);
          expect(again.isPinned(a), isTrue);

          await library.togglePin(a);
          expect(library.isPinned(a), isFalse);
        },
      );

      test('play next keeps the chosen order', () async {
        await player.playSong(
          _song('now'),
          newQueue: [_song('now'), _song('z')],
        );
        await playSongsNext(player, [_song('x'), _song('y')]);
        expect(player.queue.map((s) => s.id).take(3), ['now', 'x', 'y']);
      });
    });

    group('the screen', () {
      Future<void> pumpLibrary(
        WidgetTester tester, {
        bool light = false,
      }) async {
        await tester.pumpWidget(
          MultiProvider(
            providers: [
              ChangeNotifierProvider<LibraryProvider>.value(value: library),
              ChangeNotifierProvider<PlayerProvider>.value(value: player),
            ],
            child: MaterialApp(
              theme: light ? AppTheme.lightTheme : AppTheme.darkTheme,
              home: const LibraryScreen(),
            ),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
      }

      // Frame by frame, so chained animations (a swiped row slides, then
      // shrinks) both finish.
      Future<void> settle(WidgetTester tester) async {
        for (var i = 0; i < 8; i++) {
          await tester.pump(const Duration(milliseconds: 100));
        }
      }

      Future<void> likeAll(WidgetTester tester, List<String> ids) =>
          tester.runAsync(() async {
            for (final id in ids) {
              await library.toggleFavorite(_song(id));
            }
          });

      testWidgets(
        'a long press chooses songs and Unlike removes them, with Undo',
        (tester) async {
          await likeAll(tester, ['a', 'b', 'c']);
          await pumpLibrary(tester);
          await tester.tap(find.text('Favorites'));
          await settle(tester);

          await tester.longPress(find.text('Song a'));
          await settle(tester);
          expect(find.text('1 song chosen'), findsOneWidget);
          // The bar takes the tabs' place.
          expect(find.text('Downloads'), findsNothing);

          // While choosing, a tap chooses instead of playing.
          await tester.tap(find.text('Song b'));
          await settle(tester);
          expect(find.text('2 songs chosen'), findsOneWidget);
          expect(player.currentSong, isNull);

          await tester.tap(find.bySemanticsLabel('Unlike'));
          await settle(tester);
          expect(library.favorites.map((s) => s.id), ['c']);
          expect(find.text('Removed from Favorites'), findsOneWidget);
          expect(find.text('Downloads'), findsOneWidget);

          await tester.tap(find.text('Undo'));
          await settle(tester);
          expect(library.favorites.length, 3);
          await tester.pump(const Duration(seconds: 8));
          expect(tester.takeException(), isNull);
        },
      );

      testWidgets('Select all, then the cross lets them go', (tester) async {
        await likeAll(tester, ['a', 'b', 'c']);
        await pumpLibrary(tester);
        await tester.tap(find.text('Favorites'));
        await settle(tester);

        await tester.longPress(find.text('Song a'));
        await settle(tester);
        await tester.tap(find.text('Select all'));
        await settle(tester);
        expect(find.text('3 songs chosen'), findsOneWidget);
        expect(find.text('Select none'), findsOneWidget);

        await tester.tap(find.byTooltip('Stop choosing'));
        await settle(tester);
        expect(find.textContaining('chosen'), findsNothing);
        expect(library.favorites.length, 3);
      });

      testWidgets(
        'a favourite swiped right plays next and stays; left unlikes',
        (tester) async {
          await likeAll(tester, ['a', 'b']);
          await tester.runAsync(
            () => player.playSong(_song('now'), newQueue: [_song('now')]),
          );
          await pumpLibrary(tester);
          await tester.tap(find.text('Favorites'));
          await settle(tester);

          await tester.drag(find.text('Song a'), const Offset(300, 0));
          await settle(tester);
          expect(player.queue.map((s) => s.id), contains('a'));
          expect(find.text('Plays next'), findsOneWidget);
          expect(find.widgetWithText(SongTile, 'Song a'), findsOneWidget);
          expect(library.favorites.length, 2);
          await tester.pump(const Duration(seconds: 5));

          await tester.drag(find.text('Song b'), const Offset(-500, 0));
          await settle(tester);
          expect(library.favorites.map((s) => s.id), ['a']);
          expect(find.widgetWithText(SongTile, 'Song b'), findsNothing);
          expect(find.text('Removed from Favorites'), findsOneWidget);
          expect(find.text('Undo'), findsOneWidget);
          await tester.pump(const Duration(seconds: 8));
          expect(tester.takeException(), isNull);
        },
      );

      testWidgets('the favourites order is chosen in a sheet and kept', (
        tester,
      ) async {
        await tester.runAsync(() async {
          await library.toggleFavorite(_song('1', title: 'apple'));
          await library.toggleFavorite(_song('2', title: 'Zebra'));
        });
        await pumpLibrary(tester);
        await tester.tap(find.text('Favorites'));
        await settle(tester);
        expect(find.text('2 songs'), findsOneWidget);
        // Newest first to begin with.
        expect(
          tester.getTopLeft(find.text('Zebra')).dy,
          lessThan(tester.getTopLeft(find.text('apple')).dy),
        );

        await tester.tap(find.bySemanticsLabel('Sort, Recently added'));
        await settle(tester);
        await tester.tap(find.text('Title'));
        await settle(tester);

        expect(
          tester.getTopLeft(find.text('apple')).dy,
          lessThan(tester.getTopLeft(find.text('Zebra')).dy),
        );
        final saved = await tester.runAsync(
          () => StorageService().loadLibraryView(),
        );
        expect(saved!.favorites, SongSort.title);
      });

      for (final light in [false, true]) {
        testWidgets(
          '${light ? 'Linen' : 'Midnight'}: playlists show as a grid, and a pinned one comes first',
          (tester) async {
            late String gym;
            await tester.runAsync(() async {
              gym = await library.createPlaylist('Gym');
              await library.createPlaylist('Chill');
            });
            await pumpLibrary(tester, light: light);
            // Newest first.
            expect(
              tester.getTopLeft(find.text('Chill')).dy,
              lessThan(tester.getTopLeft(find.text('Gym')).dy),
            );

            await tester.tap(find.byTooltip('Playlist options').last);
            await settle(tester);
            await tester.tap(find.text('Pin to top'));
            await settle(tester);
            expect(library.isPinned(gym), isTrue);
            expect(
              tester.getTopLeft(find.text('Gym')).dy,
              lessThan(tester.getTopLeft(find.text('Chill')).dy),
            );
            // The row reads its name, that it is pinned, and its count.
            expect(
              find.bySemanticsLabel(RegExp(r'Gym[\s\S]*Pinned')),
              findsOneWidget,
            );
            expect(
              find.bySemanticsLabel(RegExp(r'Chill[\s\S]*Pinned')),
              findsNothing,
            );

            await tester.tap(find.byTooltip('Show as grid'));
            await settle(tester);
            expect(find.byType(GridView), findsOneWidget);
            expect(find.byTooltip('Show as list'), findsOneWidget);
            // Side by side, the pinned one on the left.
            expect(
              tester.getTopLeft(find.text('Gym')).dx,
              lessThan(tester.getTopLeft(find.text('Chill')).dx),
            );
            final saved = await tester.runAsync(
              () => StorageService().loadLibraryView(),
            );
            expect(saved!.playlistGrid, isTrue);
            expect(tester.takeException(), isNull);
          },
        );
      }
    });
  });
}
