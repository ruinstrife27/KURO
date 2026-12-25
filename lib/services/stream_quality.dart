/// How the Stream quality setting (Low, Standard, High) picks among the audio
/// streams a song offers. Pure: no network, no storage.
class StreamQuality {
  const StreamQuality._();

  static const String low = 'low';
  static const String standard = 'standard';
  static const String high = 'high';

  /// The saved word, or Standard for nothing saved or anything unknown.
  static String normalise(String? value) =>
      (value == low || value == high) ? value! : standard;

  /// The bit rate each choice aims for; 0 means as high as there is.
  static int targetBitsPerSecond(String quality) => switch (quality) {
    low => 64000,
    standard => 128000,
    _ => 0,
  };

  /// [streams] best choice first. High goes from the highest rate down. Low and
  /// Standard start with the best stream that is not above their aim (a little
  /// over is allowed, because a stream sold as 128 kbps often reports 130), then
  /// the lower ones, and only then the ones above it, nearest first.
  static List<T> order<T>(
    Iterable<T> streams,
    String quality,
    int Function(T stream) bitsPerSecond, {
    bool Function(T stream)? isPreferredCodec,
  }) {
    final list = streams.toList();
    int compareHighFirst(T a, T b) {
      final rateA = bitsPerSecond(a);
      final rateB = bitsPerSecond(b);
      if (isPreferredCodec != null && rateA > 0 && rateB > 0) {
        final hi = rateA > rateB ? rateA : rateB;
        final lo = rateA > rateB ? rateB : rateA;
        // Prefer the chosen codec within the same fidelity tier (e.g. 160 kbps
        // Opus vs 128 kbps AAC), without putting a 48 kbps fallback ahead of
        // a 160 kbps stream.
        if (lo / hi >= 0.65) {
          final pa = isPreferredCodec(a);
          final pb = isPreferredCodec(b);
          if (pa != pb) return pa ? -1 : 1;
        }
      }
      return rateB.compareTo(rateA);
    }

    int compareLowFirst(T a, T b) {
      final byRate = bitsPerSecond(a).compareTo(bitsPerSecond(b));
      if (byRate != 0 || isPreferredCodec == null) return byRate;
      final pa = isPreferredCodec(a);
      final pb = isPreferredCodec(b);
      if (pa == pb) return 0;
      return pa ? -1 : 1;
    }

    final aim = targetBitsPerSecond(normalise(quality));
    if (aim == 0) {
      return _sorted(list, compareHighFirst);
    }
    final limit = aim * 1.2;
    final within = [
      for (final s in list)
        if (bitsPerSecond(s) <= limit) s,
    ];
    final above = [
      for (final s in list)
        if (bitsPerSecond(s) > limit) s,
    ];
    return [
      ..._sorted(within, compareHighFirst),
      ..._sorted(above, compareLowFirst),
    ];
  }

  /// The order the player should try a song's streams in.
  ///
  /// The player opens a stream with one plain request. The streams that carry
  /// sound only answer a plain request with HTTP 403 (they accept only requests
  /// for a slice of the file), so each of them costs a failed try plus the
  /// player's own retries, several seconds, before the next stream is tried. The
  /// stream that carries a picture too opens at once, so it goes first, the
  /// lightest of those. The sound-only ones follow in the order the Stream
  /// quality setting asks for; they are only reached when there is no other.
  static List<T> playOrder<T>({
    required Iterable<T> openable,
    required Iterable<T> soundOnly,
    required String quality,
    required int Function(T stream) bitsPerSecond,
    bool preferPureAudio = false,
    bool Function(T stream)? isPreferredCodec,
  }) {
    final lightestFirst = _sorted(
      openable.toList(),
      (a, b) => bitsPerSecond(a).compareTo(bitsPerSecond(b)),
    );
    final orderedSound = order(
      soundOnly,
      quality,
      bitsPerSecond,
      isPreferredCodec: isPreferredCodec,
    );
    if (preferPureAudio && orderedSound.isNotEmpty) {
      return [...orderedSound, ...lightestFirst];
    }
    return [...lightestFirst, ...orderedSound];
  }

  /// How many streams a download tries before it gives up on the song.
  static const int downloadTries = 3;

  /// How many of those may be sound-only when a stream with a picture exists,
  /// so one try is always left for the picture stream.
  static const int soundOnlyDownloadTries = 2;

  /// The streams a download should try, in order, at most [downloadTries]: the
  /// sound-only ones the Stream quality setting asks for first (about a quarter
  /// of the size of a stream with the picture in it), then the streams with a
  /// picture, the lightest first.
  ///
  /// When a stream with a picture exists, at most [soundOnlyDownloadTries]
  /// sound-only streams come before it. Songs often offer three or more
  /// sound-only streams, and when those are refused they tend to be refused
  /// together, so filling every try with them left the picture stream (the one
  /// that still worked) out.
  static List<T> downloadOrder<T>({
    required Iterable<T> soundOnly,
    required Iterable<T> withPicture,
    required String quality,
    required int Function(T stream) bitsPerSecond,
    bool Function(T stream)? isPreferredCodec,
  }) {
    final lightestFirst = _sorted(
      withPicture.toList(),
      (a, b) => bitsPerSecond(a).compareTo(bitsPerSecond(b)),
    );
    final sound = order(
      soundOnly,
      quality,
      bitsPerSecond,
      isPreferredCodec: isPreferredCodec,
    ).take(lightestFirst.isEmpty ? downloadTries : soundOnlyDownloadTries).toList();
    return [
      ...sound,
      ...lightestFirst.take(downloadTries - sound.length),
    ];
  }

  // List.sort is not stable; keep the order the service gave on ties.
  static List<T> _sorted<T>(List<T> items, int Function(T a, T b) compare) {
    final indexed = [for (var i = 0; i < items.length; i++) (i, items[i])];
    indexed.sort((x, y) {
      final c = compare(x.$2, y.$2);
      return c != 0 ? c : x.$1.compareTo(y.$1);
    });
    return [for (final e in indexed) e.$2];
  }
}

/// The Download quality setting: one of the three stream qualities, or "same as
/// streaming", which follows the Stream quality setting.
class DownloadQuality {
  const DownloadQuality._();

  static const String sameAsStreaming = 'same';

  /// The saved word, or "same as streaming" for nothing saved or anything
  /// unknown.
  static String normalise(String? value) =>
      (value == StreamQuality.low ||
          value == StreamQuality.standard ||
          value == StreamQuality.high)
      ? value!
      : sameAsStreaming;
}
