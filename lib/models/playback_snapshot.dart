import 'dart:convert';

import 'song_model.dart';

enum RepeatMode { off, all, one }

/// Complete persisted playback state so reopening KURO restores the exact
/// active queue, current track index, shuffle/repeat state, radio context,
/// and playback position.
class PlaybackSnapshot {
  const PlaybackSnapshot({
    required this.queue,
    this.originalQueue,
    required this.currentIndex,
    this.queueLabel,
    this.isShuffle = false,
    this.repeatMode = RepeatMode.off,
    this.positionMs = 0,
    this.radioSeed,
    this.radioAddedIds = const [],
    this.extendWithRadio = false,
    this.savedAtMs = 0,
  });

  /// Current version of the serialized snapshot payload.
  static const int formatVersion = 1;

  /// Caps serialized queue length so SharedPreferences stays fast and bounded.
  static const int maxPersistedSongs = 200;

  /// Explicit empty marker written when the listener clears the queue so
  /// startup does not fall back to legacy queue storage.
  static const empty = PlaybackSnapshot(queue: [], currentIndex: -1);

  final List<SongModel> queue;
  final List<SongModel>? originalQueue;
  final int currentIndex;
  final String? queueLabel;
  final bool isShuffle;
  final RepeatMode repeatMode;
  final int positionMs;
  final SongModel? radioSeed;
  final List<String> radioAddedIds;
  final bool extendWithRadio;
  final int savedAtMs;

  bool get isEmpty => queue.isEmpty;

  /// Trims oversized queues around [currentIndex] while keeping recent
  /// history and upcoming tracks intact.
  PlaybackSnapshot bounded() {
    if (queue.length <= maxPersistedSongs) return this;
    final clampedIndex = currentIndex.clamp(0, queue.length - 1);
    const keepBefore = 40;
    var start = (clampedIndex - keepBefore).clamp(0, queue.length);
    var end = start + maxPersistedSongs;
    if (end > queue.length) {
      end = queue.length;
      start = (end - maxPersistedSongs).clamp(0, queue.length);
    }
    final slicedQueue = queue.sublist(start, end);
    final slicedIds = {for (final s in slicedQueue) s.id};
    final slicedOriginal = originalQueue == null
        ? null
        : [
            for (final s in originalQueue!)
              if (slicedIds.contains(s.id)) s,
          ];
    return PlaybackSnapshot(
      queue: slicedQueue,
      originalQueue: slicedOriginal,
      currentIndex: clampedIndex - start,
      queueLabel: queueLabel,
      isShuffle: isShuffle,
      repeatMode: repeatMode,
      positionMs: positionMs,
      radioSeed: radioSeed,
      radioAddedIds: [
        for (final id in radioAddedIds)
          if (slicedIds.contains(id)) id,
      ],
      extendWithRadio: extendWithRadio,
      savedAtMs: savedAtMs,
    );
  }

  Map<String, Object?> toMap() {
    final trimmed = bounded();
    return {
      'v': formatVersion,
      'queue': [for (final s in trimmed.queue) s.toMap()],
      if (trimmed.originalQueue != null && trimmed.isShuffle)
        'originalQueue': [for (final s in trimmed.originalQueue!) s.toMap()],
      'currentIndex': trimmed.currentIndex,
      if (trimmed.queueLabel != null) 'queueLabel': trimmed.queueLabel,
      'isShuffle': trimmed.isShuffle,
      'repeatMode': trimmed.repeatMode.name,
      'positionMs': trimmed.positionMs,
      if (trimmed.radioSeed != null) 'radioSeed': trimmed.radioSeed!.toMap(),
      if (trimmed.radioAddedIds.isNotEmpty)
        'radioAddedIds': trimmed.radioAddedIds,
      if (trimmed.extendWithRadio) 'extendWithRadio': true,
      if (trimmed.savedAtMs > 0) 'savedAtMs': trimmed.savedAtMs,
    };
  }

  String toJson() => jsonEncode(toMap());

  static PlaybackSnapshot? fromJson(String? raw) {
    if (raw == null || raw.isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return null;
      return fromMap(Map<String, Object?>.from(decoded));
    } catch (_) {
      return null;
    }
  }

  static PlaybackSnapshot? fromMap(Map<String, Object?> map) {
    final rawQueue = map['queue'];
    if (rawQueue is! List) return null;

    final queue = <SongModel>[];
    for (final entry in rawQueue) {
      if (entry is Map) {
        queue.add(SongModel.fromMap(Map<String, dynamic>.from(entry)));
      }
    }

    if (queue.isEmpty) return empty;

    List<SongModel>? originalQueue;
    final rawOriginal = map['originalQueue'];
    if (rawOriginal is List) {
      originalQueue = [
        for (final entry in rawOriginal)
          if (entry is Map)
            SongModel.fromMap(Map<String, dynamic>.from(entry)),
      ];
      if (originalQueue.isEmpty) originalQueue = null;
    }

    final rawIndex = map['currentIndex'];
    final index = rawIndex is int
        ? rawIndex.clamp(0, queue.length - 1)
        : 0;

    final repeatName = map['repeatMode'];
    final repeatMode = RepeatMode.values.firstWhere(
      (r) => r.name == repeatName,
      orElse: () => RepeatMode.off,
    );

    final rawSeed = map['radioSeed'];
    final radioSeed = rawSeed is Map
        ? SongModel.fromMap(Map<String, dynamic>.from(rawSeed))
        : null;

    final rawAdded = map['radioAddedIds'];
    final radioAddedIds = rawAdded is List
        ? [for (final id in rawAdded) if (id is String && id.isNotEmpty) id]
        : const <String>[];

    final pos = map['positionMs'];
    final savedAt = map['savedAtMs'];

    return PlaybackSnapshot(
      queue: queue,
      originalQueue: originalQueue,
      currentIndex: index,
      queueLabel: map['queueLabel'] is String ? map['queueLabel'] as String : null,
      isShuffle: map['isShuffle'] == true,
      repeatMode: repeatMode,
      positionMs: pos is int && pos > 0 ? pos : 0,
      radioSeed: radioSeed,
      radioAddedIds: radioAddedIds,
      extendWithRadio: map['extendWithRadio'] == true,
      savedAtMs: savedAt is int ? savedAt : 0,
    );
  }
}
