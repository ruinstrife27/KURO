// The equalizer reaches the sound: the five page gains are spread over a
// phone's own bands, and the player sends the switch and gains to the engine
// when they change, when saved values arrive, and once audio is loaded.

import 'package:flutter_test/flutter_test.dart';
import 'package:kuro_music/models/song_model.dart';
import 'package:kuro_music/providers/player_provider.dart';
import 'package:kuro_music/services/audio_equalizer.dart';
import 'package:kuro_music/services/storage_service.dart';
import 'package:kuro_music/utils/constants.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Engine implements EqualizerEngine {
  _Engine({this.supported = true});

  @override
  final bool supported;

  final calls = <({bool enabled, List<double> gains})>[];

  @override
  Future<void> apply({
    required bool enabled,
    required List<double> gains,
    double boostDb = 0.0,
  }) async => calls.add((enabled: enabled, gains: gains));
}

SongModel _song(int i) => SongModel(
  id: 's$i',
  title: 'Song $i',
  artist: 'Artist $i',
  thumbnailUrl: '',
  duration: const Duration(minutes: 3),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('mapEqualizerGains', () {
    const gains = [6.0, 3.0, 0.0, -1.0, -2.0];

    test(
      'a phone with the same five bands gets the page gains as they are',
      () {
        final mapped = mapEqualizerGains(
          gains,
          const [60, 230, 910, 3600, 14000],
          min: -15,
          max: 15,
        );
        expect(mapped, gains);
      },
    );

    test('a phone with more bands gets values between its neighbours', () {
      final mapped = mapEqualizerGains(
        gains,
        const [60, 120, 230, 500, 910, 3600, 14000],
        min: -15,
        max: 15,
      );
      expect(mapped.length, 7);
      expect(mapped[1], inExclusiveRange(3.0, 6.0));
      expect(mapped[3], inExclusiveRange(0.0, 3.0));
    });

    test('a phone with three bands still follows the shape', () {
      final mapped = mapEqualizerGains(
        gains,
        const [60, 910, 14000],
        min: -15,
        max: 15,
      );
      expect(mapped, [6.0, 0.0, -2.0]);
    });

    test('frequencies outside the page take the nearest edge', () {
      final mapped = mapEqualizerGains(
        gains,
        const [30, 20000],
        min: -15,
        max: 15,
      );
      expect(mapped, [6.0, -2.0]);
    });

    test('gains are held inside the range the phone reports', () {
      final mapped = mapEqualizerGains(
        const [10, -10, 10, -10, 10],
        const [60, 230, 910, 3600, 14000],
        min: -6,
        max: 6,
      );
      expect(mapped, [6.0, -6.0, 6.0, -6.0, 6.0]);
    });
  });

  group('the player and the engine', () {
    late _Engine engine;
    late PlayerProvider player;

    PlayerProvider make(_Engine e) => PlayerProvider(
      hooks: PlayerTestHooks(
        equalizer: e,
        loadAudio: (song, isStale, progress) async => true,
        loadStallTimeout: const Duration(hours: 1),
        recommendNext: (current, queue) async => null,
      ),
    );

    setUp(() {
      SharedPreferences.setMockInitialValues({});
      StorageService().resetForTesting();
      engine = _Engine();
      player = make(engine);
    });

    tearDown(() => player.dispose());

    test('switching on sends the switch with the saved gains', () async {
      await player.setEqualizerEnabled(true);
      expect(engine.calls.last.enabled, isTrue);
      await player.setEqualizerEnabled(false);
      expect(engine.calls.last.enabled, isFalse);
    });

    test('a preset sends its five gains', () async {
      await player.setEqualizerEnabled(true);
      await player.setEqualizerPreset('Bass Boost');
      expect(
        engine.calls.last.gains,
        PlayerProvider.equalizerPresets['Bass Boost'],
      );
      expect(engine.calls.last.enabled, isTrue);
    });

    test(
      'moving one band sends the whole set and marks the preset Custom',
      () async {
        await player.setEqualizerEnabled(true);
        await player.setEqualizerBandGain(2, 7.5);
        expect(engine.calls.last.gains, [0.0, 0.0, 7.5, 0.0, 0.0]);
        expect(player.equalizerPreset, 'Custom');
      },
    );

    test('the page tells at once, before saving is done', () async {
      var told = 0;
      player.addListener(() => told++);
      final before = told;
      final saving = player.setEqualizerBandGain(0, 4);
      expect(told, greaterThan(before));
      expect(player.equalizerBands[0], 4);
      await saving;
    });

    test('saved values are sent when they are read at start', () async {
      // Let the player made in setUp finish reading its own (empty) values.
      await pumpEventQueue(times: 40);
      SharedPreferences.setMockInitialValues({
        AppConstants.keyEqualizerEnabled: true,
        AppConstants.keyEqualizerPreset: 'Rock',
        AppConstants.keyEqualizerBands: ['3.0', '2.0', '0.5', '1.0', '2.5'],
      });
      StorageService().resetForTesting();
      final e = _Engine();
      final fresh = make(e);
      addTearDown(fresh.dispose);
      await pumpEventQueue(times: 40);
      expect(fresh.isEqualizerEnabled, isTrue);
      expect(e.calls, isNotEmpty);
      expect(e.calls.last.enabled, isTrue);
      expect(e.calls.last.gains, [3.0, 2.0, 0.5, 1.0, 2.5]);
    });

    test('the first song to be ready sends the gains again', () async {
      await player.setEqualizerEnabled(true);
      await player.setEqualizerPreset('Rock');
      engine.calls.clear();
      await player.playSong(
        _song(1),
        newQueue: [_song(1), _song(2)],
        label: 'test',
      );
      await pumpEventQueue(times: 40);
      expect(engine.calls, isNotEmpty);
      expect(engine.calls.last.enabled, isTrue);
      expect(engine.calls.last.gains, PlayerProvider.equalizerPresets['Rock']);
    });

    test('a phone without an equalizer says so', () async {
      final none = make(_Engine(supported: false));
      addTearDown(none.dispose);
      expect(none.equalizerSupported, isFalse);
      expect(player.equalizerSupported, isTrue);
    });
  });
}
