// The download button on each track of a list: it shows where the song stands
// and a tap does the obvious thing.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kuro_music/models/song_model.dart';
import 'package:kuro_music/providers/library_provider.dart';
import 'package:kuro_music/providers/player_provider.dart';
import 'package:kuro_music/services/download_queue.dart';
import 'package:kuro_music/services/network_kind.dart';
import 'package:kuro_music/services/storage_service.dart';
import 'package:kuro_music/theme/app_theme.dart';
import 'package:kuro_music/ui/search/search_rows.dart';
import 'package:kuro_music/ui/widgets/song_download_button.dart';
import 'package:kuro_music/ui/widgets/song_tile.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

SongModel _song(String id) => SongModel(
  id: id,
  title: 'Song $id',
  artist: 'Artist',
  thumbnailUrl: '',
  duration: const Duration(minutes: 3),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late LibraryProvider library;
  late PlayerProvider player;
  late DownloadQueue queue;
  late Completer<bool> gate;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    StorageService().resetForTesting();
    NetworkType.override = () async => NetworkKind.wifi;
    library = LibraryProvider();
    await pumpEventQueue(times: 40);
    player = PlayerProvider();
    gate = Completer<bool>();
    queue = DownloadQueue(
      fetch: (song, handle) => gate.future,
      limit: () async => 1,
      persist: (_) async {},
      retryDelay: Duration.zero,
      maxAttempts: 1,
    );
    addTearDown(() {
      NetworkType.override = null;
      queue.dispose();
      player.dispose();
      library.dispose();
    });
  });

  Future<void> pump(WidgetTester tester, Widget child) async {
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<LibraryProvider>.value(value: library),
          ChangeNotifierProvider<PlayerProvider>.value(value: player),
        ],
        child: MaterialApp(
          theme: AppTheme.darkTheme,
          home: Scaffold(body: child),
        ),
      ),
    );
    await tester.pump();
  }

  Finder tip(String message) => find.byTooltip(message);

  testWidgets('an idle song offers Download, and a tap queues it', (
    tester,
  ) async {
    await pump(tester, SongDownloadButton(song: _song('a'), queue: queue));
    expect(tip('Download'), findsOneWidget);

    await tester.runAsync(() async {
      await tester.tap(tip('Download'));
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });
    await tester.pump();

    expect(queue.statusOf('a'), isNotNull);
    expect(tip('Cancel download'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    gate.complete(true);
    await tester.runAsync(() => pumpEventQueue());
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('a waiting song is cancelled by a tap', (tester) async {
    queue.enqueue([_song('a')]);
    await tester.runAsync(() => pumpEventQueue());
    await pump(tester, SongDownloadButton(song: _song('a'), queue: queue));
    expect(tip('Cancel download'), findsOneWidget);

    await tester.tap(tip('Cancel download'));
    await tester.pump();
    expect(queue.statusOf('a'), isNull);
    expect(tip('Download'), findsOneWidget);
  });

  testWidgets('a saved song shows the tick', (tester) async {
    await tester.runAsync(() => library.markDownloaded(_song('a')));
    await pump(tester, SongDownloadButton(song: _song('a'), queue: queue));
    expect(tip('Downloaded'), findsOneWidget);
    expect(find.byIcon(Icons.download_done_rounded), findsOneWidget);
  });

  testWidgets('a failed song is retried by a tap', (tester) async {
    queue.enqueue([_song('a')]);
    gate.complete(false);
    await tester.runAsync(() => pumpEventQueue());
    expect(queue.statusOf('a'), DownloadStatus.failed);

    await pump(tester, SongDownloadButton(song: _song('a'), queue: queue));
    expect(tip('Download failed, tap to retry'), findsOneWidget);
    await tester.tap(tip('Download failed, tap to retry'));
    await tester.pump();
    expect(queue.statusOf('a'), isNot(DownloadStatus.failed));
    await tester.runAsync(() => pumpEventQueue());
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('search results and song lists carry both buttons', (
    tester,
  ) async {
    await pump(tester, SongResultRow(song: _song('a')));
    expect(tip('Download'), findsOneWidget);
    expect(tip('Add to playlist'), findsOneWidget);
  });

  testWidgets('a song tile shows them only when asked', (tester) async {
    await pump(tester, SongTile(song: _song('a')));
    expect(tip('Download'), findsNothing);

    await pump(
      tester,
      SongTile(song: _song('a'), showAdd: true, showDownload: true),
    );
    expect(tip('Download'), findsOneWidget);
    expect(tip('Add to playlist'), findsOneWidget);
  });
}
