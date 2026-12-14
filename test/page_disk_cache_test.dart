// PageDiskCache on its own, and artist/album pages through the client with a
// disk copy: reused while fresh, refreshed when old, shown when offline.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:kuro_music/services/page_disk_cache.dart';
import 'package:kuro_music/services/yt_music_next_client.dart';

String _fixtureText(String name) => File('test/fixtures/$name').readAsStringSync();

const _page = '''
<html><script>ytcfg.set({"INNERTUBE_API_KEY":"test-key","INNERTUBE_CONTEXT_CLIENT_VERSION":"1.20260101.00.00","VISITOR_DATA":"visitor-1"});</script></html>
''';

const _rexId = 'UCRI-Ds5eY70A4oeHggAFBbg';

class _Fake {
  final List<Map<String, dynamic>> posts = [];
  bool offline = false;

  MockClient get client => MockClient((request) async {
        if (offline) throw const SocketException('offline');
        if (request.method == 'GET') return http.Response(_page, 200);
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        posts.add(body);
        final id = body['browseId'] as String;
        final fixture = id.startsWith('MPRE') ? 'yt_browse_album.json' : 'yt_browse_artist_full.json';
        // The real service adds a per-session context to every answer.
        final json = jsonDecode(_fixtureText(fixture)) as Map<String, dynamic>;
        json['responseContext'] = {'visitorData': 'SECRET-VISITOR'};
        return http.Response.bytes(utf8.encode(jsonEncode(json)), 200, headers: {'content-type': 'application/json'});
      });
}

