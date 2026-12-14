/// How two version names compare, and when the listener should be told a newer
/// KURO is out. Pure: no requests, no storage, no clock of its own.
class UpdateRules {
  const UpdateRules._();

  /// How long an answer from GitHub is trusted during background-to-foreground
  /// resumes before asking again (4 requests/hour max — well below GitHub's
  /// 60/hour per-IP unauthenticated limit).
  static const checkEvery = Duration(minutes: 15);

  /// Most lines of a release's own words kept for the sheet.
  static const maxNoteLines = 8;

  /// The numbers in a version name: `v1.2.3`, `1.2.3+4` and `1.2.3-beta` all
  /// read as 1, 2, 3. Stops at the first part that does not begin with a
  /// number, and is empty when there is no number at all to read.
  static List<int> parse(String version) {
    var text = version.trim().toLowerCase();
    if (text.startsWith('v')) text = text.substring(1);
    text = text.split(RegExp(r'[+\-_ ]')).first;

    final numbers = <int>[];
    for (final part in text.split('.')) {
      final digits = RegExp(r'^\d+').firstMatch(part)?.group(0);
      if (digits == null) break;
      numbers.add(int.tryParse(digits) ?? 0);
    }
    return numbers;
  }

  /// -1, 0 or 1 as [a] is older than, the same as, or newer than [b]. Missing
  /// parts count as zero, so "1.1" and "1.1.0" are the same version.
  static int compare(String a, String b) {
    final left = parse(a);
    final right = parse(b);
    final length = left.length > right.length ? left.length : right.length;
    for (var i = 0; i < length; i++) {
      final x = i < left.length ? left[i] : 0;
      final y = i < right.length ? right[i] : 0;
      if (x != y) return x < y ? -1 : 1;
    }
    return 0;
  }

  /// Whether [candidate] is a later version than [current]. A name with no
  /// numbers in it is never newer, so a stray tag cannot start a prompt.
  static bool isNewer(String candidate, String current) =>
      parse(candidate).isNotEmpty && compare(candidate, current) > 0;

  /// Whether to ask GitHub again now. A [lastCheck] in the future means the
  /// phone's clock moved back; checking again beats waiting out the difference.
  static bool shouldCheck({DateTime? lastCheck, required DateTime now}) {
    if (lastCheck == null) return true;
    final since = now.difference(lastCheck);
    return since.isNegative || since >= checkEvery;
  }

  /// Whether the sheet should come up for [latest]. A skipped version silences
  /// that build alone, so a later release is still worth asking about.
  static bool shouldPrompt({
    required String latest,
    required String current,
    String? skipped,
  }) {
    if (!isNewer(latest, current)) return false;
    if (skipped == null || skipped.trim().isEmpty) return true;
    return compare(latest, skipped) > 0;
  }

  /// A release's words cut down for a sheet: blank lines dropped, headings read
  /// as plain lines, and at most [maxLines] of them.
  static String summarise(String notes, {int maxLines = maxNoteLines}) {
    final lines = <String>[];
    for (final raw in notes.replaceAll('\r\n', '\n').split('\n')) {
      final line = raw.trim().replaceAll(RegExp(r'^#+\s*'), '');
      if (line.isEmpty) continue;
      lines.add(line);
      if (lines.length == maxLines) break;
    }
    return lines.join('\n');
  }

  /// Parses GitHub release Markdown into structured heading, bullet, and
  /// paragraph blocks with clean inline emphasis (`**bold**`, `` `code` ``,
  /// and `[label](url)` links unwrapped).
  static List<ReleaseNoteBlock> parseNotes(String notes) {
    final blocks = <ReleaseNoteBlock>[];
    var inFence = false;
    for (final raw in notes.replaceAll('\r\n', '\n').split('\n')) {
      final trimmed = raw.trim();
      if (trimmed.startsWith('```')) {
        inFence = !inFence;
        continue;
      }
      if (trimmed.isEmpty) continue;
      if (!inFence && RegExp(r'^([-*_])\1{2,}$').hasMatch(trimmed)) continue;

      if (!inFence && RegExp(r'^#+\s+').hasMatch(trimmed)) {
        final headingText = trimmed.replaceFirst(RegExp(r'^#+\s+'), '').trim();
        final spans = parseInlineSpans(headingText);
        if (spans.isNotEmpty) {
          blocks.add(ReleaseNoteBlock(ReleaseNoteKind.heading, spans));
        }
        continue;
      }

      if (!inFence) {
        final bulletMatch = RegExp(
          r'^(?:[-*•+]|\d+[.)])\s+(.*)$',
        ).firstMatch(trimmed);
        if (bulletMatch != null) {
          final body = bulletMatch.group(1)!.trim();
          final spans = parseInlineSpans(body);
          if (spans.isNotEmpty) {
            blocks.add(ReleaseNoteBlock(ReleaseNoteKind.bullet, spans));
          }
          continue;
        }
      }

      final spans = parseInlineSpans(trimmed);
      if (spans.isNotEmpty) {
        blocks.add(ReleaseNoteBlock(ReleaseNoteKind.paragraph, spans));
      }
    }
    return blocks;
  }

