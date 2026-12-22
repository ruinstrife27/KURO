// Playlists in the library: making one tells the listener and puts it above the
// mixes; deleting one can be undone; several can be combined into a new one
// without touching the ones they came from.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kuro_music/models/playlist_model.dart';
import 'package:kuro_music/models/song_model.dart';
import 'package:kuro_music/providers/library_provider.dart';
import 'package:kuro_music/providers/player_provider.dart';
import 'package:kuro_music/services/storage_service.dart';
import 'package:kuro_music/theme/app_theme.dart';
import 'package:kuro_music/ui/library/combine_playlists_sheet.dart';
import 'package:kuro_music/ui/screens/library_screen.dart';
import 'package:kuro_music/ui/library/new_playlist_dialog.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

SongModel _song(String id) => SongModel(
  id: id,
  title: 'Song $id',
  artist: 'Artist',
  thumbnailUrl: '',
  duration: const Duration(seconds: 200),
);

void main() {
  late LibraryProvider library;

  setUp(() async {
    SharedPreferences.setMockInitialValues({'kuro_smart_radio': false});
    StorageService().resetForTesting();
    library = LibraryProvider();
    // The provider reads what is saved in the background; let it finish, or it
    // would overwrite what a test adds.
    await pumpEventQueue(times: 40);
  });

  tearDown(() => library.dispose());

  group('the library provider', () {
    test('two playlists made at once never share an id', () async {
      final a = await library.createPlaylist('A');
      final b = await library.createPlaylist('B');
      expect(a, isNot(b));
      expect(library.playlists.map((p) => p.id), [a, b]);
    });

    test(
      'a deleted playlist comes back where it was, with its songs',
      () async {
        final a = await library.createPlaylist('A');
        final b = await library.createPlaylist('B');
        final c = await library.createPlaylist('C');
        await library.addSongToPlaylist(b, _song('1'));
        await library.addSongToPlaylist(b, _song('2'));

        final removed = await library.deletePlaylist(b);
        expect(removed, isNotNull);
        expect(removed!.index, 1);
        expect(library.playlists.map((p) => p.id), [a, c]);

        await library.restorePlaylist(removed);
        expect(library.playlists.map((p) => p.id), [a, b, c]);
        expect(library.playlists[1].songs.map((s) => s.id), ['1', '2']);

        // Restoring twice does not make a second copy.
        await library.restorePlaylist(removed);
        expect(library.playlists.length, 3);
      },
    );

    test('deleting a playlist that is not there does nothing', () async {
      await library.createPlaylist('A');
      expect(await library.deletePlaylist('nope'), isNull);
      expect(library.playlists.length, 1);
    });

    test('a restored playlist is saved', () async {
      final a = await library.createPlaylist('A');
      final removed = await library.deletePlaylist(a);
      await library.restorePlaylist(removed!);

      final again = LibraryProvider();
      addTearDown(again.dispose);
      await pumpEventQueue(times: 40);
      expect(again.playlists.map((p) => p.id), [a]);
    });

    test(
      'combining makes a new playlist and leaves the others alone',
      () async {
        final a = await library.createPlaylist('A');
        final b = await library.createPlaylist('B');
        await library.addSongToPlaylist(a, _song('1'));
        await library.addSongToPlaylist(a, _song('2'));
        await library.addSongToPlaylist(b, _song('2'));
        await library.addSongToPlaylist(b, _song('3'));

        final id = await library.combinePlaylists(
          title: 'Both',
          sourceIds: [a, b],
        );
        expect(id, isNotNull);
        expect(library.playlists.length, 3);

        final both = library.playlists.firstWhere((p) => p.id == id);
        expect(both.title, 'Both');
        expect(both.songs.map((s) => s.id), [
          '1',
          '2',
          '3',
        ], reason: 'each song once, in order');
        expect(both.id, isNot(a));
        expect(both.id, isNot(b));

        expect(
          library.playlists.firstWhere((p) => p.id == a).songs.map((s) => s.id),
          ['1', '2'],
        );
        expect(
          library.playlists.firstWhere((p) => p.id == b).songs.map((s) => s.id),
          ['2', '3'],
        );
        expect(library.playlists.firstWhere((p) => p.id == a).title, 'A');

        // Changing the new playlist later does not reach back into the others.
        await library.addSongToPlaylist(id!, _song('9'));
        await library.removeSongFromPlaylist(id, '1');
        expect(
          library.playlists.firstWhere((p) => p.id == a).songs.map((s) => s.id),
          ['1', '2'],
        );
        expect(
          library.playlists.firstWhere((p) => p.id == b).songs.map((s) => s.id),
          ['2', '3'],
        );
      },
    );

    test('combining needs two playlists that exist', () async {
      final a = await library.createPlaylist('A');
      expect(
        await library.combinePlaylists(title: 'X', sourceIds: [a]),
        isNull,
      );
      expect(
        await library.combinePlaylists(title: 'X', sourceIds: [a, 'missing']),
        isNull,
      );
      expect(library.playlists.length, 1);
    });

    test('renaming a playlist updates its title and saves it', () async {
      final id = await library.createPlaylist('Old Title');
      expect(library.playlists.firstWhere((p) => p.id == id).title, 'Old Title');

      final success = await library.renamePlaylist(id, 'New Shiny Title');
      expect(success, isTrue);
      expect(library.playlists.firstWhere((p) => p.id == id).title, 'New Shiny Title');

      // Verify persistence across provider rebuild
      final again = LibraryProvider();
      addTearDown(again.dispose);
      await pumpEventQueue(times: 40);
      expect(again.playlists.firstWhere((p) => p.id == id).title, 'New Shiny Title');
    });

    test('renaming with empty or whitespace title returns false and does not change title', () async {
      final id = await library.createPlaylist('Keep Me');
      expect(await library.renamePlaylist(id, '   '), isFalse);
      expect(await library.renamePlaylist(id, ''), isFalse);
      expect(library.playlists.firstWhere((p) => p.id == id).title, 'Keep Me');
    });

    test('renaming a nonexistent playlist returns false', () async {
      expect(await library.renamePlaylist('nonexistent_id', 'Whatever'), isFalse);
    });

    test(
      'combineSongs keeps the first place of a song and changes nothing',
      () {
        final one = PlaylistModel(
          id: '1',
          title: 'One',
          songs: [_song('a'), _song('b')],
        );
        final two = PlaylistModel(
          id: '2',
          title: 'Two',
          songs: [_song('b'), _song('c'), _song('a')],
        );
        expect(combineSongs([one, two]).map((s) => s.id), ['a', 'b', 'c']);
        expect(combineSongs([two, one]).map((s) => s.id), ['b', 'c', 'a']);
        expect(one.songs.length, 2);
        expect(two.songs.length, 3);
        expect(combineSongs(const []), isEmpty);
      },
    );

    test(
      'combineSongs deduplicates different uploads of the same song while keeping live/remix or different artists',
      () {
        final fromSpotify = PlaylistModel(
          id: 'sp_1',
          title: 'Imported',
          songs: [
            SongModel(
              id: 'yt_canonical_1',
              title: 'Don’t Start Now',
              artist: 'Dua Lipa',
              thumbnailUrl: '',
              duration: const Duration(seconds: 183),
            ),
            SongModel(
              id: 'yt_queen_1',
              title: 'Bohemian Rhapsody - Remastered 2011',
              artist: 'Queen',
              thumbnailUrl: '',
              duration: const Duration(seconds: 355),
            ),
            SongModel(
              id: 'yt_adele_1',
              title: 'Hello',
              artist: 'Adele',
              thumbnailUrl: '',
              duration: const Duration(seconds: 295),
            ),
          ],
        );

        final fromYoutube = PlaylistModel(
          id: 'yt_1',
          title: 'My YT Mix',
          songs: [
            // Different video ID (Official Music Video upload) of the same song -> skipped.
            SongModel(
              id: 'yt_mv_upload_9',
              title: "Dua Lipa - Don't Start Now (Official Music Video)",
              artist: 'Dua Lipa - Topic',
              thumbnailUrl: '',
              duration: const Duration(seconds: 192),
            ),
            // Plain upload of Bohemian Rhapsody -> skipped.
            SongModel(
              id: 'yt_queen_topic',
              title: 'Bohemian Rhapsody (Official Audio)',
              artist: 'Queen Official',
              thumbnailUrl: '',
              duration: const Duration(seconds: 354),
            ),
            // Live version is a distinct take -> kept!
            SongModel(
              id: 'yt_dua_live',
              title: "Don't Start Now (Live in LA)",
              artist: 'Dua Lipa',
              thumbnailUrl: '',
              duration: const Duration(seconds: 195),
            ),
            // Same title by a different artist -> kept!
            SongModel(
              id: 'yt_lionel_1',
              title: 'Hello',
              artist: 'Lionel Richie',
              thumbnailUrl: '',
              duration: const Duration(seconds: 251),
            ),
          ],
        );

        final merged = combineSongs([fromSpotify, fromYoutube]);
        expect(
          merged.map((s) => s.id).toList(),
          ['yt_canonical_1', 'yt_queen_1', 'yt_adele_1', 'yt_dua_live', 'yt_lionel_1'],
        );
      },
    );
  });

  group('the songs of a playlist', () {
    List<String> ids(String playlistId) => library.playlists
        .firstWhere((p) => p.id == playlistId)
        .songs
        .map((s) => s.id)
        .toList();

    Future<String> listOf(List<String> songIds) async {
      final id = await library.createPlaylist('Mix');
      for (final s in songIds) {
        await library.addSongToPlaylist(id, _song(s));
      }
      return id;
    }

    test(
      'a removed song says where it stood, and Undo puts it back there',
      () async {
        final id = await listOf(['a', 'b', 'c', 'd']);

        final removed = await library.removeSongAt(id, 'b');
        expect(removed, isNotNull);
        expect(removed!.index, 1);
        expect(removed.song.id, 'b');
        expect(ids(id), ['a', 'c', 'd']);

        await library.restoreSong(removed);
        expect(ids(id), ['a', 'b', 'c', 'd']);
      },
    );

    test(
      'removing a song that is not there, or from no playlist, does nothing',
      () async {
        final id = await listOf(['a']);
        expect(await library.removeSongAt(id, 'zzz'), isNull);
        expect(await library.removeSongAt('missing', 'a'), isNull);
        expect(ids(id), ['a']);
      },
    );

    test('Undo twice does not put the song in twice', () async {
      final id = await listOf(['a', 'b']);
      final removed = (await library.removeSongAt(id, 'a'))!;
      await library.restoreSong(removed);
      await library.restoreSong(removed);
      expect(ids(id), ['a', 'b']);
    });

    test(
      'Undo puts the song at the end when the list got shorter meanwhile',
      () async {
        final id = await listOf(['a', 'b', 'c']);
        final removed = (await library.removeSongAt(id, 'c'))!;
        await library.removeSongAt(id, 'b');
        await library.restoreSong(removed);
        expect(ids(id), ['a', 'c']);
      },
    );

    test('Undo does nothing once the playlist is gone', () async {
      final id = await listOf(['a', 'b']);
      final removed = (await library.removeSongAt(id, 'a'))!;
      await library.deletePlaylist(id);
      await library.restoreSong(removed);
      expect(library.playlists, isEmpty);
    });

    test('the list changes at once, before the save is done', () async {
      final id = await listOf(['a', 'b']);
      final pending = library.removeSongAt(id, 'a');
      expect(ids(id), ['b']);
      await pending;
    });

    test('a song moves to a new place and the others keep their order', () async {
      final id = await listOf(['a', 'b', 'c', 'd']);
      await library.moveSong(id, 0, 2);
      expect(ids(id), ['b', 'c', 'a', 'd']);
      await library.moveSong(id, 3, 0);
      expect(ids(id), ['d', 'b', 'c', 'a']);
    });

    test('a move that goes nowhere or off the list is ignored', () async {
      final id = await listOf(['a', 'b', 'c']);
      var notified = 0;
      library.addListener(() => notified++);
      await library.moveSong(id, 1, 1);
      await library.moveSong(id, -1, 0);
      await library.moveSong(id, 0, 3);
      await library.moveSong(id, 5, 0);
      await library.moveSong('missing', 0, 1);
      expect(ids(id), ['a', 'b', 'c']);
      expect(notified, 0);
    });

    test('a move is saved', () async {
      final id = await listOf(['a', 'b', 'c']);
      await library.moveSong(id, 2, 0);
      final reloaded = LibraryProvider();
      addTearDown(reloaded.dispose);
      await pumpEventQueue(times: 40);
      expect(
        reloaded.playlists.firstWhere((p) => p.id == id).songs.map((s) => s.id),
        ['c', 'a', 'b'],
      );
    });
  });

  group('Rename playlist dialog', () {
    testWidgets('RenamePlaylistDialog validates and submits new title', (tester) async {
      String? result;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => ElevatedButton(
                onPressed: () async {
                  result = await showRenamePlaylistDialog(context, currentTitle: 'Old Name');
                },
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();

      expect(find.text('Rename playlist'), findsOneWidget);
      expect(find.text('Old Name'), findsOneWidget);

      await tester.enterText(find.byType(TextField), 'New Name');
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();

      expect(result, 'New Name');
    });

    testWidgets('RenamePlaylistDialog cancels on Cancel', (tester) async {
      String? result = 'initial';
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => ElevatedButton(
                onPressed: () async {
                  result = await showRenamePlaylistDialog(context, currentTitle: 'Unchanged');
                },
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();

      expect(result, isNull);
    });
  });

  group('the playlists tab', () {
    late PlayerProvider player;

    setUp(() {
      player = PlayerProvider(
        hooks: PlayerTestHooks(
          loadAudio: (s, i, p) async => true,
          loadStallTimeout: const Duration(hours: 1),
        ),
      );
    });

    tearDown(() => player.dispose());

    Future<void> pumpLibrary(WidgetTester tester) async {
      tester.view.physicalSize = const Size(1080, 2200);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<LibraryProvider>.value(value: library),
            ChangeNotifierProvider<PlayerProvider>.value(value: player),
          ],
          child: MaterialApp(
            theme: AppTheme.darkTheme,
            home: const LibraryScreen(),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
    }

    Future<void> realTime(WidgetTester tester) async {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 100)),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
    }

    testWidgets('the Liked Tracks row is gone; Favorites has the songs', (
      tester,
    ) async {
      await pumpLibrary(tester);
      expect(find.text('Liked Tracks'), findsNothing);
      expect(find.text('Favorites'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a new playlist tells the listener and sits above Your Mixes', (
      tester,
    ) async {
      await pumpLibrary(tester);

      await tester.tap(find.text('Create Playlist'));
      await tester.pump(const Duration(milliseconds: 400));
      await tester.enterText(find.byType(TextField), 'Road trip');
      await tester.tap(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.text('Create'),
        ),
      );
      await tester.pump();
      // The dialog fades out with its text field still on screen; nothing may
      // use the field's controller after it is gone.
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 400));
      expect(tester.takeException(), isNull);
      await realTime(tester);

      expect(library.playlists.map((p) => p.title), ['Road trip']);
      expect(find.text('Playlist created'), findsOneWidget);
      expect(find.text('Road trip'), findsWidgets);
      final row = find.byKey(
        ValueKey('playlist_${library.playlists.single.id}'),
      );
      expect(row, findsOneWidget);
      expect(
        tester.getTopLeft(row).dy,
        lessThan(tester.getTopLeft(find.text('Your Mixes')).dy),
        reason: 'above the mixes, not at the bottom',
      );
      expect(
        tester.getTopLeft(find.text('Create Playlist')).dy,
        lessThan(tester.getTopLeft(row).dy),
      );
      await tester.pump(const Duration(seconds: 5));
      expect(tester.takeException(), isNull);
    });

    testWidgets('the newest playlist is the first one listed', (tester) async {
      await tester.runAsync(() async {
        await library.createPlaylist('Old');
        await library.createPlaylist('New');
      });
      await pumpLibrary(tester);
      expect(
        tester.getTopLeft(find.text('New')).dy,
        lessThan(tester.getTopLeft(find.text('Old')).dy),
      );
    });

    testWidgets('deleting says so, and Undo brings the playlist back', (
      tester,
    ) async {
      late String a;
      await tester.runAsync(() async {
        a = await library.createPlaylist('Gym');
        await library.addSongToPlaylist(a, _song('1'));
        await library.addSongToPlaylist(a, _song('2'));
        await library.createPlaylist('Chill');
      });
      await pumpLibrary(tester);

      await tester.tap(find.byTooltip('Playlist options').last);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      await tester.tap(find.text('Delete Playlist'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      expect(library.playlists.map((p) => p.title), ['Chill']);
      expect(find.text('Playlist deleted'), findsOneWidget);
      expect(find.text('Undo'), findsOneWidget);

      await tester.tap(find.text('Undo'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      expect(library.playlists.map((p) => p.title), ['Gym', 'Chill']);
      expect(library.playlists.first.songs.length, 2);
      expect(find.text('Gym'), findsOneWidget);
      expect(find.text('Undo'), findsNothing);
      await tester.pump(const Duration(seconds: 8));
      expect(tester.takeException(), isNull);
    });

    testWidgets('a delete that is not undone stays deleted', (tester) async {
      await tester.runAsync(() => library.createPlaylist('Gym'));
      await pumpLibrary(tester);

      await tester.tap(find.byTooltip('Playlist options'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      await tester.tap(find.text('Delete Playlist'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 8));

      expect(library.playlists, isEmpty);
      expect(find.text('Undo'), findsNothing);
      expect(find.text('Gym'), findsNothing);
    });

    testWidgets('Combine appears with two playlists and makes a new one', (
      tester,
    ) async {
      late String a;
      late String b;
      await tester.runAsync(() async {
        a = await library.createPlaylist('Gym');
        b = await library.createPlaylist('Chill');
        await library.addSongToPlaylist(a, _song('1'));
        await library.addSongToPlaylist(a, _song('2'));
        await library.addSongToPlaylist(b, _song('2'));
        await library.addSongToPlaylist(b, _song('3'));
      });
      await pumpLibrary(tester);

      await tester.tap(find.text('Combine playlists'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.text('Nothing combined yet'), findsOneWidget);

      await tester.tap(
        find.descendant(
          of: find.byType(CombinePlaylistsSheet),
          matching: find.text('Gym'),
        ),
      );
      await tester.pump();
      await tester.tap(
        find.descendant(
          of: find.byType(CombinePlaylistsSheet),
          matching: find.text('Chill'),
        ),
      );
      await tester.pump();
      expect(find.text('3 songs from 2 playlists'), findsOneWidget);
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller!.text,
        'Gym + Chill',
      );

      await tester.tap(find.text('Combine'));
      await tester.pump();
      await realTime(tester);

      expect(library.playlists.length, 3);
      final made = library.playlists.last;
      expect(made.title, 'Gym + Chill');
      expect(made.songs.map((s) => s.id), ['1', '2', '3']);
      expect(
        library.playlists.firstWhere((p) => p.id == a).songs.length,
        2,
        reason: 'the first is untouched',
      );
      expect(library.playlists.firstWhere((p) => p.id == b).songs.length, 2);
      expect(find.text('Playlist created'), findsOneWidget);
      await tester.pump(const Duration(seconds: 5));
      expect(tester.takeException(), isNull);
    });

    testWidgets('Combine is not offered with fewer than two playlists', (
      tester,
    ) async {
      await tester.runAsync(() => library.createPlaylist('Gym'));
      await pumpLibrary(tester);
      expect(find.text('Combine playlists'), findsNothing);
    });

    testWidgets('Combine stays off until two are picked and it has a name', (
      tester,
    ) async {
      await tester.runAsync(() async {
        await library.createPlaylist('Gym');
        await library.createPlaylist('Chill');
      });
      await pumpLibrary(tester);
      await tester.tap(find.text('Combine playlists'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));

      await tester.tap(
        find.descendant(
          of: find.byType(CombinePlaylistsSheet),
          matching: find.text('Gym'),
        ),
      );
      await tester.pump();
      await tester.tap(find.text('Combine'));
      await tester.pump();
      await realTime(tester);
      expect(library.playlists.length, 2, reason: 'one is not enough');
    });
  });
}
