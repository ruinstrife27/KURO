// The year recap: totals, streaks, the busiest day and month, twelve months of
// bars, how old days shrink so a year stays small, and the page that shows it.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kuro_music/models/listening_stats.dart';
import 'package:kuro_music/providers/player_provider.dart';
import 'package:kuro_music/theme/app_theme.dart';
import 'package:kuro_music/ui/profile/recap_screen.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

final _now = DateTime(2026, 11, 13, 12);
DateTime _ago(int days) => DateTime(2026, 11, 13 - days, 12);
DateTime _dateAgo(int days) => DateTime(2026, 11, 13 - days);

void _day(
  ListeningStats stats,
  int daysAgo, {
  int minutes = 10,
  int plays = 2,
  String artist = 'Air',
}) {
  final when = _ago(daysAgo);
  for (var i = 0; i < plays; i++) {
    stats.recordPlay(artist, when);
  }
  stats.recordListened(Duration(minutes: minutes), when, artist: artist);
}

Widget _app(Widget home, {double scale = 1}) {
  final player = PlayerProvider(
    hooks: PlayerTestHooks(loadAudio: (s, i, p) async => true),
  );
  addTearDown(player.dispose);
  return ChangeNotifierProvider<PlayerProvider>.value(
    value: player,
    child: MaterialApp(
      theme: AppTheme.darkTheme,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(
          context,
        ).copyWith(textScaler: TextScaler.linear(scale)),
        child: child!,
      ),
      home: home,
    ),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(
    () => SharedPreferences.setMockInitialValues({'kuro_smart_radio': false}),
  );

  group('ListeningStats.recap', () {
    test('nothing listened is empty', () {
      final recap = ListeningStats().recap(_now);
      expect(recap.isEmpty, isTrue);
      expect(recap.months, hasLength(12));
      expect(recap.busiestMonth, isNull);
      expect(recap.longestStreak, 0);
      expect(recap.since, isNull);
    });

    test('adds up time, songs and days', () {
      final stats = ListeningStats();
      _day(stats, 0, minutes: 30, plays: 5);
      _day(stats, 3, minutes: 20, plays: 4);
      _day(stats, 40, minutes: 10, plays: 1);
      final recap = stats.recap(_now);
      expect(recap.minutes, 60);
      expect(recap.plays, 10);
      expect(recap.activeDays, 3);
      expect(recap.isEmpty, isFalse);
      expect(recap.since, _dateAgo(40));
    });

    test('the longest streak is the longest run of days in a row', () {
      final stats = ListeningStats();
      for (final d in [0, 1, 2, 10, 11, 12, 13, 14, 30]) {
        _day(stats, d);
      }
      expect(stats.recap(_now).longestStreak, 5);
    });

    test('a quiet gap day breaks the streak', () {
      final stats = ListeningStats();
      _day(stats, 0);
      _day(stats, 2);
      expect(stats.recap(_now).longestStreak, 1);
    });

    test('the busiest day is the one with most minutes', () {
      final stats = ListeningStats();
      _day(stats, 5, minutes: 15);
      _day(stats, 9, minutes: 95);
      _day(stats, 20, minutes: 40);
      final recap = stats.recap(_now);
      expect(recap.busiestDay, _dateAgo(9));
      expect(recap.busiestDayMinutes, 95);
    });

    test('twelve months, this month last, with the biggest one found', () {
      final stats = ListeningStats();
      _day(stats, 0, minutes: 30); // November 2026
      _day(stats, 1, minutes: 30);
      _day(stats, 20, minutes: 200); // October 2026
      _day(stats, 100, minutes: 50); // August 2026
      final recap = stats.recap(_now);
      expect(recap.months, hasLength(12));
      expect(recap.months.last.month, DateTime(2026, 11));
      expect(recap.months.first.month, DateTime(2025, 12));
      expect(recap.months.last.minutes, 60);
      expect(recap.months[10].month, DateTime(2026, 10));
      expect(recap.months[10].minutes, 200);
      expect(recap.busiestMonth!.month, DateTime(2026, 10));
    });

    test('a day older than a year is not counted', () {
      final stats = ListeningStats();
      _day(stats, 400);
      _day(stats, 2);
      final recap = stats.recap(_now);
      expect(recap.activeDays, 1);
      expect(recap.minutes, 10);
    });

    test('top artists are the ones listened to longest over the year', () {
      final stats = ListeningStats();
      _day(stats, 2, minutes: 10, artist: 'Rex');
      _day(stats, 200, minutes: 90, artist: 'Air');
      final recap = stats.recap(_now);
      expect(recap.topArtists.map((a) => a.name), ['Air', 'Rex']);
    });
  });

  group('keeping a year small', () {
    test('a year is kept and older days go', () {
      expect(ListeningStats.keepDays, 366);
      final stats = ListeningStats();
      _day(stats, 370);
      _day(stats, 300);
      stats.recordPlay('Air', _now); // pruning runs on a play
      final recap = stats.recap(_now, days: 400);
      expect(recap.activeDays, 2); // the 300-day-old one and today
    });

    test('days past 60 keep only their top artists, and their totals', () {
      final stats = ListeningStats();
      for (var i = 0; i < 12; i++) {
        final when = _ago(100);
        stats.recordPlay('Artist $i', when);
        stats.recordListened(
          Duration(minutes: 10 + i),
          when,
          artist: 'Artist $i',
        );
      }
      stats.recordPlay('Air', _now);
      final recap = stats.recap(_now);
      expect(recap.plays, 13);
      expect(recap.minutes, 10 * 12 + 66);
      final artists = stats.topArtists(limit: 50, days: 365, now: _now);
      expect(artists.where((a) => a.name.startsWith('Artist')).length, 8);
      // The ones kept are those listened to longest.
      expect(artists.map((a) => a.name), contains('Artist 11'));
      expect(artists.map((a) => a.name), isNot(contains('Artist 0')));
    });

    test('recent days keep every artist', () {
      final stats = ListeningStats();
      for (var i = 0; i < 12; i++) {
        stats.recordPlay('Artist $i', _ago(5));
      }
      stats.recordPlay('Air', _now);
      expect(stats.topArtists(limit: 50, days: 30, now: _now), hasLength(13));
    });

    test('the favourites window stays 90 days', () {
      final stats = ListeningStats();
      stats.recordPlay('Old', _ago(120));
      stats.recordPlay('New', _ago(10));
      final names = stats.topArtists(now: _now).map((a) => a.name);
      expect(names, ['New']);
    });

    test('compacted days survive saving and loading', () {
      final stats = ListeningStats();
      for (var i = 0; i < 12; i++) {
        stats.recordPlay('Artist $i', _ago(100));
        stats.recordListened(
          Duration(minutes: 5 + i),
          _ago(100),
          artist: 'Artist $i',
        );
      }
      stats.recordPlay('Air', _now);
      final again = ListeningStats.fromMap(stats.toMap());
      expect(again.recap(_now).minutes, stats.recap(_now).minutes);
      expect(again.recap(_now).plays, 13);
    });
  });

  group('the recap page', () {
    Future<void> show(WidgetTester tester, RecapSummary recap) async {
      tester.view.physicalSize = const Size(390, 1400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(_app(RecapScreen(recap: recap)));
      await tester.pump(const Duration(milliseconds: 300));
    }

    testWidgets('says what it needs when nothing is there yet', (tester) async {
      await show(tester, const RecapSummary());
      expect(find.text('Your recap'), findsWidgets);
      expect(find.textContaining('Listen for a few days'), findsOneWidget);
      expect(find.byKey(const ValueKey('recap_total')), findsNothing);
    });

    testWidgets('shows the figures, the bars and the biggest month', (
      tester,
    ) async {
      final stats = ListeningStats();
      _day(stats, 0, minutes: 90, plays: 7);
      _day(stats, 1, minutes: 30, plays: 3);
      _day(stats, 35, minutes: 400, plays: 20);
      _day(stats, 36, minutes: 10, plays: 1, artist: 'Rex');
      await show(tester, stats.recap(_now));

      expect(find.byKey(const ValueKey('recap_total')), findsOneWidget);
      expect(find.text('Songs played'), findsOneWidget);
      expect(find.text('31'), findsOneWidget);
      expect(find.text('Days listened'), findsOneWidget);
      expect(find.text('4'), findsOneWidget);
      expect(find.text('Longest streak'), findsOneWidget);
      expect(find.text('2 days'), findsOneWidget);
      expect(find.text('Busiest day'), findsOneWidget);
      expect(find.byKey(const ValueKey('month_bar_11')), findsOneWidget);
      expect(find.byKey(const ValueKey('month_bar_0')), findsOneWidget);
      expect(find.byKey(const ValueKey('recap_busiest_month')), findsOneWidget);
      expect(find.textContaining('was your biggest month'), findsOneWidget);
    });

    testWidgets('the tallest bar is the biggest month', (tester) async {
      final stats = ListeningStats();
      _day(stats, 0, minutes: 10);
      _day(stats, 35, minutes: 100);
      await show(tester, stats.recap(_now));
      double heightOf(int i) =>
          tester.getSize(find.byKey(ValueKey('month_bar_$i'))).height;
      expect(heightOf(10), greaterThan(heightOf(11)));
      expect(heightOf(0), 3); // a month with nothing is a thin line
    });

    testWidgets('holds up at a large text size', (tester) async {
      final stats = ListeningStats();
      _day(stats, 0, minutes: 5000, plays: 300);
      tester.view.physicalSize = const Size(320, 1400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        _app(RecapScreen(recap: stats.recap(_now)), scale: 1.5),
      );
      await tester.pump(const Duration(milliseconds: 300));
      expect(tester.takeException(), isNull);
    });
  });
}
