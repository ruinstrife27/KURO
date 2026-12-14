// How the player page opens and closes: the spring and the rules that decide
// a let-go drag (plain numbers), then the page itself in a real navigator -
// opening on a tap, following a finger pulled up from the mini player, closing
// by the grab bar or by a pull down, and the cover flying between the mini
// player and its place on the page.

import 'package:flutter/gestures.dart' show kTouchSlop;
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
import 'package:kuro_music/ui/player/player_launch.dart';
import 'package:kuro_music/ui/player/player_route.dart';
import 'package:kuro_music/ui/player/player_sheet_physics.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/real_fonts.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('the rule for a page let go', () {
    test('a fast flick decides, whatever the position', () {
      expect(
        PlayerSheetPhysics.shouldOpen(progress: 0.1, velocity: -900),
        isTrue,
        reason: 'flicked up',
      );
      expect(
        PlayerSheetPhysics.shouldOpen(progress: 0.9, velocity: 900),
        isFalse,
        reason: 'flicked down',
      );
    });

    test('a slow let-go opens past halfway and closes before it', () {
      expect(
        PlayerSheetPhysics.shouldOpen(progress: 0.49, velocity: -100),
        isFalse,
      );
      expect(
        PlayerSheetPhysics.shouldOpen(progress: 0.5, velocity: 100),
        isTrue,
      );
      expect(PlayerSheetPhysics.shouldOpen(progress: 0.8, velocity: 0), isTrue);
      expect(
        PlayerSheetPhysics.shouldOpen(progress: 0.2, velocity: 0),
        isFalse,
      );
    });

    test('the page follows the finger one to one, and never leaves 0..1', () {
      expect(PlayerSheetPhysics.progressForPull(200, 800), 0.25);
      expect(PlayerSheetPhysics.progressForPull(-50, 800), 0);
      expect(PlayerSheetPhysics.progressForPull(5000, 800), 1);
      expect(
        PlayerSheetPhysics.progressForPull(10, 0),
        0,
        reason: 'no travel, no progress',
      );
    });
  });

  group('the spring', () {
    test('opening arrives in about half a second and never overshoots', () {
      final sim = PlayerSheetPhysics.settle(from: 0, open: true, travel: 800);
      var last = 0.0;
      for (var ms = 0; ms <= 700; ms += 10) {
        final x = sim.x(ms / 1000);
        expect(
          x,
          lessThanOrEqualTo(1.0 + 1e-6),
          reason: 'no bounce at ${ms}ms',
        );
        expect(
          x,
          greaterThanOrEqualTo(last - 1e-9),
          reason: 'only forward at ${ms}ms',
        );
        last = x;
      }
      expect(sim.x(0.5), greaterThan(0.97));
      expect(sim.isDone(0.9), isTrue);
    });

    test('closing from the open page goes down to 0 and stops there', () {
      final sim = PlayerSheetPhysics.settle(from: 1, open: false, travel: 800);
      expect(sim.x(0), 1);
      expect(sim.x(0.5), lessThan(0.03));
      expect(sim.x(1.0), closeTo(0, 0.001));
    });

    test('a flick carries its speed into the spring', () {
      // Moving up fast (negative pixels a second) from a quarter open.
      final quick = PlayerSheetPhysics.settle(
        from: 0.25,
        open: true,
        travel: 800,
        velocity: -1600,
      );
      final still = PlayerSheetPhysics.settle(
        from: 0.25,
        open: true,
        travel: 800,
      );
      expect(
        quick.dx(0),
        closeTo(2.0, 1e-9),
        reason: '1600 px/s over 800 px is 2 pages a second',
      );
      expect(still.dx(0), 0);
      expect(quick.x(0.05), greaterThan(still.x(0.05)));
    });
  });

  group('the page in a navigator', () {
    late LibraryProvider library;
    late PlayerProvider player;
    var realFonts = false;
    final coverKey = GlobalKey();

    setUpAll(() async => realFonts = await loadRealFonts());

    setUp(() {
      SharedPreferences.setMockInitialValues({'kuro_smart_radio': false});
      StorageService().resetForTesting();
      library = LibraryProvider();
      player = PlayerProvider(
        lyricsService: LyricsService.withClient(
          MockClient((_) async => http.Response('[]', 200)),
        ),
        hooks: PlayerTestHooks(
          loadAudio: (song, isStale, progress) async => true,
          loadStallTimeout: const Duration(hours: 1),
        ),
      );
    });

    tearDown(() => library.dispose());

    void sheetTest(
      String name,
      Future<void> Function(WidgetTester tester) body,
    ) {
      testWidgets(name, (tester) async {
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
        await tester.runAsync(() async {
          final song = SongModel(
            id: 'v1',
            title: 'Pagsamo',
            artist: 'Arthur Nery',
            thumbnailUrl: '',
            duration: const Duration(seconds: 302),
          );
          await player.playSong(song, newQueue: [song], label: 'Late Night');
          await pumpEventQueue(times: 60);
        });
        try {
          await body(tester);
        } finally {
          // Even after a failure: let go of the page and the player, so one
          // failing test does not leave the next one with a page already open.
          await tester.pumpWidget(const SizedBox());
          await tester.pump(const Duration(seconds: 5));
          player.setSleepTimer(null);
          player.dispose();
          await tester.pump(const Duration(seconds: 1));
        }
      });
    }

    /// A page with a mini player at the bottom that opens the player on a tap
    /// and can be pulled up.
    Future<void> pumpApp(
      WidgetTester tester, {
      bool reduceMotion = false,
    }) async {
      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<LibraryProvider>.value(value: library),
            ChangeNotifierProvider<PlayerProvider>.value(value: player),
          ],
          child: MaterialApp(
            theme: AppTheme.darkTheme,
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(disableAnimations: reduceMotion),
              child: child!,
            ),
            home: Scaffold(
              body: Align(
                alignment: Alignment.bottomCenter,
                child: Padding(
                  padding: const EdgeInsets.only(bottom: 40),
                  child: PlayerPullUp(
                    coverKey: coverKey,
                    radius: 12,
                    child: GestureDetector(
                      key: const ValueKey('mini'),
                      behavior: HitTestBehavior.opaque,
                      onTap: () => PlayerOpener.open(
                        tester.element(find.byKey(const ValueKey('mini'))),
                        coverKey: coverKey,
                        coverRadius: 12,
                      ),
                      child: SizedBox(
                        width: 360,
                        height: 64,
                        child: Row(
                          children: [
                            MiniCover(
                              coverKey: coverKey,
                              imageUrl: '',
                              size: 42,
                              radius: 12,
                            ),
                            const SizedBox(width: 12),
                            const Text('Pagsamo'),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
    }

    Rect miniRect(WidgetTester tester) =>
        tester.getTopLeft(find.byKey(coverKey)) &
        tester.getSize(find.byKey(coverKey));

    Rect flyingCover(WidgetTester tester) {
      final finder = find.byKey(const ValueKey('album_art_view'));
      final topLeft = tester.getTopLeft(finder);
      return topLeft &
          Size(
            tester.getBottomRight(finder).dx - topLeft.dx,
            tester.getBottomRight(finder).dy - topLeft.dy,
          );
    }

    /// The page showing now: the route, or the overlay that carries it while a finger pulls.
    PlayerSheetHandle shown() =>
        (PlayerRoute.active ?? PlayerPullSheet.active)!;
    double openValue() => shown().open.value;

    sheetTest(
      'a tap opens the page on a spring, and the cover flies up from the mini cover',
      (tester) async {
        await pumpApp(tester);
        final mini = miniRect(tester);
        expect(PlayerRoute.active, isNull);

        await tester.tap(find.byKey(const ValueKey('mini')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 16));
        expect(PlayerRoute.active, isNotNull);
        expect(
          PlayerCoverOwner.held.value,
          isTrue,
          reason: 'the page holds the cover',
        );

        await tester.pump(const Duration(milliseconds: 60));
        final early = flyingCover(tester);
        expect(
          early.size.width,
          lessThan(120),
          reason: 'still near the size of the mini cover',
        );
        expect(
          (early.center - mini.center).distance,
          lessThan(300),
          reason: 'still near the mini cover',
        );
        expect(openValue(), inInclusiveRange(0.02, 0.9));

        await tester.pump(const Duration(milliseconds: 100));
        final middle = flyingCover(tester);
        expect(
          middle.size.width,
          greaterThan(early.size.width),
          reason: 'it grows as it flies',
        );

        await tester.pump(const Duration(milliseconds: 900));
        await tester.pump();
        expect(openValue(), closeTo(1.0, 0.001));
        final home = flyingCover(tester);
        expect(
          home.center.dx,
          closeTo(180, 1),
          reason: 'centred on a 360 wide screen',
        );
        expect(home.width, greaterThan(150));
        expect(
          home.width,
          lessThanOrEqualTo(300),
          reason: 'a gutter of 30 each side',
        );
        expect(
          tester.getTopLeft(find.text('Pagsamo').last).dy,
          greaterThan(home.bottom),
          reason: 'the title sits under the cover',
        );
        expect(tester.takeException(), isNull);
      },
    );

    sheetTest(
      'the grab bar closes it on the spring, and the mini cover comes back',
      (tester) async {
        await pumpApp(tester);
        await tester.tap(find.byKey(const ValueKey('mini')));
        await tester.pump();
        await tester.pump(const Duration(seconds: 1));
        expect(openValue(), closeTo(1.0, 0.001));

        await tester.tap(find.bySemanticsLabel('Close player'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 150));
        expect(openValue(), lessThan(1.0), reason: 'on its way down');
        await tester.pump(const Duration(seconds: 1));
        await tester.pump(const Duration(seconds: 1));

        expect(PlayerRoute.active, isNull, reason: 'the page is gone');
        expect(find.byKey(const ValueKey('album_art_view')), findsNothing);
        expect(PlayerCoverOwner.held.value, isFalse);
        await tester.pump();
        expect(
          tester
              .widget<Opacity>(
                find
                    .ancestor(
                      of: find.byKey(coverKey),
                      matching: find.byType(Opacity),
                    )
                    .first,
              )
              .opacity,
          1,
          reason: 'the mini cover shows again',
        );
      },
    );

    sheetTest(
      'pulling the mini player up follows the finger, and past halfway it opens',
      (tester) async {
        await pumpApp(tester);
        final gesture = await tester.startGesture(
          tester.getCenter(find.byKey(const ValueKey('mini'))),
        );
        await gesture.moveBy(const Offset(0, -30));
        await tester.pump();
        await gesture.moveBy(const Offset(0, -330));
        await tester.pump();
        expect(
          PlayerPullSheet.active,
          isNotNull,
          reason: 'carried by the overlay, so the finger is not lost',
        );
        expect(PlayerRoute.active, isNull);
        final travel = tester.view.physicalSize.height / 3;
        expect(
          openValue(),
          closeTo((360 - kTouchSlop) / travel, 0.02),
          reason: 'one to one with the finger',
        );

        await gesture.moveBy(const Offset(0, -300));
        await tester.pump();
        expect(openValue(), greaterThan(0.5));
        await gesture.up();
        await tester.pump();
        await tester.pump(const Duration(seconds: 1));
        await tester.pump();
        expect(
          PlayerRoute.active,
          isNotNull,
          reason: 'settled open, it became a route',
        );
        expect(PlayerPullSheet.active, isNull);
        expect(openValue(), closeTo(1.0, 0.001));
        expect(
          find.byKey(const ValueKey('album_art_view')),
          findsOneWidget,
          reason: 'one page, not two',
        );
        expect(find.bySemanticsLabel('Close player'), findsOneWidget);

        // And it closes like any other.
        await tester.tap(find.bySemanticsLabel('Close player'));
        await tester.pump();
        await tester.pump(const Duration(seconds: 2));
        expect(PlayerRoute.active, isNull);
      },
    );

    sheetTest(
      'a short slow pull lets go and the page goes back down and away',
      (tester) async {
        await pumpApp(tester);
        final gesture = await tester.startGesture(
          tester.getCenter(find.byKey(const ValueKey('mini'))),
        );
        await gesture.moveBy(const Offset(0, -30));
        await tester.pump();
        await gesture.moveBy(const Offset(0, -100));
        await tester.pump();
        expect(openValue(), lessThan(0.3));
        await gesture.up();
        await tester.pump();
        await tester.pump(const Duration(seconds: 1));
        await tester.pump(const Duration(seconds: 1));

        expect(PlayerRoute.active, isNull);
        expect(PlayerPullSheet.active, isNull);
        expect(
          find.byKey(const ValueKey('album_art_view')),
          findsNothing,
          reason: 'the overlay is gone',
        );
        expect(PlayerCoverOwner.held.value, isFalse);
      },
    );

    sheetTest('a fast flick up opens it even from a short pull', (
      tester,
    ) async {
      await pumpApp(tester);
      await tester.fling(
        find.byKey(const ValueKey('mini')),
        const Offset(0, -140),
        1800,
      );
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      await tester.pump();
      expect(PlayerRoute.active, isNotNull);
      expect(openValue(), closeTo(1.0, 0.001));
    });

    sheetTest('pulling the open page down follows the finger, then closes it', (
      tester,
    ) async {
      await pumpApp(tester);
      await tester.tap(find.byKey(const ValueKey('mini')));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(openValue(), closeTo(1.0, 0.001));

      final gesture = await tester.startGesture(
        tester.getCenter(find.bySemanticsLabel('Close player')),
      );
      await gesture.moveBy(const Offset(0, 30));
      await tester.pump();
      await gesture.moveBy(const Offset(0, 200));
      await tester.pump();
      final travel = tester.view.physicalSize.height / 3;
      expect(
        openValue(),
        closeTo(1 - (230 - kTouchSlop) / travel, 0.02),
        reason: 'one to one with the finger',
      );
      await gesture.moveBy(const Offset(0, 300));
      await tester.pump();
      await gesture.up();
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 1));

      expect(PlayerRoute.active, isNull);
    });

    sheetTest('a short pull down on the open page springs back open', (
      tester,
    ) async {
      await pumpApp(tester);
      await tester.tap(find.byKey(const ValueKey('mini')));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));

      final gesture = await tester.startGesture(
        tester.getCenter(find.bySemanticsLabel('Close player')),
      );
      await gesture.moveBy(const Offset(0, 30));
      await tester.pump();
      await gesture.moveBy(const Offset(0, 80));
      await tester.pump();
      expect(openValue(), lessThan(1.0));
      await gesture.up();
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));

      expect(PlayerRoute.active, isNotNull);
      expect(openValue(), closeTo(1.0, 0.001));
    });

    sheetTest('a second tap while it is closing turns it around', (
      tester,
    ) async {
      await pumpApp(tester);
      await tester.tap(find.byKey(const ValueKey('mini')));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));

      PlayerRoute.active!.close();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 120));
      final falling = openValue();
      expect(falling, lessThan(1.0));

      PlayerOpener.open(
        tester.element(find.byKey(const ValueKey('mini'))),
        coverKey: coverKey,
      );
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(PlayerRoute.active, isNotNull, reason: 'still there');
      expect(openValue(), closeTo(1.0, 0.001));
    });

    sheetTest('with reduce motion the page fades and the cover does not fly', (
      tester,
    ) async {
      await pumpApp(tester, reduceMotion: true);
      await tester.tap(find.byKey(const ValueKey('mini')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 16));
      await tester.pump(const Duration(milliseconds: 60));
      final early = flyingCover(tester);

      await tester.pump(const Duration(seconds: 1));
      final settled = flyingCover(tester);
      expect(
        early.topLeft,
        settled.topLeft,
        reason: 'it was at its place all along',
      );
      expect(early.size, settled.size);
    });
  });
}