void main() {
  late Directory dir;
  late PageDiskCache cache;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('kuro_pages_test');
    cache = PageDiskCache(directory: () async => dir, maxFiles: 3);
  });

  tearDown(() async {
    await cache.flush();
    if (await dir.exists()) await dir.delete(recursive: true);
  });

  YtMusicNextClient client(_Fake fake) => YtMusicNextClient(
        httpClient: fake.client,
        timeout: const Duration(seconds: 2),
        retryDelay: Duration.zero,
        diskCache: cache,
      );

  /// The client saves pages in the background; waits until [key] has been.
  Future<void> saved(String key) async {
    for (var i = 0; i < 200; i++) {
      if (await cache.read(key) != null) return;
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    fail('$key was never saved');
  }

  Future<void> age(String key, Duration by) async {
    final file = File('${dir.path}${Platform.pathSeparator}${PageDiskCache.fileNameFor(key)}');
    await file.setLastModified(DateTime.now().subtract(by));
  }

  group('PageDiskCache', () {
    test('reads back what was written', () async {
      await cache.write('artist:UC1', {'a': 1});
      expect(await cache.read('artist:UC1'), {'a': 1});
      expect(await cache.read('artist:other'), isNull);
    });

    test('does not keep the per-session context', () async {
      await cache.write('artist:UC1', {'a': 1, 'responseContext': {'visitorData': 'x'}});
      expect(await cache.read('artist:UC1'), {'a': 1});
      final text = await File('${dir.path}${Platform.pathSeparator}${PageDiskCache.fileNameFor('artist:UC1')}').readAsString();
      expect(text, isNot(contains('visitorData')));
    });

    test('a copy older than maxAge is not returned, but is without a limit', () async {
      await cache.write('album:MPRE1', {'a': 1});
      await age('album:MPRE1', const Duration(hours: 7));
      expect(await cache.read('album:MPRE1', maxAge: const Duration(hours: 6)), isNull);
      expect(await cache.read('album:MPRE1'), {'a': 1});
    });

    test('a damaged or non-object file reads as nothing', () async {
      File('${dir.path}${Platform.pathSeparator}${PageDiskCache.fileNameFor('artist:bad')}').writeAsStringSync('{not json');
      File('${dir.path}${Platform.pathSeparator}${PageDiskCache.fileNameFor('artist:list')}').writeAsStringSync('[1,2]');
      expect(await cache.read('artist:bad'), isNull);
      expect(await cache.read('artist:list'), isNull);
    });

    test('keeps only the newest maxFiles pages', () async {
      for (var i = 1; i <= 5; i++) {
        await cache.write('artist:$i', {'n': i});
        await age('artist:$i', Duration(minutes: 10 - i));
      }
      await cache.write('artist:6', {'n': 6});
      final names = dir.listSync().map((e) => e.path.split(Platform.pathSeparator).last).toSet();
      expect(names, hasLength(3));
      expect(await cache.read('artist:6'), {'n': 6});
      expect(await cache.read('artist:1'), isNull);
    });

    test('keys with odd characters make safe file names', () {
      expect(PageDiskCache.fileNameFor('artist:UC-1_x'), 'artist_UC-1_x.json');
      expect(PageDiskCache.fileNameFor('../../etc'), '______etc.json');
    });

    test('a storage failure is swallowed', () async {
      final broken = PageDiskCache(directory: () async => throw const FileSystemException('no storage'));
      await broken.write('artist:x', {'a': 1});
      expect(await broken.read('artist:x'), isNull);
    });
  });

  group('artist pages with a disk copy', () {
    test('the first open is saved without the session context', () async {
      final fake = _Fake();
      final profile = await client(fake).artistProfile(_rexId);
      expect(profile.name, 'Rex Orange County');
      await saved('artist:$_rexId');

      final onDisk = await cache.read('artist:$_rexId');
      expect(onDisk!.containsKey('responseContext'), isFalse);
    });

    test('after a restart a fresh copy is used with no request at all', () async {
      final first = _Fake();
      await client(first).artistProfile(_rexId);
      await saved('artist:$_rexId');

      final second = _Fake();
      final profile = await client(second).artistProfile(_rexId);
      expect(profile.name, 'Rex Orange County');
      expect(profile.topSongs, isNotEmpty);
      expect(second.posts, isEmpty);
    });

    test('an old copy is refreshed from the service', () async {
      await client(_Fake()).artistProfile(_rexId);
      await saved('artist:$_rexId');
      await age('artist:$_rexId', const Duration(hours: 7));

      final second = _Fake();
      await client(second).artistProfile(_rexId);
      expect(second.posts, hasLength(1));
      // Written again, so it is young once more.
      for (var i = 0; i < 200 && await cache.read('artist:$_rexId', maxAge: const Duration(hours: 1)) == null; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
    });

    test('offline, an old copy is still shown', () async {
      await client(_Fake()).artistProfile(_rexId);
      await saved('artist:$_rexId');
      await age('artist:$_rexId', const Duration(days: 20));

      final offline = _Fake()..offline = true;
      final profile = await client(offline).artistProfile(_rexId);
      expect(profile.name, 'Rex Orange County');
    });

    test('offline with nothing saved is still an error', () async {
      final offline = _Fake()..offline = true;
      await expectLater(client(offline).artistProfile(_rexId), throwsA(isA<YtMusicNextException>()));
    });

    test('a damaged copy is ignored and the page is fetched', () async {
      File('${dir.path}${Platform.pathSeparator}${PageDiskCache.fileNameFor('artist:$_rexId')}').writeAsStringSync('oops');
      final fake = _Fake();
      final profile = await client(fake).artistProfile(_rexId);
      expect(profile.name, 'Rex Orange County');
      expect(fake.posts, hasLength(1));
      await saved('artist:$_rexId');
    });

    test('a copy that is not an artist page is ignored', () async {
      await cache.write('artist:$_rexId', {'unrelated': true});
      final fake = _Fake();
      final profile = await client(fake).artistProfile(_rexId);
      expect(profile.name, 'Rex Orange County');
      expect(fake.posts, hasLength(1));
      for (var i = 0; i < 200 && !(await cache.read('artist:$_rexId') ?? {}).containsKey('contents'); i++) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
    });

    test('albums are kept the same way', () async {
      await client(_Fake()).album('MPREb_2cAbYSqcD5J');
      await saved('album:MPREb_2cAbYSqcD5J');

      final offline = _Fake()..offline = true;
      final album = await client(offline).album('MPREb_2cAbYSqcD5J');
      expect(album.tracks, isNotEmpty);
      expect(offline.posts, isEmpty);
    });
  });
}
