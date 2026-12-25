import 'dart:math' as math;

/// Preferred audio codec when choosing among pure audio streams or downloads.
abstract final class AudioCodecPreference {
  static const String opus = 'opus';
  static const String aac = 'aac';

  static String normalise(String? value) => value == aac ? aac : opus;
}

/// How KURO responds when another app (notifications, navigation) asks for
/// brief audio focus.
abstract final class AudioFocusMode {
  static const String duck = 'duck';
  static const String pause = 'pause';

  static String normalise(String? value) => value == pause ? pause : duck;
}

/// Technical signal-path metadata for a resolved stream or downloaded file.
class AudioStreamSpec {
  const AudioStreamSpec({
    this.codec = '',
    this.container = '',
    this.bitrateKbps,
    this.sampleRateHz,
    this.itag,
    this.loudnessDb,
    this.isAudioOnly = true,
    this.source = 'Direct',
    this.fileSizeBytes,
  });

  /// `'Opus'`, `'AAC'`, `'MP3'`, or `''` when unknown.
  final String codec;

  /// `'WebM'`, `'M4A'`, `'MP4'`, `'MP3'`, or `''` when unknown.
  final String container;

  /// Nominal or measured audio bit rate in kilobits per second (e.g. 160, 128).
  final int? bitrateKbps;

  /// Audio sample rate in hertz (e.g. 48000, 44100).
  final int? sampleRateHz;

  /// YouTube format tag when known (e.g. 251, 140, 774, 18).
  final int? itag;

  /// Track loudness offset in dB above reference (`playerConfig.audioConfig.loudnessDb`).
  final double? loudnessDb;

  /// False for progressive muxed video+audio streams such as `itag 18`.
  final bool isAudioOnly;

  /// `'Offline'`, `'Direct'`, `'Account'`, `'Cloud'`, or `'Cached'`.
  final String source;

  /// Size on disk (or known `contentLength`) in bytes.
  final int? fileSizeBytes;

  /// Builds an [AudioStreamSpec] from InnerTube format fields and known `itag`
  /// defaults.
  factory AudioStreamSpec.fromItagAndMime({
    int? itag,
    String? mimeType,
    int? bitrateBps,
    int? sampleRateHz,
    double? loudnessDb,
    bool? isAudioOnly,
    String source = 'Direct',
    int? fileSizeBytes,
  }) {
    final lowerMime = (mimeType ?? '').toLowerCase();
    final defaults = _itagDefaults(itag);
    final audioOnly =
        isAudioOnly ??
        (lowerMime.startsWith('video/')
            ? false
            : (defaults?.audioOnly ?? true));

    String codec = defaults?.codec ?? '';
    if (codec.isEmpty) {
      if (lowerMime.contains('opus') || lowerMime.contains('webm')) {
        codec = 'Opus';
      } else if (lowerMime.contains('mp4a') || lowerMime.contains('mp4')) {
        codec = 'AAC';
      } else if (lowerMime.contains('mpeg') || lowerMime.contains('mp3')) {
        codec = 'MP3';
      }
    }

    String container = defaults?.container ?? '';
    if (container.isEmpty) {
      if (lowerMime.contains('webm')) {
        container = 'WebM';
      } else if (lowerMime.startsWith('video/mp4')) {
        container = 'MP4';
      } else if (lowerMime.contains('mp4')) {
        container = audioOnly ? 'M4A' : 'MP4';
      } else if (lowerMime.contains('mpeg')) {
        container = 'MP3';
      }
    }

    //Muxed itag 18 reports total video+audio bitrate (~300-600 kbps); its audio
    //track is 96 kbps AAC, so report the audio track's real bitrate.
    int? kbps;
    if (!audioOnly && itag == 18) {
      kbps = 96;
    } else if (bitrateBps != null && bitrateBps > 0) {
      kbps = _snapBitrateKbps((bitrateBps / 1000).round());
    } else {
      kbps = defaults?.kbps;
    }

    return AudioStreamSpec(
      codec: codec,
      container: container,
      bitrateKbps: kbps,
      sampleRateHz: (sampleRateHz != null && sampleRateHz > 0)
          ? sampleRateHz
          : defaults?.sampleRateHz,
      itag: itag,
      loudnessDb: loudnessDb,
      isAudioOnly: audioOnly,
      source: source,
      fileSizeBytes: fileSizeBytes,
    );
  }

