// The mini player that sits at the bottom of the artist, album and playlist
// pages: it appears only when something is playing.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:kuro_music/providers/library_provider.dart';
import 'package:kuro_music/providers/player_provider.dart';
import 'package:kuro_music/services/storage_service.dart';
import 'package:kuro_music/ui/widgets/mini_player.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('shows nothing while no song is playing', (tester) async {
    SharedPreferences.setMockInitialValues({});
    StorageService().resetForTesting();
    final player = PlayerProvider();
    final library = LibraryProvider();
    addTearDown(() {
      player.dispose();
      library.dispose();
    });

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<PlayerProvider>.value(value: player),
          ChangeNotifierProvider<LibraryProvider>.value(value: library),
        ],
        child: const MaterialApp(
          home: Scaffold(body: Stack(children: [PageMiniPlayer()])),
        ),
      ),
    );
    await tester.pump();

    expect(find.byType(PageMiniPlayer), findsOneWidget);
    expect(find.byType(MiniPlayer), findsNothing);
  });
}
