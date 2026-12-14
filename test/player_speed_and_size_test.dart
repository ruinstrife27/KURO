// Playback speed and the lyrics size: what the player remembers and how they step.
import 'package:flutter_test/flutter_test.dart';
import 'package:kuro_music/providers/player_provider.dart';
import 'package:kuro_music/services/storage_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({'kuro_smart_radio': false});
    StorageService().resetForTesting();
  });

  group('playback speed', () {
    test(
      'starts normal and steps through the choices, then round to the first',
      () async {
        final player = PlayerProvider();
        addTearDown(player.dispose);
        expect(player.playbackSpeed, 1.0);

        final seen = <double>[];
        for (var i = 0; i < PlayerProvider.speedChoices.length; i++) {
          await player.cyclePlaybackSpeed();
          seen.add(player.playbackSpeed);
        }
        expect(seen, [1.25, 1.5, 2.0, 0.75, 1.0]);
      },
    );

    test(
      'is kept inside what the player can do, and listeners hear about it',
      () async {
        final player = PlayerProvider();
        addTearDown(player.dispose);
        var heard = 0;
        player.addListener(() => heard++);

        await player.setPlaybackSpeed(9);
        expect(player.playbackSpeed, 2.0);
        await player.setPlaybackSpeed(0.1);
        expect(player.playbackSpeed, 0.5);
        expect(heard, greaterThanOrEqualTo(2));
      },
    );
  });

  group('lyrics size', () {
    test(
      'starts normal, is kept inside its three steps, and survives a restart',
      () async {
        final player = PlayerProvider();
        expect(player.lyricsSize, 1);
        await player.setLyricsSize(2);
        expect(player.lyricsSize, 2);
        await player.setLyricsSize(7);
        expect(player.lyricsSize, 2);
        await player.setLyricsSize(-3);
        expect(player.lyricsSize, 0);
        await player.setLyricsSize(2);
        player.dispose();

        final again = PlayerProvider();
        addTearDown(again.dispose);
        await Future<void>.delayed(const Duration(milliseconds: 50));
        expect(again.lyricsSize, 2);
      },
    );
  });
}
