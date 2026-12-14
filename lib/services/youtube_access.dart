import 'package:flutter/foundation.dart';
import 'package:youtube_explode_dart/youtube_explode_dart.dart';

import 'debug_log_service.dart';

/// Why YouTube turned a request down (as opposed to the song being unavailable
/// or the phone being offline).
enum YoutubeBlockKind {
  /// HTTP 429, or the library's "too many requests": this connection asked too
  /// often and is being slowed down.
  rateLimited,

  /// HTTP 403: the request was refused outright.
  forbidden,

  /// "Sign in to confirm you're not a bot" and similar: the connection looks
  /// automated to YouTube.
  botCheck,
}

extension YoutubeBlockKindText on YoutubeBlockKind {
  String get title => switch (this) {
    YoutubeBlockKind.rateLimited => 'Too many requests',
    YoutubeBlockKind.forbidden => 'Request refused',
    YoutubeBlockKind.botCheck => 'Bot check',
  };

  /// What it means and what usually helps, in plain words.
  String get advice => switch (this) {
    YoutubeBlockKind.rateLimited =>
      'YouTube is slowing this connection down. Wait a few minutes; switching '
          'between Wi-Fi and mobile data usually clears it sooner.',
    YoutubeBlockKind.forbidden =>
      'YouTube refused the request (HTTP 403). It often passes by itself; '
          'if it keeps happening try another network.',
    YoutubeBlockKind.botCheck =>
      'YouTube asked this connection to prove it is not a robot. Another '
          'network (or signing in to YouTube Music) usually helps.',
  };
}

/// Works out whether a failure is YouTube blocking us. Pure, so it is easy to
/// test against the exact words the service uses.
abstract final class BlockDetector {
  static YoutubeBlockKind? fromStatus(int status) => switch (status) {
    429 => YoutubeBlockKind.rateLimited,
    403 => YoutubeBlockKind.forbidden,
    _ => null,
  };

  static YoutubeBlockKind? fromText(String message) {
    final text = message.toLowerCase();
    if (text.contains('not a bot') ||
        text.contains("confirm you're") ||
        text.contains('confirm you’re') ||
        text.contains('unusual traffic') ||
        text.contains('automated queries') ||
        text.contains('captcha')) {
      return YoutubeBlockKind.botCheck;
    }
    if (text.contains('too many requests') ||
        text.contains('rate limit') ||
        text.contains('request limit') ||
        text.contains('http 429') ||
        text.contains('(429)')) {
      return YoutubeBlockKind.rateLimited;
    }
    if (text.contains('http 403') ||
        text.contains('(403)') ||
        text.contains('forbidden')) {
      return YoutubeBlockKind.forbidden;
    }
    return null;
  }

  static YoutubeBlockKind? fromError(Object error) {
    if (error is RequestLimitExceededException) {
      return YoutubeBlockKind.rateLimited;
    }
    if (error is FatalFailureException) {
      return fromStatus(error.statusCode) ?? fromText(error.message);
    }
    if (error is YoutubeExplodeException) return fromText(error.message);
    return fromText(error.toString());
  }
}

/// One request that YouTube answered or refused.
class AccessEvent {
  const AccessEvent({
    required this.at,
    required this.source,
    required this.detail,
    this.block,
  });

  final DateTime at;

  /// Which part of the app asked: "Stream lookup", "YouTube Music"...
  final String source;
  final String detail;

  /// Null when the request worked.
  final YoutubeBlockKind? block;

  bool get ok => block == null;
}

enum YoutubeAccess {
  /// Nothing asked yet (or the last blocks are old news).
  unknown,

  /// Requests are getting through.
  working,

  /// One request was refused; may be a one-off.
  suspected,

  /// Requests keep being refused: YouTube is blocking this connection.
  blocked,
}

/// Keeps track of whether YouTube is letting requests through. Streaming and
/// the YouTube Music client report every answer here; the debug screen shows
/// the verdict.
class YoutubeAccessMonitor extends ChangeNotifier {
  YoutubeAccessMonitor({DateTime Function()? clock})
    : _clock = clock ?? DateTime.now;

  static final YoutubeAccessMonitor instance = YoutubeAccessMonitor();

  final DateTime Function() _clock;

  static const int maxEvents = 60;

  /// A refusal older than this no longer counts.
  static const Duration window = Duration(minutes: 10);

  /// Refusals in a row (with no success between) that make it "blocked".
  static const int blockedAfter = 2;

  final List<AccessEvent> _events = [];

  List<AccessEvent> get events => List.unmodifiable(_events);

  int _okCount = 0;
  int _blockCount = 0;

  /// Answers that worked / were refused since the app opened.
  int get okCount => _okCount;
  int get blockCount => _blockCount;

  AccessEvent? get lastOk =>
      _events.cast<AccessEvent?>().lastWhere((e) => e!.ok, orElse: () => null);

  AccessEvent? get lastBlock =>
      _events.cast<AccessEvent?>().lastWhere((e) => !e!.ok, orElse: () => null);

  /// Refusals since the last request that worked, ignoring old ones.
  int get streak {
    final now = _clock();
    var count = 0;
    for (final e in _events.reversed) {
      if (e.ok) break;
      if (now.difference(e.at) > window) break;
      count++;
    }
    return count;
  }

  YoutubeAccess get state {
    final s = streak;
    if (s >= blockedAfter) return YoutubeAccess.blocked;
    if (s > 0) return YoutubeAccess.suspected;
    final ok = lastOk;
    if (ok != null && _clock().difference(ok.at) <= window) {
      return YoutubeAccess.working;
    }
    return YoutubeAccess.unknown;
  }

  /// The kind of the latest refusal still counted, or null.
  YoutubeBlockKind? get currentKind {
    if (streak == 0) return null;
    return lastBlock?.block;
  }

  void recordSuccess(String source, [String detail = 'ok']) {
    final before = state;
    _add(AccessEvent(at: _clock(), source: source, detail: detail));
    _okCount++;
    if (before == YoutubeAccess.blocked || before == YoutubeAccess.suspected) {
      DebugLogService().network('YouTube', '$source is getting through again');
    }
    notifyListeners();
  }

  void recordBlock(String source, YoutubeBlockKind kind, String detail) {
    _add(
      AccessEvent(at: _clock(), source: source, detail: detail, block: kind),
    );
    _blockCount++;
    DebugLogService().error(
      'YouTube',
      'Blocked: ${kind.title} ($source)',
      error: detail,
    );
    notifyListeners();
  }

  /// Looks at a failure and records it if it is a block. Returns the kind, or
  /// null when it was something else.
  YoutubeBlockKind? checkError(String source, Object error) {
    final kind = BlockDetector.fromError(error);
    if (kind != null) recordBlock(source, kind, _short(error.toString()));
    return kind;
  }

  /// Looks at an HTTP status and records it if it is a block.
  YoutubeBlockKind? checkStatus(String source, int status) {
    final kind = BlockDetector.fromStatus(status);
    if (kind != null) recordBlock(source, kind, 'HTTP $status');
    return kind;
  }

  void clear() {
    _events.clear();
    _okCount = 0;
    _blockCount = 0;
    notifyListeners();
  }

  void _add(AccessEvent e) {
    if (_events.length >= maxEvents) _events.removeAt(0);
    _events.add(e);
  }

  static String _short(String text) {
    final line = text
        .split('\n')
        .firstWhere((l) => l.trim().isNotEmpty, orElse: () => text);
    return line.length > 160 ? '${line.substring(0, 160)}…' : line;
  }
}
