import 'dart:async';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:youtube_explode_dart/youtube_explode_dart.dart';

import 'music_service.dart' show StreamFailure, StreamFailureKind;
import 'youtube_access.dart';

/// Why a song could not be downloaded. Listed from the most telling reason to
/// the least, so when several tries fail for different reasons the one worth
/// showing wins (see [DownloadFailureRules.worse]).
enum DownloadFailure {
  /// The song is gone, private or blocked in this country.
  unavailable,

  /// YouTube wants a signed-in adult account for it.
  ageRestricted,

  /// The phone has no room left for it.
  noSpace,

  /// YouTube refused the request (403, 429, a bot check).
  blocked,

  /// There was no connection at all.
  offline,

  /// The connection was there but went quiet or dropped part-way.
  timedOut,

  /// Something else.
  unknown,
}

extension DownloadFailureText on DownloadFailure {
  /// A few words for the song's row on the Downloads page.
  String get label => switch (this) {
    DownloadFailure.unavailable => 'Not available on YouTube',
    DownloadFailure.ageRestricted => 'Age-restricted on YouTube',
    DownloadFailure.noSpace => 'Phone storage is full',
    DownloadFailure.blocked => 'YouTube refused the download',
    DownloadFailure.offline => 'No connection · will retry',
    DownloadFailure.timedOut => 'Connection dropped',
    DownloadFailure.unknown => 'Could not be downloaded',
  };
}

/// Pure rules about download failures: how to read an error, which of two
/// reasons to keep, and whether (and when) to try again.
abstract final class DownloadFailureRules {
  /// What [error] means for a download.
  static DownloadFailure classify(Object error) {
    // A bot check arrives as "video unplayable", so blocks are looked for
    // first: they pass with time, the song itself is fine.
    if (BlockDetector.fromError(error) != null) return DownloadFailure.blocked;
    if (error is VideoUnplayableException) {
      final kind = StreamFailure.fromMessage(error.message).kind;
      return kind == StreamFailureKind.ageRestricted
          ? DownloadFailure.ageRestricted
          : DownloadFailure.unavailable;
    }
    if (error is FileSystemException) {
      return _isNoSpace(error)
          ? DownloadFailure.noSpace
          : DownloadFailure.unknown;
    }
    if (error is TimeoutException) return DownloadFailure.timedOut;
    if (error is TransientFailureException) return DownloadFailure.timedOut;
    if (error is SocketException) return _fromNetworkText(error.toString());
    if (error is http.ClientException) {
      if (RegExp(r'\b(403|429)\b').hasMatch(error.message)) {
        return DownloadFailure.blocked;
      }
      return _fromNetworkText(error.message);
    }
    if (error is HttpException) {
      if (RegExp(r'\b(403|429)\b').hasMatch(error.message)) {
        return DownloadFailure.blocked;
      }
      return DownloadFailure.timedOut;
    }
    return DownloadFailure.unknown;
  }

  /// What an HTTP status from a plain download address means. Only refusals
  /// say something about YouTube; a missing fallback address says nothing
  /// about the song.
  static DownloadFailure fromStatus(int status) =>
      BlockDetector.fromStatus(status) != null
      ? DownloadFailure.blocked
      : DownloadFailure.unknown;

  /// The more telling of two reasons ([a] may be null: nothing yet).
  static DownloadFailure worse(DownloadFailure? a, DownloadFailure b) =>
      a == null || b.index < a.index ? b : a;

  /// How long to wait before the next try after try number [attempt] failed
  /// for [failure], or null when another try now would not help. [base] is the
  /// shortest wait; it grows three times over with each try, and starts
  /// higher when YouTube is refusing, because asking again at once is what
  /// keeps a block going.
  static Duration? retryDelay(
    DownloadFailure failure,
    int attempt, {
    required Duration base,
  }) {
    final step = switch (failure) {
      // Gone for good, or needs something the listener has to do.
      DownloadFailure.unavailable ||
      DownloadFailure.ageRestricted ||
      DownloadFailure.noSpace => null,
      // Waits for the connection instead: see [retriesWhenOnline].
      DownloadFailure.offline => null,
      DownloadFailure.blocked => attempt,
      DownloadFailure.timedOut || DownloadFailure.unknown => attempt - 1,
    };
    if (step == null) return null;
    var factor = 1;
    for (var i = 0; i < step; i++) {
      factor *= 3;
    }
    return base * factor;
  }

  /// Failures that are tried again by themselves once the phone is online.
  static bool retriesWhenOnline(DownloadFailure failure) =>
      failure == DownloadFailure.offline || failure == DownloadFailure.timedOut;

  static bool _isNoSpace(FileSystemException e) {
    // ENOSPC is 28 on Linux and Android; 112 is Windows' ERROR_DISK_FULL.
    final code = e.osError?.errorCode;
    if (code == 28 || code == 112) return true;
    final text = '${e.message} ${e.osError?.message ?? ''}'.toLowerCase();
    return text.contains('no space') || text.contains('disk full');
  }

  static DownloadFailure _fromNetworkText(String text) {
    final t = text.toLowerCase();
    if (t.contains('host lookup') ||
        t.contains('network is unreachable') ||
        t.contains('no address associated') ||
        t.contains('no route to host')) {
      return DownloadFailure.offline;
    }
    return DownloadFailure.timedOut;
  }
}
