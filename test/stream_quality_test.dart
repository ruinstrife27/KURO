// How the Stream quality setting orders the audio streams a song offers, and
// that the version shown in the app is the one in pubspec.yaml.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kuro_music/services/stream_quality.dart';
import 'package:kuro_music/ui/screens/settings_screen.dart';

// (itag, bits per second) of what YouTube usually offers for a song.
const _offer = <(int, int)>[
  (139, 48000),
  (249, 50000),
  (250, 70000),
  (140, 130000),
  (251, 135000),
];

List<int> _order(String quality, [List<(int, int)> offer = _offer]) => [
  for (final s in StreamQuality.order(offer, quality, (s) => s.$2)) s.$1,
];

void main() {
  group('StreamQuality.order', () {
    test('high starts with the highest rate', () {
      expect(_order('high'), [251, 140, 250, 249, 139]);
    });

    test('standard starts near 128 kbps, then lower ones, then higher', () {
      expect(_order('standard').first, anyOf(140, 251));
      expect(_order('standard').sublist(0, 2).toSet(), {140, 251});
      expect(_order('standard').sublist(2), [250, 249, 139]);
    });

    test('low starts with the best stream that is about 64 kbps or less', () {
      expect(_order('low'), [250, 249, 139, 140, 251]);
    });

    test('when everything is above the aim, the lightest comes first', () {
      expect(_order('low', const [(140, 130000), (251, 135000)]), [140, 251]);
    });

    test('an unknown word means standard, and nothing is lost', () {
      expect(_order('???'), _order('standard'));
      expect(_order('low').toSet(), _offer.map((e) => e.$1).toSet());
    });

    test('nothing saved means standard, and a saved high stays high', () {
      expect(StreamQuality.normalise(null), StreamQuality.standard);
      expect(StreamQuality.normalise('???'), StreamQuality.standard);
      expect(StreamQuality.normalise('high'), StreamQuality.high);
      expect(StreamQuality.normalise('low'), StreamQuality.low);
    });

    test('an empty list stays empty', () {
      expect(_order('standard', const []), isEmpty);
    });

    test('equal rates keep the order the service gave', () {
      expect(_order('high', const [(1, 100), (2, 100), (3, 100)]), [1, 2, 3]);
    });
  });

  group('StreamQuality.playOrder', () {
    // (itag, bits per second): 18 carries a picture and opens with one plain
    // request; the others are sound only and answer a plain request with 403.
    List<int> play(
      String quality,
      List<(int, int)> open,
      List<(int, int)> sound,
    ) => [
      for (final s in StreamQuality.playOrder<(int, int)>(
        openable: open,
        soundOnly: sound,
        quality: quality,
        bitsPerSecond: (s) => s.$2,
      ))
        s.$1,
    ];

    test('the stream that opens at once comes before every sound-only one', () {
      for (final quality in ['low', 'standard', 'high']) {
        expect(
          play(quality, const [(18, 300000)], _offer).first,
          18,
          reason: quality,
        );
      }
    });

    test('sound-only streams follow in the order the setting asks for', () {
      expect(play('high', const [(18, 300000)], _offer), [
        18,
        251,
        140,
        250,
        249,
        139,
      ]);
      expect(
        play('standard', const [(18, 300000)], _offer).sublist(1, 3).toSet(),
        {140, 251},
      );
    });

    test('the lightest openable stream is tried first', () {
      expect(play('high', const [(22, 900000), (18, 300000)], const []), [
        18,
        22,
      ]);
    });

    test('without an openable stream the sound-only ones are all there is', () {
      expect(play('high', const [], _offer).first, 251);
      expect(play('high', const [], const []), isEmpty);
    });
  });

  test('the version in the app is the version in pubspec.yaml', () {
    final pubspec = File('pubspec.yaml').readAsStringSync();
    final version = RegExp(
      r'^version:\s*([0-9.]+)',
      multiLine: true,
    ).firstMatch(pubspec)?.group(1);
    expect(kuroVersion, version);
  });
}
