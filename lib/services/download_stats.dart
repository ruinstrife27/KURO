import 'package:flutter/foundation.dart';

import 'download_failure.dart';

/// One song's download, from the moment the queue started fetching it.
class DownloadRecord {
  DownloadRecord(this.songId, this.started);

  final String songId;
  final DateTime started;
  DateTime? ended;

  /// Null while it is still being fetched.
  bool? ok;
  DownloadFailure? failure;
  int attempts = 0;

  /// Size of the saved file.
  int bytes = 0;

  /// It was already on the phone (saved while it played), so nothing was
  /// fetched.
  bool reused = false;

  /// It carried on from bytes kept by an earlier try.
  bool resumed = false;

  Duration? get took => ended?.difference(started);

  /// Bytes a second, only for songs fetched whole in one go (a reused or
  /// carried-on song would make the connection look faster than it is).
  double? get speed {
    final t = took;
    if (ok != true || reused || resumed || bytes <= 0 || t == null) return null;
    final seconds = t.inMilliseconds / 1000;
    return seconds <= 0 ? null : bytes / seconds;
  }
}

/// One run of the queue, from its first song to when it went quiet.
class DownloadRun {
  DownloadRun(this.started);

  final DateTime started;
  DateTime? ended;
  int saved = 0;
  int failed = 0;
  int reused = 0;

  /// Bytes of the songs saved in this run (reused ones not counted).
  int bytes = 0;

  /// Bytes a second over the whole run, all songs at once together: the
  /// number that shows whether fetching more songs at once helps.
  double? speedAt(DateTime now) {
    final seconds = (ended ?? now).difference(started).inMilliseconds / 1000;
    return seconds <= 0 || bytes <= 0 ? null : bytes / seconds;
  }
}

/// How downloads went, for the Debug screen and the debug report: how long
/// songs take, how fast they come in, and why they fail. Kept in memory only.
class DownloadStats extends ChangeNotifier {
  DownloadStats({DateTime Function()? clock}) : _clock = clock ?? DateTime.now;

  static final DownloadStats shared = DownloadStats();

  /// Songs remembered; older ones are forgotten.
  static const int maxRecords = 60;

  final DateTime Function() _clock;
  final List<DownloadRecord> _records = [];
  final Map<String, DownloadRecord> _open = {};
  DownloadRun? _run;
  DownloadRun? _lastRun;
  int _limit = 0;

  /// Newest first.
  List<DownloadRecord> get records => List.unmodifiable(_records.reversed);

  /// The run going on now, or null.
  DownloadRun? get currentRun => _run;

  /// The last run that finished, or null.
  DownloadRun? get lastRun => _lastRun;

  /// How many songs the queue fetches at once, as last chosen (0: not yet).
  int get limit => _limit;
  set limit(int value) {
    if (value == _limit) return;
    _limit = value;
    notifyListeners();
  }

  DateTime get now => _clock();

  /// The queue started fetching [songId].
  void started(String songId) {
    _run ??= DownloadRun(_clock());
    final record = DownloadRecord(songId, _clock());
    _open[songId] = record;
    _records.add(record);
    if (_records.length > maxRecords) _records.removeAt(0);
    notifyListeners();
  }

  /// The song's file is on the phone, [bytes] long.
  void saved(String songId, int bytes) {
    final r = _open[songId];
    if (r == null) return;
    r.bytes = bytes;
  }

  /// The song was already on the phone and was kept as a download.
  void reusedCopy(String songId, int bytes) {
    final r = _open[songId];
    if (r == null) return;
    r
      ..bytes = bytes
      ..reused = true;
  }

  /// The song carried on from bytes an earlier try kept.
  void resumed(String songId) => _open[songId]?.resumed = true;

  /// The queue is done with [songId]. Returns its record.
  DownloadRecord? finished(
    String songId, {
    required bool ok,
    DownloadFailure? failure,
    int attempts = 1,
  }) {
    final r = _open.remove(songId);
    if (r == null) return null;
    r
      ..ended = _clock()
      ..ok = ok
      ..failure = ok ? null : failure
      ..attempts = attempts;
    final run = _run;
    if (run != null) {
      if (!ok) {
        run.failed++;
      } else if (r.reused) {
        run.reused++;
      } else {
        run.saved++;
        run.bytes += r.bytes;
      }
    }
    notifyListeners();
    return r;
  }

  /// The listener cancelled [songId]: it counts neither way.
  void cancelled(String songId) {
    final r = _open.remove(songId);
    if (r == null) return;
    _records.remove(r);
    notifyListeners();
  }

  /// The queue went quiet: the run is over.
  void runEnded() {
    final run = _run;
    if (run == null) return;
    run.ended = _clock();
    _lastRun = run;
    _run = null;
    notifyListeners();
  }

