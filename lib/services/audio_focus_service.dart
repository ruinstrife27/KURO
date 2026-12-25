import 'package:audio_session/audio_session.dart';
import 'package:flutter/foundation.dart';

import '../models/audio_stream_spec.dart';

/// Configures platform audio focus: either ducking volume briefly for
/// notifications/navigation or pausing playback completely.
abstract final class AudioFocusService {
  @visibleForTesting
  static String? lastConfiguredMode;

  static Future<void> apply(String rawMode) async {
    final mode = AudioFocusMode.normalise(rawMode);
    lastConfiguredMode = mode;
    if (kIsWeb) return;
    try {
      final session = await AudioSession.instance;
      if (mode == AudioFocusMode.pause) {
        await session.configure(
          const AudioSessionConfiguration(
            avAudioSessionCategory: AVAudioSessionCategory.playback,
            avAudioSessionMode: AVAudioSessionMode.defaultMode,
            androidAudioAttributes: AndroidAudioAttributes(
              contentType: AndroidAudioContentType.music,
              usage: AndroidAudioUsage.media,
            ),
            androidAudioFocusGainType: AndroidAudioFocusGainType.gain,
            androidWillPauseWhenDucked: true,
          ),
        );
      } else {
        await session.configure(const AudioSessionConfiguration.music());
      }
    } catch (_) {
      // Headless tests or desktop platforms without an audio session plugin.
    }
  }
}
