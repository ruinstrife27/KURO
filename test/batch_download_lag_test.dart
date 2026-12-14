// Batch downloads must not make the app stutter: finished songs are written to
// storage in one go instead of once each, and fetching a song does not reload
// the whole library.

import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kuro_music/models/song_model.dart';
import 'package:kuro_music/providers/library_provider.dart';
import 'package:kuro_music/services/download_queue.dart';
import 'package:kuro_music/services/storage_service.dart';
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

  late Directory home;
  late LibraryProvider library;

  setUp(() async {
    home = await Directory.systemTemp.createTemp('kuro_lag_test');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          (call) async => home.path,
        );
    SharedPreferences.setMockInitialValues({'kuro_smart_radio': false});
    StorageService().resetForTesting();
    library = LibraryProvider();
    await pumpEventQueue(times: 40);
  });

  tearDown(() async {
    library.dispose();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          null,
        );
    await home.delete(recursive: true);
  });

  void saveFile(String id) {
    final dir = Directory('${home.path}/kuro_cache')..createSync(recursive: true);
    File('${dir.path}/$id.m4a').writeAsBytesSync(List.filled(2048, 1));
  }

  test('a deferred save lists the song at once and writes storage later, once',
      () async {
    for (final id in ['a', 'b', 'c']) {
      saveFile(id);
      await library.markDownloaded(_song(id), deferSave: true);
    }
    // In memory straight away...
    expect(library.downloadedSongIds, {'a', 'b', 'c'});
    // ...but nothing written yet.
    expect(await StorageService().loadDownloadedSongs(), isEmpty);

    await library.flushDownloadedSongs();
    final saved = await StorageService().loadDownloadedSongs();
    expect(saved.map((s) => s.id).toSet(), {'a', 'b', 'c'});
  });

  test('a normal save still writes before it returns', () async {
    saveFile('a');
    await library.markDownloaded(_song('a'));
    expect((await StorageService().loadDownloadedSongs()).map((s) => s.id), [
      'a',
    ]);
  });

  test('deleting a download first saves the ones still waiting to be saved',
      () async {
    for (final id in ['a', 'b']) {
      saveFile(id);
      await library.markDownloaded(_song(id), deferSave: true);
    }
    await library.deleteDownload('a');
    final saved = await StorageService().loadDownloadedSongs();
    expect(saved.map((s) => s.id), ['b']);
  });

  test('the save fires by itself after the delay', () async {
    saveFile('a');
    await library.markDownloaded(_song('a'), deferSave: true);
    await Future<void>.delayed(
      LibraryProvider.downloadSaveDelay + const Duration(milliseconds: 300),
    );
    expect((await StorageService().loadDownloadedSongs()).map((s) => s.id), [
      'a',
    ]);
  });

  test('fetching a song does not reload the library', () async {
    final queue = DownloadQueue(
      loadSaved: () async => [],
      persist: (_) async {},
      limit: () async => 1,
    )..useLibrary(library);
    addTearDown(queue.dispose);
    await library.markDownloaded(_song('x')); // already on the phone: no fetch work
    var notified = 0;
    library.addListener(() => notified++);

    queue.enqueue([_song('x')]);
    // 'x' is skipped by callers, so force it through the fetch directly.
    final ok = await queue.fetch!(_song('x'), DownloadHandle((_) {}));
    await pumpEventQueue(times: 20);

    expect(ok, isTrue);
    expect(library.isLoading, isFalse);
    expect(notified, 0, reason: 'no reload, so no "loading" flip');
  });
}
