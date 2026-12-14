// The queue panel (a face of the player page): what it says, where it opens,
// and playing, removing and reordering from it.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kuro_music/models/song_model.dart';
import 'package:kuro_music/providers/library_provider.dart';
import 'package:kuro_music/providers/player_provider.dart';
import 'package:kuro_music/services/storage_service.dart';
import 'package:kuro_music/theme/app_theme.dart';
import 'package:kuro_music/ui/player/queue_panel.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/readability.dart';
import 'support/real_fonts.dart';

SongModel _song(int i) =>
    SongModel(id: 's$i', title: 'Song $i', artist: 'Artist $i', thumbnailUrl: '', duration: Duration(minutes: 3, seconds: i % 60));

List<SongModel> _songs(int n) => [for (var i = 0; i < n; i++) _song(i)];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  var realFonts = false;
  setUpAll(() async => realFonts = await loadRealFonts());

  late PlayerProvider player;
  late LibraryProvider library;

  setUp(() {
    SharedPreferences.setMockInitialValues({'kuro_smart_radio': false});
    StorageService().resetForTesting();
    library = LibraryProvider();
    player = PlayerProvider(
      hooks: PlayerTestHooks(
        loadAudio: (song, isStale, progress) async => true,
        loadStallTimeout: const Duration(hours: 1),
        recommendNext: (current, queue) async => null,
      ),
    );
  });

  tearDown(() => library.dispose());

  /// Like [testWidgets], then lets go of the player (the audio player keeps a
  /// frame timer alive that a test may not leave behind).
  void testSheet(String name, Future<void> Function(WidgetTester tester) body) {
    testWidgets(name, (tester) async {
      await body(tester);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));
      player.dispose();
      await tester.pump(const Duration(seconds: 1));
    });
  }

  Future<void> start(WidgetTester tester, int count, {int playing = 0, String? label}) async {
    final songs = _songs(count);
    await tester.runAsync(() async {
      await player.playSong(songs[playing], newQueue: songs, label: label);
      await pumpEventQueue(times: 40);
    });
  }

  Future<void> pumpSheet(WidgetTester tester, {bool light = false}) async {
    final previous = FlutterError.onError;
    if (!realFonts) {
      FlutterError.onError = (d) {
        if (d.exceptionAsString().contains('overflowed')) return;
        previous?.call(d);
      };
    }
    addTearDown(() => FlutterError.onError = previous);
    tester.view.physicalSize = const Size(1080, 2200);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<PlayerProvider>.value(value: player),
          ChangeNotifierProvider<LibraryProvider>.value(value: library),
        ],
        child: MaterialApp(
          theme: light ? AppTheme.lightTheme : AppTheme.darkTheme,
          home: const Scaffold(body: Align(alignment: Alignment.bottomCenter, child: SizedBox(height: 560, child: QueuePanel()))),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
  }

  testSheet('says how many songs follow and where the list comes from', (tester) async {
    await start(tester, 5, playing: 1, label: 'Late Night');
    await pumpSheet(tester);

    expect(find.text('Queue'), findsOneWidget);
    expect(find.text('3 songs after this · From Late Night'), findsOneWidget);
    for (var i = 0; i < 5; i++) {
      expect(find.text('Song $i'), findsOneWidget);
    }
  });

  testSheet('one song after is worded in the singular', (tester) async {
    await start(tester, 2, playing: 0);
    await pumpSheet(tester);
    expect(find.textContaining('1 song after this'), findsOneWidget);
  });

  testSheet('opens on the playing song, not at the top of a long queue', (tester) async {
    await start(tester, 40, playing: 25);
    await pumpSheet(tester);

    expect(find.text('Song 25'), findsOneWidget);
    expect(find.text('Song 0'), findsNothing, reason: 'far above');
  });

  testSheet('tapping a song plays it', (tester) async {
    await start(tester, 6, playing: 0);
    await pumpSheet(tester);

    await tester.tap(find.text('Song 3'));
    await tester.pump();
    await tester.runAsync(() => pumpEventQueue(times: 40));
    expect(player.currentSong?.id, 's3');
  });

  testSheet('sweeping a song aside takes it out of the queue', (tester) async {
    await start(tester, 6, playing: 0);
    await pumpSheet(tester);

    await tester.drag(find.text('Song 4'), const Offset(-600, 0));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));

    expect(player.queue.map((s) => s.id), isNot(contains('s4')));
    expect(player.queue, hasLength(5));
    expect(find.text('Song 4'), findsNothing);
    expect(player.currentSong?.id, 's0');
  });

  testSheet('dragging by the handle moves a song, and the playing one stays playing', (tester) async {
    await start(tester, 6, playing: 0);
    await pumpSheet(tester);

    // The handle of "Song 4" up past "Song 2": two rows of 64.
    final handle = find.byIcon(Icons.drag_handle_rounded).at(4);
    await tester.timedDrag(handle, const Offset(0, -135), const Duration(milliseconds: 600));
    await tester.pump(const Duration(milliseconds: 500));

    expect(player.queue.map((s) => s.id).toList(), ['s0', 's1', 's4', 's2', 's3', 's5']);
    expect(player.currentSong?.id, 's0');
  });

  testSheet('the close key takes a song out of the queue', (tester) async {
    await start(tester, 6, playing: 0);
    await pumpSheet(tester);

    await tester.tap(find.byKey(const ValueKey('remove_s3')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(player.queue.map((s) => s.id), isNot(contains('s3')));
    expect(player.queue, hasLength(5));
  });

  testSheet('an empty queue says so', (tester) async {
    await pumpSheet(tester);
    expect(find.text('Nothing queued'), findsOneWidget);
  });

  for (final light in [false, true]) {
    testSheet('${light ? 'Linen' : 'Midnight'}: reads well', (tester) async {
      await start(tester, 8, playing: 2, label: 'Late Night');
      await pumpSheet(tester, light: light);
      expect(unreadableTexts(tester, minimum: 1.8), isEmpty);
      expect(tester.takeException(), isNull);
    });
  }
}
