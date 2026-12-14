import 'dart:async';
import 'package:flutter/foundation.dart';

enum LogLevel { info, stream, download, exoplayer, network, storage, error }

class LogEntry {
  final DateTime timestamp;
  final LogLevel level;
  final String tag;
  final String message;
  final String? details;

  LogEntry({
    required this.timestamp,
    required this.level,
    required this.tag,
    required this.message,
    this.details,
  });

  String get formattedTime {
    final h = timestamp.hour.toString().padLeft(2, '0');
    final m = timestamp.minute.toString().padLeft(2, '0');
    final s = timestamp.second.toString().padLeft(2, '0');
    final ms = timestamp.millisecond.toString().padLeft(3, '0');
    return '$h:$m:$s.$ms';
  }

  String get levelLabel {
    switch (level) {
      case LogLevel.info:
        return 'INFO';
      case LogLevel.stream:
        return 'STREAM';
      case LogLevel.download:
        return 'DOWNLOAD';
      case LogLevel.exoplayer:
        return 'EXOPLAYER';
      case LogLevel.network:
        return 'NETWORK';
      case LogLevel.storage:
        return 'STORAGE';
      case LogLevel.error:
        return 'ERROR';
    }
  }

  @override
  String toString() {
    final detailStr = details != null && details!.isNotEmpty ? '\nDetails: $details' : '';
    return '[$formattedTime] [$levelLabel] [$tag] $message$detailStr';
  }
}

class DebugLogService {
  static final DebugLogService _instance = DebugLogService._internal();
  factory DebugLogService() => _instance;
  DebugLogService._internal();

  static const int maxLogs = 300;
  final List<LogEntry> _logs = [];
  final StreamController<List<LogEntry>> _streamController = StreamController<List<LogEntry>>.broadcast();

  Stream<List<LogEntry>> get logStream => _streamController.stream;
  List<LogEntry> get logs => List.unmodifiable(_logs);

  void _addLog(LogLevel level, String tag, String message, {String? details}) {
    final entry = LogEntry(
      timestamp: DateTime.now(),
      level: level,
      tag: tag,
      message: message,
      details: details,
    );

    if (_logs.length >= maxLogs) {
      _logs.removeAt(0);
    }
    _logs.add(entry);

    if (kDebugMode) {
      debugPrint(entry.toString());
    }

    if (!_streamController.isClosed) {
      _streamController.add(List.unmodifiable(_logs));
    }
  }

  void info(String tag, String message, {String? details}) {
    _addLog(LogLevel.info, tag, message, details: details);
  }

  void stream(String tag, String message, {String? details}) {
    _addLog(LogLevel.stream, tag, message, details: details);
  }

  void download(String tag, String message, {String? details}) {
    _addLog(LogLevel.download, tag, message, details: details);
  }

  void player(String tag, String message, {String? details}) {
    _addLog(LogLevel.exoplayer, tag, message, details: details);
  }

  void network(String tag, String message, {String? details}) {
    _addLog(LogLevel.network, tag, message, details: details);
  }

  void storage(String tag, String message, {String? details}) {
    _addLog(LogLevel.storage, tag, message, details: details);
  }

  void error(String tag, String message, {Object? error, StackTrace? stackTrace}) {
    final detailStr = StringBuffer();
    if (error != null) detailStr.writeln('Error: $error');
    if (stackTrace != null) detailStr.writeln('StackTrace: $stackTrace');
    _addLog(
      LogLevel.error,
      tag,
      message,
      details: detailStr.isNotEmpty ? detailStr.toString() : null,
    );
  }

  void clear() {
    _logs.clear();
    if (!_streamController.isClosed) {
      _streamController.add(List.unmodifiable(_logs));
    }
  }

  String exportLogsAsString() {
    return _logs.map((e) => e.toString()).join('\n');
  }
}
