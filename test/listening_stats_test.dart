// The counts behind the profile page: songs and minutes by day, and the artist
// played most this week. Kept on the device, cleared with the history.

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kuro_music/models/listening_stats.dart';
import 'package:kuro_music/models/song_model.dart';
import 'package:kuro_music/providers/library_provider.dart';
import 'package:kuro_music/providers/player_provider.dart';
import 'package:kuro_music/providers/profile_provider.dart';
import 'package:kuro_music/services/storage_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

SongModel _song(String id, String artist) => SongModel(
  id: id,
  title: 'Song $id',
  artist: artist,
  thumbnailUrl: '',
  duration: const Duration(seconds: 200),
);

final _today = DateTime(2026, 11, 8, 15);

DateTime _daysAgo(int days) => DateTime(2026, 11, 8 - days, 15);

void main() {
  group('ListeningStats', () {
    test('a new listener has an empty week', () {
      final week = ListeningStats().week(_today);
      expect(week.isEmpty, isTrue);
      expect(week.topArtist, isNull);
      expect(week.plays, 0);
      expect(week.minutes, 0);
    });

    test('counts songs, minutes and the artist played most', () {
      final stats = ListeningStats()
        ..recordPlay('Rex', _today)
        ..recordPlay('Rex', _today)
        ..recordPlay('Air', _today)
        ..recordListened(const Duration(seconds: 200), _today)
        ..recordListened(const Duration(seconds: 100), _today);
      final week = stats.week(_today);
      expect(week.plays, 3);
      expect(week.minutes, 5);
      expect(week.topArtist, 'Rex');
      expect(week.topArtistPlays, 2);
    });

    test('only the last seven days count', () {
      final stats = ListeningStats()
        ..recordPlay('Old', _daysAgo(7))
        ..recordListened(const Duration(minutes: 30), _daysAgo(7))
        ..recordPlay('Edge', _daysAgo(6))
        ..recordPlay('Today', _today);
      final week = stats.week(_today);
      expect(week.plays, 2);
      expect(week.minutes, 0);
      expect({week.topArtist}, anyOf({'Edge'}, {'Today'}));
    });

    test('"Daniel Caesar, H.E.R." and "daniel caesar" are one artist', () {
      final stats = ListeningStats()
        ..recordPlay('Daniel Caesar, H.E.R.', _today)
        ..recordPlay('daniel caesar', _today)
        ..recordPlay('Other', _today);
      final week = stats.week(_today);
      expect(week.topArtist, 'Daniel Caesar');
      expect(week.topArtistPlays, 2);
    });

    test('a tie goes to the name that comes first, so it does not flicker', () {
      final stats = ListeningStats()
        ..recordPlay('Zed', _today)
        ..recordPlay('Abe', _today);
      expect(stats.week(_today).topArtist, 'Abe');
    });

    test('a song with no artist still counts as a play', () {
      final stats = ListeningStats()..recordPlay('', _today);
      final week = stats.week(_today);
      expect(week.plays, 1);
      expect(week.topArtist, isNull);
    });

    test('nothing that is not listening is added', () {
      final stats = ListeningStats()
        ..recordListened(Duration.zero, _today)
        ..recordListened(const Duration(seconds: -5), _today);
      expect(stats.isEmpty, isTrue);
    });

    test('days older than the kept span are dropped', () {
      final stats = ListeningStats()..recordPlay('Old', _daysAgo(400));
      stats.recordPlay('New', _today);
      expect(stats.toMap().keys, [ListeningStats.dayKey(_today)]);
    });

    test('saves and reads back, and unreadable data gives an empty one', () {
      final stats = ListeningStats()
        ..recordPlay('Rex', _today)
        ..recordListened(const Duration(seconds: 90), _today);
      final again = ListeningStats.fromMap(stats.toMap());
      final week = again.week(_today);
      expect(week.plays, 1);
      expect(week.minutes, 2);
      expect(week.topArtist, 'Rex');

      expect(ListeningStats.fromMap('nonsense').isEmpty, isTrue);
      expect(ListeningStats.fromMap({'2026-11-08': 'bad'}).isEmpty, isTrue);
    });

    test('keeps no song titles, only counts by artist', () {
      final text = ListeningStats().toMap().toString();
      expect(text, '{}');
      final stats = ListeningStats()..recordPlay('Rex', _today);
      expect(stats.toMap().toString(), isNot(contains('Song')));
    });
  });

  group('the library keeps the counts', () {
    late LibraryProvider library;
    var now = _today;

    setUp(() async {
      SharedPreferences.setMockInitialValues({'kuro_smart_radio': false});
      StorageService().resetForTesting();
      now = _today;
      library = LibraryProvider(clock: () => now);
      await pumpEventQueue(times: 40);
    });

    tearDown(() => library.dispose());

    test('a played song counts once for its artist', () async {
      await library.addToHistory(_song('1', 'Rex'));
      await library.addToHistory(_song('2', 'Rex'));
      final week = library.thisWeek;
      expect(week.plays, 2);
      expect(week.topArtist, 'Rex');
    });

    test('listening time adds up, and is saved after about a minute', () async {
      await library.addListened(const Duration(seconds: 20));
      await library.addListened(const Duration(seconds: 20));
      expect(library.thisWeek.minutes, 1);

      final early = LibraryProvider(clock: () => now);
      addTearDown(early.dispose);
      await pumpEventQueue(times: 40);
      expect(early.thisWeek.minutes, 0, reason: 'not saved yet');

      await library.addListened(const Duration(seconds: 20));
      final later = LibraryProvider(clock: () => now);
      addTearDown(later.dispose);
      await pumpEventQueue(times: 40);
      expect(later.thisWeek.minutes, 1, reason: 'a minute listened is saved');
    });

    test('a play is saved with the history', () async {
      await library.addToHistory(_song('1', 'Rex'));
      final again = LibraryProvider(clock: () => now);
      addTearDown(again.dispose);
      await pumpEventQueue(times: 40);
      expect(again.thisWeek.plays, 1);
      expect(again.thisWeek.topArtist, 'Rex');
    });

    test('the week moves on with the days', () async {
      await library.addToHistory(_song('1', 'Rex'));
      now = _today.add(const Duration(days: 8));
      expect(library.thisWeek.isEmpty, isTrue);
    });

    test('clearing the history clears the counts, saved too', () async {
      await library.addToHistory(_song('1', 'Rex'));
      await library.addListened(const Duration(seconds: 70));
      await library.clearHistory();
      expect(library.thisWeek.isEmpty, isTrue);

      final again = LibraryProvider(clock: () => now);
      addTearDown(again.dispose);
      await pumpEventQueue(times: 40);
      expect(again.thisWeek.isEmpty, isTrue);
    });
  });

  group('the profile', () {
    setUp(() {
      SharedPreferences.setMockInitialValues({});
      StorageService().resetForTesting();
    });

    test('starts with no name and remembers the day it began', () async {
      final first = ProfileProvider(clock: () => DateTime(2026, 11, 8));
      addTearDown(first.dispose);
      await pumpEventQueue(times: 40);
      expect(first.name, '');
      expect(first.displayName, 'You');
      expect(first.initial, '');
      expect(first.since, DateTime(2026, 11, 8));

      // Opened again much later: the day does not move.
      final later = ProfileProvider(clock: () => DateTime(2027, 3, 1));
      addTearDown(later.dispose);
      await pumpEventQueue(times: 40);
      expect(later.since, DateTime(2026, 11, 8));
    });

    test(
      'a name is tidied, cut at 24 letters, saved, and can be cleared',
      () async {
        final profile = ProfileProvider();
        addTearDown(profile.dispose);
        await pumpEventQueue(times: 40);

        await profile.setName('   rvn   lrc  ');
        expect(profile.name, 'rvn lrc');
        expect(profile.initial, 'R');

        await profile.setName('A' * 40);
        expect(profile.name.length, ProfileProvider.maxNameLength);

        await profile.setName('Zoë');
        final again = ProfileProvider();
        addTearDown(again.dispose);
        await pumpEventQueue(times: 40);
        expect(again.name, 'Zoë');

        await profile.setName('   ');
        expect(profile.name, '');
        expect(profile.displayName, 'You');
      },
    );
  });

  group('the player counts listening', () {
    testWidgets('time passes only while a song plays, not on a seek', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({'kuro_smart_radio': false});
      StorageService().resetForTesting();
      final heard = <Duration>[];
      final player = PlayerProvider(
        hooks: PlayerTestHooks(
          loadAudio: (song, isStale, progress) async => true,
          loadStallTimeout: const Duration(hours: 1),
        ),
      )..onListened = heard.add;
      final song = _song('1', 'Rex');
      await tester.runAsync(() async {
        await player.playSong(song, newQueue: [song], label: 'x');
        await pumpEventQueue(times: 40);
      });
      // The player reports that it is playing a moment later.
      await tester.pump(const Duration(milliseconds: 800));
      expect(player.isPlaying, isTrue);

      // 30 s of ordinary playback in half-second steps.
      for (var ms = 500; ms <= 30000; ms += 500) {
        player.positionChangedForTesting(Duration(milliseconds: ms));
      }
      expect(heard, hasLength(1));
      expect(heard.single, greaterThanOrEqualTo(const Duration(seconds: 20)));
      expect(heard.single, lessThan(const Duration(seconds: 21)));

      // The 10 s left over, then a jump of 90 s (a seek), then 10 s more: the
      // jump adds nothing, so what is reported is 20 s and not 110.
      heard.clear();
      player.positionChangedForTesting(const Duration(seconds: 120));
      for (var ms = 120500; ms <= 130000; ms += 500) {
        player.positionChangedForTesting(Duration(milliseconds: ms));
      }
      expect(heard, hasLength(1));
      expect(heard.single, lessThan(const Duration(seconds: 21)));

      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 5));
      player.setSleepTimer(null);
      player.dispose();
      await tester.pump(const Duration(seconds: 1));
    });
  });
}
