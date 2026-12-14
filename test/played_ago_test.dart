import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:kuro_music/models/song_model.dart';
import 'package:kuro_music/providers/library_provider.dart';
import 'package:kuro_music/providers/player_provider.dart';
import 'package:kuro_music/services/played_ago.dart';
import 'package:kuro_music/services/storage_service.dart';
import 'package:kuro_music/ui/screens/recently_played_screen.dart';

SongModel _song(String id) =>
    SongModel(id: id, title: 'Song $id', artist: 'Artist', thumbnailUrl: '', duration: const Duration(minutes: 3));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('PlayedAgo.label', () {
    final now = DateTime(2026, 6, 15, 14, 30);

    test('minutes and hours', () {
      expect(PlayedAgo.label(now.subtract(const Duration(seconds: 20)), now), 'Just now');
      expect(PlayedAgo.label(now.subtract(const Duration(minutes: 1)), now), '1 min ago');
      expect(PlayedAgo.label(now.subtract(const Duration(minutes: 59)), now), '59 min ago');
      expect(PlayedAgo.label(now.subtract(const Duration(hours: 2, minutes: 10)), now), '2 h ago');
      expect(PlayedAgo.label(now.subtract(const Duration(hours: 23)), now), '23 h ago');
    });

    test('yesterday and days, counted by calendar day', () {
      expect(PlayedAgo.label(DateTime(2026, 6, 14, 9), now), 'Yesterday');
      expect(PlayedAgo.label(DateTime(2026, 6, 14, 23, 59), DateTime(2026, 6, 15, 0, 10)), '11 min ago');
      expect(PlayedAgo.label(DateTime(2026, 6, 12, 20), now), '3 days ago');
      expect(PlayedAgo.label(DateTime(2026, 6, 9, 15), now), '6 days ago');
    });

    test('older than a week gives the date, with the year when it is not this one', () {
      expect(PlayedAgo.label(DateTime(2026, 6, 8, 12), now), 'Jun 8');
      expect(PlayedAgo.label(DateTime(2026, 3, 4), now), 'Mar 4');
      expect(PlayedAgo.label(DateTime(2025, 12, 31), now), 'Dec 31, 2025');
    });

    test('a time in the future reads as just now', () {
      expect(PlayedAgo.label(now.add(const Duration(hours: 3)), now), 'Just now');
    });
  });

  group('history play times', () {
    setUp(() {
      SharedPreferences.setMockInitialValues({});
      StorageService().resetForTesting();
    });

    test('are recorded, replaced by a replay, and remembered', () async {
      var clock = DateTime(2026, 6, 15, 10);
      final library = LibraryProvider(clock: () => clock);
      addTearDown(library.dispose);
      await pumpEventQueue();

      await library.addToHistory(_song('a'));
      clock = DateTime(2026, 6, 15, 11);
      await library.addToHistory(_song('b'));
      expect(library.playedAt('a'), DateTime(2026, 6, 15, 10));
      expect(library.playedAt('b'), DateTime(2026, 6, 15, 11));
      expect(library.playedAt('nope'), isNull);

      clock = DateTime(2026, 6, 15, 12);
      await library.addToHistory(_song('a'));
      expect(library.playedAt('a'), DateTime(2026, 6, 15, 12));

      final restarted = LibraryProvider();
      addTearDown(restarted.dispose);
      await pumpEventQueue();
      expect(restarted.playedAt('b'), DateTime(2026, 6, 15, 11));
      expect(restarted.playedAt('a'), DateTime(2026, 6, 15, 12));
    });

    test('history saved before times were kept has none', () async {
      final first = LibraryProvider();
      addTearDown(first.dispose);
      await pumpEventQueue();
      await first.addToHistory(_song('old'));

      final prefs = await SharedPreferences.getInstance();
      await prefs.remove('kuro_history_played_at');
      StorageService().resetForTesting();

      final restarted = LibraryProvider();
      addTearDown(restarted.dispose);
      await pumpEventQueue();
      expect(restarted.history.map((s) => s.id), ['old']);
      expect(restarted.playedAt('old'), isNull);
    });

    test('times of songs that fell out of the 50-song history are dropped', () async {
      final library = LibraryProvider();
      addTearDown(library.dispose);
      await pumpEventQueue();
      for (var i = 0; i < 55; i++) {
        await library.addToHistory(_song('s$i'));
      }
      expect(library.history, hasLength(50));
      expect(library.playedAt('s0'), isNull);
      expect(library.playedAt('s54'), isNotNull);
    });
  });

  testWidgets('the recently played list says when each song was played', (tester) async {
    SharedPreferences.setMockInitialValues({});
    StorageService().resetForTesting();
    final library = LibraryProvider(clock: () => DateTime.now().subtract(const Duration(hours: 2)));
    final player = PlayerProvider();
    addTearDown(() {
      library.dispose();
      player.dispose();
    });
    await library.addToHistory(_song('a'));

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<LibraryProvider>.value(value: library),
          ChangeNotifierProvider<PlayerProvider>.value(value: player),
        ],
        child: const MaterialApp(home: RecentlyPlayedScreen()),
      ),
    );
    await tester.pump();
    expect(find.text('Artist · 2 h ago'), findsOneWidget);
  });
}
