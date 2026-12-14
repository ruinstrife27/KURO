// A downloaded song keeps its cover and details on the phone, so it looks right
// with no network: the cover is saved with the sound, found again whatever size
// of the picture is asked for, drawn from the file, and deleted with the song.

import 'dart:io';
import 'dart:typed_data';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kuro_music/models/song_model.dart';
import 'package:kuro_music/services/offline_media.dart';
import 'package:kuro_music/services/yt_image.dart';
import 'package:kuro_music/ui/widgets/kuro_image.dart';

import 'support/test_png.dart';

const _cover = 'https://lh3.googleusercontent.com/abc123=w120-h120-l90-rj';

SongModel _song(String id, {String url = _cover}) => SongModel(
  id: id,
  title: 'Choosin Texas',
  artist: 'Ella Langley',
  album: 'Dandelion',
  thumbnailUrl: url,
  duration: const Duration(minutes: 3, seconds: 49),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory dir;
  late List<String> asked;
  late Uint8List picture;

  OfflineMedia make({bool failing = false}) => OfflineMedia(
    directory: () async => dir,
    fetch: (url) async {
      asked.add(url);
      return failing ? null : picture;
    },
  );

  setUp(() {
    dir = Directory.systemTemp.createTempSync('kuro_offline_test');
    asked = [];
    picture = Uint8List.fromList(List.filled(2000, 7));
  });
  tearDown(() {
    OfflineMedia.shared = OfflineMedia();
    if (dir.existsSync()) dir.deleteSync(recursive: true);
  });

  group('YtImage.identity', () {
    test('a small and a large size of one picture are the same picture', () {
      expect(
        YtImage.identity('https://lh3.googleusercontent.com/abc123=w60-h60'),
        YtImage.identity(
          'https://lh3.googleusercontent.com/abc123=w1088-h1088-l90-rj',
        ),
      );
      expect(
        YtImage.identity('https://yt3.ggpht.com/xyz=s88-c-k'),
        YtImage.identity('https://yt3.ggpht.com/xyz=s320'),
      );
    });

    test(
      'different pictures stay different, and other hosts are untouched',
      () {
        expect(
          YtImage.identity('https://lh3.googleusercontent.com/aaa=w60-h60'),
          isNot(
            YtImage.identity('https://lh3.googleusercontent.com/bbb=w60-h60'),
          ),
        );
        const video = 'https://i.ytimg.com/vi/abc/hqdefault.jpg';
        expect(YtImage.identity(video), video);
      },
    );
  });

  group('OfflineMedia', () {
    test('saves the cover and the details next to each other', () async {
      final media = make();
      expect(await media.save(_song('v1')), isTrue);
      expect(File('${dir.path}/v1.jpg').existsSync(), isTrue);
      expect(
        File('${dir.path}/v1.json').readAsStringSync(),
        contains('Ella Langley'),
      );
      expect(
        File('${dir.path}/v1.json').readAsStringSync(),
        contains('Dandelion'),
      );
      expect(media.hasCover('v1'), isTrue);
    });

    test('the cover is fetched sharp, not at the small list size', () async {
      await make().save(_song('v1'));
      expect(
        asked.single,
        contains('=w${OfflineMedia.coverPixels}-h${OfflineMedia.coverPixels}'),
      );
    });

    test('it is found again at any size of the picture', () async {
      final media = make();
      await media.save(_song('v1'));
      final path = media.coverFor(_cover);
      expect(path, isNotNull);
      expect(
        media.coverFor('https://lh3.googleusercontent.com/abc123=w1088-h1088'),
        path,
      );
      expect(
        media.coverFor('https://lh3.googleusercontent.com/other=w120-h120'),
        isNull,
      );
      expect(media.coverFor(''), isNull);
      expect(media.coverFor(null), isNull);
    });

    test('a new start reads what was saved', () async {
      await make().save(_song('v1'));
      final fresh = make();
      expect(fresh.coverFor(_cover), isNull, reason: 'not read yet');
      await fresh.load();
      expect(fresh.coverFor(_cover), isNotNull);
      expect(fresh.hasCover('v1'), isTrue);
    });

    test('a picture that will not load does not fail the song', () async {
      final media = make(failing: true);
      expect(await media.save(_song('v1')), isFalse);
      expect(media.coverFor(_cover), isNull);
      expect(
        File('${dir.path}/v1.json').existsSync(),
        isTrue,
        reason: 'the details are kept',
      );
    });

    test('a song with no picture has nothing to fetch', () async {
      final media = make();
      expect(await media.save(_song('v1', url: '')), isTrue);
      expect(asked, isEmpty);
    });

    test('a saved cover is not fetched again', () async {
      final media = make();
      await media.save(_song('v1'));
      await media.save(_song('v1'));
      expect(asked, hasLength(1));
    });

    test('removing a song deletes both files', () async {
      final media = make();
      await media.save(_song('v1'));
      await media.remove('v1');
      expect(File('${dir.path}/v1.jpg').existsSync(), isFalse);
      expect(File('${dir.path}/v1.json').existsSync(), isFalse);
      expect(media.coverFor(_cover), isNull);
      expect(media.hasCover('v1'), isFalse);
    });

    test('prune keeps the songs still downloaded and drops the rest', () async {
      final media = make();
      await media.save(_song('v1'));
      await media.save(
        _song('v2', url: 'https://lh3.googleusercontent.com/two=w60-h60'),
      );
      await media.prune({'v1'});
      expect(File('${dir.path}/v1.jpg').existsSync(), isTrue);
      expect(File('${dir.path}/v2.jpg').existsSync(), isFalse);
      expect(File('${dir.path}/v2.json').existsSync(), isFalse);
    });

    test('backfill fills in only the covers that are missing', () async {
      final media = make();
      await media.save(_song('v1'));
      asked.clear();
      final saved = await media.backfill([
        _song('v1'),
        _song('v2', url: 'https://lh3.googleusercontent.com/two=w60-h60'),
        _song('v3', url: 'https://lh3.googleusercontent.com/three=w60-h60'),
        _song('v4', url: ''),
      ]);
      expect(saved, 2);
      expect(asked, hasLength(2));
      expect(media.hasCover('v2'), isTrue);
      expect(media.hasCover('v3'), isTrue);
    });

    test('offline, backfill saves nothing and does not throw', () async {
      final media = make(failing: true);
      expect(await media.backfill([_song('v1')]), 0);
    });

    test(
      'at start, songs saved by the last version get their covers',
      () async {
        final media = make();
        OfflineMedia.shared = media;
        OfflineMedia.attach(
          loaded: Future<void>.value(),
          ids: () => {'old1', 'old2'},
          downloaded: () => [
            _song('old1', url: 'https://lh3.googleusercontent.com/one=w60-h60'),
            _song('old2', url: 'https://lh3.googleusercontent.com/two=w60-h60'),
          ],
          settle: Duration.zero,
          allowed: () async => true,
        );
        await Future<void>.delayed(const Duration(milliseconds: 200));
        expect(media.hasCover('old1'), isTrue);
        expect(media.hasCover('old2'), isTrue);
      },
    );

    test(
      'on mobile data with Wi-Fi only on, the start leaves them for later',
      () async {
        final media = make();
        OfflineMedia.shared = media;
        OfflineMedia.attach(
          loaded: Future<void>.value(),
          ids: () => {'old1'},
          downloaded: () => [_song('old1')],
          settle: Duration.zero,
          allowed: () async => false,
        );
        await Future<void>.delayed(const Duration(milliseconds: 200));
        expect(asked, isEmpty);
        expect(media.hasCover('old1'), isFalse);
      },
    );
  });

  group('where the saved cover is used', () {
    test('the phone\'s media controls get the file, not the address', () async {
      final media = make();
      OfflineMedia.shared = media;
      await media.save(_song('v1'));
      final item = _song('v1').toMediaItem();
      expect(item.artUri?.scheme, 'file');
      expect(File.fromUri(item.artUri!).existsSync(), isTrue);
    });

    test('a song that is not downloaded keeps its web address', () {
      OfflineMedia.shared = make();
      final item = _song(
        'v9',
        url: 'https://lh3.googleusercontent.com/zzz=w120-h120',
      ).toMediaItem();
      expect(item.artUri?.scheme, 'https');
    });

    testWidgets('KuroImage draws the saved file, with no network', (
      tester,
    ) async {
      final png = (await tester.runAsync(() => makeTestPng(256, 256)))!;
      picture = png;
      final media = make();
      OfflineMedia.shared = media;
      await tester.runAsync(() => media.save(_song('v1')));
      await tester.pumpWidget(
        MaterialApp(
          home: Center(child: KuroImage(_cover, width: 120, height: 120)),
        ),
      );
      expect(find.byType(Image), findsOneWidget);
      expect(find.byType(CachedNetworkImage), findsNothing);
    });

    testWidgets('a picture with no saved cover still comes from the network', (
      tester,
    ) async {
      OfflineMedia.shared = make();
      await tester.pumpWidget(
        MaterialApp(
          home: Center(child: KuroImage(_cover, width: 120, height: 120)),
        ),
      );
      expect(find.byType(CachedNetworkImage), findsOneWidget);
    });
  });
}
