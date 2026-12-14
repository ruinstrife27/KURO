// "Add songs" mode follows the listener from Search to artist pages (a "+" on
// every row, one bar for the whole run), and a Keep-offline sync held back for
// lack of room says so.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kuro_music/models/artist_profile.dart';
import 'package:kuro_music/models/song_model.dart';
import 'package:kuro_music/providers/library_provider.dart';
import 'package:kuro_music/providers/player_provider.dart';
import 'package:kuro_music/providers/playlist_pick_session.dart';
import 'package:kuro_music/services/download_queue.dart';
import 'package:kuro_music/services/free_space.dart';
import 'package:kuro_music/services/network_kind.dart';
import 'package:kuro_music/services/offline_playlist_sync.dart';
import 'package:kuro_music/services/storage_service.dart';
import 'package:kuro_music/theme/app_theme.dart';
import 'package:kuro_music/ui/artist/popular_songs.dart';
import 'package:kuro_music/ui/library/downloads_strip.dart';
import 'package:kuro_music/ui/library/playlist_pick_host.dart';
import 'package:kuro_music/ui/library/playlist_pick_scope.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

SongModel _song(String id, {int seconds = 180}) => SongModel(
  id: id,
  title: 'Song $id',
  artist: 'Artist',
  thumbnailUrl: '',
  duration: Duration(seconds: seconds),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late LibraryProvider library;
  late PlayerProvider player;

  setUp(() async {
    SharedPreferences.setMockInitialValues({'kuro_smart_radio': false});
    StorageService().resetForTesting();
    NetworkType.override = () async => NetworkKind.wifi;
    FreeSpace.override = null;
    OfflinePlaylistSync.lowSpace.value = null;
    library = LibraryProvider();
    player = PlayerProvider(
      hooks: PlayerTestHooks(
        loadAudio: (song, isStale, progress) async => true,
        loadStallTimeout: const Duration(hours: 1),
      ),
    );
    await pumpEventQueue(times: 40);
  });

  tearDown(() {
    NetworkType.override = null;
    FreeSpace.override = null;
    OfflinePlaylistSync.lowSpace.value = null;
    PlaylistPickController.shared.clear();
    player.dispose();
    library.dispose();
  });

  Future<void> pumpApp(
    WidgetTester tester,
    Widget child, {
    PlaylistPickController? controller,
  }) async {
    tester.view.physicalSize = const Size(900, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<LibraryProvider>.value(value: library),
          ChangeNotifierProvider<PlayerProvider>.value(value: player),
        ],
        child: MaterialApp(
          theme: AppTheme.createTheme(
            background: const Color(0xFF0B0B0D),
            surface: const Color(0xFF151518),
            cardSurface: const Color(0xFF1C1C20),
            primary: Colors.white,
            primaryLight: Colors.white,
            isLight: false,
            fontFamily: 'Roboto',
          ),
          builder: (context, page) =>
              PlaylistPickHost(controller: controller, child: page!),
          home: Scaffold(body: SingleChildScrollView(child: child)),
        ),
      ),
    );
    await tester.pump();
  }

  ArtistProfile profile() => ArtistProfile(
    browseId: 'UC1',
    name: 'Artist',
    topSongs: [_song('a'), _song('b')],
  );

  group('add-songs mode on an artist page', () {
    testWidgets('has the quick buttons and plays on a tap when no session runs', (
      tester,
    ) async {
      await pumpApp(tester, PopularSongs(profile: profile()));
      // Outside add-songs mode every row still offers Download and +.
      expect(find.byTooltip('Add to playlist'), findsNWidgets(2));
      expect(find.byTooltip('Download'), findsNWidgets(2));
      expect(find.text('Done'), findsNothing);
    });

    testWidgets('shows a + on each row and a tap adds instead of playing', (
      tester,
    ) async {
      final id = await library.createPlaylist('Gym');
      final controller = PlaylistPickController();
      addTearDown(controller.session.dispose);
      final session = PlaylistPickSession(playlistId: id, playlistTitle: 'Gym');
      addTearDown(session.dispose);
      controller.start(session, null);

      await pumpApp(
        tester,
        PopularSongs(profile: profile()),
        controller: controller,
      );
      expect(find.byTooltip('Add to playlist'), findsNWidgets(2));
      expect(find.text('Gym'), findsOneWidget, reason: 'the bar');
      expect(find.text('Tap + on a song to add it'), findsOneWidget);

      await tester.tap(find.text('Song a'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(library.playlistHasSong(id, 'a'), isTrue);
      expect(player.currentSong, isNull, reason: 'a tap must not play it');
      expect(find.text('1 song added'), findsOneWidget);
      expect(find.byTooltip('In playlist'), findsOneWidget);

      // The + does the same, and tapping again takes the mistake back out.
      await tester.tap(find.byTooltip('In playlist'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(library.playlistHasSong(id, 'a'), isFalse);
      expect(find.text('Tap + on a song to add it'), findsOneWidget);
    });

    testWidgets('Undo takes everything back out', (tester) async {
      final id = await library.createPlaylist('Gym');
      final controller = PlaylistPickController();
      addTearDown(controller.session.dispose);
      final session = PlaylistPickSession(playlistId: id, playlistTitle: 'Gym');
      addTearDown(session.dispose);
      controller.start(session, null);
      await pumpApp(
        tester,
        PopularSongs(profile: profile()),
        controller: controller,
      );

      await tester.tap(find.byTooltip('Add to playlist').first);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(find.byTooltip('Add to playlist').last);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('2 songs added'), findsOneWidget);

      await tester.tap(find.text('Undo'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(library.playlists.single.songs, isEmpty);
    });

    testWidgets('the bar goes away when the session ends', (tester) async {
      final id = await library.createPlaylist('Gym');
      final controller = PlaylistPickController();
      addTearDown(controller.session.dispose);
      final session = PlaylistPickSession(playlistId: id, playlistTitle: 'Gym');
      addTearDown(session.dispose);
      controller.start(session, null);
      await pumpApp(
        tester,
        PopularSongs(profile: profile()),
        controller: controller,
      );
      expect(find.text('Done'), findsOneWidget);

      controller.clear();
      await tester.pump();
      expect(find.text('Done'), findsNothing);
      expect(find.byTooltip('Add to playlist'), findsNWidgets(2));
      expect(find.byTooltip('Download'), findsNWidgets(2));
    });
  });

  group('songTapOrPick', () {
    testWidgets('runs the normal tap when no session runs', (tester) async {
      var played = 0;
      late VoidCallback tap;
      await pumpApp(
        tester,
        Builder(
          builder: (context) {
            tap = songTapOrPick(context, _song('a'), () => played++);
            return const SizedBox();
          },
        ),
      );
      tap();
      expect(played, 1);
    });
  });

  group('a Keep-offline sync held back for lack of room', () {
    late DownloadQueue queue;
    late Completer<bool> gate;
    late OfflinePlaylistSync sync;
    late String playlistId;

    setUp(() async {
      gate = Completer<bool>();
      queue = DownloadQueue(
        fetch: (song, handle) => gate.future,
        limit: () async => 1,
        persist: (_) async {},
        maxAttempts: 1,
      );
      sync = OfflinePlaylistSync(library, queue: queue);
      playlistId = await library.createPlaylist('Gym');
      await library.addSongsToPlaylist(playlistId, [_song('a'), _song('b')]);
      await library.setKeepOffline(playlistId, true);
    });

    tearDown(() {
      gate.complete(true);
      sync.dispose();
      queue.dispose();
    });

    test('sets a notice saying how many songs and how much room', () async {
      FreeSpace.override = () async => 10 * 1024 * 1024;
      expect(await sync.sync(), 0);
      final notice = OfflinePlaylistSync.lowSpace.value;
      expect(notice, isNotNull);
      expect(notice!.songs, 2);
      expect(notice.message, 'Not enough space to keep 2 songs offline');
      expect(notice.detail, contains('They need about'));
      expect(notice.detail, contains('is free'));
    });

    test('says "1 song" for one', () {
      const one = LowSpaceNotice(songs: 1, needed: '3 MB', free: '');
      expect(one.message, 'Not enough space to keep 1 song offline');
      expect(one.detail, 'They need about 3 MB');
    });

    test('an unchanged notice does not fire again', () async {
      FreeSpace.override = () async => 10 * 1024 * 1024;
      var fired = 0;
      void count() => fired++;
      OfflinePlaylistSync.lowSpace.addListener(count);
      addTearDown(() => OfflinePlaylistSync.lowSpace.removeListener(count));

      await sync.sync();
      await sync.sync();
      expect(fired, 1);
    });

    test('clears once there is room, and when nothing is left to fetch', () async {
      FreeSpace.override = () async => 10 * 1024 * 1024;
      await sync.sync();
      expect(OfflinePlaylistSync.lowSpace.value, isNotNull);

      FreeSpace.override = () async => 50 * 1024 * 1024 * 1024;
      expect(await sync.sync(), 2);
      expect(OfflinePlaylistSync.lowSpace.value, isNull);

      FreeSpace.override = () async => 10 * 1024 * 1024;
      await library.markDownloaded(_song('a'));
      await library.markDownloaded(_song('b'));
      OfflinePlaylistSync.lowSpace.value = const LowSpaceNotice(
        songs: 2,
        needed: '1 MB',
        free: '',
      );
      await sync.sync();
      expect(OfflinePlaylistSync.lowSpace.value, isNull);
    });

    testWidgets('shows as a warning in the Downloads tab', (tester) async {
      final notice = ValueNotifier<LowSpaceNotice?>(null);
      addTearDown(notice.dispose);
      await pumpApp(
        tester,
        DownloadsStrip(queue: queue, lowSpace: notice),
      );
      expect(find.textContaining('Not enough space'), findsNothing);

      notice.value = const LowSpaceNotice(
        songs: 3,
        needed: '12 MB',
        free: '40 MB',
      );
      await tester.pump();
      expect(
        find.text('Not enough space to keep 3 songs offline'),
        findsOneWidget,
      );
      expect(find.textContaining('12 MB'), findsOneWidget);

      notice.value = null;
      await tester.pump();
      expect(find.textContaining('Not enough space'), findsNothing);
    });
  });
}
