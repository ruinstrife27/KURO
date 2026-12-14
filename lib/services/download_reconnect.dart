import 'dart:async';

import '../providers/connectivity_provider.dart';
import 'download_failure.dart';
import 'download_queue.dart';

/// Starts again the downloads that failed for want of a connection, once the
/// phone is back online.
///
/// Two ways in: the connection check sees the phone go from offline to online;
/// or songs fail as "no connection" while the check still thinks it is online
/// (it looks only every so often). Then the check is asked to look now. If it
/// finds the phone offline, the first way takes over when it comes back; if it
/// finds it online, the songs go back in line after [settle], so a connection
/// that keeps dropping is not hammered.
class DownloadReconnect {
  DownloadReconnect({
    required this.queue,
    required this.connectivity,
    this.settle = const Duration(seconds: 15),
  }) : _wasOffline = connectivity.isOffline {
    connectivity.addListener(_onConnectivity);
    queue.addListener(_onQueue);
  }

  final DownloadQueue queue;
  final ConnectivityProvider connectivity;
  final Duration settle;

  bool _wasOffline;
  bool _asking = false;
  Timer? _later;
  bool _disposed = false;

  /// Songs failed for want of a connection that are not yet being handled.
  bool get _hasWaiting => queue.tasks.any(
    (t) =>
        t.status == DownloadStatus.failed &&
        t.failure != null &&
        DownloadFailureRules.retriesWhenOnline(t.failure!),
  );

  void _onConnectivity() {
    final offline = connectivity.isOffline;
    if (_wasOffline && !offline) {
      _later?.cancel();
      _later = null;
      queue.retryWhenOnline();
    }
    _wasOffline = offline;
  }

  void _onQueue() {
    if (_asking || _later != null || connectivity.isOffline || !_hasWaiting) {
      return;
    }
    _asking = true;
    unawaited(_ask());
  }

  Future<void> _ask() async {
    try {
      final online = await connectivity.check();
      if (_disposed || !online) return;
      _later = Timer(settle, () {
        _later = null;
        if (!_disposed) queue.retryWhenOnline();
      });
    } finally {
      _asking = false;
    }
  }

  void dispose() {
    _disposed = true;
    _later?.cancel();
    connectivity.removeListener(_onConnectivity);
    queue.removeListener(_onQueue);
  }
}
