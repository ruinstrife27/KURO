import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kuro_music/providers/library_provider.dart';
import 'package:kuro_music/providers/player_provider.dart';
import 'package:kuro_music/services/storage_service.dart';
import 'package:kuro_music/theme/app_theme.dart';
import 'package:kuro_music/theme/kuro_colors.dart';
import 'package:kuro_music/ui/screens/library_screen.dart';
import 'package:kuro_music/ui/widgets/kuro_glass_surface.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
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
      ),
    );
  });

  tearDown(() {
    player.dispose();
    library.dispose();
  });

  Future<void> pumpLibrary(WidgetTester tester, {bool light = false}) async {
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<LibraryProvider>.value(value: library),
          ChangeNotifierProvider<PlayerProvider>.value(value: player),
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

  /// The colour of the line under a tab's name.
  Color? lineOf(WidgetTester tester, String tab) {
    final box = find
        .ancestor(of: find.text(tab), matching: find.byType(Container))
        .first;
    final border =
        ((tester.widget<Container>(box)).decoration as BoxDecoration?)?.border
            as Border?;
    return border?.bottom.color;
  }

  FontWeight? weightOf(WidgetTester tester, String tab) =>
      tester.widget<Text>(find.text(tab)).style?.fontWeight;

  for (final light in [false, true]) {
    testWidgets(
      '${light ? 'Linen' : 'Midnight'}: the tabs are plain words, the chosen one bold with a line, and it follows a tap',
      (tester) async {
        await pumpLibrary(tester, light: light);
        final kuro = tester.element(find.byType(LibraryScreen)).kuro;

        expect(lineOf(tester, 'Playlists'), kuro.ink);
        expect(lineOf(tester, 'Favorites'), isNot(kuro.ink));
        expect(weightOf(tester, 'Playlists'), FontWeight.w800);

        await tester.tap(find.text('Favorites'));
        await tester.pump(const Duration(milliseconds: 300));
        expect(lineOf(tester, 'Favorites'), kuro.ink);
        expect(lineOf(tester, 'Playlists'), isNot(kuro.ink));
        expect(weightOf(tester, 'Favorites'), FontWeight.w800);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      '${light ? 'Linen' : 'Midnight'}: the playlists tab is flat rows, with no glass cards',
      (tester) async {
        await pumpLibrary(tester, light: light);

        expect(find.byType(KuroGlassSurface), findsNothing);
        expect(find.text('Create Playlist'), findsOneWidget);
        // Favourites have their own tab, so there is no Liked Tracks row.
        expect(find.text('Liked Tracks'), findsNothing);
        expect(find.text('NEW MIX'), findsNothing);
        expect(find.text('FAVORITES'), findsNothing);
        // Create Playlist sits above the mixes.
        expect(
          tester.getTopLeft(find.text('Your Mixes')).dy,
          greaterThan(tester.getTopLeft(find.text('Create Playlist')).dy),
        );
        expect(tester.takeException(), isNull);
      },
    );
  }
}
