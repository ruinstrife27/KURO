// "Download all" and the single-song download put songs in the queue and say so;
// the button, the badge, the strip and the Downloads page follow the queue.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kuro_music/models/song_model.dart';
import 'package:kuro_music/providers/library_provider.dart';
import 'package:kuro_music/services/download_queue.dart';
import 'package:kuro_music/services/network_kind.dart';
import 'package:kuro_music/services/storage_service.dart';
import 'package:kuro_music/theme/app_theme.dart';
import 'package:kuro_music/ui/library/downloads_strip.dart';
import 'package:kuro_music/ui/player/download_all.dart';
import 'package:kuro_music/ui/player/download_all_button.dart';
import 'package:kuro_music/ui/screens/downloads_screen.dart';
import 'package:kuro_music/ui/widgets/download_badge.dart';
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
  late Completer<bool> gate;
  late DownloadQueue queue;
  late List<String> fetched;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    StorageService().resetForTesting();
    NetworkType.override = () async => NetworkKind.wifi;
    library = LibraryProvider();
    await pumpEventQueue(times: 40);
    gate = Completer<bool>();
    fetched = [];
    queue = DownloadQueue(
      fetch: (song, handle) async {
        fetched.add(song.id);
        return gate.future;
      },
      limit: () async => 1,
      persist: (_) async {},
      retryDelay: Duration.zero,
      maxAttempts: 1,
    );
    addTearDown(() {
      NetworkType.override = null;
      queue.dispose();
      library.dispose();
    });
  });

  Future<void> pumpApp(
    WidgetTester tester,
    Future<void> Function(BuildContext context) onTap,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.darkTheme,
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () => onTap(context),
                child: const Text('Go'),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> press(WidgetTester tester) async {
    await tester.runAsync(() async {
      await tester.tap(find.text('Go'));
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
  }

  test('only songs not on the phone yet are listed, each once', () {
    final todo = notYetDownloaded(
      [_song('a'), _song('b'), _song('a'), _song('c'), _song('')],
      {'b'},
    );
    expect(todo.map((s) => s.id), ['a', 'c']);
  });

  group('Download all', () {
    testWidgets('queues what is missing, skips what is saved, and says so', (
      tester,
    ) async {
      await tester.runAsync(() => library.markDownloaded(_song('b')));
      await pumpApp(
        tester,
        (context) => downloadAllOffline(
          context,
          [_song('a'), _song('b'), _song('c')],
          library,
          playlistTitle: 'Gym',
          queue: queue,
        ),
      );
      await press(tester);

      expect(find.text('Downloading 2 songs'), findsOneWidget);
      expect(find.text('Gym · about 6.0 MB'), findsOneWidget);
      expect(queue.total, 2);
      expect(queue.label, 'Gym');
      expect(fetched, ['a'], reason: 'one at a time with this limit');
      gate.complete(true);
      await tester.pump(const Duration(seconds: 5));
    });

    testWidgets('pressing it again while it runs says it is already going', (
      tester,
    ) async {
      await pumpApp(
        tester,
        (context) => downloadAllOffline(
          context,
          [_song('a'), _song('b')],
          library,
          queue: queue,
        ),
      );
      await press(tester);
      await tester.pump(const Duration(seconds: 5));
      await press(tester);

      expect(find.text('Already downloading'), findsOneWidget);
      expect(queue.total, 2, reason: 'nothing was added twice');
      gate.complete(true);
      await tester.pump(const Duration(seconds: 5));
    });

    testWidgets('when everything is saved already nothing is queued', (
      tester,
    ) async {
      await tester.runAsync(() => library.markDownloaded(_song('a')));
      await pumpApp(
        tester,
        (context) =>
            downloadAllOffline(context, [_song('a')], library, queue: queue),
      );
      await press(tester);

      expect(queue.total, 0);
      expect(find.text('Already downloaded'), findsOneWidget);
      await tester.pump(const Duration(seconds: 4));
    });

    testWidgets(
      'on mobile data with Wi-Fi only on, it waits and queues nothing',
      (tester) async {
        NetworkType.override = () async => NetworkKind.cellular;
        await pumpApp(
          tester,
          (context) => downloadAllOffline(
            context,
            [_song('a'), _song('b')],
            library,
            queue: queue,
          ),
        );
        await press(tester);

        expect(queue.total, 0);
        expect(find.text('Waiting for Wi-Fi'), findsOneWidget);
        await tester.pump(const Duration(seconds: 4));
      },
    );

    testWidgets(
      'on mobile data with Wi-Fi only off, it asks once for the whole list',
      (tester) async {
        SharedPreferences.setMockInitialValues({
          'kuro_wifi_only_downloads': false,
        });
        StorageService().resetForTesting();
        NetworkType.override = () async => NetworkKind.cellular;
        await pumpApp(
          tester,
          (context) => downloadAllOffline(
            context,
            [_song('a'), _song('b')],
            library,
            queue: queue,
          ),
        );
        await press(tester);
        expect(find.text('Download using mobile data?'), findsOneWidget);
        expect(queue.total, 0);

        await tester.runAsync(() async {
          await tester.tap(find.widgetWithText(TextButton, 'Download').last);
          await Future<void>.delayed(const Duration(milliseconds: 100));
        });
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
        expect(queue.total, 2);
        gate.complete(true);
        await tester.pump(const Duration(seconds: 5));
      },
    );
  });

  group('one song', () {
    testWidgets('goes in the queue with a toast that opens the page', (
      tester,
    ) async {
      await pumpApp(
        tester,
        (context) => queueSongDownload(context, _song('a'), library, queue: queue),
      );
      await press(tester);

      expect(find.text('Downloading for Offline'), findsOneWidget);
      expect(find.text('View'), findsOneWidget);
      expect(queue.statusOf('a'), DownloadStatus.downloading);
      gate.complete(true);
      await tester.pump(const Duration(seconds: 5));
    });
  });

  group('the summary toast', () {
    Future<void> show(WidgetTester tester, DownloadSummary summary) async {
      await pumpApp(
        tester,
        (context) async => showDownloadSummaryToast(context, summary),
      );
      await press(tester);
    }

    testWidgets('names the playlist that was downloaded', (tester) async {
      await show(
        tester,
        const DownloadSummary(
          saved: 3,
          failed: [],
          cancelled: false,
          label: 'Gym',
        ),
      );
      expect(find.text('"Gym" downloaded'), findsOneWidget);
      expect(find.text('3 songs'), findsOneWidget);
      await tester.pump(const Duration(seconds: 5));
    });

    testWidgets('says how many failed and offers a retry', (tester) async {
      await show(
        tester,
        DownloadSummary(
          saved: 1,
          failed: [_song('x')],
          cancelled: false,
        ),
      );
      expect(find.text('Saved 1 of 2'), findsOneWidget);
      expect(find.text('1 song could not be downloaded'), findsOneWidget);
      expect(find.text('Retry'), findsOneWidget);
      await tester.pump(const Duration(seconds: 7));
    });

    testWidgets('says so when it was cancelled', (tester) async {
      await show(
        tester,
        const DownloadSummary(saved: 1, failed: [], cancelled: true),
      );
      expect(find.text('Download cancelled'), findsOneWidget);
      expect(find.text('1 song saved'), findsOneWidget);
      await tester.pump(const Duration(seconds: 5));
    });
  });

  Future<void> pumpWidgetUnderProviders(WidgetTester tester, Widget child) {
    return tester.pumpWidget(
      ChangeNotifierProvider<LibraryProvider>.value(
        value: library,
        child: MaterialApp(
          theme: AppTheme.darkTheme,
          home: Scaffold(body: Center(child: child)),
        ),
      ),
    );
  }

  group('the Download all button', () {
    testWidgets('says what it does, shows progress, ticks when all are saved', (
      tester,
    ) async {
      final songs = [_song('a'), _song('b')];
      await pumpWidgetUnderProviders(
        tester,
        DownloadAllButton(songs: songs, queue: queue),
      );
      expect(find.bySemanticsLabel('Download all'), findsWidgets);

      queue.enqueue([songs.first]);
      await tester.pump();
      expect(find.bySemanticsLabel('Downloading 0 of 1'), findsWidgets);

      gate.complete(true);
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 50));
        await library.markDownloaded(songs[0]);
        await library.markDownloaded(songs[1]);
      });
      await tester.pump();
      expect(find.bySemanticsLabel('All downloaded'), findsWidgets);
    });

    testWidgets('another playlist downloading does not make it look busy', (
      tester,
    ) async {
      await pumpWidgetUnderProviders(
        tester,
        DownloadAllButton(songs: [_song('a')], queue: queue),
      );
      queue.enqueue([_song('zzz')]);
      await tester.pump();
      expect(find.bySemanticsLabel('Download all'), findsWidgets);
      gate.complete(true);
      // The fetch ends in real time; the queue's watchdog timer ends with it.
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump();
    });
  });

  group('the badge on a song', () {
    testWidgets('follows the song through the queue', (tester) async {
      await pumpWidgetUnderProviders(
        tester,
        DownloadBadge(songId: 'b', queue: queue),
      );
      expect(find.byType(Icon), findsNothing);
      expect(find.byType(CircularProgressIndicator), findsNothing);

      queue.enqueue([_song('a'), _song('b')]);
      await tester.pump();
      expect(find.bySemanticsLabel('Waiting to download'), findsOneWidget);

      gate.complete(true);
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump();
      await tester.pump();
      // 'b' is being fetched now, or saved: either way it is no longer waiting.
      expect(find.bySemanticsLabel('Waiting to download'), findsNothing);
    });
  });

  group('the Downloads page', () {
    testWidgets('shows the queue and drives it', (tester) async {
      final failing = DownloadQueue(
        fetch: (song, handle) async => song.id != 'bad',
        limit: () async => 1,
        persist: (_) async {},
        retryDelay: Duration.zero,
        maxAttempts: 1,
      );
      addTearDown(failing.dispose);
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.darkTheme,
          home: DownloadsScreen(queue: failing, storage: StorageService()),
        ),
      );
      expect(find.text('No downloads waiting'), findsOneWidget);

      await tester.runAsync(() async {
        failing.enqueue([_song('ok'), _song('bad')]);
        await Future<void>.delayed(const Duration(milliseconds: 50));
      });
      await tester.pump();

      expect(find.text('1 saved, 1 failed'), findsOneWidget);
      expect(find.text('Song bad'), findsOneWidget);
      expect(find.text('Artist · Could not be downloaded'), findsOneWidget);
      expect(find.text('Retry 1 failed'), findsOneWidget);

      await tester.tap(find.byTooltip('Remove'));
      await tester.pump();
      expect(find.text('Song bad'), findsNothing);
    });

    testWidgets('says why a song failed, and offers space when full', (
      tester,
    ) async {
      final failing = DownloadQueue(
        fetch: (song, handle) async {
          handle.fail(
            song.id == 'full' ? DownloadFailure.noSpace : DownloadFailure.blocked,
          );
          return false;
        },
        limit: () async => 1,
        persist: (_) async {},
        persistFailed: (_) async {},
        persistReasons: (_) async {},
        retryDelay: Duration.zero,
        maxAttempts: 1,
      );
      addTearDown(failing.dispose);
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.darkTheme,
          home: DownloadsScreen(queue: failing, storage: StorageService()),
        ),
      );
      await tester.runAsync(() async {
        failing.enqueue([_song('full'), _song('refused')]);
        await Future<void>.delayed(const Duration(milliseconds: 50));
      });
      await tester.pump();

      expect(find.text('Artist · Phone storage is full'), findsOneWidget);
      expect(find.text('Artist · YouTube refused the download'), findsOneWidget);
      // Full storage gets a way to free space instead of a Retry that would
      // fail again; the refused song keeps its Retry.
      expect(find.byTooltip('Free up space'), findsOneWidget);
      expect(find.byTooltip('Retry'), findsOneWidget);
    });

    testWidgets('has Pause and Cancel while a run is going', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.darkTheme,
          home: DownloadsScreen(queue: queue, storage: StorageService()),
        ),
      );
      await tester.runAsync(() async {
        queue.enqueue([_song('a'), _song('b')], label: 'Gym');
        await Future<void>.delayed(const Duration(milliseconds: 50));
      });
      await tester.pump();

      expect(find.text('Downloading 0 of 2'), findsOneWidget);
      expect(find.text('Gym'), findsOneWidget);

      await tester.tap(find.text('Pause'));
      await tester.pump();
      expect(queue.paused, isTrue);
      expect(find.text('Resume'), findsOneWidget);

      await tester.tap(find.text('Cancel all'));
      await tester.pump();
      gate.complete(false);
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump();
      expect(queue.busy, isFalse);
    });
  });

  group('the strip in the library', () {
    testWidgets('appears while downloading and is gone when idle', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.darkTheme,
          home: Scaffold(body: DownloadsStrip(queue: queue)),
        ),
      );
      expect(find.textContaining('Downloading'), findsNothing);

      await tester.runAsync(() async {
        queue.enqueue([_song('a'), _song('b')]);
        await Future<void>.delayed(const Duration(milliseconds: 50));
      });
      await tester.pump();
      expect(find.text('Downloading 0 of 2'), findsOneWidget);

      await tester.runAsync(() async {
        gate.complete(true);
        await Future<void>.delayed(const Duration(milliseconds: 100));
      });
      await tester.pump();
      expect(find.textContaining('Downloading'), findsNothing);
    });
  });
}
