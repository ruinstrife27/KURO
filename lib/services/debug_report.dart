import 'debug_checks.dart';
import 'debug_log_service.dart';
import 'youtube_access.dart';

/// The text a listener sends when something fails: the app and phone, whether
/// YouTube lets requests through, the last connection check, the requests that
/// were answered or refused, and the log. Built from plain values so it can be
/// tested; secrets are hidden before it leaves the app.
class DebugReport {
  const DebugReport._();

  /// How many requests and log lines are included.
  static const maxRequests = 30;
  static const maxLogs = 300;

  /// Names whose value is hidden when they appear as `name=value` or
  /// `name: value` (cookies, tokens, signed-address parts).
  static final RegExp _secret = RegExp(
    r'''\b(__secure-[a-z0-9]+|sapisid|apisid|sid|hsid|ssid|sidcc|authorization|cookie|token|access_token|password|secret|signature|sig|lsig|key|visitor_data|po_token)(\s*[=:]\s*)([^\s&;,"'<>]+)''',
    caseSensitive: false,
  );

  /// [text] with the values of cookies, tokens and signatures replaced.
  static String redact(String text) => text
      .replaceAllMapped(_wholeLine, (m) => '${m[1]}${m[2]}[hidden]')
      .replaceAllMapped(_secret, (m) => '${m[1]}${m[2]}[hidden]');

  /// A cookie or authorization header hides to the end of its line, whatever
  /// the cookies in it are called.
  static final RegExp _wholeLine = RegExp(
    r'''\b((?:set-)?cookie|authorization)(\s*:\s*)[^\r\n]*''',
    caseSensitive: false,
  );

  static String build({
    required String version,
    required String platform,
    required DateTime at,
    required YoutubeAccessMonitor monitor,
    required Iterable<CheckResult> checks,
    required Iterable<LogEntry> logs,
    Iterable<String> downloads = const [],
  }) {
    final out = StringBuffer()
      ..writeln('KURO debug report')
      ..writeln('App: $version')
      ..writeln('Phone: $platform')
      ..writeln('Time: ${at.toIso8601String()}')
      ..writeln()
      ..writeln(
        'YouTube access: ${monitor.state.name} '
        '(${monitor.okCount} answered, ${monitor.blockCount} refused)',
      );

    final results = checks.where((c) => c.state != CheckState.waiting).toList();
    out
      ..writeln()
      ..writeln('Connection check:');
    if (results.isEmpty) {
      out.writeln('  not run');
    } else {
      for (final c in results) {
        final took = c.elapsed == null
            ? ''
            : ' ${c.elapsed!.inMilliseconds} ms';
        final detail = (c.detail ?? '').isEmpty ? '' : ' - ${c.detail}';
        out.writeln('  ${c.name}: ${c.state.name}$took$detail');
      }
    }

    if (downloads.isNotEmpty) {
      out
        ..writeln()
        ..writeln('Downloads:');
      for (final line in downloads) {
        out.writeln('  $line');
      }
    }

    final events = monitor.events.reversed.take(maxRequests).toList();
    out
      ..writeln()
      ..writeln('Requests (newest first):');
    if (events.isEmpty) {
      out.writeln('  none');
    } else {
      for (final e in events) {
        final verdict = e.ok ? 'ok' : 'refused (${e.block!.name})';
        out.writeln(
          '  ${e.at.toIso8601String()} ${e.source}: $verdict - ${e.detail}',
        );
      }
    }

    final lines = logs.toList();
    final shown = lines.length > maxLogs
        ? lines.sublist(lines.length - maxLogs)
        : lines;
    out
      ..writeln()
      ..writeln('Log (${shown.length} lines):');
    if (shown.isEmpty) {
      out.writeln('  empty');
    } else {
      for (final l in shown) {
        out.writeln(l);
      }
    }
    return redact(out.toString());
  }

  /// A file name that sorts by time: `kuro-debug-20260101-093000.txt`.
  static String fileName(DateTime at) {
    String two(int n) => n.toString().padLeft(2, '0');
    return 'kuro-debug-${at.year}${two(at.month)}${two(at.day)}-'
        '${two(at.hour)}${two(at.minute)}${two(at.second)}.txt';
  }
}
