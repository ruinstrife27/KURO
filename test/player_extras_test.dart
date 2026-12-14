// The player's extras: a double tap on the cover seeks, the Song info sheet,
// the first and last play kept with each song's count, and the year a song
// came out.
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kuro_music/models/play_counts.dart';
import 'package:kuro_music/models/song_model.dart';
import 'package:kuro_music/providers/library_provider.dart';
import 'package:kuro_music/services/release_year.dart';
import 'package:kuro_music/services/storage_service.dart';
import 'package:kuro_music/theme/app_theme.dart';
import 'package:kuro_music/ui/player/cover_seek.dart';
import 'package:kuro_music/ui/player/now_playing_extras.dart';
import 'package:kuro_music/ui/player/song_info_sheet.dart';
import 'package:kuro_music/utils/haptics.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

Duration s(int v) => Duration(seconds: v);

SongModel song({String id = 'a', String album = 'Letters'}) => SongModel(
  id: id,
  title: 'Pagsamo',
  artist: 'Arthur Nery',
  album: album,
  thumbnailUrl: '',
  duration: const Duration(minutes: 5, seconds: 2),
);

void main() {
  group('double tap to seek', () {
    test('ten seconds either way', () {
      expect(CoverSeek.target(s(60), s(300), 1), s(70));
      expect(CoverSeek.target(s(60), s(300), -1), s(50));
    });

    test('never before the start or past the end', () {
      expect(CoverSeek.target(s(4), s(300), -1), Duration.zero);
      expect(CoverSeek.target(s(295), s(300), 1), s(299));
      expect(CoverSeek.target(s(5), Duration.zero, 1), s(15));
    });

    test('the left half goes back, the right half forward', () {
      expect(CoverSeek.sideAt(10, 300), -1);
      expect(CoverSeek.sideAt(149, 300), -1);
      expect(CoverSeek.sideAt(151, 300), 1);
    });

    Future<List<int>> pumpLayer(WidgetTester tester) async {
      final seeks = <int>[];
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.darkTheme,
          home: Center(
            child: CoverSeekLayer(
              onSeek: seeks.add,
              child: const SizedBox(width: 300, height: 300),
            ),
          ),
        ),
      );
      return seeks;
    }

    Future<void> doubleTap(WidgetTester tester, Offset at) async {
      await tester.tapAt(at);
      await tester.pump(const Duration(milliseconds: 60));
      await tester.tapAt(at);
      await tester.pump(const Duration(milliseconds: 60));
    }

    testWidgets('a double tap seeks with a flash and a tick; again adds up', (
      tester,
    ) async {
      final kinds = <HapticKind>[];
      KuroHaptics.spy = kinds.add;
      addTearDown(() => KuroHaptics.spy = null);
      final seeks = await pumpLayer(tester);
      final box = tester.getRect(find.byType(CoverSeekLayer));

      await doubleTap(tester, box.centerRight - const Offset(30, 0));
      expect(seeks, [1]);
      expect(kinds, [HapticKind.tick]);
      expect(find.text('10 s'), findsOneWidget);
      expect(find.byIcon(Icons.fast_forward_rounded), findsOneWidget);

      await doubleTap(tester, box.centerRight - const Offset(30, 0));
      expect(seeks, [1, 1]);
      expect(find.text('20 s'), findsOneWidget);

      await tester.pump(const Duration(seconds: 2));
      expect(find.text('20 s'), findsNothing, reason: 'the flash fades');

      await doubleTap(tester, box.centerLeft + const Offset(30, 0));
      expect(seeks, [1, 1, -1]);
      expect(find.text('10 s'), findsOneWidget);
      expect(find.byIcon(Icons.fast_rewind_rounded), findsOneWidget);
      await tester.pump(const Duration(seconds: 2));
    });

    testWidgets('a single tap does nothing', (tester) async {
      final seeks = await pumpLayer(tester);
      await tester.tap(find.byType(CoverSeekLayer));
      await tester.pump(const Duration(seconds: 1));
      expect(seeks, isEmpty);
    });

    testWidgets('screen readers get both jumps as actions', (tester) async {
      final handle = tester.ensureSemantics();
      final seeks = await pumpLayer(tester);
      final node = tester.getSemantics(find.byType(CoverSeekLayer));
      final ids = node.getSemanticsData().customSemanticsActionIds!;
      final labels = {
        for (final id in ids) CustomSemanticsAction.getAction(id)!.label,
      };
      expect(labels, {'Back 10 seconds', 'Forward 10 seconds'});
      final back = ids.firstWhere(
        (i) => CustomSemanticsAction.getAction(i)!.label == 'Back 10 seconds',
      );
      tester.binding.pipelineOwner.semanticsOwner!.performAction(
        node.id,
        SemanticsAction.customAction,
        back,
      );
      expect(seeks, [-1]);
      handle.dispose();
    });
  });

  group('room for the extras', () {
    test('a short phone keeps its cover big', () {
      expect(NowPlayingRoom.lyricLine(const Size(360, 640)), isFalse);
      expect(NowPlayingRoom.peek(const Size(360, 700)), isFalse);
      expect(NowPlayingRoom.lyricLine(const Size(360, 780)), isTrue);
      expect(NowPlayingRoom.peek(const Size(360, 780)), isTrue);
    });
  });

  group('first and last play', () {
    test('kept with each count, and saved', () {
      final counts = PlayCounts();
      final one = DateTime(2026, 3, 1, 9);
      final two = DateTime(2026, 11, 2, 22);
      counts.record(song(), at: one);
      counts.record(song(), at: two);
      final tally = counts.tallyOf('a')!;
      expect(tally.count, 2);
      expect(tally.first, one);
      expect(tally.last, two);

      final back = PlayCounts.fromJson(counts.toJson()).tallyOf('a')!;
      expect(back.count, 2);
      expect(back.first, one);
      expect(back.last, two);
    });

    test(
      'counts saved before dates were kept leave the first play unknown',
      () {
        final old = PlayCounts.fromJson(
          '[{"c":3,"s":${jsonEncode(song().toMap())}}]',
        );
        expect(old.tallyOf('a')!.first, isNull);
        old.record(song(), at: DateTime(2026, 11, 15));
        final tally = old.tallyOf('a')!;
        expect(tally.count, 4);
        expect(tally.first, isNull, reason: 'it was really played earlier');
        expect(tally.last, DateTime(2026, 11, 15));
      },
    );
  });

  group('the year a song came out', () {
    test('from "Released on" in the description first', () {
      expect(
        ReleaseYear.from(
          description: 'Provided to YouTube\n\nReleased on: 2019-05-03\n',
          uploaded: DateTime(2021, 1, 1),
        ),
        2019,
      );
    });

    test('else from the upload date, else unknown', () {
      expect(
        ReleaseYear.from(description: 'Live', uploaded: DateTime(2021, 6, 1)),
        2021,
      );
      expect(ReleaseYear.from(description: ''), isNull);
    });
  });

  group('Song info', () {
    test('the words', () {
      expect(
        SongInfoText.length(const Duration(minutes: 5, seconds: 2)),
        '5:02',
      );
      expect(
        SongInfoText.length(const Duration(hours: 1, minutes: 2, seconds: 3)),
        '1:02:03',
      );
      expect(SongInfoText.plays(0), 'Not played yet');
      expect(SongInfoText.plays(1), 'Once');
      expect(SongInfoText.plays(2), 'Twice');
      expect(SongInfoText.plays(7), '7 times');
      expect(SongInfoText.date(DateTime(2026, 11, 15)), '15 Nov 2026');
    });

    late LibraryProvider library;

    setUp(() {
      SharedPreferences.setMockInitialValues({});
      StorageService().resetForTesting();
      library = LibraryProvider();
    });
    tearDown(() => library.dispose());

    Future<void> pumpInfo(WidgetTester tester, SongModel song) async {
      await tester.pumpWidget(
        ChangeNotifierProvider<LibraryProvider>.value(
          value: library,
          child: MaterialApp(
            theme: AppTheme.darkTheme,
            home: Scaffold(
              body: SongInfoBody(song: song, year: (_) async => 2019),
            ),
          ),
        ),
      );
      await tester.pump();
    }

    String valueOf(WidgetTester tester, String label) {
      final row = tester.widget<InfoRow>(
        find.ancestor(of: find.text(label), matching: find.byType(InfoRow)),
      );
      return row.value;
    }

    testWidgets('a song never played', (tester) async {
      await pumpInfo(tester, song());
      expect(valueOf(tester, 'Album'), 'Letters');
      expect(valueOf(tester, 'Released'), '2019');
      expect(valueOf(tester, 'Length'), '5:02');
      expect(valueOf(tester, 'Your plays'), 'Not played yet');
      expect(find.text('First played'), findsNothing);
      expect(valueOf(tester, 'On this phone'), 'Not downloaded');
    });

    testWidgets('a song played twice, with its dates', (tester) async {
      await tester.runAsync(() async {
        await library.loadLibraryData();
        await library.addToHistory(song());
        await library.addToHistory(song());
      });
      await pumpInfo(tester, song());
      expect(valueOf(tester, 'Your plays'), 'Twice');
      expect(valueOf(tester, 'First played'), isNotEmpty);
      expect(valueOf(tester, 'Last played'), isNotEmpty);
    });

    testWidgets('no album, no row; the year still loading says so', (
      tester,
    ) async {
      await tester.pumpWidget(
        ChangeNotifierProvider<LibraryProvider>.value(
          value: library,
          child: MaterialApp(
            theme: AppTheme.darkTheme,
            home: Scaffold(
              body: SongInfoBody(
                song: song(album: ''),
                year: (_) => Future<int?>.delayed(const Duration(seconds: 1)),
              ),
            ),
          ),
        ),
      );
      expect(find.text('Album'), findsNothing);
      expect(valueOf(tester, 'Released'), 'Looking it up');
      await tester.pump(const Duration(seconds: 1));
      expect(valueOf(tester, 'Released'), 'Unknown');
    });
  });
}