  /// Strips raw Markdown link/backtick/bold syntax into clean [ReleaseNoteSpan]s.
  static List<ReleaseNoteSpan> parseInlineSpans(String input) {
    if (input.isEmpty) return const [];
    // Unwrap Markdown links `[label](url)` -> `label`.
    final unlinked = input.replaceAllMapped(
      RegExp(r'\[([^\]]+)\]\([^)]+\)'),
      (m) => m.group(1) ?? '',
    );
    final tokenPattern = RegExp(r'(\*\*([^*]+)\*\*|__([^_]+)__|`([^`]+)`)');
    final spans = <ReleaseNoteSpan>[];
    var cursor = 0;

    void push(String text, {bool bold = false}) {
      if (text.isEmpty) return;
      if (spans.isNotEmpty && spans.last.bold == bold) {
        final prev = spans.removeLast();
        spans.add(ReleaseNoteSpan('${prev.text}$text', bold: bold));
      } else {
        spans.add(ReleaseNoteSpan(text, bold: bold));
      }
    }

    for (final match in tokenPattern.allMatches(unlinked)) {
      if (match.start > cursor) {
        push(unlinked.substring(cursor, match.start));
      }
      final boldText = match.group(2) ?? match.group(3);
      final codeText = match.group(4);
      if (boldText != null) {
        push(boldText, bold: true);
      } else if (codeText != null) {
        push(codeText, bold: true);
      }
      cursor = match.end;
    }
    if (cursor < unlinked.length) {
      push(unlinked.substring(cursor));
    }
    return spans;
  }

  /// Returns [title] only when it carries a real release subtitle beyond just
  /// repeating the app name and [version] (e.g. "KURO 1.2.0 — Liquid Glass"
  /// returns "Liquid Glass"; "KURO 1.1.0" or "v1.1.0" returns null).
  static String? distinctTitle({
    required String title,
    required String version,
  }) {
    var cleaned = title.trim();
    if (cleaned.isEmpty) return null;
    final escapedVer = RegExp.escape(version.trim());
    cleaned = cleaned.replaceFirst(
      RegExp(
        '^\\s*(?:kuro\\s*)?(?:v?$escapedVer)\\s*[-—:·|]*\\s*',
        caseSensitive: false,
      ),
      '',
    );
    if (cleaned.isEmpty) return null;
    if (cleaned.toLowerCase() == 'kuro') return null;
    return cleaned;
  }

  static const _months = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];

  /// Short human-readable release date ("Nov 20, 2026").
  static String formatDate(DateTime date) {
    final local = date.toLocal();
    return '${_months[local.month - 1]} ${local.day}, ${local.year}';
  }

  /// Human-readable byte size ("24.6 MB" or "840 KB").
  static String formatSize(int bytes) {
    if (bytes >= 1024 * 1024) {
      final mb = bytes / (1024 * 1024);
      return '${mb >= 100 ? mb.toStringAsFixed(0) : mb.toStringAsFixed(1)} MB';
    }
    final kb = (bytes / 1024).round();
    return '${kb < 1 ? 1 : kb} KB';
  }
}

enum ReleaseNoteKind { heading, bullet, paragraph }

class ReleaseNoteSpan {
  const ReleaseNoteSpan(this.text, {this.bold = false});

  final String text;
  final bool bold;
}

class ReleaseNoteBlock {
  const ReleaseNoteBlock(this.kind, this.spans);

  final ReleaseNoteKind kind;
  final List<ReleaseNoteSpan> spans;

  String get plainText => spans.map((s) => s.text).join();
}
