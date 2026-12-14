// The page of the playing song: its controls, the lyrics page in its states,
// the sheet for fixing lyrics, and the menu of the song. Played with a fake
// lyrics service and no real audio.

import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:kuro_music/models/song_model.dart';
import 'package:kuro_music/providers/library_provider.dart';
import 'package:kuro_music/providers/player_provider.dart';
import 'package:kuro_music/services/lyrics_service.dart';
import 'package:kuro_music/services/storage_service.dart';
import 'package:kuro_music/theme/app_theme.dart';
import 'package:kuro_music/theme/kuro_colors.dart';
import 'package:kuro_music/ui/glass/glass_kit.dart';
import 'package:kuro_music/ui/player/lyrics_sheet.dart';
import 'package:kuro_music/ui/screens/player_screen.dart';
import 'package:kuro_music/ui/widgets/custom_equalizer_sheet.dart';
import 'package:kuro_music/ui/player/cover_seek.dart';
import 'package:kuro_music/ui/player/now_playing_extras.dart';
import 'package:kuro_music/ui/player/now_playing_parts.dart';
import 'package:kuro_music/ui/player/queue_panel.dart';
import 'package:kuro_music/ui/widgets/album_art_hero.dart';
import 'package:kuro_music/ui/widgets/kuro_glass_surface.dart';
import 'package:kuro_music/ui/widgets/synced_lyrics_view.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/readability.dart';
import 'support/real_fonts.dart';

final _listings = [
  for (final item
      in jsonDecode(
            File('test/fixtures/lrclib_pagsamo.json').readAsStringSync(),
          )
          as List)
    item as Map<String, dynamic>,
];

SongModel _song({
  String title = 'Pagsamo',
  String artist = 'Arthur Nery',
  String id = 'v1',
}) => SongModel(
  id: id,
  title: title,
  artist: artist,
  thumbnailUrl: '',
  duration: const Duration(seconds: 302),
);

