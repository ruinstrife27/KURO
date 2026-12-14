// The library's "Your Mixes": made only from what the listener plays and likes,
// two to a row, nothing hard-coded, and the same in both looks.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kuro_music/models/song_model.dart';
import 'package:kuro_music/providers/connectivity_provider.dart';
import 'package:kuro_music/providers/library_provider.dart';
import 'package:kuro_music/providers/player_provider.dart';
import 'package:kuro_music/services/home_extras_rules.dart';
import 'package:kuro_music/services/storage_service.dart';
import 'package:kuro_music/theme/app_theme.dart';
import 'package:kuro_music/ui/library/library_mixes.dart';
import 'package:kuro_music/ui/screens/library_screen.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/readability.dart';
import 'support/real_fonts.dart';

SongModel _song(String id, String artist, {String? cover}) => SongModel(
  id: id,
  title: 'Title $id',
  artist: artist,
  thumbnailUrl: cover ?? '',
  duration: const Duration(minutes: 3),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  var realFonts = false;
  setUpAll(() async => realFonts = await loadRealFonts());

  group('the rules', () {
    final history = [
      for (final artist in ['A', 'B', 'C', 'D', 'E', 'F', 'G'])
        for (var i = 0; i < 2; i++)
          _song(
            '$artist$i',
            artist,
            cover: 'https://example.invalid/$artist$i.jpg',
          ),
    ];

    test('the library shows more mixes than the home row', () {
      final home = HomeExtrasRules.mixes(favorites: [], history: history);
      final library = HomeExtrasRules.mixes(
        favorites: [],
        history: history,
        limit: HomeExtrasRules.libraryMixLimit,
      );
      expect(home, hasLength(HomeExtrasRules.mixLimit));
      expect(library.length, greaterThan(home.length));
      expect(
        library.length,
        lessThanOrEqualTo(HomeExtrasRules.libraryMixLimit),
      );
    });

    test('a mix knows how many of the listener\'s songs it is made from', () {
      final mixes = HomeExtrasRules.mixes(
        favorites: [_song('f1', 'A'), _song('f2', 'A')],
        history: [_song('h1', 'A'), _song('h1', 'A')],
      );
      expect(
        mixes.single.songCount,
        3,
        reason: 'h1 counted once, plus two likes',
      );
    });

    test('four covers make a collage, fewer leave the seed cover alone', () {
      List<SongModel> by(String artist, int n) => [
        for (var i = 0; i < n; i++)
          _song(
            '$artist$i',
            artist,
            cover: 'https://example.invalid/$artist$i.jpg',
          ),
      ];
      final four = HomeExtrasRules.mixes(
        favorites: [],
        history: by('A', 5),
      ).single;
      expect(four.covers, hasLength(4));
      final three = HomeExtrasRules.mixes(
        favorites: [],
        history: by('A', 3),
      ).single;
      expect(three.covers, isEmpty);
    });
  });

  group('the page', () {
    late LibraryProvider library;
    late PlayerProvider player;

    setUp(() {
      SharedPreferences.setMockInitialValues({'kuro_smart_radio': false});
      StorageService().resetForTesting();
      library = LibraryProvider();
      player = PlayerProvider(
        hooks: PlayerTestHooks(
          loadAudio: (s, i, p) async => true,
          loadStallTimeout: const Duration(hours: 1),
          recommendNext: (current, queue) async => null,
        ),
      );
    });

    tearDown(() {
      player.dispose();
      library.dispose();
    });

    Future<void> pumpLibrary(
      WidgetTester tester, {
      bool light = false,
      ConnectivityProvider? connectivity,
    }) async {
      tester.view.physicalSize = const Size(390, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final previous = FlutterError.onError;
      FlutterError.onError = (d) {
        if (d.exceptionAsString().contains('overflowed') && !realFonts) return;
        previous?.call(d);
      };
      addTearDown(() => FlutterError.onError = previous);
      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<LibraryProvider>.value(value: library),
            ChangeNotifierProvider<PlayerProvider>.value(value: player),
            if (connectivity != null)
              ChangeNotifierProvider<ConnectivityProvider>.value(
                value: connectivity,
              ),
          ],
          child: MaterialApp(
            theme: light ? AppTheme.lightTheme : AppTheme.darkTheme,
            home: const LibraryScreen(),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
    }

    Future<void> listen(WidgetTester tester, List<SongModel> songs) async {
      await tester.runAsync(() async {
        for (final s in songs) {
          await library.addToHistory(s);
        }
      });
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
    }

    testWidgets('offline, the mixes are not shown, and they return online', (
      tester,
    ) async {
      var online = false;
      final connectivity = ConnectivityProvider(
        probe: () async => online,
        observeLifecycle: false,
      );
      addTearDown(connectivity.dispose);
      await tester.runAsync(() async {
        await connectivity.check();
        for (final artist in ['Rex', 'Air']) {
          for (var i = 0; i < 2; i++) {
            await library.addToHistory(_song('$artist$i', artist));
          }
        }
      });
      await pumpLibrary(tester, connectivity: connectivity);
      expect(connectivity.isOffline, isTrue);
      expect(find.text('Your Mixes'), findsNothing);
      expect(find.byType(MixCard), findsNothing);

      online = true;
      await tester.runAsync(connectivity.check);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Your Mixes'), findsOneWidget);
      expect(find.byType(MixCard), findsNWidgets(2));
    });

    for (final light in [false, true]) {
      final look = light ? 'Linen' : 'Midnight';

      testWidgets(
        '$look: nothing is made up; with no listening there is a hint, no mixes',
        (tester) async {
          await pumpLibrary(tester, light: light);
          expect(find.text('Your Mixes'), findsOneWidget);
          expect(find.byType(MixCard), findsNothing);
          expect(find.textContaining('Play a few songs'), findsOneWidget);
          for (final starter in [
            'Acoustic Afternoons',
            'Late Night R&B',
            'Midnight Waves',
            'Asian Pop Radio',
          ]) {
            expect(find.text(starter), findsNothing);
          }
          expect(
            find.text('Playlists'),
            findsOneWidget,
            reason: 'the tab only; no empty section',
          );
          expect(tester.takeException(), isNull);
        },
      );

      testWidgets('$look: mixes follow what is played, two to a row', (
        tester,
      ) async {
        await pumpLibrary(tester, light: light);
        await listen(tester, [
          for (final artist in ['Rex', 'Air', 'Bo', 'Cy'])
            for (var i = 0; i < 2; i++) _song('$artist$i', artist),
        ]);

        expect(find.byType(MixCard), findsNWidgets(4));
        expect(find.text('Rex Mix'), findsOneWidget);
        expect(find.text('Made from 2 songs'), findsNWidgets(4));
        expect(find.textContaining('Play a few songs'), findsNothing);

        final cards = [
          for (var i = 0; i < 4; i++)
            tester.getTopLeft(find.byType(MixCard).at(i)),
        ];
        expect(cards[1].dy, cards[0].dy, reason: 'two in a row');
        expect(cards[1].dx, greaterThan(cards[0].dx));
        expect(cards[2].dx, cards[0].dx);
        expect(cards[2].dy, greaterThan(cards[0].dy));
        expect(cards[3].dy, cards[2].dy);
        expect(tester.takeException(), isNull);
      });

      testWidgets('$look: a mix is played by a tap and says so', (
        tester,
      ) async {
        await pumpLibrary(tester, light: light);
        await listen(tester, [_song('r1', 'Rex'), _song('r2', 'Rex')]);

        await tester.tap(find.text('Rex Mix'));
        await tester.pump(const Duration(milliseconds: 200));
        expect(player.currentSong?.artist, 'Rex');
        expect(find.text('Rex Mix started'), findsOneWidget);
        await tester.pump(const Duration(seconds: 4));
      });

      testWidgets(
        '$look: own playlists have their own section, with their count',
        (tester) async {
          await pumpLibrary(tester, light: light);
          await tester.runAsync(() async {
            await Future<void>.delayed(const Duration(milliseconds: 50));
            await library.createPlaylist('Gym');
          });
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 300));

          expect(
            find.text('Playlists'),
            findsNWidgets(2),
            reason: 'the tab and the section',
          );
          expect(find.text('Gym'), findsOneWidget);
          expect(find.text('0 songs'), findsOneWidget);
          expect(tester.takeException(), isNull);
        },
      );

      testWidgets('$look: the text is readable', (tester) async {
        await pumpLibrary(tester, light: light);
        await listen(tester, [_song('r1', 'Rex'), _song('r2', 'Rex')]);
        expect(unreadableTexts(tester), isEmpty);
      });
    }
  });
}
