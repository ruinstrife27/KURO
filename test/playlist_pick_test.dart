// Adding songs to a playlist without choosing it every time: the batch methods
// on the library, the "add songs" session, and the "+" on a search row.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kuro_music/models/song_model.dart';
import 'package:kuro_music/providers/library_provider.dart';
import 'package:kuro_music/providers/player_provider.dart';
import 'package:kuro_music/providers/playlist_pick_session.dart';
import 'package:kuro_music/services/storage_service.dart';
import 'package:kuro_music/ui/library/playlist_pick_scope.dart';
import 'package:kuro_music/ui/search/search_rows.dart';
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
  TestWidgetsFlutterBinding.ensureInitialized();

  late LibraryProvider library;
  late PlayerProvider player;

  setUp(() async {
    SharedPreferences.setMockInitialValues({'kuro_smart_radio': false});
    StorageService().resetForTesting();
    library = LibraryProvider();
    player = PlayerProvider(
      hooks: PlayerTestHooks(
        loadAudio: (song, isStale, progress) async => true,
        loadStallTimeout: const Duration(hours: 1),
      ),
    );
    await pumpEventQueue(times: 40);
  });

  tearDown(() {
    player.dispose();
    library.dispose();
  });

  group('the library', () {
    test('adds many songs at once, skipping ones it holds and repeats', () async {
      final id = await library.createPlaylist('Gym');
      await library.addSongsToPlaylist(id, [_song('a')]);
      final added = await library.addSongsToPlaylist(id, [
        _song('a'),
        _song('b'),
        _song('b'),
        _song('c'),
      ]);
      expect(added.map((s) => s.id), ['b', 'c']);
      expect(library.playlists.single.songs.map((s) => s.id), ['a', 'b', 'c']);
      expect(library.playlistHasSong(id, 'b'), isTrue);
      expect(library.playlistHasSong(id, 'zzz'), isFalse);
    });

    test('takes several songs out in one go', () async {
      final id = await library.createPlaylist('Gym');
      await library.addSongsToPlaylist(id, [_song('a'), _song('b'), _song('c')]);
      await library.removeSongsFromPlaylist(id, {'a', 'c'});
      expect(library.playlists.single.songs.map((s) => s.id), ['b']);
    });

    test('remembers the playlist used last, across restarts', () async {
      final a = await library.createPlaylist('A');
      final b = await library.createPlaylist('B');
      expect(library.lastUsedPlaylist, isNull);
      await library.rememberPlaylist(b);
      expect(library.lastUsedPlaylist?.id, b);
      expect(library.lastUsedPlaylist?.id, isNot(a));

      final again = LibraryProvider();
      addTearDown(again.dispose);
      await pumpEventQueue(times: 40);
      expect(again.lastUsedPlaylist?.id, b);
    });

    test('forgets a last-used playlist that was deleted', () async {
      final a = await library.createPlaylist('A');
      await library.rememberPlaylist(a);
      await library.deletePlaylist(a);
      expect(library.lastUsedPlaylist, isNull);
    });
  });

  group('the add-songs session', () {
    late String playlistId;
    late PlaylistPickSession session;

    setUp(() async {
      playlistId = await library.createPlaylist('Gym');
      await library.addSongsToPlaylist(playlistId, [_song('old')]);
      session = PlaylistPickSession(
        playlistId: playlistId,
        playlistTitle: 'Gym',
      );
    });

    tearDown(() => session.dispose());

    test('adds a song, and taking it back out is one more tap', () async {
      expect(await session.toggle(library, _song('a')), PickOutcome.added);
      expect(library.playlistHasSong(playlistId, 'a'), isTrue);
      expect(session.addedCount, 1);

      expect(await session.toggle(library, _song('a')), PickOutcome.removed);
      expect(library.playlistHasSong(playlistId, 'a'), isFalse);
      expect(session.addedCount, 0);
    });

    test('never removes a song the playlist already held', () async {
      expect(await session.toggle(library, _song('old')), PickOutcome.alreadyIn);
      expect(library.playlistHasSong(playlistId, 'old'), isTrue);
      expect(session.addedCount, 0);
    });

    test('adding makes it the playlist used last', () async {
      await session.toggle(library, _song('a'));
      expect(library.lastUsedPlaylist?.id, playlistId);
    });

    test('undo takes out everything the session added and nothing else', () async {
      await session.toggle(library, _song('a'));
      await session.toggle(library, _song('b'));
      expect(await session.undoAll(library), 2);
      expect(library.playlists.single.songs.map((s) => s.id), ['old']);
      expect(session.addedCount, 0);
      expect(await session.undoAll(library), 0);
    });
  });

  group('the + on a search row', () {
    Future<void> pump(WidgetTester tester, Widget child) async {
      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<LibraryProvider>.value(value: library),
            ChangeNotifierProvider<PlayerProvider>.value(value: player),
          ],
          child: MaterialApp(home: Scaffold(body: child)),
        ),
      );
      await tester.pump();
    }

    testWidgets('adds to the playlist used last in one tap', (tester) async {
      final id = await library.createPlaylist('Gym');
      await library.rememberPlaylist(id);
      await pump(tester, SongResultRow(song: _song('a')));

      await tester.tap(find.byTooltip('Add to playlist'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(library.playlistHasSong(id, 'a'), isTrue);
      expect(find.byTooltip('In playlist'), findsOneWidget);
      expect(find.text('Added to Gym'), findsOneWidget);
      await tester.pump(const Duration(seconds: 5));
    });

    testWidgets('in add-songs mode a row tap adds the song', (tester) async {
      final id = await library.createPlaylist('Gym');
      final session = PlaylistPickSession(playlistId: id, playlistTitle: 'Gym');
      addTearDown(session.dispose);
      await pump(
        tester,
        PlaylistPickScope(
          session: session,
          child: SongResultRow(song: _song('a')),
        ),
      );

      await tester.tap(find.text('Song a'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(library.playlistHasSong(id, 'a'), isTrue);
      expect(session.addedCount, 1);
      expect(player.currentSong, isNull, reason: 'a tap must not play it');
    });
  });
}