/// An LRCLIB that lists [listings] for any search.
MockClient _lrclib(
  List<Map<String, dynamic>> listings, {
  List<String>? searched,
}) => MockClient((request) async {
  http.Response ok(Object body) => http.Response(
    jsonEncode(body),
    200,
    headers: {'content-type': 'application/json; charset=utf-8'},
  );
  if (request.url.path == '/api/search') {
    searched?.add(
      request.url.queryParameters['q'] ??
          request.url.queryParameters['track_name'] ??
          '',
    );
    return ok(listings);
  }
  if (request.url.path.startsWith('/api/get/')) {
    final id = int.tryParse(request.url.path.split('/').last);
    final found = listings.where((l) => l['id'] == id).firstOrNull;
    return found == null ? http.Response('{}', 404) : ok(found);
  }
  return http.Response('', 404);
});

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  var realFonts = false;
  setUpAll(() async => realFonts = await loadRealFonts());

  late LibraryProvider library;
  late PlayerProvider player;
  late List<String> searched;

  setUp(() {
    SharedPreferences.setMockInitialValues({'kuro_smart_radio': false});
    StorageService().resetForTesting();
    searched = [];
    library = LibraryProvider();
  });

  tearDown(() => library.dispose());

  /// Like [testWidgets], then lets go of the player. The audio player keeps a
  /// frame timer running for as long as it lives, which a test may not leave.
  void testPage(String name, Future<void> Function(WidgetTester tester) body) {
    testWidgets(name, (tester) async {
      await body(tester);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 5));
      player.setSleepTimer(null);
      player.dispose();
      await tester.pump(const Duration(seconds: 1));
    });
  }

  PlayerProvider makePlayer(List<Map<String, dynamic>> listings) =>
      player = PlayerProvider(
        lyricsService: LyricsService.withClient(
          _lrclib(listings, searched: searched),
        ),
        hooks: PlayerTestHooks(
          loadAudio: (song, isStale, progress) async => true,
          loadStallTimeout: const Duration(hours: 1),
        ),
      );

  Future<void> start(WidgetTester tester, SongModel song) async {
    await tester.runAsync(() async {
      await player.playSong(song, newQueue: [song], label: 'Late Night');
      await pumpEventQueue(times: 60);
    });
  }

  Future<void> pumpPage(WidgetTester tester, {bool light = false}) async {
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
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<LibraryProvider>.value(value: library),
          ChangeNotifierProvider<PlayerProvider>.value(value: player),
        ],
        child: MaterialApp(
          theme: light ? AppTheme.lightTheme : AppTheme.darkTheme,
          home: const PlayerScreen(),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
  }

  Future<void> openLyrics(WidgetTester tester) async {
    await tester.tap(find.bySemanticsLabel('Lyrics'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
  }

  group('the page', () {
    testPage(
      'names the song, where it plays from, and keeps the controls in view',
      (tester) async {
        makePlayer(_listings);
        await start(tester, _song());
        await pumpPage(tester);

        expect(find.text('PLAYING FROM'), findsOneWidget);
        expect(find.text('Late Night'), findsOneWidget);
        expect(find.text('Pagsamo'), findsOneWidget);
        expect(find.text('Arthur Nery'), findsOneWidget);
        for (final label in [
          'Shuffle',
          'Previous',
          'Next',
          'Repeat',
          'Like',
          'Playback tools',
          'Up next',
          'More',
        ]) {
          expect(find.bySemanticsLabel(label), findsWidgets, reason: label);
        }
        expect(find.byType(NowPlayingScrubber), findsOneWidget);
        expect(
          find.bySemanticsLabel('Pause'),
          findsOneWidget,
          reason: 'it is playing',
        );
        expect(tester.takeException(), isNull);
      },
    );

    testPage('liking the song from its page keeps it in the library', (
      tester,
    ) async {
      makePlayer(_listings);
      await start(tester, _song());
      await pumpPage(tester);
      expect(library.isFavorite('v1'), isFalse);

      await tester.tap(find.bySemanticsLabel('Like'));
      await tester.pump();
      expect(library.isFavorite('v1'), isTrue);
      expect(find.bySemanticsLabel('Remove from liked'), findsOneWidget);
    });

    testPage('shuffle and repeat answer the touch', (tester) async {
      makePlayer(_listings);
      await start(tester, _song());
      await pumpPage(tester);

      final shuffle = player.isShuffle;
      await tester.tap(find.bySemanticsLabel('Shuffle'));
      await tester.pump();
      expect(player.isShuffle, !shuffle);

      final repeat = player.repeatMode;
      await tester.tap(find.bySemanticsLabel('Repeat'));
      await tester.pump();
      expect(player.repeatMode, isNot(repeat));
    });

    testPage(
      'the page is always dark with white type, even in the Linen look',
      (tester) async {
        makePlayer(_listings);
        await start(tester, _song());
        await pumpPage(tester, light: true);

        final inside = tester.element(find.byType(NowPlayingScrubber));
        expect(Theme.of(inside).brightness, Brightness.dark);
        expect(inside.kuro.isLight, isFalse);
        final title = tester.widget<Text>(find.text('Pagsamo'));
        expect(
          title.style?.color?.computeLuminance(),
          greaterThan(0.8),
          reason: 'white type',
        );
        expect(tester.takeException(), isNull);
      },
    );

    for (final light in [false, true]) {
      testPage(
        '${light ? 'Linen' : 'Midnight'}: the cover page and the lyrics page read well',
        (tester) async {
          makePlayer(_listings);
          await start(tester, _song());
          await pumpPage(tester, light: light);

          expect(unreadableTexts(tester, minimum: 1.8), isEmpty);
          await openLyrics(tester);
          expect(find.byType(SyncedLyricsView), findsOneWidget);
          expect(unreadableTexts(tester, minimum: 1.8), isEmpty);
          expect(tester.takeException(), isNull);
        },
      );
    }
  });

  group('the new controls', () {
    testPage(
      'play is a bare icon with no button behind it, and it follows the state',
      (tester) async {
        makePlayer(_listings);
        await start(tester, _song());
        await pumpPage(tester);

        final transport = find.byType(TransportControls);
        expect(player.isPlaying, isTrue);
        expect(
          find.descendant(
            of: transport,
            matching: find.byIcon(Icons.pause_rounded),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(of: transport, matching: find.byType(DecoratedBox)),
          findsNothing,
          reason: 'flat: nothing behind the icons',
        );
        expect(
          find.descendant(
            of: transport,
            matching: find.byType(AnimatedContainer),
          ),
          findsNothing,
        );

        await tester.tap(find.bySemanticsLabel('Pause'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        expect(player.isPlaying, isFalse);
        expect(
          find.descendant(
            of: transport,
            matching: find.byIcon(Icons.play_arrow_rounded),
          ),
          findsOneWidget,
        );
      },
    );

    testPage(
      'the top is a grab bar that closes the page, and the menu sits by the title',
      (tester) async {
        makePlayer(_listings);
        await start(tester, _song());
        await pumpPage(tester);

        expect(find.bySemanticsLabel('Close player'), findsOneWidget);
        expect(
          find.byIcon(Icons.keyboard_arrow_down_rounded),
          findsNothing,
          reason: 'no back button, only the grab bar',
        );
        expect(find.bySemanticsLabel('More'), findsOneWidget);
        expect(
          tester.getTopLeft(find.bySemanticsLabel('More')).dy,
          greaterThan(
            tester.getBottomLeft(find.bySemanticsLabel('Close player')).dy,
          ),
        );
      },
    );

    for (final size in [
      const Size(320, 568),
      const Size(360, 640),
      const Size(412, 915),
    ]) {
      testPage(
        'fits a ${size.width.toInt()}x${size.height.toInt()} phone, even with a long title and a timer set',
        (tester) async {
          makePlayer(_listings);
          await start(
            tester,
            _song(
              title: 'A very long song title that goes on and on and on',
              artist: 'An Artist With A Rather Long Name',
            ),
          );
          await pumpPage(tester);
          player.setSleepTimer(const Duration(minutes: 15));
          tester.view.physicalSize = size;
          tester.view.devicePixelRatio = 1;
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 500));

          expect(tester.takeException(), isNull, reason: 'no overflow');
          for (final label in [
            'Lyrics',
            'Shuffle',
            'Repeat',
            'Playback tools',
            'Up next',
          ]) {
            final box = tester.getRect(find.bySemanticsLabel(label));
            expect(box.left, greaterThanOrEqualTo(0), reason: label);
            expect(box.right, lessThanOrEqualTo(size.width), reason: label);
          }
        },
      );
    }

    testPage(
      'the bottom row keeps its keys on one line, with no glass behind them',
      (tester) async {
        makePlayer(_listings);
        await start(tester, _song());
        await pumpPage(tester);

        final ys = [
          for (final label in [
            'Lyrics',
            'Shuffle',
            'Repeat',
            'Playback tools',
            'Up next',
          ])
            tester.getCenter(find.bySemanticsLabel(label)).dy,
        ];
        expect(
          ys.every((y) => (y - ys.first).abs() < 1),
          isTrue,
          reason: 'all on one line: $ys',
        );
        expect(
          find.byType(KuroGlassSurface),
          findsNothing,
          reason: 'no glass containers on the page',
        );
      },
    );

    testPage(
      'the tools key opens speed and the sleep timer, and lights up when one is set',
      (tester) async {
        makePlayer(_listings);
        await start(tester, _song());
        await pumpPage(tester);

        await tester.tap(find.bySemanticsLabel('Playback tools'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        for (final speed in ['0.75×', '1×', '1.25×', '1.5×', '2×']) {
          expect(find.text(speed), findsOneWidget, reason: speed);
        }
        await tester.tap(find.text('1.25×'));
        await tester.pump();
        expect(player.playbackSpeed, 1.25);

        await tester.tap(find.text('Sleep timer'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        expect(find.text('Sleep timer'), findsWidgets);
        await tester.tap(find.text('15m'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        expect(player.sleepTimerRemaining, const Duration(minutes: 15));
      },
    );

    testPage('the tools sheet has an Equalizer row that opens the equalizer', (
      tester,
    ) async {
      makePlayer(_listings);
      await start(tester, _song());
      await pumpPage(tester);

      await tester.tap(find.bySemanticsLabel('Playback tools'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text('Equalizer'), findsOneWidget);
      expect(find.text('Sleep timer'), findsOneWidget);

      await tester.tap(find.text('Equalizer'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.byType(CustomEqualizerSheet), findsOneWidget);
      expect(find.text('Speed'), findsNothing, reason: 'the tools sheet closed');
    });

    testPage('there is no visualizer, only the cover and the lyrics', (
      tester,
    ) async {
      makePlayer(_listings);
      await start(tester, _song());
      await pumpPage(tester);

      expect(find.bySemanticsLabel('Visual'), findsNothing);
      expect(find.bySemanticsLabel('Lyrics'), findsOneWidget);
      await openLyrics(tester);
      expect(find.byType(SyncedLyricsView), findsOneWidget);
      await tester.tap(find.bySemanticsLabel('Lyrics').first);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      expect(
        find.byType(SyncedLyricsView),
        findsNothing,
        reason: 'the same key returns to the cover',
      );
    });

    testPage(
      'the download button sits beside the heart, and the song menu still has Download',
      (tester) async {
        makePlayer(_listings);
        await start(tester, _song());
        await pumpPage(tester);

        final download = tester.getCenter(find.byTooltip('Download'));
        final heart = tester.getCenter(find.byTooltip('Like'));
        expect(download.dy, heart.dy, reason: 'on the same line');
        expect(download.dx, lessThan(heart.dx), reason: 'just left of the heart');
        expect(heart.dx - download.dx, lessThan(60));

        await tester.tap(find.bySemanticsLabel('More'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        expect(find.text('Download'), findsOneWidget);
      },
    );

    testPage('flicking the cover sideways skips, and a slow drag does not', (
      tester,
    ) async {
      final second = _song(title: 'Another', artist: 'Someone', id: 'v2');
      makePlayer(_listings);
      await tester.runAsync(() async {
        await player.playSong(
          _song(),
          newQueue: [_song(), second],
          label: 'Late Night',
        );
        await pumpEventQueue(times: 60);
      });
      await pumpPage(tester);
      expect(player.currentSong!.id, 'v1');

      await tester.drag(
        find.byKey(const ValueKey('album_art_view')),
        const Offset(-30, 0),
      );
      await tester.pump();
      expect(
        player.currentSong!.id,
        'v1',
        reason: 'a short slow drag is not a flick',
      );

      await tester.fling(
        find.byKey(const ValueKey('album_art_view')),
        const Offset(-200, 0),
        1500,
      );
      await tester.runAsync(() => pumpEventQueue(times: 60));
      await tester.pump();
      expect(player.currentSong!.id, 'v2');
    });
  });

  group('the queue face', () {
    testPage('the queue key folds the cover and shows the queue on the page, not in a sheet', (
      tester,
    ) async {
      final second = _song(title: 'Another', artist: 'Someone', id: 'v2');
      makePlayer(_listings);
      await tester.runAsync(() async {
        await player.playSong(_song(), newQueue: [_song(), second], label: 'Late Night');
        await pumpEventQueue(times: 60);
      });
      await pumpPage(tester);

      final cover = find.byKey(const ValueKey('album_art_view'));
      double side() => tester.getBottomRight(cover).dx - tester.getTopLeft(cover).dx;
      final big = side();
      await tester.tap(find.bySemanticsLabel('Up next'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));

      expect(find.byType(QueuePanel), findsOneWidget);
      expect(find.byType(BottomSheet), findsNothing, reason: 'a face of the page, not a sheet');
      expect(find.text('Another'), findsOneWidget);
      expect(side(), closeTo(54, 0.5), reason: 'folded like the lyrics page');
      expect(find.bySemanticsLabel('Autoplay'), findsOneWidget, reason: 'the third key of the capsule on this face');
      expect(find.bySemanticsLabel('Playback tools'), findsNothing);

      await tester.tap(find.bySemanticsLabel('Up next'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.byType(QueuePanel), findsNothing);
      expect(side(), closeTo(big, 0.5));
      expect(find.bySemanticsLabel('Playback tools'), findsOneWidget);
    });

    testPage('a flick up over the cover opens the queue, a slow drag does not', (tester) async {
      makePlayer(_listings);
      await start(tester, _song());
      await pumpPage(tester);
      final cover = find.byKey(const ValueKey('album_art_view'));

      await tester.timedDrag(cover, const Offset(0, -40), const Duration(seconds: 2));
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.byType(QueuePanel), findsNothing, reason: 'too slow');

      await tester.fling(cover, const Offset(0, -200), 1500);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.byType(QueuePanel), findsOneWidget);
    });

    testPage('lyrics and the queue swap in the same folded page', (tester) async {
      makePlayer(_listings);
      await start(tester, _song());
      await pumpPage(tester);

      await openLyrics(tester);
      expect(find.byType(SyncedLyricsView), findsOneWidget);
      await tester.tap(find.bySemanticsLabel('Up next'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.byType(QueuePanel), findsOneWidget);
      expect(find.byType(SyncedLyricsView), findsNothing);

      await tester.tap(find.bySemanticsLabel('Lyrics'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.byType(SyncedLyricsView), findsOneWidget);
      expect(find.byType(QueuePanel), findsNothing);
    });

    testPage('back closes the open face first, and only then the page', (tester) async {
      makePlayer(_listings);
      await start(tester, _song());
      await pumpPage(tester);

      await tester.tap(find.bySemanticsLabel('Up next'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.byType(QueuePanel), findsOneWidget);

      await tester.binding.handlePopRoute();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.byType(QueuePanel), findsNothing, reason: 'the face closed');
      expect(find.byType(PlayerScreen), findsOneWidget, reason: 'the page stayed');
    });

    testPage('the track menu\'s Up next opens the queue face', (tester) async {
      makePlayer(_listings);
      await start(tester, _song());
      await pumpPage(tester);

      await tester.tap(find.bySemanticsLabel('More'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.tap(find.text('Up next').last);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 800));
      expect(find.byType(QueuePanel), findsOneWidget);
    });
  });

  group('the controls on the lyrics page', () {
    Finder controls() => find.ancestor(of: find.byType(TransportControls), matching: find.byType(AnimatedOpacity)).first;
    double opacity(WidgetTester tester) => tester.widget<AnimatedOpacity>(controls()).opacity;

    testPage('fade away after five idle seconds and come back at a touch', (tester) async {
      makePlayer(_listings);
      await start(tester, _song());
      await pumpPage(tester);
      await openLyrics(tester);
      expect(opacity(tester), 1);
      final withControls = tester.getSize(find.byType(SyncedLyricsView)).height;

      await tester.pump(const Duration(seconds: 4));
      expect(opacity(tester), 1, reason: 'not yet');
      await tester.pump(const Duration(seconds: 2));
      await tester.pump(const Duration(milliseconds: 400));
      expect(opacity(tester), 0);
      final blocker = find.ancestor(of: find.byType(TransportControls), matching: find.byType(IgnorePointer)).first;
      expect(tester.widget<IgnorePointer>(blocker).ignoring, isTrue);
      final longer = tester.getSize(find.byType(SyncedLyricsView)).height;
      expect(longer, greaterThan(withControls), reason: 'the words reach the bottom once the controls are gone');

      await tester.tapAt(const Offset(200, 400));
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump(const Duration(milliseconds: 400));
      expect(opacity(tester), 1);
      expect(
        tester.getSize(find.byType(SyncedLyricsView)).height,
        withControls,
        reason: 'the words give the room back to the controls',
      );
    });

    testPage('stay on the cover page, and stay when the lyrics are closed', (tester) async {
      makePlayer(_listings);
      await start(tester, _song());
      await pumpPage(tester);
      await tester.pump(const Duration(seconds: 8));
      expect(opacity(tester), 1, reason: 'only the lyrics face hides them');

      await openLyrics(tester);
      await tester.pump(const Duration(seconds: 2));
      await tester.tap(find.bySemanticsLabel('Lyrics'));
      await tester.pump(const Duration(seconds: 8));
      expect(opacity(tester), 1);
    });

    testPage('scrolling the words forward hides them, and scrolling back shows them', (tester) async {
      makePlayer(_listings);
      await start(tester, _song());
      await pumpPage(tester);
      await openLyrics(tester);

      final lines = find.byType(ListView);
      await tester.drag(lines, const Offset(0, -120));
      await tester.pump(const Duration(milliseconds: 400));
      expect(opacity(tester), 0);
      await tester.drag(lines, const Offset(0, 120));
      await tester.pump(const Duration(milliseconds: 400));
      expect(opacity(tester), 1);
      await tester.pump(const Duration(seconds: 6));
    });
  });

  group('gaps in the lyrics', () {
    testPage('a gap shows three dots that fill as the gap passes', (tester) async {
      final gapped = [
        {
          ..._listings.first,
          'syncedLyrics': '[00:05.00] one\n[00:20.00] \n[00:40.00] two',
          'plainLyrics': 'one\ntwo',
        },
      ];
      makePlayer(gapped);
      await start(tester, _song());
      await pumpPage(tester);
      await openLyrics(tester);

      expect(player.lyrics.map((l) => l.text), ['one', '', 'two']);
      final dots = find.descendant(
        of: find.byType(SyncedLyricsView),
        matching: find.byWidgetPredicate((w) => w is Container && w.decoration is BoxDecoration && (w.decoration as BoxDecoration).shape == BoxShape.circle && w.constraints?.maxWidth == 13),
      );
      expect(dots, findsNWidgets(3));
      expect(tester.takeException(), isNull);
    });
  });

  group('the lyrics page', () {
    testPage(
      'the cover folds up beside the title, and a tap on it brings it back',
      (tester) async {
        makePlayer(_listings);
        await start(tester, _song());
        await pumpPage(tester);

        final cover = find.byKey(const ValueKey('album_art_view'));
        Size shown() {
          final d = tester.getBottomRight(cover) - tester.getTopLeft(cover);
          return Size(d.dx, d.dy);
        }

        final big = shown();
        await openLyrics(tester);

        final lyrics = find.byType(SyncedLyricsView);
        expect(
          find.descendant(of: lyrics, matching: find.byType(AlbumArtHero)),
          findsNothing,
          reason: 'the page header has the song',
        );
        expect(find.text('Pagsamo'), findsOneWidget);
        expect(find.text('Arthur Nery'), findsOneWidget);
        expect(
          shown().width,
          closeTo(54, 0.5),
          reason: 'the small cover of the header',
        );
        expect(find.text('SYNCED'), findsNothing);
        expect(find.text('NOT SYNCED'), findsNothing);
        expect(find.byTooltip('Lyrics options'), findsOneWidget);

        await tester.tap(cover);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 600));
        expect(find.byType(SyncedLyricsView), findsNothing);
        expect(
          shown().width,
          closeTo(big.width, 0.5),
          reason: 'the full cover is back',
        );
      },
    );

    testPage(
      'the lyrics page is flat: a tune key, text for the sizes, no glass',
      (tester) async {
        makePlayer(_listings);
        await start(tester, _song());
        await pumpPage(tester);
        await openLyrics(tester);

        final lyrics = find.byType(SyncedLyricsView);
        expect(
          find.descendant(of: lyrics, matching: find.byType(KuroGlassSurface)),
          findsNothing,
        );
        expect(
          find.descendant(
            of: lyrics,
            matching: find.byIcon(Icons.tune_rounded),
          ),
          findsOneWidget,
        );

        await tester.tap(find.byTooltip('Lyrics options'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        for (final size in ['Small', 'Normal', 'Large']) {
          expect(find.text(size), findsOneWidget, reason: size);
        }
        expect(
          find.byType(GlassButton),
          findsNothing,
          reason: 'sizes are words, not buttons',
        );
        await tester.tap(find.text('Small'));
        await tester.pump();
        expect(player.lyricsSize, 0);
        await tester.tap(find.text('Normal'));
        await tester.pump();
        expect(player.lyricsSize, 1);
      },
    );

    testPage('the lyric lines are set in large type', (tester) async {
      makePlayer(_listings);
      await start(tester, _song());
      await pumpPage(tester);
      await openLyrics(tester);

      final sizes = <double>{
        for (final t in tester.widgetList<AnimatedDefaultTextStyle>(
          find.descendant(
            of: find.byType(SyncedLyricsView),
            matching: find.byType(AnimatedDefaultTextStyle),
          ),
        ))
          t.style.fontSize ?? 0,
      };
      expect(sizes.any((s) => s >= 28), isTrue, reason: 'big type: $sizes');
    });

    testPage(
      'liking from the header keeps the song in the library while the lyrics show',
      (tester) async {
        makePlayer(_listings);
        await start(tester, _song());
        await pumpPage(tester);
        await openLyrics(tester);

        await tester.tap(find.bySemanticsLabel('Like'));
        await tester.pump();
        expect(library.isFavorite('v1'), isTrue);
      },
    );

    testPage(
      'the lyrics menu says whose lyrics these are and sets the text size',
      (tester) async {
        makePlayer(_listings);
        await start(tester, _song());
        await pumpPage(tester);
        await openLyrics(tester);

        await tester.tap(find.byTooltip('Lyrics options'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        expect(
          find.text('Pagsamo · Arthur Nery'),
          findsWidgets,
          reason: 'the menu, and the status line under it',
        );
        expect(find.text('Fix lyrics'), findsOneWidget);
        expect(find.text('Song options'), findsOneWidget);

        expect(player.lyricsSize, 1);
        await tester.tap(find.text('Large'));
        await tester.pump();
        expect(player.lyricsSize, 2);
      },
    );

    test('lines further from the one being sung are blurrier and dimmer, up to a limit', () {
      expect(lyricBlurFor(0), 0);
      expect([for (var d = 0; d <= 5; d++) lyricBlurFor(d)], [0, 1, 1, 1.7, 2.4, 2.4]);
      expect(lyricBlurFor(50), lyricBlurFor(10), reason: 'capped');
      expect([for (var d = 0; d <= 6; d++) lyricOpacityFor(d)], [1, 0.74, 0.6, 0.48, 0.40, 0.34, 0.34]);
      expect(lyricOpacityFor(99), 0.34, reason: 'capped');
    });

    testPage('lyrics without timings are shown plain and say so', (
      tester,
    ) async {
      final plainOnly = [
        for (final l in _listings.take(1)) {...l, 'syncedLyrics': null},
      ];
      makePlayer(plainOnly);
      await start(tester, _song());
      await pumpPage(tester);
      await openLyrics(tester);

      expect(player.lyricsAreSynced, isFalse);
      expect(find.text('NOT SYNCED'), findsNothing);
      expect(find.text('SYNCED'), findsNothing);
    });

    testPage('a song with no lyrics offers to search for them', (tester) async {
      makePlayer(const []);
      await start(
        tester,
        _song(title: 'Unlisted Thing', artist: 'Nobody', id: 'v9'),
      );
      await pumpPage(tester);
      await openLyrics(tester);

      expect(find.text('No lyrics for this version'), findsOneWidget);
      await tester.tap(find.text('Search for lyrics'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.byType(LyricsSheetBody), findsOneWidget);
      expect(find.text('No lyrics for this song yet'), findsOneWidget);
    });
  });

  group('fixing the lyrics', () {
    Future<void> openSheet(WidgetTester tester) async {
      await tester.tap(find.byTooltip('Lyrics options'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.tap(find.text('Fix lyrics'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
    }

    testPage('the timing buttons move the lyrics, and reset puts them back', (
      tester,
    ) async {
      makePlayer(_listings);
      await start(tester, _song());
      await pumpPage(tester);
      await openLyrics(tester);
      await openSheet(tester);

      expect(find.text('0.00 s'), findsOneWidget);
      await tester.tap(find.byTooltip('Show lines earlier'));
      await tester.pump(const Duration(milliseconds: 50));
      await tester.tap(find.byTooltip('Show lines earlier'));
      await tester.pump(const Duration(milliseconds: 50));
      expect(player.lyricsOffset, const Duration(milliseconds: 500));
      expect(find.text('+0.50 s'), findsWidgets);

      await tester.tap(find.byTooltip('Show lines later'));
      await tester.pump(const Duration(milliseconds: 50));
      expect(player.lyricsOffset, const Duration(milliseconds: 250));

      await tester.tap(find.text('Reset'));
      await tester.pump(const Duration(milliseconds: 50));
      expect(player.lyricsOffset, Duration.zero);
      expect(find.text('0.00 s'), findsWidgets);
    });

    testPage('lists the other versions and switches to the one picked', (
      tester,
    ) async {
      makePlayer(_listings);
      await start(tester, _song());
      await pumpPage(tester);
      await openLyrics(tester);
      await openSheet(tester);

      final current = player.lyricsResult.source!;
      // A version whose line differs from the one in use, so the row is unambiguous.
      final other = player.lyricsAlternatives.firstWhere(
        (c) =>
            c.id != current.id &&
            c.hasLyrics &&
            lyricsListingDetail(c) != lyricsListingDetail(current),
      );
      expect(
        find.byIcon(Icons.check_circle_rounded),
        findsOneWidget,
        reason: 'the one in use is marked',
      );

      final row = find
          .text(
            [
              other.artistName,
              if (other.albumName.isNotEmpty) other.albumName,
              lyricsListingDetail(other),
            ].join(' · '),
          )
          .first;
      await tester.ensureVisible(row);
      await tester.pump();
      await tester.tap(row);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));

      expect(player.lyricsResult.source!.id, other.id);
      expect(
        find.byType(LyricsSheetBody),
        findsNothing,
        reason: 'the sheet closes after a choice',
      );
    });

    testPage('searching by hand asks for what was typed', (tester) async {
      makePlayer(_listings);
      await start(tester, _song());
      await pumpPage(tester);
      await openLyrics(tester);
      await openSheet(tester);

      final field = find.descendant(
        of: find.byType(LyricsSheetBody),
        matching: find.byType(TextField),
      );
      expect(
        tester.widget<TextField>(field).controller!.text,
        'Pagsamo Arthur Nery',
      );

      searched.clear();
      await tester.enterText(field, 'higa arthur nery');
      await tester.tap(find.byTooltip('Search lyrics'));
      await tester.pump();
      await tester.runAsync(() => pumpEventQueue(times: 30));
      await tester.pump();

      expect(searched, isNotEmpty);
      expect(searched.join(' ').toLowerCase(), contains('higa'));
    });

    test('the label for the shift is signed', () {
      expect(lyricsOffsetLabel(Duration.zero), '0.00 s');
      expect(lyricsOffsetLabel(const Duration(milliseconds: 250)), '+0.25 s');
      expect(lyricsOffsetLabel(const Duration(milliseconds: -1500)), '-1.50 s');
    });
  });

  group('the menu of the song', () {
    /// A control of the open menu itself, not of the page behind it.
    Finder inMenu(Finder what) =>
        find.descendant(of: find.byType(GlassSheet), matching: what);

    Future<void> openMenu(WidgetTester tester) async {
      await tester.tap(find.bySemanticsLabel('More'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
    }

    testPage('shows the song with its heart, four quick actions and the list below', (
      tester,
    ) async {
      makePlayer(_listings);
      await start(tester, _song());
      await pumpPage(tester);
      await openMenu(tester);

      for (final text in [
        'Download',
        'Playlist',
        'Sleep',
        'Copy link',
        'Go to artist',
        'Lyrics',
        'Up next',
        'Equalizer',
      ]) {
        expect(find.text(text), findsWidgets, reason: text);
      }
      expect(
        find.text('Pagsamo · Arthur Nery'),
        findsWidgets,
        reason: 'the lyrics row says whose they are',
      );
    });

    testPage('Like in the menu likes the song and stays open', (tester) async {
      makePlayer(_listings);
      await start(tester, _song());
      await pumpPage(tester);
      await openMenu(tester);

      await tester.tap(inMenu(find.byTooltip('Like')));
      await tester.pump();
      expect(library.isFavorite('v1'), isTrue);
      expect(inMenu(find.byTooltip('Liked')), findsOneWidget);
    });

    testPage('the sleep timer is set from its own sheet', (tester) async {
      makePlayer(_listings);
      await start(tester, _song());
      await pumpPage(tester);
      await openMenu(tester);

      await tester.tap(find.text('Sleep'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text('Sleep timer'), findsOneWidget);

      await tester.tap(find.text('30m'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(player.sleepTimerRemaining, const Duration(minutes: 30));
      await tester.pump(const Duration(seconds: 4));
    });

    testPage('the equalizer row opens the equalizer, which it did not before', (
      tester,
    ) async {
      makePlayer(_listings);
      await start(tester, _song());
      await pumpPage(tester);
      await openMenu(tester);

      await tester.tap(find.text('Equalizer'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.text('Bass Boost'), findsOneWidget);
    });

    testPage('the lyrics row opens the lyrics sheet', (tester) async {
      makePlayer(_listings);
      await start(tester, _song());
      await pumpPage(tester);
      await openMenu(tester);

      await tester.tap(find.text('Lyrics').last);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.byType(LyricsSheetBody), findsOneWidget);
    });

    testPage(
      'adding to a playlist lists the playlists, and a new one can be made',
      (tester) async {
        makePlayer(_listings);
        await library.createPlaylist('Late Night');
        await start(tester, _song());
        await pumpPage(tester);
        await openMenu(tester);

        await tester.tap(find.text('Playlist'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        expect(find.text('Add to playlist'), findsOneWidget);

        await tester.tap(find.text('Late Night').last);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        expect(library.playlists.single.songs.map((s) => s.id), ['v1']);
        await tester.pump(const Duration(seconds: 4));
      },
    );

    testPage('Copy link puts the link of the song on the clipboard and says so', (
      tester,
    ) async {
      String? copied;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, (call) async {
            if (call.method == 'Clipboard.setData') {
              copied = (call.arguments as Map)['text'] as String?;
            }
            return null;
          });
      addTearDown(
        () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(SystemChannels.platform, null),
      );
      makePlayer(_listings);
      await start(tester, _song());
      await pumpPage(tester);
      await openMenu(tester);

      await tester.tap(find.text('Copy link'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(copied, 'https://music.youtube.com/watch?v=v1');
      expect(find.text('Link copied'), findsOneWidget);
      await tester.pump(const Duration(seconds: 4));
    });

    for (final light in [false, true]) {
      testPage('${light ? 'Linen' : 'Midnight'}: the menu is readable, with the heart beside the title', (
        tester,
      ) async {
        makePlayer(_listings);
        await start(tester, _song());
        await pumpPage(tester, light: light);
        await openMenu(tester);

        final heart = tester.getCenter(inMenu(find.byTooltip('Like')));
        final title = tester.getTopLeft(inMenu(find.text('Pagsamo')));
        expect(heart.dx, greaterThan(title.dx), reason: 'the heart is at the right');
        expect(heart.dy, lessThan(tester.getTopLeft(find.text('Download')).dy));
        expect(tester.takeException(), isNull);
      });
    }
  });

  group('extras on the cover face', () {
    testPage('the line being sung shows over the scrubber and opens the lyrics', (
      tester,
    ) async {
      makePlayer(_listings);
      await start(tester, _song());
      await pumpPage(tester);
      expect(player.lyricsAreSynced, isTrue);
      final line = find.byType(NowLyricLine);
      expect(line, findsOneWidget);
      expect(
        tester.widget<NowLyricLine>(line).text,
        player.lyrics[player.activeLyricIndex].text,
      );
      // Over the scrubber.
      expect(
        tester.getBottomLeft(line).dy,
        lessThanOrEqualTo(tester.getTopLeft(find.byType(NowPlayingScrubber)).dy),
      );
      await tester.tap(line);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.byType(SyncedLyricsView), findsOneWidget);
    });

    testPage('the next song shows under the controls; a tap plays it', (
      tester,
    ) async {
      final second = _song(title: 'Another', artist: 'Someone', id: 'v2');
      makePlayer(_listings);
      await tester.runAsync(() async {
        await player.playSong(_song(), newQueue: [_song(), second], label: 'Late Night');
        await pumpEventQueue(times: 60);
      });
      await pumpPage(tester);
      final peek = find.byType(UpNextPeek);
      expect(peek, findsOneWidget);
      expect(find.bySemanticsLabel('Next: Another by Someone. Play it now'), findsOneWidget);
      expect(
        tester.getTopLeft(peek).dy,
        greaterThan(tester.getTopLeft(find.bySemanticsLabel('Up next')).dy),
        reason: 'under the controls',
      );
      await tester.tap(peek);
      await tester.runAsync(() => pumpEventQueue(times: 60));
      await tester.pump(const Duration(milliseconds: 400));
      expect(player.currentSong!.id, 'v2');
      expect(find.byType(UpNextPeek), findsNothing, reason: 'nothing after the last song');
    });

    testPage('the cover takes double taps; folded, it does not', (tester) async {
      makePlayer(_listings);
      await start(tester, _song());
      await pumpPage(tester);
      expect(find.byType(CoverSeekLayer), findsOneWidget);
      await openLyrics(tester);
      expect(find.byType(CoverSeekLayer), findsNothing);
    });

    testPage('the song menu has Song info', (tester) async {
      makePlayer(_listings);
      await start(tester, _song());
      await pumpPage(tester);
      await tester.tap(find.bySemanticsLabel('More'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text('Song info'), findsOneWidget);
      expect(find.text('Album, year and your plays'), findsOneWidget);
    });
  });
}