  /// Resolves an offline/cached file's spec from its file path, size, and any
  /// persisted metadata from download time.
  factory AudioStreamSpec.fromLocalFile(
    String path, {
    int? fileSizeBytes,
    AudioStreamSpec? saved,
    Duration? duration,
  }) {
    final lower = path.toLowerCase();
    final isOpus = lower.endsWith('.opus') || lower.endsWith('.webm');
    final isMp3 = lower.endsWith('.mp3');

    final codec = saved != null && saved.codec.isNotEmpty
        ? saved.codec
        : (isOpus ? 'Opus' : (isMp3 ? 'MP3' : 'AAC'));
    final container = saved != null && saved.container.isNotEmpty
        ? saved.container
        : (isOpus ? 'WebM' : (isMp3 ? 'MP3' : 'M4A'));
    final sampleRate =
        saved?.sampleRateHz ?? (codec == 'Opus' ? 48000 : 44100);

    int? kbps = saved?.bitrateKbps;
    final audioOnly = saved?.isAudioOnly ?? isOpus;
    if (kbps == null &&
        fileSizeBytes != null &&
        fileSizeBytes > 0 &&
        duration != null &&
        duration.inSeconds > 10) {
      final rawKbps = ((fileSizeBytes * 8) / duration.inSeconds / 1000).round();
      // A >300 kbps .m4a without saved spec is a muxed video+audio itag 18 file.
      if (!isOpus && rawKbps > 280) {
        kbps = 96;
      } else {
        kbps = _snapBitrateKbps(rawKbps);
      }
    }

    return AudioStreamSpec(
      codec: codec,
      container: container,
      bitrateKbps: kbps,
      sampleRateHz: sampleRate,
      itag: saved?.itag,
      loudnessDb: saved?.loudnessDb,
      isAudioOnly: audioOnly && !(kbps == 96 && saved == null && !isOpus),
      source: 'Offline',
      fileSizeBytes: fileSizeBytes ?? saved?.fileSizeBytes,
    );
  }

  /// True when this is a pure audio-only high-bitrate stream (>= 120 kbps),
  /// used to identify older muxed (`itag 18`) or low-bitrate downloads that can
  /// be upgraded.
  bool get isPureHighBitrate => isAudioOnly && (bitrateKbps ?? 0) >= 120;

  /// Short pill text shown beneath the Now Playing seek bar.
  String get badgeLabel {
    final parts = <String>[
      if (source == 'Offline') 'OFFLINE',
      if (codec.isNotEmpty) codec.toUpperCase(),
      if (bitrateKbps != null && bitrateKbps! > 0) '$bitrateKbps kbps',
    ];
    if (parts.isEmpty) return source.toUpperCase();
    return parts.join(' · ');
  }

  /// Human-readable codec + container for Song Info (e.g. `"Opus · WebM"`).
  String get formatLabel {
    if (codec.isEmpty && container.isEmpty) return 'Unknown';
    final base = [
      if (codec.isNotEmpty) codec,
      if (container.isNotEmpty && container.toLowerCase() != codec.toLowerCase())
        container,
    ].join(' · ');
    return isAudioOnly ? base : '$base (muxed)';
  }

  /// Human-readable bitrate + sample rate (e.g. `"160 kbps · 48 kHz"`).
  String? get qualityLabel {
    final parts = <String>[
      if (bitrateKbps != null && bitrateKbps! > 0) '$bitrateKbps kbps',
      if (sampleRateHz != null && sampleRateHz! > 0)
        _formatSampleRate(sampleRateHz!),
    ];
    return parts.isEmpty ? null : parts.join(' · ');
  }

  AudioStreamSpec copyWith({
    String? codec,
    String? container,
    int? bitrateKbps,
    int? sampleRateHz,
    int? itag,
    double? loudnessDb,
    bool? isAudioOnly,
    String? source,
    int? fileSizeBytes,
  }) => AudioStreamSpec(
    codec: codec ?? this.codec,
    container: container ?? this.container,
    bitrateKbps: bitrateKbps ?? this.bitrateKbps,
    sampleRateHz: sampleRateHz ?? this.sampleRateHz,
    itag: itag ?? this.itag,
    loudnessDb: loudnessDb ?? this.loudnessDb,
    isAudioOnly: isAudioOnly ?? this.isAudioOnly,
    source: source ?? this.source,
    fileSizeBytes: fileSizeBytes ?? this.fileSizeBytes,
  );

  Map<String, Object?> toMap() => {
    if (codec.isNotEmpty) 'c': codec,
    if (container.isNotEmpty) 'ct': container,
    if (bitrateKbps != null) 'br': bitrateKbps,
    if (sampleRateHz != null) 'sr': sampleRateHz,
    if (itag != null) 'it': itag,
    if (loudnessDb != null) 'ld': loudnessDb,
    'ao': isAudioOnly,
    if (fileSizeBytes != null) 'sz': fileSizeBytes,
  };

