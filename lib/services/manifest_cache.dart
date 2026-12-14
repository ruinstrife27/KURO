import 'dart:async';

/// Lookups started early, so the next song's list of streams is ready by the
/// time its download starts. Each one is used once; one that is too old or
/// failed is forgotten (the caller then looks again itself).
class ManifestCache<T> {
  ManifestCache({
    this.keepFor = const Duration(minutes: 30),
    this.maxEntries = 4,
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;

  /// Stream addresses stop working after some hours; this stays well inside.
  final Duration keepFor;
  final int maxEntries;
  final DateTime Function() _clock;

  final Map<String, ({DateTime at, Future<T> value})> _entries = {};

  int get length => _entries.length;

  /// Starts [fetch] for [id] unless a fresh one is already waiting.
  void prefetch(String id, Future<T> Function() fetch) {
    final old = _entries[id];
    if (old != null && _fresh(old.at)) return;
    final Future<T> value;
    try {
      value = fetch();
    } catch (_) {
      return;
    }
    final entry = (at: _clock(), value: value);
    _entries[id] = entry;
    // A failed lookup is dropped (and counts as handled, so it is never
    // reported as an error nobody caught).
    unawaited(
      value.then<void>(
        (_) {},
        onError: (Object _) {
          if (identical(_entries[id], entry)) _entries.remove(id);
        },
      ),
    );
    while (_entries.length > maxEntries) {
      _entries.remove(_entries.keys.first);
    }
  }

  /// The lookup started for [id], if one is still fresh. It is removed: the
  /// next download of the same song looks again.
  Future<T>? take(String id) {
    final entry = _entries.remove(id);
    if (entry == null || !_fresh(entry.at)) return null;
    return entry.value;
  }

  bool _fresh(DateTime at) => _clock().difference(at) < keepFor;

  void clear() => _entries.clear();
}
