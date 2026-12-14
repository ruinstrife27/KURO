// The top artist is the one listened to longest, not the one played most; the
// day-by-day minutes and the streak that the profile shows come from the same
// counts.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kuro_music/models/listening_stats.dart';
import 'package:kuro_music/models/song_model.dart';
import 'package:kuro_music/ui/profile/profile_insights.dart';
import 'package:kuro_music/ui/profile/profile_parts.dart';

final _today = DateTime(2026, 11, 8, 15);
DateTime _daysAgo(int days) => DateTime(2026, 11, 8 - days, 15);

SongModel _song(String id, String artist) => SongModel(
  id: id,
  title: 'Song $id',
  artist: artist,
  thumbnailUrl: '',
  duration: const Duration(minutes: 3),
);

void main() {
  group('top artist by listening time', () {
    test('the artist listened to longest wins over the most played', () {
      final stats = ListeningStats()
        // Rex: many short plays. Air: one long listen.
        ..recordPlay('Rex', _today)
        ..recordPlay('Rex', _today)
        ..recordPlay('Rex', _today)
        ..recordListened(const Duration(seconds: 60), _today, artist: 'Rex')
        ..recordPlay('Air', _today)
        ..recordListened(const Duration(minutes: 20), _today, artist: 'Air');
      final week = stats.week(_today);
      expect(week.topArtist, 'Air');
      expect(week.topArtistSeconds, 1200);
      expect(week.topArtists.map((a) => a.name), ['Air', 'Rex']);
    });

    test('falls back to plays for stats saved without per-artist time', () {
      final stats = ListeningStats()
        ..recordPlay('Rex', _today)
        ..recordPlay('Rex', _today)
        ..recordPlay('Air', _today)
        ..recordListened(const Duration(minutes: 5), _today);
      final week = stats.week(_today);
      expect(week.topArtist, 'Rex');
      expect(week.topArtistSeconds, 0);
    });

    test('adds time over the week and ignores days older than a week', () {
      final stats = ListeningStats()
        ..recordListened(const Duration(minutes: 10), _daysAgo(3), artist: 'A')
        ..recordListened(const Duration(minutes: 10), _today, artist: 'A')
        ..recordListened(const Duration(minutes: 15), _daysAgo(2), artist: 'B')
        ..recordListened(const Duration(hours: 5), _daysAgo(9), artist: 'C');
      final week = stats.week(_today);
      expect(week.topArtist, 'A');
      expect(week.topArtistSeconds, 1200);
      expect(week.topArtists.map((a) => a.name), ['A', 'B']);
    });

    test('keeps at most five artists', () {
      final stats = ListeningStats();
      for (var i = 0; i < 8; i++) {
        stats.recordListened(
          Duration(minutes: 10 + i),
          _today,
          artist: 'Artist $i',
        );
      }
      expect(stats.week(_today).topArtists, hasLength(WeekSummary.topCount));
    });

    test('survives being saved and loaded', () {
      final stats = ListeningStats()
        ..recordListened(const Duration(minutes: 7), _today, artist: 'Rex');
      final back = ListeningStats.fromMap(stats.toMap());
      expect(back.week(_today).topArtist, 'Rex');
      expect(back.week(_today).topArtistSeconds, 420);
      expect(stats.toMap().values.first, containsPair('x', isA<Map>()));
    });

    test('a zero or negative listen is ignored', () {
      final stats = ListeningStats()
        ..recordListened(Duration.zero, _today, artist: 'Rex');
      expect(stats.isEmpty, isTrue);
    });
  });

  group('week minutes and streak', () {
    test('weekMinutes is oldest first with today last', () {
      final stats = ListeningStats()
        ..recordListened(const Duration(minutes: 30), _today)
        ..recordListened(const Duration(minutes: 12), _daysAgo(6))
        ..recordListened(const Duration(minutes: 5), _daysAgo(1));
      expect(stats.weekMinutes(_today), [12, 0, 0, 0, 0, 5, 30]);
    });

    test('streak counts the days in a row up to today', () {
      final stats = ListeningStats()
        ..recordPlay('A', _today)
        ..recordPlay('A', _daysAgo(1))
        ..recordPlay('A', _daysAgo(2))
        ..recordPlay('A', _daysAgo(4));
      expect(stats.streak(_today), 3);
    });

    test('today not played yet does not break the streak', () {
      final stats = ListeningStats()
        ..recordPlay('A', _daysAgo(1))
        ..recordPlay('A', _daysAgo(2));
      expect(stats.streak(_today), 2);
    });

    test('a gap yesterday means no streak', () {
      final stats = ListeningStats()..recordPlay('A', _daysAgo(3));
      expect(stats.streak(_today), 0);
    });

    test('a day with under 30 seconds and no plays does not count', () {
      final stats = ListeningStats()
        ..recordListened(const Duration(seconds: 10), _today);
      expect(stats.streak(_today), 0);
    });
  });

  group('listenTimeText', () {
    test('reads short, minutes and hours', () {
      expect(listenTimeText(20), 'Under a minute');
      expect(listenTimeText(45 * 60), '45 min');
      expect(listenTimeText(2 * 3600 + 5 * 60), '2 h 5 min');
    });
  });

  group('profile insight widgets', () {
    Future<void> pump(WidgetTester tester, Widget child) => tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: SingleChildScrollView(child: child)),
      ),
    );

    testWidgets('the chart letters the days and shows the streak', (
      tester,
    ) async {
      // 2026-11-08 is a Sunday (weekday 7).
      await pump(
        tester,
        const WeekChart(
          minutes: [0, 10, 0, 20, 5, 0, 30],
          streak: 3,
          todayWeekday: 7,
        ),
      );
      expect(find.text('DAY BY DAY'), findsOneWidget);
      expect(find.byKey(const ValueKey('listening_streak')), findsOneWidget);
      expect(find.text('3 day streak'), findsOneWidget);
      expect(find.text('S'), findsNWidgets(2));
      expect(find.text('M'), findsOneWidget);
    });

    testWidgets('no streak line under two days', (tester) async {
      await pump(
        tester,
        const WeekChart(
          minutes: [0, 0, 0, 0, 0, 0, 5],
          streak: 1,
          todayWeekday: 3,
        ),
      );
      expect(find.byKey(const ValueKey('listening_streak')), findsNothing);
    });

    testWidgets('the artists list shows time, and is hidden for one artist', (
      tester,
    ) async {
      await pump(
        tester,
        const TopArtistsList(
          artists: [
            ArtistTime(name: 'Air', seconds: 3600, plays: 1),
            ArtistTime(name: 'Rex', seconds: 600, plays: 9),
          ],
        ),
      );
      expect(find.text('Air'), findsOneWidget);
      expect(find.text('1 h'), findsOneWidget);
      expect(find.text('10 min'), findsOneWidget);

      await pump(
        tester,
        const TopArtistsList(
          artists: [ArtistTime(name: 'Air', seconds: 3600, plays: 1)],
        ),
      );
      expect(find.text('Air'), findsNothing);
    });

    testWidgets('a most played song plays when tapped', (tester) async {
      SongModel? played;
      final songs = [_song('a', 'X'), _song('b', 'Y')];
      await pump(
        tester,
        TopSongsList(
          songs: songs,
          playsOf: (id) => id == 'a' ? 5 : 1,
          onPlay: (s) => played = s,
        ),
      );
      expect(find.text('5 plays'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('top_song_b')));
      expect(played?.id, 'b');
    });
  });
}
