// The lyrics page follows the sung line: when it is opened mid-song, when it is
// opened again after being closed, when the listener has scrolled far away and
// taps "Follow the song", and when the song jumps far while the page is open.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'dart:convert';
import 'package:kuro_music/models/song_model.dart';
import 'package:kuro_music/providers/library_provider.dart';
import 'package:kuro_music/providers/player_provider.dart';
import 'package:kuro_music/services/lyrics_service.dart';
import 'package:kuro_music/services/storage_service.dart';
import 'package:kuro_music/theme/app_theme.dart';
import 'package:kuro_music/ui/screens/player_screen.dart';
import 'package:kuro_music/ui/widgets/synced_lyrics_view.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _lineCount = 200;

/// Line [i] starts at 5 + 2i seconds.
String _synced() => [
  for (var i = 0; i < _lineCount; i++)
    '[${((5 + 2 * i) ~/ 60).toString().padLeft(2, '0')}:'
        '${((5 + 2 * i) % 60).toString().padLeft(2, '0')}.00] Line $i',
].join('\n');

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
    'plainLyrics': List.generate(_lineCount, (i) => 'Line $i').join('\n'),
    'syncedLyrics': _synced(),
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

  setUp(() {
    SharedPreferences.setMockInitialValues({'kuro_smart_radio': false});
    StorageService().resetForTesting();
    library = LibraryProvider();
  });

  tearDown(() => library.dispose());

  void testLyrics(
    String name,
    Future<void> Function(WidgetTester tester) body,
  ) {
    testWidgets(name, (tester) async {
      player = PlayerProvider(
        lyricsService: LyricsService.withClient(_lrclib()),
        hooks: PlayerTestHooks(
          loadAudio: (song, isStale, progress) async => true,
          loadStallTimeout: const Duration(hours: 1),
        ),
      );
      tester.view.physicalSize = const Size(1080, 2200);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      await tester.runAsync(() async {
        await player.playSong(_song, newQueue: [_song], label: 'Late Night');
        await pumpEventQueue(times: 60);
      });
      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<LibraryProvider>.value(value: library),
            ChangeNotifierProvider<PlayerProvider>.value(value: player),
          ],
          child: MaterialApp(
            theme: AppTheme.darkTheme,
            home: const PlayerScreen(),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await body(tester);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 5));
      player.setSleepTimer(null);
      player.dispose();
      await tester.pump(const Duration(seconds: 1));
    });
  }

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> openLyrics(WidgetTester tester) async {
    await tester.tap(find.bySemanticsLabel('Lyrics'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    await settle(tester);
  }

  Future<void> closeLyrics(WidgetTester tester) async {
    await tester.binding.handlePopRoute();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
  }

  /// Plays the song up to line [i]'s start.
  void sing(int i) {
    final at = Duration(seconds: 5 + 2 * i, milliseconds: 500);
    player.setPositionForTesting(at);
    player.positionChangedForTesting(at);
  }

  /// Whether the text of line [i] is on screen, inside the lyrics list.
  bool onScreen(WidgetTester tester, int i) {
    final line = find.descendant(
      of: find.byType(SyncedLyricsView),
      matching: find.text('Line $i'),
    );
    if (line.evaluate().isEmpty) return false;
    final list = tester.getRect(find.byType(ListView));
    final centre = tester.getCenter(line.first);
    return centre.dy > list.top && centre.dy < list.bottom;
  }

  testLyrics('opened mid-song, the page starts on the sung line', (
    tester,
  ) async {
    sing(150);
    expect(player.activeLyricIndex, 150);
    await openLyrics(tester);
    expect(player.lyrics.length, _lineCount);
    expect(onScreen(tester, 150), isTrue);
    expect(tester.takeException(), isNull);
  });

  testLyrics('closed and opened again, it goes to the line being sung now', (
    tester,
  ) async {
    sing(3);
    await openLyrics(tester);
    expect(onScreen(tester, 3), isTrue);

    await closeLyrics(tester);
    expect(find.byType(SyncedLyricsView), findsNothing);
    sing(120);
    await tester.pump(const Duration(milliseconds: 300));

    await openLyrics(tester);
    expect(
      onScreen(tester, 120),
      isTrue,
      reason: 'it followed after reopening',
    );
    expect(onScreen(tester, 3), isFalse);
    expect(tester.takeException(), isNull);
  });

  testLyrics('a line that comes up far from the screen is still followed', (
    tester,
  ) async {
    sing(2);
    await openLyrics(tester);
    expect(onScreen(tester, 2), isTrue);

    sing(180);
    await tester.pump();
    await settle(tester);
    expect(onScreen(tester, 180), isTrue);
    expect(tester.takeException(), isNull);
  });

  testLyrics('Follow the song brings back a line scrolled far away', (
    tester,
  ) async {
    sing(5);
    await openLyrics(tester);
    expect(onScreen(tester, 5), isTrue);

    // The listener reads far down; the song carries on where it was.
    await tester.fling(find.byType(ListView), const Offset(0, -3000), 6000);
    await tester.pump();
    await settle(tester);
    expect(onScreen(tester, 5), isFalse);

    final follow = find.text('Follow the song');
    expect(follow, findsOneWidget);
    sing(160);
    await tester.tap(follow);
    await tester.pump();
    await settle(tester);
    expect(onScreen(tester, 160), isTrue);
    expect(find.text('Follow the song'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
