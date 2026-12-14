// The page of one of the listener's own playlists: big cover, the header with
// who made it, its description and status pills, Play and Shuffle, and the
// name coming up in the top bar once the header scrolls away.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kuro_music/models/playlist_model.dart';
import 'package:kuro_music/models/song_model.dart';
import 'package:kuro_music/providers/library_provider.dart';
import 'package:kuro_music/providers/player_provider.dart';
import 'package:kuro_music/services/playlist_publisher.dart';
import 'package:kuro_music/services/storage_service.dart';
import 'package:kuro_music/theme/app_theme.dart';
import 'package:kuro_music/ui/glass/glass_kit.dart';
import 'package:kuro_music/ui/library/playlist_header.dart';
import 'package:kuro_music/ui/screens/playlist_detail_screen.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

SongModel _song(int n) => SongModel(
  id: 'vid${n.toString().padLeft(8, '0')}',
  title: 'Track $n',
  artist: 'Band',
  thumbnailUrl: '',
  duration: const Duration(minutes: 3),
);

PlaylistModel _playlist({
  int songs = 3,
  String description = '',
  bool keepOffline = false,
  String author = 'You',
}) => PlaylistModel(
  id: 'pl-1',
  title: 'Road trip',
  description: description,
  author: author,
  keepOffline: keepOffline,
  songs: [for (var i = 0; i < songs; i++) _song(i)],
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late LibraryProvider library;
  late PlayerProvider player;

  setUp(() async {
    SharedPreferences.setMockInitialValues({'kuro_smart_radio': false});
    StorageService().resetForTesting();
    library = LibraryProvider();
    await pumpEventQueue(times: 40);
    player = PlayerProvider(
      hooks: PlayerTestHooks(
        loadAudio: (song, isStale, progress) async => true,
        loadStallTimeout: const Duration(hours: 1),
      ),
    );
    addTearDown(() {
      player.dispose();
      library.dispose();
    });
  });

  Future<void> pumpPage(
    WidgetTester tester,
    PlaylistModel playlist, {
    ThemeData? theme,
    double height = 891,
  }) async {
    tester.view.physicalSize = Size(411, height);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<PlayerProvider>.value(value: player),
          ChangeNotifierProvider<LibraryProvider>.value(value: library),
        ],
        child: MaterialApp(
          theme: theme ?? AppTheme.darkTheme,
          home: PlaylistDetailScreen(playlist: playlist),
        ),
      ),
    );
    await tester.pump();
  }

  test('who made it, in words', () {
    expect(playlistByline(_playlist()), 'By you');
    expect(playlistByline(_playlist(author: '')), 'By you');
    expect(playlistByline(_playlist(author: 'Mara')), 'By Mara');
  });

  test('the cover takes about two thirds of the width, within limits', () {
    expect(PlaylistHeroCover.sizeFor(411), closeTo(263, 1));
    expect(PlaylistHeroCover.sizeFor(240), 180);
    expect(PlaylistHeroCover.sizeFor(1000), 300);
  });

  testWidgets('the header: name, who made it, length, Play and Shuffle', (
    tester,
  ) async {
    await pumpPage(tester, _playlist());
    expect(find.text('Road trip'), findsOneWidget);
    expect(find.text('By you'), findsOneWidget);
    expect(find.text('3 songs · 9 min'), findsOneWidget);
    expect(find.widgetWithText(GlassButton, 'Play'), findsOneWidget);
    expect(find.widgetWithText(GlassButton, 'Shuffle'), findsOneWidget);
    expect(find.byTooltip('Smart shuffle'), findsOneWidget);
    expect(find.byTooltip('Add songs'), findsOneWidget);
    expect(find.text('Track 0'), findsOneWidget);
  });

  testWidgets('Play starts the playlist from its first song', (tester) async {
    await pumpPage(tester, _playlist());
    await tester.tap(find.widgetWithText(GlassButton, 'Play'));
    await tester.pump();
    expect(player.currentSong?.title, 'Track 0');
    expect(player.queue, hasLength(3));
  });

  testWidgets('an empty playlist cannot be played, only filled', (
    tester,
  ) async {
    await pumpPage(tester, _playlist(songs: 0));
    final play = tester.widget<GlassButton>(
      find.widgetWithText(GlassButton, 'Play'),
    );
    final shuffle = tester.widget<GlassButton>(
      find.widgetWithText(GlassButton, 'Shuffle'),
    );
    expect(play.onTap, isNull);
    expect(shuffle.onTap, isNull);
    expect(find.byTooltip('Smart shuffle'), findsNothing);
    expect(find.byTooltip('Add songs'), findsOneWidget);
  });

  testWidgets('the description shows two lines, all of it on a tap', (
    tester,
  ) async {
    const words =
        'Songs for the long drive up the coast, windows down, '
        'from the first coffee to the last stop of the night, '
        'with a few slow ones for when the sun goes down over the sea.';
    await pumpPage(tester, _playlist(description: words));
    Text description() => tester.widget<Text>(find.text(words));
    expect(description().maxLines, 2);
    await tester.tap(find.text(words));
    await tester.pumpAndSettle();
    expect(description().maxLines, isNull);
  });

  testWidgets('status pills: kept offline, and shared once it has a link', (
    tester,
  ) async {
    await pumpPage(tester, _playlist(keepOffline: true));
    expect(find.text('Kept offline'), findsOneWidget);
    expect(find.textContaining('Shared'), findsNothing);

    await (const PublishedPlaylistStore().put(
      'pl-1',
      const PublishedPlaylist(
        youtubeId: 'PLmadeByKuro01',
        privacy: SharedPrivacy.unlisted,
        title: 'Road trip',
        songIds: [],
      ),
    ));
    await tester.pump();
    await tester.pump();
    expect(find.text('Shared · Unlisted'), findsOneWidget);
  });

  testWidgets('the name comes up in the top bar once the header is gone', (
    tester,
  ) async {
    await pumpPage(tester, _playlist(songs: 60), height: 560);
    expect(find.text('Road trip'), findsOneWidget);

    await tester.drag(find.byType(CustomScrollView), const Offset(0, -700));
    await tester.pumpAndSettle();
    final inBar = find.descendant(
      of: find.byType(AppBar),
      matching: find.text('Road trip'),
    );
    expect(inBar, findsOneWidget);
  });

  testWidgets('reads right in the light look too', (tester) async {
    await pumpPage(tester, _playlist(), theme: AppTheme.lightTheme);
    expect(find.text('By you'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
