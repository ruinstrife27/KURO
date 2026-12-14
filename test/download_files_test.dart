// Saving a song to the phone: the file appears whole or not at all, a dropped
// connection leaves nothing playable behind, and "Clear cache" leaves the
// listener's downloads alone.

import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';
import 'package:kuro_music/models/song_model.dart';
import 'package:kuro_music/services/storage_service.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:youtube_explode_dart/youtube_explode_dart.dart';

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
  late HttpServer server;
  late StorageService storage;
  late YoutubeExplode offlineClient;

  String url(String path) => 'http://${server.address.host}:${server.port}$path';

  Directory audioDir() => Directory('${home.path}/kuro_cache');

  setUpAll(() {
    // The test binding answers every request itself; the local server needs the real client.
    HttpOverrides.global = null;
  });

  setUp(() async {
    home = await Directory.systemTemp.createTemp('kuro_dl_test');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          (call) async => home.path,
        );
    SharedPreferences.setMockInitialValues({});
    storage = StorageService()..resetForTesting();

    // The song's own streams are never reachable here (a closed client fails
    // at once instead of retrying for seconds), so the plain addresses are
    // what gets used.
    offlineClient = YoutubeExplode(
      httpClient: YoutubeHttpClient(
        MockClient((_) async => throw const SocketException('offline')),
      ),
    )..close();

    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) async {
      final response = request.response;
      switch (request.uri.path) {
        case '/good':
          final body = List<int>.filled(20000, 7);
          response.contentLength = body.length;
          response.add(body);
          await response.close();
        case '/dropped':
          // Promises 30000 bytes, delivers 12000 and hangs up.
          final socket = await response.detachSocket(writeHeaders: false);
          socket.write('HTTP/1.1 200 OK\r\ncontent-length: 30000\r\n\r\n');
          socket.add(List<int>.filled(12000, 7));
          await socket.flush();
          socket.destroy();
        case '/tiny':
          const body = 'not found';
          response.contentLength = body.length;
          response.write(body);
          await response.close();
        default:
          response.statusCode = 404;
          await response.close();
      }
    });
  });

  tearDown(() async {
    await server.close(force: true);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          null,
        );
    await home.delete(recursive: true);
  });

  Future<String?> save(
    List<String> urls, {
    void Function(double)? onProgress,
    bool Function()? isCancelled,
  }) => storage.downloadSong(
    songId: 'abcdefghijk',
    client: offlineClient,
    fallbackUrls: () async => urls,
    onProgress: onProgress,
    isCancelled: isCancelled,
  );

  List<String> names() => audioDir().existsSync()
      ? [for (final f in audioDir().listSync()) f.uri.pathSegments.last]
      : [];

  test('a whole song is renamed into place and progress reaches 1', () async {
    final seen = <double>[];
    final path = await save([url('/good')], onProgress: seen.add);

    expect(path, endsWith('abcdefghijk.m4a'));
    expect(File(path!).lengthSync(), 20000);
    expect(names(), ['abcdefghijk.m4a'], reason: 'no .part file is left behind');
    expect(seen.last, 1.0);
  });

  test('a song already saved whole while it played is kept, not fetched', () async {
    await audioDir().create(recursive: true);
    final copy = File('${audioDir().path}/abcdefghijk.m4a');
    await copy.writeAsBytes(List<int>.filled(30000, 3));
    var asked = false;
    final path = await storage.downloadSong(
      songId: 'abcdefghijk',
      client: offlineClient,
      fallbackUrls: () async {
        asked = true;
        return [url('/good')];
      },
    );
    expect(path, copy.path);
    expect(asked, isFalse, reason: 'nothing is fetched');
    expect(copy.lengthSync(), 30000, reason: 'the copy is kept as it was');
  });

  test('a scrap too small to be a song is fetched again', () async {
    await audioDir().create(recursive: true);
    await File('${audioDir().path}/abcdefghijk.m4a').writeAsBytes([1, 2, 3]);
    final path = await save([url('/good')]);
    expect(File(path!).lengthSync(), 20000);
  });

  test('a dropped connection leaves nothing playable behind', () async {
    final path = await save([url('/dropped')]);

    expect(path, isNull);
    expect(names(), isEmpty);
    expect(await storage.getLocalCachedPath('abcdefghijk'), isNull);
  });

  test('an error page is not kept as a song', () async {
    expect(await save([url('/tiny')]), isNull);
    expect(names(), isEmpty);
  });

  test('the next address is tried when one fails', () async {
    final path = await save([url('/missing'), url('/dropped'), url('/good')]);
    expect(path, endsWith('abcdefghijk.m4a'));
    expect(names(), ['abcdefghijk.m4a']);
  });

  test('with no addresses at all it ends cleanly', () async {
    // With no addresses at all the call still ends cleanly with null.
    expect(await save(const []), isNull);
    expect(names(), isEmpty);
  });

  test('cancelling stops the fetch and removes the half file', () async {
    var polls = 0;
    final path = await save(
      [url('/good')],
      isCancelled: () => ++polls > 1,
    );
    expect(path, isNull);
    expect(names(), isEmpty);
  });

  group('clearing the cache', () {
    setUp(() async {
      final dir = audioDir()..createSync(recursive: true);
      File('${dir.path}/kept.m4a').writeAsBytesSync(List.filled(4000, 1));
      File('${dir.path}/streamed.m4a').writeAsBytesSync(List.filled(4000, 1));
      File('${dir.path}/busy.m4a.part').writeAsBytesSync(List.filled(4000, 1));
      await storage.saveDownloadedSongs([_song('kept')]);
    });

    test('everything goes except downloads and a download in progress', () async {
      await storage.clearAudioCache();
      expect(names()..sort(), ['busy.m4a.part', 'kept.m4a']);
    });

    test('clearing only streamed songs also leaves them', () async {
      await storage.clearStreamCache();
      expect(names()..sort(), ['busy.m4a.part', 'kept.m4a']);
    });
  });
}

