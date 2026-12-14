// Covers from the lists are 60 to 226 px; the image host makes any size, so the
// picture is asked for at the size it is drawn.

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kuro_music/models/song_model.dart';
import 'package:kuro_music/services/yt_image.dart';
import 'package:kuro_music/ui/widgets/kuro_image.dart';

const _base = 'https://lh3.googleusercontent.com/abc123';

void main() {
  group('YtImage.atWidth', () {
    test('a small square cover is asked for at the wanted size', () {
      expect(YtImage.atWidth('$_base=w120-h120-l90-rj', 640), '$_base=w640-h640-l90-rj');
    });

    test('the shape is kept: a wide banner stays wide', () {
      expect(YtImage.atWidth('$_base=w544-h226', 1088), '$_base=w1088-h452');
    });

    test('a picture that is big enough is left alone', () {
      expect(YtImage.atWidth('$_base=w544-h544', 300), '$_base=w544-h544');
      expect(YtImage.atWidth('$_base=w544-h544', 544), '$_base=w544-h544');
    });

    test('an artist photo with a side size grows too', () {
      expect(
        YtImage.atWidth('https://yt3.ggpht.com/xyz=s88-c-k-c0x00ffffff-no-rj', 320),
        'https://yt3.ggpht.com/xyz=s320-c-k-c0x00ffffff-no-rj',
      );
      expect(YtImage.atWidth('https://yt3.ggpht.com/xyz=s88', 320), 'https://yt3.ggpht.com/xyz=s320');
    });

    test('nothing is asked for beyond the largest size', () {
      expect(YtImage.atWidth('$_base=w60-h60', 5000), '$_base=w${YtImage.maxPixels}-h${YtImage.maxPixels}');
    });

    test('addresses that cannot be resized come back as they were', () {
      for (final url in [
        'https://i.ytimg.com/vi/abc/hqdefault.jpg',
        'https://example.com/pic.jpg=w60-h60',
        _base,
        '',
      ]) {
        expect(YtImage.atWidth(url, 640), url, reason: url);
      }
    });
  });

  group('the cover on the phone\'s controls', () {
    SongModel song(String url) => SongModel(
      id: 'v1',
      title: 'T',
      artist: 'A',
      thumbnailUrl: url,
      duration: const Duration(minutes: 3),
    );

    test('is asked for large', () {
      expect(song('$_base=w120-h120').toMediaItem().artUri.toString(), '$_base=w544-h544');
    });

    test('a video thumbnail and a missing picture stay as they are', () {
      expect(
        song('https://i.ytimg.com/vi/v1/hqdefault.jpg').toMediaItem().artUri.toString(),
        'https://i.ytimg.com/vi/v1/hqdefault.jpg',
      );
      expect(song('').toMediaItem().artUri, isNull);
    });
  });

  group('KuroImage', () {
    String asked(WidgetTester tester) => tester.widget<CachedNetworkImage>(find.byType(CachedNetworkImage)).imageUrl;

    testWidgets('asks for the pixels it draws', (tester) async {
      tester.view.devicePixelRatio = 3;
      tester.view.physicalSize = const Size(1080, 2000);
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          home: Center(child: KuroImage('$_base=w120-h120', width: 300, height: 300)),
        ),
      );
      // 300 dp at 3x is 900 px, kept to the 64 px step.
      expect(asked(tester), '$_base=w${KuroImage.cachePixels(300, 3)}-h${KuroImage.cachePixels(300, 3)}');
    });

    testWidgets('a small tile does not ask for more than it needs', (tester) async {
      tester.view.devicePixelRatio = 2;
      tester.view.physicalSize = const Size(1000, 2000);
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          home: Center(child: KuroImage('$_base=w226-h226', width: 56, height: 56)),
        ),
      );
      expect(asked(tester), '$_base=w226-h226');
    });
  });
}
