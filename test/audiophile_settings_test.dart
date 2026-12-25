import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kuro_music/models/audio_stream_spec.dart';
import 'package:kuro_music/models/song_model.dart';
import 'package:kuro_music/providers/player_provider.dart';
import 'package:kuro_music/services/audio_equalizer.dart';
import 'package:kuro_music/services/audio_focus_service.dart';
import 'package:kuro_music/services/library_backup.dart';
import 'package:kuro_music/services/storage_service.dart';
import 'package:kuro_music/services/stream_quality.dart';
import 'package:kuro_music/services/web_remix_player_client.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _RecordingEqualizer implements EqualizerEngine {
  @override
  bool get supported => true;

  bool lastEnabled = false;
  List<double> lastGains = const [0, 0, 0, 0, 0];
  double lastBoostDb = 0.0;

  @override
  Future<void> apply({
    required bool enabled,
    required List<double> gains,
    double boostDb = 0.0,
  }) async {
    lastEnabled = enabled;
    lastGains = List<double>.of(gains);
    lastBoostDb = boostDb;
  }
}

SongModel _song(String id, {String title = 'Track'}) => SongModel(
  id: id,
  title: title,
  artist: 'Artist',
  thumbnailUrl: '',
  duration: const Duration(minutes: 3, seconds: 20),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({'kuro_smart_radio': false});
    StorageService().resetForTesting();
    AudioFocusService.lastConfiguredMode = null;
  });

  group('AudioStreamSpec & LoudnessNormalizer', () {
    test('parses Opus, AAC and muxed itag specs accurately', () {
      final opus = AudioStreamSpec.fromItagAndMime(
        itag: 251,
        mimeType: 'audio/webm; codecs="opus"',
        bitrateBps: 162100,
        sampleRateHz: 48000,
        loudnessDb: 3.4,
      );
      expect(opus.codec, 'Opus');
      expect(opus.container, 'WebM');
      expect(opus.bitrateKbps, 160);
      expect(opus.sampleRateHz, 48000);
      expect(opus.isPureHighBitrate, isTrue);
      expect(opus.badgeLabel, 'OPUS · 160 kbps');
      expect(opus.formatLabel, 'Opus · WebM');
      expect(opus.qualityLabel, '160 kbps · 48 kHz');

      final muxed = AudioStreamSpec.fromItagAndMime(
        itag: 18,
        mimeType: 'video/mp4; codecs="avc1.42001E, mp4a.40.2"',
        bitrateBps: 450000,
      );
      expect(muxed.codec, 'AAC');
      expect(muxed.bitrateKbps, 96);
      expect(muxed.isAudioOnly, isFalse);
      expect(muxed.isPureHighBitrate, isFalse);
      expect(muxed.formatLabel, 'AAC · MP4 (muxed)');
    });

    test('LoudnessNormalizer attenuates loud tracks without boosting quiet ones', () {
      expect(LoudnessNormalizer.gainFor(null), 1.0);
      expect(LoudnessNormalizer.gainFor(-4.2), 1.0);
      expect(LoudnessNormalizer.gainFor(0.0), 1.0);
      // +6 dB should attenuate by ~0.501
      expect(LoudnessNormalizer.gainFor(6.0), closeTo(0.501187, 0.001));
    });
  });

  group('StreamQuality pure audio priority & codec preference', () {
    final muxed18 = WebRemixStream(
      tag: 18,
      url: Uri.parse('https://rr1---sn.googlevideo.com/videoplayback?itag=18'),
      mimeType: 'video/mp4',
      isMuxed: true,
      bitrate: 380000,
    );
    final opus251 = WebRemixStream(
      tag: 251,
      url: Uri.parse('https://rr1---sn.googlevideo.com/videoplayback?itag=251'),
      mimeType: 'audio/webm; codecs="opus"',
      isMuxed: false,
      bitrate: 160000,
    );
    final aac140 = WebRemixStream(
      tag: 140,
      url: Uri.parse('https://rr1---sn.googlevideo.com/videoplayback?itag=140'),
      mimeType: 'audio/mp4; codecs="mp4a.40.2"',
      isMuxed: false,
      bitrate: 128000,
    );
    final aac139 = WebRemixStream(
      tag: 139,
      url: Uri.parse('https://rr1---sn.googlevideo.com/videoplayback?itag=139'),
      mimeType: 'audio/mp4; codecs="mp4a.40.2"',
      isMuxed: false,
      bitrate: 48000,
    );

    test('playOrder honors preferPureAudio and Opus vs AAC preference without promoting 48k over 160k', () {
      // Default fast-start: muxed 18 goes first
      final fast = StreamQuality.playOrder<WebRemixStream>(
        openable: [muxed18],
        soundOnly: [aac139, aac140, opus251],
        quality: StreamQuality.high,
        bitsPerSecond: (s) => s.bitrate,
      );
      expect(fast.first.tag, 18);

      // Pure audio + Opus preferred: 251 first, then 140, then 139, then 18
      final pureOpus = StreamQuality.playOrder<WebRemixStream>(
        openable: [muxed18],
        soundOnly: [aac139, aac140, opus251],
        quality: StreamQuality.high,
        bitsPerSecond: (s) => s.bitrate,
        preferPureAudio: true,
        isPreferredCodec: (s) => s.isOpus,
      );
      expect(pureOpus.map((s) => s.tag).toList(), [251, 140, 139, 18]);

      // Pure audio + AAC preferred: 140 (128k AAC) beats 251 (160k Opus), while
      // 139 (48k AAC) stays behind 251!
      final pureAac = StreamQuality.playOrder<WebRemixStream>(
        openable: [muxed18],
        soundOnly: [aac139, aac140, opus251],
        quality: StreamQuality.high,
        bitsPerSecond: (s) => s.bitrate,
        preferPureAudio: true,
        isPreferredCodec: (s) => !s.isOpus,
      );
      expect(pureAac.map((s) => s.tag).toList(), [140, 251, 139, 18]);
    });

    test('download ordering tries pure audio first and keeps itag 18 as fallback', () {
      final remix = WebRemixLookupResult(
        muxed: [muxed18],
        audioOnly: [aac139, aac140, opus251],
      );
      final ordered = StorageService().orderWebRemixDownloadsForTesting(
        remix,
        StreamQuality.high,
        codecPref: AudioCodecPreference.opus,
      );
      expect(ordered.map((s) => s.tag).toList(), [251, 140, 18]);
    });
  });

  group('StorageService upgrade detection', () {
    late Directory tempDir;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('kuro_upgrade_test');
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
            const MethodChannel('plugins.flutter.io/path_provider'),
            (call) async => tempDir.path,
          );
    });

    tearDown(() async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
            const MethodChannel('plugins.flutter.io/path_provider'),
            null,
          );
      if (await tempDir.exists()) await tempDir.delete(recursive: true);
    });

    test('flags older muxed downloads for upgrade and skips pure high-bitrate Opus', () async {
      final storage = StorageService();
      final cacheDir = (await storage.getAudioCacheDirectory())!;

      // Old large muxed .m4a (~10 MB for 200s = 400 kbps total -> inferred 96 kbps muxed)
      await File('${cacheDir.path}/old_muxed.m4a').writeAsBytes(
        List<int>.filled(10 * 1024 * 1024, 1),
      );

      // Pure high-bitrate Opus download with persisted spec
      await File('${cacheDir.path}/pure_hi.opus').writeAsBytes(
        List<int>.filled(4 * 1024 * 1024, 2),
      );
      await storage.saveDownloadedStreamSpec(
        'pure_hi',
        AudioStreamSpec.fromItagAndMime(itag: 251),
      );

      final upgradeable = await storage.findUpgradeableDownloads([
        _song('old_muxed'),
        _song('pure_hi'),
      ]);
      expect(upgradeable.map((s) => s.id).toList(), ['old_muxed']);
    });
  });

  group('PlayerProvider audiophile DSP, normalization, pitch & focus', () {
    test('composes loudness normalization, anti-clipping headroom, positive preamp, pitch, and custom presets', () async {
      final volumes = <double>[];
      final pitches = <double>[];
      final eq = _RecordingEqualizer();

      final player = PlayerProvider(
        hooks: PlayerTestHooks(
          equalizer: eq,
          loadAudio: (s, isStale, progress) async => true,
          loadStallTimeout: const Duration(hours: 1),
          setVolume: (v) async => volumes.add(v),
          setPitch: (p) async => pitches.add(p),
          streamSpecFor: (s) => AudioStreamSpec.fromItagAndMime(
            itag: 251,
            loudnessDb: 6.0, // +6 dB loud master -> ~0.501 gain
          ),
        ),
      );
      addTearDown(player.dispose);

      await player.playSong(_song('loud_track'));
      expect(player.activeStreamSpec?.codec, 'Opus');

      // Enable volume normalization -> attenuates +6 dB track to ~0.501
      await player.setVolumeNormalization(true);
      expect(volumes.last, closeTo(0.501187, 0.002));

      // Enable EQ with Bass Boost (+6 dB peak) + Prevent clipping -> additional -6 dB headroom (~0.501 * ~0.501 = ~0.251)
      await player.setEqualizerEnabled(true);
      await player.setEqualizerPreset('Bass Boost');
      expect(player.effectiveEqualizerPreampDb, closeTo(-6.0, 0.01));
      expect(volumes.last, closeTo(0.251188, 0.002));

      // Flat EQ with +4 dB preamp -> routes boostDb 4.0 to hardware LoudnessEnhancer
      await player.setEqualizerPreset('Flat');
      await player.setEqualizerPreampDb(4.0);
      expect(eq.lastBoostDb, closeTo(4.0, 0.01));

      // Save and backup custom EQ preset
      await player.setEqualizerBandGain(0, 3.5);
      await player.setEqualizerBandGain(4, 2.0);
      expect(await player.saveCustomEqualizerPreset('Flat'), isFalse);
      expect(await player.saveCustomEqualizerPreset('My IEMs'), isTrue);
      expect(player.equalizerPreset, 'My IEMs');
      expect(player.customEqualizerPresets['My IEMs'], [3.5, 0, 0, 0, 2.0]);

      final backup = await LibraryBackup.export(appVersion: '1.1.2');
      expect(backup, contains('My IEMs'));

      await player.deleteCustomEqualizerPreset('My IEMs');
      expect(player.customEqualizerPresets, isEmpty);

      // Natural pitch links speed to pitch
      await player.setPlaybackSpeed(1.25);
      expect(pitches.last, 1.0);
      await player.setNaturalPitch(true);
      expect(pitches.last, 1.25);
      await player.setNaturalPitch(false);
      expect(pitches.last, 1.0);

      // Audio focus mode updates AudioFocusService
      await player.setAudioFocusMode(AudioFocusMode.pause);
      expect(AudioFocusService.lastConfiguredMode, AudioFocusMode.pause);
    });
  });
}
