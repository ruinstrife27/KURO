import 'dart:convert';

/// Which artists the listener keeps skipping, remembered between sessions.
///
/// Each entry is a count and the time of the last skip. Entries older than
/// [expiry] are ignored, so one bad evening does not colour radio for good.
/// Immutable: [record] returns a new memory.
class SkipMemory {
  const SkipMemory([this._entries = const {}]);

  static const empty = SkipMemory();

  /// How long a skip counts.
  static const expiry = Duration(days: 14);

  /// Most artists kept; the oldest go first.
  static const maxArtists = 200;

  final Map<String, ({int count, DateTime last})> _entries;

  /// A skip of [artistKey] at [now].
  SkipMemory record(String artistKey, DateTime now) {
    if (artistKey.isEmpty) return this;
    final next = Map<String, ({int count, DateTime last})>.of(_entries);
    final known = next[artistKey];
    final live = known != null && now.difference(known.last) < expiry;
    next[artistKey] = (count: (live ? known.count : 0) + 1, last: now);

    if (next.length > maxArtists) {
      final byAge = next.entries.toList()..sort((a, b) => a.value.last.compareTo(b.value.last));
      for (final old in byAge.take(next.length - maxArtists)) {
        next.remove(old.key);
      }
    }
    return SkipMemory(next);
  }

  /// Skip counts that have not expired as of [now].
  Map<String, int> activeCounts(DateTime now) => {
        for (final e in _entries.entries)
          if (now.difference(e.value.last) < expiry) e.key: e.value.count,
      };

  String toJson() => jsonEncode({
        for (final e in _entries.entries) e.key: [e.value.count, e.value.last.millisecondsSinceEpoch],
      });

  /// Reads what [toJson] wrote. Anything unreadable gives an empty memory,
  /// and unreadable single entries are skipped.
  factory SkipMemory.fromJson(String? json) {
    if (json == null || json.isEmpty) return empty;
    try {
      final decoded = jsonDecode(json);
      if (decoded is! Map) return empty;
      final entries = <String, ({int count, DateTime last})>{};
      for (final e in decoded.entries) {
        final value = e.value;
        if (e.key is! String || value is! List || value.length != 2) continue;
        final count = value[0], millis = value[1];
        if (count is! int || millis is! int || count < 1) continue;
        entries[e.key as String] = (count: count, last: DateTime.fromMillisecondsSinceEpoch(millis));
      }
      return SkipMemory(entries);
    } catch (_) {
      return empty;
    }
  }
}
