import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:kuro_music/models/song_model.dart';
import 'package:kuro_music/providers/library_provider.dart';
import 'package:kuro_music/providers/player_provider.dart';
import 'package:kuro_music/services/storage_service.dart';
import 'package:kuro_music/ui/home/keep_listening_section.dart';
import 'package:kuro_music/ui/screens/recently_played_screen.dart';

SongModel _song(String id) => SongModel(
      id: id,
      title: 'Song $id',
      artist: 'Artist $id',
      thumbnailUrl: '',
      duration: const Duration(minutes: 3),
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late PlayerProvider player;
  late LibraryProvider library;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    StorageService().resetForTesting();
    player = PlayerProvider();
    library = LibraryProvider();
    addTearDown(() {
      player.dispose();
      library.dispose();
    });
  });

  Future<void> pumpSection(WidgetTester tester, {SongModel? lastPlayed}) async {
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<LibraryProvider>.value(value: library),
          ChangeNotifierProvider<PlayerProvider>.value(value: player),
        ],
        child: MaterialApp(
          home: Scaffold(body: SingleChildScrollView(child: KeepListeningSection(lastPlayed: lastPlayed))),
        ),
      ),
    );
    await tester.pump();
  }

  testWidgets('is absent with no history', (tester) async {
    await pumpSection(tester);
    expect(find.text('Keep Listening'), findsNothing);
  });

  testWidgets('lists earlier tracks and leaves out the one the hero shows', (tester) async {
    await library.addToHistory(_song('old'));
    await library.addToHistory(_song('mid'));
    await library.addToHistory(_song('last'));
    await pumpSection(tester, lastPlayed: _song('last'));

    expect(find.text('Keep Listening'), findsOneWidget);
    expect(find.text('Song mid'), findsOneWidget);
    expect(find.text('Song old'), findsOneWidget);
    expect(find.text('Song last'), findsNothing);
  });

  testWidgets('is absent when the only history entry is the hero song', (tester) async {
    await library.addToHistory(_song('only'));
    await pumpSection(tester, lastPlayed: _song('only'));
    expect(find.text('Keep Listening'), findsNothing);
  });

  testWidgets('See all opens the full history', (tester) async {
    await library.addToHistory(_song('a'));
    await library.addToHistory(_song('b'));
    await library.addToHistory(_song('c'));
    await pumpSection(tester, lastPlayed: _song('c'));

    await tester.tap(find.text('See all'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));

    expect(find.byType(RecentlyPlayedScreen), findsOneWidget);
    expect(find.text('Recently played'), findsOneWidget);
    expect(find.text('Song c'), findsOneWidget, reason: 'the full list includes the newest');
  });
}
