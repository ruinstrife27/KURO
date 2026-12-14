import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../models/song_model.dart';
import '../utils/formatters.dart';
import 'storage_service.dart';
import 'stream_quality.dart';

/// Whether there is room on the phone for a batch of downloads.
class SpaceCheck {
  const SpaceCheck({required this.needed, required this.free});

  /// About how many bytes the songs will take.
  final int needed;

  /// Free bytes on the phone, or null when that cannot be told.
  final int? free;

  /// True when the songs would not fit with [FreeSpace.reserveBytes] to spare.
  /// Never true when the free space is unknown: it is not a reason to refuse.
  bool get low => free != null && free! < needed + FreeSpace.reserveBytes;

  String get neededText => Formatters.formatBytes(needed);
  String get freeText => free == null ? '' : Formatters.formatBytes(free!);
}

/// How much room the phone has, and how much a list of songs will need.
class FreeSpace {
  const FreeSpace._();

  static const MethodChannel _channel = MethodChannel(
    'com.music.kuro/storage',
  );

  /// The room always left for the phone itself, whatever is downloaded.
  static const int reserveBytes = 150 * 1024 * 1024;

  /// Used for a song whose length is not known.
  static const int unknownSongBytes = 4 * 1024 * 1024;

  /// Tests set this to say how many bytes are free.
  @visibleForTesting
  static Future<int?> Function()? override;

  /// Free bytes in the app's storage, or null when the phone cannot say
  /// (other platforms, tests).
  static Future<int?> bytes() async {
    final fake = override;
    if (fake != null) return fake();
    if (kIsWeb) return null;
    try {
      return await _channel.invokeMethod<int>('freeBytes');
    } catch (_) {
      return null;
    }
  }

  /// About how many bytes [songs] take at the Stream quality [quality]: the
  /// song's length times the rate that quality aims for, a tenth over for the
  /// container.
  static int estimate(Iterable<SongModel> songs, String quality) {
    final bitsPerSecond = switch (StreamQuality.normalise(quality)) {
      StreamQuality.low => 64000,
      StreamQuality.standard => 128000,
      _ => 160000,
    };
    var total = 0;
    for (final song in songs) {
      final seconds = song.duration.inSeconds;
      total += seconds <= 0
          ? unknownSongBytes
          : (seconds * bitsPerSecond / 8 * 1.1).round();
    }
    return total;
  }

  /// Whether [songs] fit, by the setting saved now.
  static Future<SpaceCheck> check(
    Iterable<SongModel> songs, {
    StorageService? storage,
  }) async {
    final quality = await (storage ?? StorageService())
        .getEffectiveDownloadQuality();
    return SpaceCheck(
      needed: estimate(songs, quality),
      free: await bytes(),
    );
  }
}
