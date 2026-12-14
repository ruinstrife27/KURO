// Things that keep the app smooth while data loads: reading big responses off
// the UI thread, pictures decoded at the size shown, and song rows that do not
// rebuild on every playback tick.

import 'dart:convert';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:kuro_music/models/song_model.dart';
import 'package:kuro_music/providers/library_provider.dart';
import 'package:kuro_music/providers/player_provider.dart';
import 'package:kuro_music/services/frame_jank_logger.dart';
import 'package:kuro_music/services/off_thread.dart';
import 'package:kuro_music/services/storage_service.dart';
import 'package:kuro_music/theme/app_theme.dart';
import 'package:kuro_music/ui/widgets/album_art_hero.dart';
import 'package:kuro_music/ui/widgets/kuro_image.dart';
import 'package:kuro_music/ui/widgets/song_tile.dart';

SongModel _song(String id) =>
    SongModel(id: id, title: 'Song $id', artist: 'Artist', thumbnailUrl: '', duration: const Duration(minutes: 3));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('off the UI thread', () {
    tearDown(() => OffThread.enabled = false);

    Map<String, Object?> bigPage() => {
          'rows': [
            for (var i = 0; i < 1500; i++) {'id': 'row$i', 'title': 'Title number $i', 'n': i, 'tags': ['a', 'b', null]},
          ],
        };

    test('a big response is read on another isolate and comes back the same', () async {
      OffThread.enabled = true;
      final page = bigPage();
      final bytes = Uint8List.fromList(utf8.encode(jsonEncode(page)));
      expect(bytes.length, greaterThan(OffThread.minBytes));

      final decoded = await OffThread.decodeJson(bytes);
      expect(decoded, page);

      final fromText = await OffThread.decodeJsonString(jsonEncode(page));
      expect(fromText, page);
    });

    test('a small response is read in place', () async {
      OffThread.enabled = true;
      expect(await OffThread.decodeJson(Uint8List.fromList(utf8.encode('{"a":[1,2]}'))), {'a': [1, 2]});
      expect(await OffThread.decodeJsonString('[1]'), [1]);
    });

    test('when switched off it still reads big responses', () async {
      OffThread.enabled = false;
      final page = bigPage();
      expect(await OffThread.decodeJson(Uint8List.fromList(utf8.encode(jsonEncode(page)))), page);
    });

    test('invalid JSON still fails the same way', () async {
      OffThread.enabled = true;
      final junk = Uint8List.fromList(utf8.encode('{"a": ${'x' * (OffThread.minBytes + 10)}'));
      await expectLater(OffThread.decodeJson(junk), throwsA(isA<FormatException>()));
    });
  });

  group('KuroImage', () {
    setUp(() {
      // CachedNetworkImage looks for its cache folder.
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/path_provider'),
        (call) async => '.',
      );
    });

    test('decodes at the shown size times the pixel ratio, in steps, within limits', () {
      expect(KuroImage.cachePixels(52, 3), 192, reason: '156 rounds up to a step of 64');
      expect(KuroImage.cachePixels(52, 2), 128);
      expect(KuroImage.cachePixels(4, 1), 64, reason: 'never tiny');
      expect(KuroImage.cachePixels(2000, 3), 1536, reason: 'never huge');
      // Two sizes in the same step share one decode.
      expect(KuroImage.cachePixels(100, 2), KuroImage.cachePixels(98, 2));
    });

    test('an unbounded size decodes at the largest step instead of throwing', () {
      expect(KuroImage.cachePixels(double.infinity, 3), 1536);
      expect(KuroImage.cachePixels(double.nan, 3), 1536);
    });

    testWidgets('a cover drawn at double.infinity (the player artwork) builds without error', (tester) async {
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.darkTheme,
        home: const Scaffold(
          body: Center(
            child: SizedBox(
              width: 300,
              child: AspectRatio(
                aspectRatio: 1,
                child: AlbumArtHero(imageUrl: 'https://example.invalid/a.jpg', size: double.infinity, borderRadius: 24),
              ),
            ),
          ),
        ),
      ));
      expect(tester.takeException(), isNull);
      expect(tester.getSize(find.byType(AlbumArtHero)), const Size(300, 300));
    });

    testWidgets('no address shows the fallback or a flat block, never a request', (tester) async {
      await tester.pumpWidget(MaterialApp(theme: AppTheme.darkTheme, home: const Scaffold(body: KuroImage('', width: 50, height: 50))));
      expect(find.byType(CachedNetworkImage), findsNothing);
      expect(find.byIcon(Icons.music_note_rounded), findsOneWidget);

      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.darkTheme,
        home: const Scaffold(body: KuroImage(null, width: 50, height: 50, fallback: Text('mine'))),
      ));
      expect(find.text('mine'), findsOneWidget);
    });

    testWidgets('a picture is asked for at the size it is shown', (tester) async {
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.darkTheme,
        home: const Scaffold(body: Center(child: KuroImage('https://example.com/a.jpg', width: 52, height: 52))),
      ));
      final image = tester.widget<CachedNetworkImage>(find.byType(CachedNetworkImage));
      expect(image.memCacheWidth, 192);
      expect(image.fadeInDuration, isNot(Duration.zero));
    });

    testWidgets('without a set width it uses the width it is given', (tester) async {
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.darkTheme,
        home: const Scaffold(
          body: Center(child: SizedBox(width: 100, height: 100, child: KuroImage('https://example.com/a.jpg'))),
        ),
      ));
      expect(tester.widget<CachedNetworkImage>(find.byType(CachedNetworkImage)).memCacheWidth, 256);
    });
  });

  group('song rows', () {
    testWidgets('do not rebuild on every playback tick, but do when the playing song changes', (tester) async {
      SharedPreferences.setMockInitialValues({});
      StorageService().resetForTesting();
      final library = LibraryProvider();
      final player = PlayerProvider(
        hooks: PlayerTestHooks(
          loadAudio: (song, isStale, progress) async => true,
          loadStallTimeout: const Duration(hours: 1),
          recommendNext: (current, queue) async => null,
        ),
      );
      addTearDown(library.dispose);

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<LibraryProvider>.value(value: library),
            ChangeNotifierProvider<PlayerProvider>.value(value: player),
          ],
          child: MaterialApp(
            theme: AppTheme.darkTheme,
            home: Scaffold(
              body: ListView(children: [for (var i = 0; i < 6; i++) SongTile(song: _song('s$i'))]),
            ),
          ),
        ),
      );
      await tester.pump();

      var rebuilds = 0;
      final previous = debugOnRebuildDirtyWidget;
      debugOnRebuildDirtyWidget = (element, builtOnce) {
        if (element.widget is SongTile) rebuilds++;
      };
      addTearDown(() => debugOnRebuildDirtyWidget = previous);

      for (var i = 0; i < 10; i++) {
        // ignore: invalid_use_of_protected_member, invalid_use_of_visible_for_testing_member
        player.notifyListeners();
        await tester.pump();
      }
      expect(rebuilds, 0, reason: 'ten playback ticks, no tile rebuilt');

      player.playSong(_song('s2'), newQueue: [_song('s2'), _song('s3')]);
      await tester.pump();
      expect(rebuilds, greaterThan(0), reason: 'the tile of the song that started now shows it');
      expect(rebuilds, lessThanOrEqualTo(3), reason: 'only the tiles whose answer changed');

      // The audio engine's position timer lives until the player is disposed.
      await tester.pumpWidget(const SizedBox());
      player.dispose();
    });
  });

  group('slow frame summary', () {
    const fast = Duration(milliseconds: 8);
    const slowFrame = Duration(milliseconds: 40);

    test('says nothing while frames are fast', () {
      final w = JankWindow();
      for (var i = 0; i < 1000; i++) {
        expect(w.add(build: fast, raster: fast, screen: 'Home'), isNull);
      }
    });

    test('reports once the window is full, naming the screen and the worst frame', () {
      final w = JankWindow(report: const Duration(seconds: 1));
      String? summary;
      for (var i = 0; i < 200 && summary == null; i++) {
        summary = w.add(
          build: i == 10 ? slowFrame : fast,
          raster: i == 20 ? const Duration(milliseconds: 55) : fast,
          screen: 'Library',
        );
      }
      expect(summary, isNotNull);
      expect(summary, contains('Library'));
      expect(summary, contains('2 of'));
      expect(summary, contains('worst 55 ms'));
    });

    test('starts again after a report', () {
      final w = JankWindow(report: const Duration(milliseconds: 100));
      String? first;
      for (var i = 0; i < 50 && first == null; i++) {
        first = w.add(build: slowFrame, raster: fast, screen: 'A');
      }
      expect(first, isNotNull);
      String? second;
      for (var i = 0; i < 50 && second == null; i++) {
        second = w.add(build: fast, raster: fast, screen: 'B');
      }
      expect(second, isNull, reason: 'the slow frames were already reported');
    });
  });
}
