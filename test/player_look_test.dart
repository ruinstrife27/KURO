// The look of the player page: the colour field made from a cover, where the
// cover and title sit as the page folds for the lyrics, the scrubber and
// transport sizes, the bottom row, and the backdrop for each look.

import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kuro_music/providers/player_provider.dart';
import 'package:kuro_music/services/storage_service.dart';
import 'package:kuro_music/theme/app_theme.dart';
import 'package:kuro_music/theme/artwork_mesh.dart';
import 'package:kuro_music/ui/player/now_playing_parts.dart';
import 'package:kuro_music/ui/player/player_action_row.dart';
import 'package:kuro_music/ui/player/player_backdrop.dart';
import 'package:kuro_music/ui/player/player_deck_geometry.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// A cover of [w] by [h] pixels, filled by [paint].
Uint8List cover(int w, int h, List<int> Function(int x, int y) paint) {
  final out = Uint8List(w * h * 4);
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      final c = paint(x, y);
      final i = (y * w + x) * 4;
      out[i] = c[0];
      out[i + 1] = c[1];
      out[i + 2] = c[2];
      out[i + 3] = 255;
    }
  }
  return out;
}

List<int> pixel(Uint8List texture, int x, int y) {
  final i = (y * ArtworkMesh.texture + x) * 4;
  return [texture[i], texture[i + 1], texture[i + 2], texture[i + 3]];
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('the colour field made from a cover', () {
    test('is a small opaque texture', () {
      final texture = ArtworkMesh.build(
        cover(40, 40, (x, y) => [200, 40, 40]),
        40,
        40,
        7,
      );
      expect(texture.length, ArtworkMesh.texture * ArtworkMesh.texture * 4);
      for (var i = 3; i < texture.length; i += 4) {
        expect(texture[i], 255);
      }
    });

    test('a plain red cover gives a red field', () {
      final texture = ArtworkMesh.build(
        cover(40, 40, (x, y) => [200, 40, 40]),
        40,
        40,
        7,
      );
      final mid = pixel(texture, 16, 16);
      expect(mid[0], greaterThan(mid[1] + 60));
      expect(mid[0], greaterThan(mid[2] + 60));
    });

    test('is turned upside down: the cover\'s bottom edge is at the top', () {
      // Blue on the top half of the cover, green on the bottom half.
      final texture = ArtworkMesh.build(
        cover(60, 60, (x, y) => y < 30 ? [20, 20, 220] : [20, 220, 20]),
        60,
        60,
        0,
      );
      final top = pixel(texture, 16, 0);
      final bottom = pixel(texture, 16, ArtworkMesh.texture - 1);
      expect(top[1], greaterThan(top[2]), reason: 'green first');
      expect(bottom[2], greaterThan(bottom[1]), reason: 'blue last');
    });

    test('a black cover is lifted so the field is never a hole', () {
      final texture = ArtworkMesh.build(
        cover(40, 40, (x, y) => [0, 0, 0]),
        40,
        40,
        3,
      );
      final mid = pixel(texture, 16, 16);
      expect(mid[0] + mid[1] + mid[2], greaterThan(0));
    });

    test('colours are made a little more vivid', () {
      final texture = ArtworkMesh.build(
        cover(40, 40, (x, y) => [150, 100, 100]),
        40,
        40,
        1,
      );
      final mid = pixel(texture, 16, 16);
      final before = HSLColor.fromColor(
        const Color.fromARGB(255, 150, 100, 100),
      ).saturation;
      final after = HSLColor.fromColor(
        Color.fromARGB(255, mid[0], mid[1], mid[2]),
      ).saturation;
      expect(after, greaterThan(before));
    });

    test(
      'the same song always gives the same field; other songs seldom do',
      () {
        final plan = cover(60, 60, (x, y) => [x * 4, y * 4, 128]);
        final a = ArtworkMesh.build(
          plan,
          60,
          60,
          ArtworkMesh.seedFor('song-a'),
        );
        final b = ArtworkMesh.build(
          plan,
          60,
          60,
          ArtworkMesh.seedFor('song-a'),
        );
        final c = ArtworkMesh.build(
          plan,
          60,
          60,
          ArtworkMesh.seedFor('song-b'),
        );
        expect(a, b);
        expect(a, isNot(c));
        expect(ArtworkMesh.seedFor('song-a'), ArtworkMesh.seedFor('song-a'));
      },
    );
  });

  group('where the cover and the title sit', () {
    const deck = Size(390, 520);

    test(
      'on the cover page the cover is as wide as the room, a square, centred',
      () {
        final frame = PlayerDeckGeometry.frame(deck, 0);
        expect(frame.cover.width, frame.cover.height);
        expect(frame.cover.width, deck.width - 2 * PlayerDeckGeometry.gutter);
        expect(frame.cover.center.dx, closeTo(deck.width / 2, 0.01));
        expect(
          frame.titleRow.top,
          closeTo(frame.cover.bottom + PlayerDeckGeometry.coverGap, 0.01),
        );
        expect(frame.textInset, 0);
        expect(frame.textScale, 1);
      },
    );

    test(
      'folded, the cover is the small one at the top left and the title sits beside it',
      () {
        final frame = PlayerDeckGeometry.frame(deck, 1);
        expect(frame.cover.size, const Size(54, 54));
        expect(frame.cover.left, PlayerDeckGeometry.gutter);
        expect(frame.textInset, 54 + PlayerDeckGeometry.thumbGap);
        expect(frame.textScale, closeTo(0.8, 0.001));
        expect(
          frame.titleRow.center.dy,
          closeTo(frame.cover.center.dy, 0.01),
          reason: 'centred on the small cover',
        );
        expect(frame.panelTop, greaterThan(frame.cover.bottom));
      },
    );

    test('in between, every part is in between', () {
      final from = PlayerDeckGeometry.frame(deck, 0);
      final to = PlayerDeckGeometry.frame(deck, 1);
      final half = PlayerDeckGeometry.frame(deck, 0.5);
      expect(
        half.cover.width,
        closeTo((from.cover.width + to.cover.width) / 2, 0.01),
      );
      expect(
        half.cover.top,
        closeTo((from.cover.top + to.cover.top) / 2, 0.01),
      );
      expect(half.textScale, closeTo(0.9, 0.001));
    });

    test(
      'a short deck shrinks the cover to fit, but never below the folded size',
      () {
        expect(
          PlayerDeckGeometry.coverSide(const Size(390, 300)),
          lessThan(PlayerDeckGeometry.roomFor(390)),
        );
        expect(PlayerDeckGeometry.coverSide(const Size(390, 20)), 54);
      },
    );

    test('on a wide screen the content stops at its widest', () {
      final frame = PlayerDeckGeometry.frame(const Size(1200, 900), 0);
      expect(
        frame.cover.width,
        lessThanOrEqualTo(PlayerDeckGeometry.contentMax),
      );
      expect(frame.titleRow.width, PlayerDeckGeometry.contentMax);
    });

    test('progress outside 0..1 is held', () {
      expect(
        PlayerDeckGeometry.frame(deck, -1).cover,
        PlayerDeckGeometry.frame(deck, 0).cover,
      );
      expect(
        PlayerDeckGeometry.frame(deck, 2).cover,
        PlayerDeckGeometry.frame(deck, 1).cover,
      );
    });
  });

  group('the scrubber', () {
    Future<void> pumpScrubber(
      WidgetTester tester, {
      required ValueChanged<Duration> onSeek,
      Duration position = const Duration(seconds: 30),
    }) {
      return tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.darkTheme,
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: 300,
                child: NowPlayingScrubber(
                  position: position,
                  duration: const Duration(seconds: 120),
                  onSeek: onSeek,
                ),
              ),
            ),
          ),
        ),
      );
    }

    testWidgets('is a bar with no knob and no time bubble, 40 dp to touch', (
      tester,
    ) async {
      await pumpScrubber(tester, onSeek: (_) {});
      final bar = find.descendant(
        of: find.byType(NowPlayingScrubber),
        matching: find.byType(CustomPaint),
      );
      expect(tester.getSize(bar.first).height, NowPlayingScrubber.touchHeight);
      expect(find.text('0:30'), findsOneWidget);
      expect(find.text('-1:30'), findsOneWidget);
    });

    testWidgets('a tap seeks at once', (tester) async {
      Duration? sought;
      await pumpScrubber(tester, onSeek: (t) => sought = t);
      final box = tester.getRect(find.byType(NowPlayingScrubber));
      await tester.tapAt(Offset(box.left + box.width * 0.5, box.top + 20));
      expect(sought, const Duration(seconds: 60));
    });

    testWidgets(
      'a drag only seeks when the finger lifts, and shows the time it would jump to',
      (tester) async {
        final sought = <Duration>[];
        await pumpScrubber(tester, onSeek: sought.add);
        final box = tester.getRect(find.byType(NowPlayingScrubber));
        final gesture = await tester.startGesture(
          Offset(box.left + 10, box.top + 20),
        );
        await gesture.moveBy(const Offset(100, 0));
        await tester.pump();
        await gesture.moveBy(const Offset(100, 0));
        await tester.pump();
        expect(
          sought,
          isEmpty,
          reason: 'nothing is sought while the finger is down',
        );
        expect(find.text('0:30'), findsNothing);
        await gesture.up();
        await tester.pump();
        expect(sought, hasLength(1));
        expect(sought.single.inSeconds, greaterThan(60));
      },
    );

    testWidgets('the bar is thicker under a finger than at rest', (
      tester,
    ) async {
      await pumpScrubber(tester, onSeek: (_) {});
      expect(
        NowPlayingScrubber.dragThickness,
        greaterThan(NowPlayingScrubber.restThickness),
      );
      expect(NowPlayingScrubber.restThickness, 7);
      expect(NowPlayingScrubber.dragThickness, 12);
    });
  });

  group('the transport', () {
    late PlayerProvider player;

    setUp(() {
      SharedPreferences.setMockInitialValues({'kuro_smart_radio': false});
      StorageService().resetForTesting();
      player = PlayerProvider(
        hooks: PlayerTestHooks(
          loadAudio: (s, i, p) async => true,
          loadStallTimeout: const Duration(hours: 1),
        ),
      );
    });

    tearDown(() => player.dispose());

    testWidgets(
      'play is 74 dp in a 92 dp key and the skips are 53 dp in 64 dp keys',
      (tester) async {
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.darkTheme,
            home: Scaffold(body: TransportControls(player: player)),
          ),
        );
        final transport = find.byType(TransportControls);
        final sizes = {
          for (final icon in tester.widgetList<Icon>(
            find.descendant(of: transport, matching: find.byType(Icon)),
          ))
            icon.icon: icon.size,
        };
        expect(sizes[Icons.play_arrow_rounded], 74);
        expect(sizes[Icons.skip_previous_rounded], 53);
        expect(sizes[Icons.skip_next_rounded], 53);
        expect(tester.getSize(find.bySemanticsLabel('Play').first).width, 92);
        expect(tester.getSize(find.bySemanticsLabel('Next').first).width, 64);
      },
    );
  });

  group('the bottom row', () {
    late PlayerProvider player;

    setUp(() {
      SharedPreferences.setMockInitialValues({'kuro_smart_radio': false});
      StorageService().resetForTesting();
      player = PlayerProvider(
        hooks: PlayerTestHooks(
          loadAudio: (s, i, p) async => true,
          loadStallTimeout: const Duration(hours: 1),
        ),
      );
    });

    tearDown(() => player.dispose());

    Future<void> pumpRow(
      WidgetTester tester, {
      bool lyrics = false,
      bool queue = false,
      VoidCallback? onLyrics,
      VoidCallback? onQueue,
    }) {
      return tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.darkTheme,
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: 260,
                child: PlayerActionRow(
                  player: player,
                  lyricsOn: lyrics,
                  queueOn: queue,
                  onLyrics: onLyrics ?? () {},
                  onQueue: onQueue ?? () {},
                ),
              ),
            ),
          ),
        ),
      );
    }

    testWidgets(
      'has lyrics at the left, the queue at the right, and a capsule of three keys between',
      (tester) async {
        await pumpRow(tester);
        final lyrics = tester.getCenter(find.bySemanticsLabel('Lyrics'));
        final shuffle = tester.getCenter(find.bySemanticsLabel('Shuffle'));
        final repeat = tester.getCenter(find.bySemanticsLabel('Repeat'));
        final tools = tester.getCenter(find.bySemanticsLabel('Playback tools'));
        final queue = tester.getCenter(find.bySemanticsLabel('Up next'));
        expect(lyrics.dx, lessThan(shuffle.dx));
        expect(shuffle.dx, lessThan(repeat.dx));
        expect(repeat.dx, lessThan(tools.dx));
        expect(tools.dx, lessThan(queue.dx));
        expect(
          tester.getSize(find.byType(ActionCapsule)).height,
          ActionCapsule.height,
        );
        expect(
          tester.takeException(),
          isNull,
          reason: 'fits 260 dp, the narrowest content of a 320 dp phone',
        );
      },
    );

    testWidgets('shuffle and repeat answer the touch', (tester) async {
      await pumpRow(tester);
      final shuffle = player.isShuffle;
      await tester.tap(find.bySemanticsLabel('Shuffle'));
      await tester.pump();
      expect(player.isShuffle, !shuffle);
      final repeat = player.repeatMode;
      await tester.tap(find.bySemanticsLabel('Repeat'));
      await tester.pump();
      expect(player.repeatMode, isNot(repeat));
    });

    testWidgets(
      'the lyrics and queue keys call back, and the open one is lit',
      (tester) async {
        var lyricsTaps = 0;
        var queueTaps = 0;
        await pumpRow(
          tester,
          onLyrics: () => lyricsTaps++,
          onQueue: () => queueTaps++,
        );
        await tester.tap(find.bySemanticsLabel('Lyrics'));
        await tester.tap(find.bySemanticsLabel('Up next'));
        expect((lyricsTaps, queueTaps), (1, 1));
        expect(find.byIcon(Icons.lyrics_outlined), findsOneWidget);

        await pumpRow(tester, lyrics: true);
        await tester.pump(const Duration(milliseconds: 300));
        expect(
          find.byIcon(Icons.lyrics_rounded),
          findsOneWidget,
          reason: 'lit while the lyrics are open',
        );
      },
    );

    testWidgets(
      'the tools key opens speed and the sleep timer and lights up for a speed',
      (tester) async {
        await pumpRow(tester);
        Color tools() => tester
            .widget<Icon>(
              find.descendant(
                of: find.bySemanticsLabel('Playback tools'),
                matching: find.byType(Icon),
              ),
            )
            .color!;
        final rest = tools();
        unawaited(player.setPlaybackSpeed(1.5));
        await pumpRow(tester);
        await tester.pump(const Duration(milliseconds: 300));
        expect(tools(), isNot(rest), reason: 'lit when the speed is not 1×');
      },
    );
  });

  group('the backdrop', () {
    Future<void> pumpBackdrop(WidgetTester tester, String look) {
      return tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: Scaffold(
            body: PlayerBackdrop(
              look: look,
              url: '',
              seam: ValueNotifier<double>(200),
              gradient: const [Color(0xFF223344), Color(0xFF0A0A10)],
            ),
          ),
        ),
      );
    }

    test('an unknown look falls back to the mesh', () {
      expect(PlayerLook.normalise(null), PlayerLook.mesh);
      expect(PlayerLook.normalise('nonsense'), PlayerLook.mesh);
      expect(PlayerLook.normalise(PlayerLook.gradient), PlayerLook.gradient);
    });

    for (final look in PlayerLook.all) {
      testWidgets('the $look look paints a dark page, even in the Linen look', (
        tester,
      ) async {
        await pumpBackdrop(tester, look);
        await tester.pump(const Duration(milliseconds: 700));
        expect(tester.takeException(), isNull);
        final filled = tester
            .widgetList<ColoredBox>(find.byType(ColoredBox))
            .where((c) => c.color == ArtworkMesh.fallback);
        if (look != PlayerLook.gradient) {
          expect(filled, isNotEmpty, reason: 'a dark base under the colours');
        }
      });
    }

    testWidgets(
      'a texture that is already known is painted at once, without waiting',
      (tester) async {
        ArtworkMeshService.reset();
        final bytes = ArtworkMesh.build(
          cover(30, 30, (x, y) => [180, 60, 60]),
          30,
          30,
          2,
        );
        late ui.Image image;
        await tester.runAsync(() async {
          final done = Completer<ui.Image>();
          ui.decodeImageFromPixels(
            bytes,
            ArtworkMesh.texture,
            ArtworkMesh.texture,
            ui.PixelFormat.rgba8888,
            done.complete,
          );
          image = await done.future;
        });
        ArtworkMeshService.remember(
          'https://example.invalid/a.jpg',
          MeshTexture(image),
        );
        expect(
          ArtworkMeshService.peek('https://example.invalid/a.jpg'),
          isNotNull,
        );
        expect(
          ArtworkMeshService.peek('https://example.invalid/b.jpg'),
          isNull,
        );
        ArtworkMeshService.reset();
        expect(
          ArtworkMeshService.peek('https://example.invalid/a.jpg'),
          isNull,
        );
      },
    );
  });
}
