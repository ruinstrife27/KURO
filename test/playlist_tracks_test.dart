// The tracks of a playlist sit in a box that scrolls on its own. A row is
// swiped away to remove it, with Undo; in edit mode rows are dragged to move
// and have a remove button.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kuro_music/models/song_model.dart';
import 'package:kuro_music/providers/library_provider.dart';
import 'package:kuro_music/providers/player_provider.dart';
import 'package:kuro_music/services/storage_service.dart';
import 'package:kuro_music/theme/app_theme.dart';
import 'package:kuro_music/ui/library/playlist_tracks.dart';
import 'package:kuro_music/ui/screens/playlist_detail_screen.dart';
import 'package:kuro_music/ui/widgets/song_tile.dart';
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
    await pumpEventQueue(times: 40);
    player = PlayerProvider();
    addTearDown(() {
      player.dispose();
      library.dispose();
    });
  });

  test('the box grows with the tracks, up to five and a half rows', () {
    expect(PlaylistTracks.heightFor(1), PlaylistTracks.rowExtent);
    expect(PlaylistTracks.heightFor(3), PlaylistTracks.rowExtent * 3);
    expect(PlaylistTracks.heightFor(5), PlaylistTracks.rowExtent * 5);
    expect(PlaylistTracks.heightFor(6), PlaylistTracks.maxHeight);
    expect(PlaylistTracks.heightFor(300), PlaylistTracks.maxHeight);
  });

  Future<String> makeList(WidgetTester tester, int count) async {
    late String id;
    await tester.runAsync(() async {
      id = await library.createPlaylist('Road trip');
      for (var i = 1; i <= count; i++) {
        await library.addSongToPlaylist(id, _song('$i'));
      }
    });
    return id;
  }

  Future<void> open(WidgetTester tester, String id) async {
    final playlist = library.playlists.firstWhere((p) => p.id == id);
    tester.view.physicalSize = const Size(800, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<PlayerProvider>.value(value: player),
          ChangeNotifierProvider<LibraryProvider>.value(value: library),
        ],
        child: MaterialApp(
          theme: AppTheme.darkTheme,
          home: PlaylistDetailScreen(playlist: playlist),
        ),
      ),
    );
    await tester.pump();
  }

  List<String> stored(String id) => library.playlists
      .firstWhere((p) => p.id == id)
      .songs
      .map((s) => s.id)
      .toList();

  testWidgets('a long playlist scrolls inside its box, not the page', (
    tester,
  ) async {
    final id = await makeList(tester, 30);
    await open(tester, id);

    final box = find.byKey(const ValueKey('playlist_tracks_box'));
    expect(tester.getSize(box).height, PlaylistTracks.maxHeight);
    expect(
      find.text('Song 30'),
      findsNothing,
      reason: 'rows far down are not built',
    );

    await tester.drag(box, const Offset(0, -2500));
    await tester.pumpAndSettle();
    expect(find.text('Song 30'), findsOneWidget);
  });

  testWidgets('a short playlist gets a box just as tall as its rows', (
    tester,
  ) async {
    final id = await makeList(tester, 2);
    await open(tester, id);
    final box = find.byKey(const ValueKey('playlist_tracks_box'));
    expect(tester.getSize(box).height, PlaylistTracks.rowExtent * 2);
  });

  testWidgets('swiping a row removes the song and Undo brings it back', (
    tester,
  ) async {
    final id = await makeList(tester, 4);
    await open(tester, id);

    await tester.drag(find.text('Song 2'), const Offset(-700, 0));
    await tester.pumpAndSettle();
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    await tester.pump();

    // The toast names the song too, so look only at the rows.
    final row = find.descendant(
      of: find.byType(SongTile),
      matching: find.text('Song 2'),
    );
    expect(stored(id), ['1', '3', '4']);
    expect(row, findsNothing);
    expect(find.text('Undo'), findsOneWidget);

    await tester.tap(find.text('Undo'));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    await tester.pumpAndSettle();
    expect(stored(id), ['1', '2', '3', '4']);
    expect(row, findsOneWidget);
    await tester.pump(const Duration(seconds: 6));
  });

  testWidgets('the row menu has Remove from this playlist', (tester) async {
    // The test font is wider than the real one, so the menu rows overflow here.
    final onError = FlutterError.onError;
    FlutterError.onError = (details) {
      if (details.exceptionAsString().contains('overflowed')) return;
      onError?.call(details);
    };
    addTearDown(() => FlutterError.onError = onError);

    final id = await makeList(tester, 3);
    await open(tester, id);

    await tester.tap(find.byIcon(Icons.more_vert).first);
    await tester.pumpAndSettle();
    expect(find.text('Remove from this playlist'), findsOneWidget);

    await tester.tap(find.text('Remove from this playlist'));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    await tester.pump(const Duration(milliseconds: 600));
    expect(stored(id), ['2', '3']);
    await tester.pump(const Duration(seconds: 6));
  });

  testWidgets('Edit shows handles and remove buttons, Done goes back', (
    tester,
  ) async {
    final id = await makeList(tester, 3);
    await open(tester, id);
    expect(find.byIcon(Icons.drag_handle_rounded), findsNothing);
    expect(find.byType(SongTile), findsNWidgets(3));

    await tester.tap(find.text('Edit'));
    await tester.pump();
    expect(find.byIcon(Icons.drag_handle_rounded), findsNWidgets(3));
    expect(find.byType(SongTile), findsNothing);
    expect(find.text('Done'), findsOneWidget);

    await tester.tap(find.text('Done'));
    await tester.pump();
    expect(find.byIcon(Icons.drag_handle_rounded), findsNothing);
    expect(find.byType(SongTile), findsNWidgets(3));
  });

  testWidgets('dragging a handle moves the song', (tester) async {
    final id = await makeList(tester, 4);
    await open(tester, id);
    await tester.tap(find.text('Edit'));
    await tester.pump();

    final handle = find.byIcon(Icons.drag_handle_rounded).first;
    final gesture = await tester.startGesture(tester.getCenter(handle));
    await tester.pump(const Duration(milliseconds: 100));
    for (var i = 0; i < 14; i++) {
      await gesture.moveBy(const Offset(0, 12));
      await tester.pump(const Duration(milliseconds: 20));
    }
    await tester.pump(const Duration(milliseconds: 100));
    await gesture.up();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    await tester.pump(const Duration(milliseconds: 400));

    expect(stored(id), ['2', '3', '1', '4']);
  });

  testWidgets('the remove button in edit mode removes the song', (
    tester,
  ) async {
    final id = await makeList(tester, 3);
    await open(tester, id);
    await tester.tap(find.text('Edit'));
    await tester.pump();

    await tester.tap(find.byTooltip('Remove Song 3'));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    await tester.pump(const Duration(milliseconds: 400));
    expect(stored(id), ['1', '2']);
    await tester.pump(const Duration(seconds: 6));
  });

  testWidgets('an empty playlist has no Tracks box', (tester) async {
    final id = await makeList(tester, 0);
    await open(tester, id);
    expect(find.text('Tracks'), findsNothing);
    expect(find.text('No tracks in this playlist yet'), findsOneWidget);
  });
}