  /// The run to show: the one going on, else the last one.
  DownloadRun? get shownRun => _run ?? _lastRun;

  List<DownloadRecord> get _done => [
    for (final r in _records)
      if (r.ok != null) r,
  ];

  int get savedCount => _done.where((r) => r.ok == true).length;
  int get failedCount => _done.where((r) => r.ok == false).length;
  int get reusedCount => _done.where((r) => r.reused).length;
  int get resumedCount => _done.where((r) => r.resumed && r.ok == true).length;

  /// Time per song fetched whole, on average.
  Duration? get averageTime {
    final timed = [
      for (final r in _done)
        if (r.speed != null) r.took!,
    ];
    if (timed.isEmpty) return null;
    final ms = timed.fold<int>(0, (s, d) => s + d.inMilliseconds);
    return Duration(milliseconds: ms ~/ timed.length);
  }

  /// Bytes a second of one song, on average over the songs fetched whole.
  double? get averageSpeed {
    var bytes = 0;
    var ms = 0;
    for (final r in _done) {
      if (r.speed == null) continue;
      bytes += r.bytes;
      ms += r.took!.inMilliseconds;
    }
    return ms <= 0 ? null : bytes / (ms / 1000);
  }

  /// How many songs failed for each reason, most first.
  List<MapEntry<DownloadFailure, int>> get failuresByReason {
    final counts = <DownloadFailure, int>{};
    for (final r in _done) {
      if (r.ok == false) {
        final f = r.failure ?? DownloadFailure.unknown;
        counts[f] = (counts[f] ?? 0) + 1;
      }
    }
    return counts.entries.toList()..sort((a, b) => b.value - a.value);
  }

  void clear() {
    _records.clear();
    _open.clear();
    _run = null;
    _lastRun = null;
    notifyListeners();
  }

  /// "1.2 MB", "340 KB".
  static String size(int bytes) {
    if (bytes < 1024 * 1024) return '${(bytes / 1024).round()} KB';
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }

  /// "220 KB/s".
  static String speedText(double bytesPerSecond) =>
      '${(bytesPerSecond / 1024).round()} KB/s';

  /// "1 min 5 s", "18 s".
  static String durationText(Duration d) {
    final s = d.inSeconds;
    if (s < 60) return '$s s';
    return '${s ~/ 60} min ${s % 60} s';
  }

  /// A line about [run]: "12 saved, 1 failed · 48.0 MB in 3 min 10 s · 250 KB/s".
  String runText(DownloadRun run) {
    final parts = <String>[
      '${run.saved} saved',
      if (run.reused > 0) '${run.reused} already on the phone',
      if (run.failed > 0) '${run.failed} failed',
    ];
    final took = (run.ended ?? _clock()).difference(run.started);
    final speed = run.speedAt(_clock());
    return '${parts.join(', ')} · ${size(run.bytes)} in ${durationText(took)}'
        '${speed == null ? '' : ' · ${speedText(speed)}'}';
  }

  /// The failures as one line: "Connection dropped 2, YouTube refused… 1".
  String get failuresText {
    final f = failuresByReason;
    if (f.isEmpty) return 'None';
    return f.map((e) => '${e.key.label} ${e.value}').join(', ');
  }

  /// The numbers as plain lines, for the debug report.
  List<String> reportLines() {
    final run = shownRun;
    final avgTime = averageTime;
    final avgSpeed = averageSpeed;
    return [
      'Songs at once: ${_limit == 0 ? 'not started' : _limit}',
      'Run: ${run == null ? 'none yet' : runText(run)}',
      'Average song: ${avgTime == null ? '-' : durationText(avgTime)}'
          '${avgSpeed == null ? '' : ' · ${speedText(avgSpeed)}'}',
      'Saved $savedCount, failed $failedCount, already on the phone '
          '$reusedCount, carried on $resumedCount',
      'Failures: $failuresText',
      for (final r in _records.reversed.take(15))
        '  ${r.songId}: ${_recordText(r)}',
    ];
  }

  static String _recordText(DownloadRecord r) {
    if (r.ok == null) return 'downloading';
    final took = r.took == null ? '' : ' in ${durationText(r.took!)}';
    if (r.ok == false) {
      return 'failed (${(r.failure ?? DownloadFailure.unknown).name}) after '
          '${r.attempts} ${r.attempts == 1 ? 'try' : 'tries'}$took';
    }
    if (r.reused) return 'already on the phone';
    final speed = r.speed;
    return 'saved ${size(r.bytes)}$took'
        '${speed == null ? '' : ' · ${speedText(speed)}'}'
        '${r.resumed ? ' (carried on)' : ''}';
  }
}
