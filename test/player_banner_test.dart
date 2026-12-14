// The Cover look of the player page: the cover is a full-width banner from the
// top edge of the page that fades into the colours below, with a larger,
// left-aligned title under it. The other looks keep the square cover.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kuro_music/models/song_model.dart';
import 'package:kuro_music/providers/library_provider.dart';
import 'package:kuro_music/providers/player_provider.dart';
import 'package:kuro_music/providers/settings_provider.dart';
import 'package:kuro_music/services/lyrics_service.dart';
import 'package:kuro_music/services/storage_service.dart';
import 'package:kuro_music/theme/app_theme.dart';
import 'package:kuro_music/ui/player/player_backdrop.dart';
import 'package:kuro_music/ui/player/player_deck_geometry.dart';
import 'package:kuro_music/ui/screens/player_screen.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

final _song = SongModel(
  id: 'v1',
  title: 'Choosin Texas',
  artist: 'Ella Langley',
  thumbnailUrl: '',
  duration: const Duration(seconds: 229),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('PlayerDeckGeometry for the banner', () {
    const page = Size(400, 860);
    const deck = Rect.fromLTWH(0, 70, 400, 480);

    test('the banner is square, as wide as the page, from its top edge', () {
      final cover = PlayerDeckGeometry.bannerCover(deck, page, 0);
      expect(cover, const Rect.fromLTWH(0, 0, 400, 400));
    });

    test('folded, it is the small cover of the header', () {
      final cover = PlayerDeckGeometry.bannerCover(deck, page, 1);
      final header = PlayerDeckGeometry.frame(
        deck.size,
        1,
      ).cover.shift(deck.topLeft);
      expect(cover, header);
      expect(cover.width, PlayerDeckGeometry.thumb);
    });

    test('halfway it is between the two', () {
      final half = PlayerDeckGeometry.bannerCover(deck, page, 0.5);
      expect(half.width, lessThan(400));
      expect(half.width, greaterThan(PlayerDeckGeometry.thumb));
    });

    test('on a short page it is only as tall as the room above the title', () {
      const shortDeck = Rect.fromLTWH(0, 70, 400, 220);
      final cover = PlayerDeckGeometry.bannerCover(
        shortDeck,
        const Size(400, 600),
        0,
      );
      final titleTop =
          70 +
          220 -
          PlayerDeckGeometry.bottomPad -
          PlayerDeckGeometry.bannerRowHeight;
      expect(cover.height, closeTo(titleTop - 8, 0.01));
      expect(cover.width, cover.height, reason: 'still square');
      expect(cover.top, 0);
    });

    test('the title row is large, at the bottom of the deck', () {
      final frame = PlayerDeckGeometry.frame(deck.size, 0, banner: true);
      expect(frame.titleRow.height, PlayerDeckGeometry.bannerRowHeight);
      expect(frame.titleRow.bottom, deck.height - PlayerDeckGeometry.bottomPad);
      expect(frame.textScale, PlayerDeckGeometry.bannerTextScale);
      expect(frame.textInset, 0);
    });

    test('folded, the title row is the same as on the square look', () {
      final banner = PlayerDeckGeometry.frame(deck.size, 1, banner: true);
      final square = PlayerDeckGeometry.frame(deck.size, 1);
      expect(banner.titleRow, square.titleRow);
      expect(banner.textScale, closeTo(square.textScale, 1e-9));
      expect(banner.textInset, square.textInset);
    });
  });

  group('the page', () {
    late LibraryProvider library;
    late PlayerProvider player;
    late SettingsProvider settings;

    Future<void> open(WidgetTester tester, String? look) async {
      SharedPreferences.setMockInitialValues({
        'kuro_smart_radio': false,
        'kuro_player_look': ?look,
        'kuro_player_look_banner': true,
      });
      StorageService().resetForTesting();
      library = LibraryProvider();
      player = PlayerProvider(
        lyricsService: LyricsService.withClient(
          MockClient((_) async => http.Response('', 404)),
        ),
        hooks: PlayerTestHooks(
          loadAudio: (song, isStale, progress) async => true,
          loadStallTimeout: const Duration(hours: 1),
        ),
      );
      settings = (await tester.runAsync(() async {
        final s = SettingsProvider();
        await s.whenReady;
        return s;
      }))!;
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      await tester.runAsync(() async {
        await player.playSong(_song, newQueue: [_song], label: 'Quick picks');
        await pumpEventQueue(times: 40);
      });
      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<SettingsProvider>.value(value: settings),
            ChangeNotifierProvider<LibraryProvider>.value(value: library),
            ChangeNotifierProvider<PlayerProvider>.value(value: player),
          ],
          child: MaterialApp(
            theme: AppTheme.darkTheme,
            home: const PlayerScreen(),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
    }

    Future<void> close(WidgetTester tester) async {
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 5));
      player.setSleepTimer(null);
      player.dispose();
      settings.dispose();
      library.dispose();
      await tester.pump(const Duration(seconds: 1));
    }

    Rect cover(WidgetTester tester) =>
        tester.getRect(find.byKey(const ValueKey('album_art_view')));

    testWidgets('the cover is the default look', (tester) async {
      await open(tester, null);
      expect(settings.playerLook, PlayerLook.cover);
      expect(find.byKey(const ValueKey('cover_banner')), findsOneWidget);
      await close(tester);
    });

    testWidgets('the cover is a full-width banner from the top edge', (
      tester,
    ) async {
      await open(tester, PlayerLook.cover);
      final rect = cover(tester);
      expect(rect.left, 0);
      expect(rect.top, 0);
      expect(rect.width, 360, reason: 'the page is 360 dp wide');
      expect(rect.height, 360);
      await close(tester);
    });

    testWidgets('it fades out at the bottom into the colours of the page', (
      tester,
    ) async {
      await open(tester, PlayerLook.cover);
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('cover_banner')),
          matching: find.byType(ShaderMask),
        ),
        findsOneWidget,
      );
      await close(tester);
    });

    testWidgets('the title is large and left-aligned under the banner', (
      tester,
    ) async {
      await open(tester, PlayerLook.cover);
      final title = find.text('Choosin Texas');
      final rect = tester.getRect(title);
      expect(rect.left, closeTo(PlayerDeckGeometry.gutter, 1));
      expect(rect.top, greaterThan(cover(tester).bottom * 0.85));
      expect(
        tester.widget<Text>(title).style?.fontSize,
        20 * PlayerDeckGeometry.bannerTextScale,
      );
      expect(find.text('Ella Langley'), findsOneWidget);
      await close(tester);
    });

    testWidgets('"Playing from" is above the banner, over the picture', (
      tester,
    ) async {
      await open(tester, PlayerLook.cover);
      final shown = find.text('Quick picks').hitTestable();
      expect(shown, findsOneWidget);
      expect(tester.getRect(shown).top, lessThan(cover(tester).bottom * 0.4));
      await close(tester);
    });

    testWidgets(
      '"Playing from" fades after two seconds and a touch brings it back',
      (tester) async {
        await open(tester, PlayerLook.cover);
        double shown() => tester
            .widget<AnimatedOpacity>(
              find
                  .ancestor(
                    of: find.text('Quick picks').hitTestable(),
                    matching: find.byType(AnimatedOpacity),
                  )
                  .first,
            )
            .opacity;
        expect(shown(), 1);
        await tester.pump(const Duration(milliseconds: 600));
        expect(shown(), 1, reason: 'still there before the two seconds are up');
        await tester.pump(const Duration(milliseconds: 1000));
        expect(shown(), 0, reason: 'gone, so the picture is clear');

        await tester.tapAt(const Offset(180, 200));
        await tester.pump();
        expect(shown(), 1, reason: 'a touch shows it again');
        await tester.pump(const Duration(milliseconds: 2200));
        expect(shown(), 0, reason: 'and it fades again');
        await close(tester);
      },
    );

    testWidgets('a new song shows it again', (tester) async {
      await open(tester, PlayerLook.cover);
      await tester.pump(const Duration(seconds: 3));
      final next = SongModel(
        id: 'v2',
        title: 'Next one',
        artist: 'Ella Langley',
        thumbnailUrl: '',
        duration: const Duration(seconds: 200),
      );
      await tester.runAsync(() async {
        await player.playSong(next, newQueue: [next], label: 'Quick picks');
        await pumpEventQueue(times: 40);
      });
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      final opacity = tester
          .widget<AnimatedOpacity>(
            find
                .ancestor(
                  of: find.text('Quick picks').hitTestable(),
                  matching: find.byType(AnimatedOpacity),
                )
                .first,
          )
          .opacity;
      expect(opacity, 1);
      await close(tester);
    });

    testWidgets('opening the lyrics folds the banner into the small cover', (
      tester,
    ) async {
      await open(tester, PlayerLook.cover);
      await tester.tap(find.bySemanticsLabel('Lyrics'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 700));
      final rect = cover(tester);
      expect(rect.width, closeTo(PlayerDeckGeometry.thumb, 0.5));
      expect(rect.left, closeTo(PlayerDeckGeometry.gutter, 1));
      await tester.binding.handlePopRoute();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 700));
      expect(cover(tester).width, closeTo(360, 0.5), reason: 'and back again');
      await close(tester);
    });

    testWidgets('the other looks keep the square cover with its margins', (
      tester,
    ) async {
      await open(tester, PlayerLook.mesh);
      final rect = cover(tester);
      expect(find.byKey(const ValueKey('cover_banner')), findsNothing);
      expect(rect.left, greaterThanOrEqualTo(PlayerDeckGeometry.gutter));
      expect(rect.top, greaterThan(0));
      await close(tester);
    });
  });
}