  static AudioStreamSpec? fromMap(Object? raw) {
    if (raw is! Map) return null;
    return AudioStreamSpec(
      codec: raw['c'] is String ? raw['c'] as String : '',
      container: raw['ct'] is String ? raw['ct'] as String : '',
      bitrateKbps: raw['br'] is int ? raw['br'] as int : null,
      sampleRateHz: raw['sr'] is int ? raw['sr'] as int : null,
      itag: raw['it'] is int ? raw['it'] as int : null,
      loudnessDb: raw['ld'] is num ? (raw['ld'] as num).toDouble() : null,
      isAudioOnly: raw['ao'] is bool ? raw['ao'] as bool : true,
      source: 'Offline',
      fileSizeBytes: raw['sz'] is int ? raw['sz'] as int : null,
    );
  }

  static String _formatSampleRate(int hz) {
    final khz = hz / 1000.0;
    if (khz == khz.roundToDouble()) return '${khz.toInt()} kHz';
    return '${khz.toStringAsFixed(1)} kHz';
  }

  /// Snaps slightly variable VBR header averages (e.g. 131 -> 128, 163 -> 160)
  /// to clean standard tiers when within 8%.
  static int _snapBitrateKbps(int raw) {
    const tiers = [48, 50, 64, 70, 96, 128, 160, 192, 256, 320];
    for (final tier in tiers) {
      if ((raw - tier).abs() <= (tier * 0.08).round()) return tier;
    }
    return raw;
  }

  static ({
    String codec,
    String container,
    int kbps,
    int sampleRateHz,
    bool audioOnly,
  })?
  _itagDefaults(int? itag) => switch (itag) {
    774 => (
      codec: 'Opus',
      container: 'WebM',
      kbps: 256,
      sampleRateHz: 48000,
      audioOnly: true,
    ),
    251 => (
      codec: 'Opus',
      container: 'WebM',
      kbps: 160,
      sampleRateHz: 48000,
      audioOnly: true,
    ),
    250 => (
      codec: 'Opus',
      container: 'WebM',
      kbps: 70,
      sampleRateHz: 48000,
      audioOnly: true,
    ),
    249 => (
      codec: 'Opus',
      container: 'WebM',
      kbps: 50,
      sampleRateHz: 48000,
      audioOnly: true,
    ),
    141 => (
      codec: 'AAC',
      container: 'M4A',
      kbps: 256,
      sampleRateHz: 44100,
      audioOnly: true,
    ),
    140 => (
      codec: 'AAC',
      container: 'M4A',
      kbps: 128,
      sampleRateHz: 44100,
      audioOnly: true,
    ),
    139 => (
      codec: 'AAC',
      container: 'M4A',
      kbps: 48,
      sampleRateHz: 22050,
      audioOnly: true,
    ),
    18 => (
      codec: 'AAC',
      container: 'MP4',
      kbps: 96,
      sampleRateHz: 44100,
      audioOnly: false,
    ),
    _ => null,
  };
}

/// ReplayGain-style loudness matching and EQ pre-amp / anti-clipping math.
/// Pure: no I/O, no state.
abstract final class LoudnessNormalizer {
  /// Linear gain multiplier for [loudnessDb] (dB above YouTube's -14 LUFS
  /// reference). Attenuates loud masters (`loudnessDb > 0`) without boosting
  /// quiet ones above `1.0`, so dynamics never clip.
  static double gainFor(double? loudnessDb) {
    if (loudnessDb == null || loudnessDb.isNaN || loudnessDb <= 0) return 1.0;
    return math.pow(10.0, -loudnessDb / 20.0).clamp(0.25, 1.0).toDouble();
  }

  /// Converts a decibel attenuation (`<= 0 dB`) to a `0..1` linear volume
  /// factor. Positive values clamp to `1.0` (handled by hardware loudness
  /// enhancer where available).
  static double dbToLinearAttenuation(double db) {
    if (db >= 0) return 1.0;
    if (db <= -60) return 0.0;
    return math.pow(10.0, db / 20.0).clamp(0.0, 1.0).toDouble();
  }

  /// Net pre-amp gain in dB after subtracting the highest positive EQ band
  /// boost when [preventClipping] and [eqEnabled] are active.
  static double effectivePreampDb({
    required double preampDb,
    required bool preventClipping,
    required bool eqEnabled,
    required List<double> bands,
  }) {
    final clampedPreamp = preampDb.clamp(-6.0, 6.0);
    if (!eqEnabled) return 0.0;
    var maxBoost = 0.0;
    if (preventClipping) {
      for (final g in bands) {
        if (g > maxBoost) maxBoost = g;
      }
    }
    return (clampedPreamp - maxBoost).clamp(-18.0, 6.0);
  }
}
