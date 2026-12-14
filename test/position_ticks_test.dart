// The playing position changes about five times a second. It has its own
// notifier, so a tick redraws only what shows the position (the mini player's
// bar, the scrubber, the dots of a wordless stretch) and never makes every
// widget that watches the player rebuild.

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:kuro_music/models/song_model.dart';
import 'package:kuro_music/providers/library_provider.dart';
import 'package:kuro_music/providers/player_provider.dart';
import 'package:kuro_music/services/lyrics_service.dart';
import 'package:kuro_music/services/storage_service.dart';
import 'package:kuro_music/theme/app_theme.dart';
import 'package:kuro_music/ui/screens/player_screen.dart';
import 'package:kuro_music/ui/widgets/mini_player.dart';
import 'package:kuro_music/ui/widgets/synced_lyrics_view.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Four lines with a wordless stretch (20 s to 40 s) between "one" and "two".
const _lrc = '[00:05.00] one\n[00:20.00] \n[00:40.00] two\n[00:50.00] three';

final _song = SongModel(
  id: 'v1',
  title: 'Pagsamo',
  artist: 'Arthur Nery',
  thumbnailUrl: '',
  duration: const Duration(seconds: 302),
);

MockClient _lrclib() {
  final listing = {
    'id': 7,
    'trackName': 'Pagsamo',
    'artistName': 'Arthur Nery',
    'albumName': 'Pagsamo',
    'duration': 302,
    'instrumental': false,
    'plainLyrics': 'one\ntwo\nthree',
    'syncedLyrics': _lrc,
  };
  http.Response ok(Object body) => http.Response(
    jsonEncode(body),
    200,
    headers: {'content-type': 'application/json; charset=utf-8'},
  );
  return MockClient((request) async {
    if (request.url.path == '/api/search') return ok([listing]);
    if (request.url.path.startsWith('/api/get/')) return ok(listing);
    return http.Response('', 404);
  });
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late LibraryProvider library;
  late PlayerProvider player;
  late int providerNotices;
  late int positionNotices;

  setUp(() {
    SharedPreferences.setMockInitialValues({'kuro_smart_radio': false});
    StorageService().resetForTesting();
    library = LibraryProvider();
  });

  tearDown(() => library.dispose());

  /// A player with the song loaded and its lyrics found; the counters start
  /// from nothing once it is ready.
  Future<void> ready(WidgetTester tester) async {
    player = PlayerProvider(
      lyricsService: LyricsService.withClient(_lrclib()),
      hooks: PlayerTestHooks(
        loadAudio: (song, isStale, progress) async => true,
        loadStallTimeout: const Duration(hours: 1),
      ),
    );
    await tester.runAsync(() async {
      await player.playSong(_song, newQueue: [_song], label: 'Late Night');
      await pumpEventQueue(times: 60);
    });
    providerNotices = 0;
    positionNotices = 0;
    player.addListener(() => providerNotices++);
    player.positionListenable.addListener(() => positionNotices++);
  }

  Future<void> shutDown(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 5));
    player.setSleepTimer(null);
    player.dispose();
    await tester.pump(const Duration(seconds: 1));
  }

  void tick(int seconds, [int millis = 0]) => player.positionChangedForTesting(
    Duration(seconds: seconds, milliseconds: millis),
  );

  Widget app(Widget home) => MultiProvider(
    providers: [
      ChangeNotifierProvider<LibraryProvider>.value(value: library),
      ChangeNotifierProvider<PlayerProvider>.value(value: player),
    ],
    child: MaterialApp(theme: AppTheme.darkTheme, home: home),
  );

  testWidgets('a tick moves the position and tells only its own listeners', (
    tester,
  ) async {
    await ready(tester);
    expect(player.activeLyricIndex, 0);

    tick(6);
    tick(7);
    tick(8);

    expect(player.position, const Duration(seconds: 8));
    expect(player.positionListenable.value, const Duration(seconds: 8));
    expect(positionNotices, 3);
    expect(providerNotices, 0, reason: 'the provider is quiet while a line goes on');
    await shutDown(tester);
  });

  testWidgets('a tick that reaches the next sung line does tell the provider', (
    tester,
  ) async {
    await ready(tester);
    tick(6);
    expect(providerNotices, 0);

    tick(25); // into the wordless stretch
    expect(player.activeLyricIndex, 1);
    expect(providerNotices, 1);

    tick(26);
    expect(providerNotices, 1, reason: 'still the same line');
    await shutDown(tester);
  });

  testWidgets('a new song or a reset position reaches the position listeners', (
    tester,
  ) async {
    await ready(tester);
    tick(30);
    expect(positionNotices, 1);
    player.setPositionForTesting(Duration.zero);
    expect(player.position, Duration.zero);
    expect(positionNotices, 2);
    await shutDown(tester);
  });

  testWidgets('the mini player bar follows the position without the provider', (
    tester,
  ) async {
    await ready(tester);
    await tester.pumpWidget(
      app(const Scaffold(body: Stack(children: [PageMiniPlayer()]))),
    );
    await tester.pump();

    double bar() =>
        tester.widget<LinearProgressIndicator>(find.byType(LinearProgressIndicator)).value!;
    expect(bar(), 0);

    // Ticks inside one sung line: the bar moves, the provider says nothing.
    final before = providerNotices;
    tick(6);
    await tester.pump();
    expect(bar(), closeTo(6 / 302, 0.001));
    tick(15);
    await tester.pump();
    expect(bar(), closeTo(15 / 302, 0.001));
    expect(providerNotices, before);
    expect(positionNotices, 2);
    await shutDown(tester);
  });

  testWidgets('the scrubber on the player page follows the position', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1080, 2200);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await ready(tester);
    await tester.pumpWidget(app(const PlayerScreen()));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));

    expect(find.text('0:00'), findsOneWidget);
    expect(find.text('-5:02'), findsOneWidget);
    final before = providerNotices;
    tick(12);
    await tester.pump();
    expect(find.text('0:12'), findsOneWidget);
    expect(find.text('-4:50'), findsOneWidget);
    expect(providerNotices, before, reason: 'the page was not rebuilt for it');
    await shutDown(tester);
  });

  testWidgets('the dots of a wordless stretch fill as the song goes', (
    tester,
  ) async {
    await ready(tester);
    await tester.pumpWidget(app(const Scaffold(body: SyncedLyricsView())));
    await tester.pump(const Duration(milliseconds: 500));

    double? dots() {
      final found = find.byWidgetPredicate(
        (w) => w.runtimeType.toString() == '_BreakDots',
      );
      if (found.evaluate().isEmpty) return null;
      return (tester.widget(found.first) as dynamic).progress as double;
    }

    // In the stretch, 5.25 s of its 20 s in (the view leads the song by 250 ms).
    tick(25);
    await tester.pump(const Duration(milliseconds: 500));
    expect(dots(), closeTo(0.2625, 0.01));

    // Ticks inside the stretch tell the position listeners only, yet the dots move.
    final before = providerNotices;
    tick(35);
    await tester.pump(const Duration(milliseconds: 500));
    expect(providerNotices, before, reason: 'the provider stayed quiet');
    expect(dots(), closeTo(0.7625, 0.01));
    await shutDown(tester);
  });

  testWidgets('a view of lyrics that is gone no longer listens', (tester) async {
    await ready(tester);
    await tester.pumpWidget(app(const Scaffold(body: SyncedLyricsView())));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpWidget(app(const Scaffold(body: SizedBox())));
    await tester.pump(const Duration(milliseconds: 500));

    tick(25);
    tick(26);
    await tester.pump();
    expect(tester.takeException(), isNull);
    await shutDown(tester);
  });
}
