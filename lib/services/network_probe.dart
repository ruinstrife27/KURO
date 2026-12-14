import 'dart:async';
import 'dart:io' show InternetAddress, Socket;

import 'package:flutter/foundation.dart' show kIsWeb, visibleForTesting;

/// Asks whether the music service can be reached right now.
class NetworkProbe {
  const NetworkProbe._();

  /// The hosts the music service is served from. Reaching either is enough.
  static const List<String> hosts = ['music.youtube.com', 'www.youtube.com'];

  /// True when the music service can really be reached: its address resolves and
  /// a connection to it opens. A look-up alone is not enough (a phone that has
  /// just woken can answer from a stale cache while its radio is still down),
  /// and one failed try is not enough to say offline (the first seconds after
  /// unlocking the phone are slow), so it tries [attempts] times, [pause] apart,
  /// and answers as soon as one works. Never throws.
  static Future<bool> canReachMusicService({
    Duration timeout = const Duration(seconds: 3),
    int attempts = 3,
    Duration pause = const Duration(milliseconds: 800),
    @visibleForTesting Future<bool> Function(String host)? tryHost,
  }) async {
    if (kIsWeb) return true;
    final open = tryHost ?? (host) => _open(host, timeout);
    for (var i = 0; i < attempts; i++) {
      if (i > 0) await Future<void>.delayed(pause);
      if (await _anyTrue([for (final h in hosts) _safe(open, h, timeout)])) {
        return true;
      }
    }
    return false;
  }

  /// How long it takes to open a connection to the music service: the quickest
  /// of the [hosts]. Null when none opens within [timeout]. Never throws.
  static Future<Duration?> measureLatency({
    Duration timeout = const Duration(seconds: 6),
    @visibleForTesting Future<bool> Function(String host)? tryHost,
    @visibleForTesting Stopwatch Function()? stopwatch,
  }) async {
    if (kIsWeb) return Duration.zero;
    final open = tryHost ?? (host) => _open(host, timeout);
    final watch = (stopwatch?.call() ?? Stopwatch())..start();
    final reached = await _anyTrue([for (final h in hosts) _safe(open, h, timeout)]);
    watch.stop();
    return reached ? watch.elapsed : null;
  }

  static Future<bool> _safe(
    Future<bool> Function(String host) open,
    String host,
    Duration timeout,
  ) async {
    try {
      return await open(host).timeout(timeout);
    } catch (_) {
      return false;
    }
  }

  /// Resolves [host] and opens (then closes) a connection to its secure port.
  static Future<bool> _open(String host, Duration timeout) async {
    final found = await InternetAddress.lookup(host).timeout(timeout);
    if (found.isEmpty || found.first.rawAddress.isEmpty) return false;
    final socket = await Socket.connect(found.first, 443, timeout: timeout);
    socket.destroy();
    return true;
  }

  /// True as soon as one of [checks] is true; false when all finish false.
  static Future<bool> _anyTrue(List<Future<bool>> checks) {
    final done = Completer<bool>();
    var left = checks.length;
    for (final check in checks) {
      check.then((ok) {
        if (ok && !done.isCompleted) done.complete(true);
        if (--left == 0 && !done.isCompleted) done.complete(false);
      });
    }
    return done.future;
  }
}
