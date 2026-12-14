// Profile habits: the top songs of each month and the hours music is played,
// and the mini player's swipes.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kuro_music/models/listening_habits.dart';
import 'package:kuro_music/models/song_model.dart';
import 'package:kuro_music/providers/player_provider.dart';
import 'package:kuro_music/services/storage_service.dart';
import 'package:kuro_music/theme/app_theme.dart';
import 'package:kuro_music/ui/brand/kuro_cat.dart';
import 'package:kuro_music/ui/player/player_launch.dart';
import 'package:kuro_music/ui/profile/profile_habits.dart';
import 'package:kuro_music/ui/widgets/mini_swipe.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

SongModel song(String id) => SongModel(
  id: id,
  title: 'Song $id',
  artist: 'Artist',
  thumbnailUrl: '',
  duration: const Duration(minutes: 3),
);

void main() {
  group('top songs by month', () {
    test('each month keeps its own counts, newest month first', () {
      final h = ListeningHabits();
      final oct = DateTime(2026, 10, 3);
      final nov = DateTime(2026, 11, 2);
      for (var i = 0; i < 3; i++) {
        h.recordPlay(song('a'), oct);
      }
      h.recordPlay(song('b'), oct);
      h.recordPlay(song('b'), nov);
      h.recordPlay(song('c'), nov);
      h.recordPlay(song('c'), nov);

      final months = h.topByMonth();
      expect(months.map((m) => m.$1), [DateTime(2026, 11), DateTime(2026, 10)]);
      expect([for (final m in months[0].$2) m.song.id], ['c', 'b']);
      expect([for (final m in months[1].$2) m.plays], [3, 1]);
    });

    test('a year of months is kept; old months keep only their top ten', () {
      final h = ListeningHabits();
      for (var i = 0; i < 15; i++) {
        h.recordPlay(song('old$i'), DateTime(2025, 1, 5));
      }
      expect(
        h.topByMonth(limit: 99).single.$2.length,
        15,
        reason: 'the month going on keeps more',
      );
      h.recordPlay(song('x'), DateTime(2025, 2, 1));
      expect(
        h.topByMonth(limit: 99).last.$2.length,
        ListeningHabits.songsPerMonth,
      );
      h.recordPlay(song('y'), DateTime(2026, 2, 1));
      expect(
        h.topByMonth().map((m) => m.$1),
        [DateTime(2026, 2)],
        reason: 'January and February 2025 are more than a year back',
      );
    });

    test('saved and read back', () {
      final h = ListeningHabits();
      h.recordPlay(song('a'), DateTime(2026, 11, 1));
      h.recordListened(const Duration(minutes: 5), DateTime(2026, 11, 1, 21));
      final back = ListeningHabits.fromJson(h.toJson());
      expect(back.topByMonth().single.$2.single.song.id, 'a');
      expect(back.hourSeconds[21], 300);
      expect(ListeningHabits.fromJson('nonsense').isEmpty, isTrue);
      expect(ListeningHabits.fromJson(null).isEmpty, isTrue);
    });
  });

  group('the listening clock', () {
    test('four parts of the day and the busiest hour', () {
      final h = ListeningHabits();
      expect(h.busiestHour, isNull);
      h.recordListened(const Duration(minutes: 30), DateTime(2026, 1, 1, 7));
      h.recordListened(const Duration(minutes: 50), DateTime(2026, 1, 1, 22));
      h.recordListened(const Duration(minutes: 20), DateTime(2026, 1, 2, 23));
      h.recordListened(const Duration(minutes: 5), DateTime(2026, 1, 2, 2));
      expect(h.partMinutes(), [5, 30, 0, 70]);
      expect(h.busiestHour, 22);
    });

    test('the words', () {
      expect(HabitWords.hour(0), '12 AM');
      expect(HabitWords.hour(9), '9 AM');
      expect(HabitWords.hour(12), '12 PM');
      expect(HabitWords.hour(23), '11 PM');
      expect(HabitWords.minutes(45), '45 min');
      expect(HabitWords.minutes(125), '2 hr 5 min');
      expect(
        HabitWords.month(DateTime(2026, 11), DateTime(2026, 11, 15)),
        'November',
      );
      expect(
        HabitWords.month(DateTime(2025, 12), DateTime(2026, 11, 15)),
        'December 2025',
      );
    });

    Future<void> pump(WidgetTester tester, Widget child) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.darkTheme,
          home: Scaffold(body: SingleChildScrollView(child: child)),
        ),
      );
    }

    testWidgets('empty, it says it counts from today', (tester) async {
      await pump(tester, ListeningClock(habits: ListeningHabits()));
      expect(find.textContaining('Counting from today'), findsOneWidget);
    });

    testWidgets('with listening, the bars and the hour', (tester) async {
      final h = ListeningHabits()
        ..recordListened(const Duration(minutes: 40), DateTime(2026, 1, 1, 21));
      await pump(tester, ListeningClock(habits: h));
      expect(find.text('Most around 9 PM'), findsOneWidget);
      expect(find.text('Evening'), findsOneWidget);
      expect(find.text('40 min'), findsOneWidget);
    });

    testWidgets('months can be chosen, and a song played', (tester) async {
      final h = ListeningHabits()
        ..recordPlay(song('a'), DateTime(2026, 10, 3))
        ..recordPlay(song('b'), DateTime(2026, 11, 3));
      final played = <String>[];
      await pump(
        tester,
        TopSongsByMonth(
          habits: h,
          now: DateTime(2026, 11, 15),
          onPlay: (s, _) => played.add(s.id),
        ),
      );
      expect(find.text('November'), findsOneWidget);
      expect(find.text('Song b'), findsOneWidget);
      expect(find.text('Song a'), findsNothing);
      await tester.tap(find.text('October'));
      await tester.pumpAndSettle();
      expect(find.text('Song a'), findsOneWidget);
      await tester.tap(find.text('Song a'));
      expect(played, ['a']);
    });
  });

  group('mini player swipes', () {
    test('far or fast enough skips; left is next, right is back', () {
      expect(MiniSwipeRules.side(-80, 0), 1);
      expect(MiniSwipeRules.side(80, 0), -1);
      expect(MiniSwipeRules.side(-20, -900), 1);
      expect(MiniSwipeRules.side(20, 100), 0);
      expect(MiniSwipeRules.stops(40, 0), isTrue);
      expect(MiniSwipeRules.stops(10, 200), isFalse);
      expect(MiniSwipeRules.stops(10, 800), isTrue);
    });

    test('the capsule follows, then slows, and stops at its travel', () {
      expect(MiniSwipeRules.follow(30), 30);
      expect(MiniSwipeRules.follow(-140), -80);
      expect(MiniSwipeRules.follow(900), MiniSwipeRules.travel);
    });

    testWidgets('a swipe skips with a tick and springs back', (tester) async {
      final did = <String>[];
      await tester.pumpWidget(
        MaterialApp(
          home: Center(
            child: MiniSwipe(
              onNext: () => did.add('next'),
              onPrevious: () => did.add('back'),
              child: const SizedBox(width: 300, height: 64),
            ),
          ),
        ),
      );
      await tester.drag(find.byType(MiniSwipe), const Offset(-120, 0));
      await tester.pumpAndSettle();
      await tester.drag(find.byType(MiniSwipe), const Offset(120, 0));
      await tester.pumpAndSettle();
      await tester.drag(find.byType(MiniSwipe), const Offset(-20, 0));
      await tester.pumpAndSettle();
      expect(did, ['next', 'back']);
      final t = tester.widget<Transform>(
        find.descendant(
          of: find.byType(MiniSwipe),
          matching: find.byType(Transform),
        ),
      );
      expect(t.transform.getTranslation().x, 0, reason: 'back in place');
    });
  });

  group('pull down to stop', () {
    testWidgets('a pull down calls it; a small one does not', (tester) async {
      var stops = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: Center(
            child: PlayerPullUp(
              coverKey: GlobalKey(),
              radius: 12,
              onPullDown: () => stops++,
              child: const SizedBox(width: 300, height: 64),
            ),
          ),
        ),
      );
      await tester.timedDrag(
        find.byType(PlayerPullUp),
        const Offset(0, 10),
        const Duration(milliseconds: 400),
      );
      await tester.pumpAndSettle();
      expect(stops, 0);
      await tester.drag(find.byType(PlayerPullUp), const Offset(0, 80));
      await tester.pumpAndSettle();
      expect(stops, 1);
    });

    testWidgets('stopping clears the mini player; Undo brings it back', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({'kuro_smart_radio': false});
      StorageService().resetForTesting();
      final player = PlayerProvider(
        hooks: PlayerTestHooks(
          loadAudio: (song, isStale, progress) async => true,
          loadStallTimeout: const Duration(hours: 1),
        ),
      );
      await tester.runAsync(
        () => player.playSong(
          song('a'),
          newQueue: [song('a'), song('b')],
          label: 'Mix',
        ),
      );
      await tester.pumpWidget(
        ChangeNotifierProvider<PlayerProvider>.value(
          value: player,
          child: MaterialApp(
            theme: AppTheme.darkTheme,
            home: Builder(
              builder: (context) => Scaffold(
                body: Center(
                  child: TextButton(
                    onPressed: () => stopFromMiniPlayer(context),
                    child: const Text('stop'),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('stop'));
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(player.currentSong, isNull);
      expect(find.text('Stopped'), findsOneWidget);

      await tester.tap(find.text('Undo'));
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      await tester.pump();
      expect(player.currentSong?.id, 'a');
      expect(player.queue.length, 2);
      expect(player.queueLabel, 'Mix');
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpWidget(const SizedBox());
      // Undo started playing inside the test's clock: stop its timers here.
      player.dispose();
      await tester.pump(const Duration(seconds: 30));
    });
  });

  group('empty states', () {
    testWidgets('the still cat draws once and never ticks', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: const Scaffold(
            body: Center(
              child: CatEmpty(title: 'No favorites yet', detail: 'Tap a heart'),
            ),
          ),
        ),
      );
      // Settles at once (a live cat would never settle) and asks for no more
      // frames.
      await tester.pumpAndSettle();
      expect(tester.binding.hasScheduledFrame, isFalse);
      expect(find.byType(CatStill), findsOneWidget);
      expect(find.text('No favorites yet'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
