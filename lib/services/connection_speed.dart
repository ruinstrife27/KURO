/// How good the connection is, from how long it takes to open a connection to
/// the music service. This is a measure of delay, not of bandwidth, but a
/// phone with a weak signal shows it clearly.
enum ConnectionSpeed {
  /// Fast enough that nothing needs saying.
  good,

  /// Slow: songs may take a moment to start, but streaming works.
  slow,

  /// Very weak: streaming is likely to stall. It is still tried.
  weak;

  /// A connection that opens faster than this is [good].
  static const slowAfter = Duration(milliseconds: 1200);

  /// A connection that takes longer than this (but still opens) is [weak].
  static const weakAfter = Duration(milliseconds: 3500);

  /// The class for a connection that took [latency] to open; null means it
  /// never opened, which is offline and not a speed at all, so it counts as
  /// [good] here (the offline state is handled elsewhere).
  static ConnectionSpeed of(Duration? latency) {
    if (latency == null) return good;
    if (latency >= weakAfter) return weak;
    if (latency >= slowAfter) return slow;
    return good;
  }
}
