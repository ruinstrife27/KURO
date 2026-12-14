import '../../providers/account_options_provider.dart';
import '../../services/account_bridge.dart';
import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../providers/account_feed_provider.dart';
import '../../providers/connectivity_provider.dart';
import '../../providers/library_sync_provider.dart';
import '../../providers/player_provider.dart';
import '../../services/connection_speed.dart';
import '../../services/debug_checks.dart';
import '../../services/debug_log_service.dart';
import '../../services/debug_report.dart';
import '../../services/download_stats.dart';
import '../../services/share_text_file.dart';
import '../../services/storage_service.dart';
import '../../services/yt_account.dart';
import '../../services/youtube_access.dart';
import '../../theme/kuro_colors.dart';
import '../screens/settings_screen.dart' show kuroVersionLabel;
import '../glass/glass_kit.dart';
import '../settings/settings_widgets.dart';
import '../widgets/kuro_loader.dart';
import '../widgets/liquid_glass_toast.dart';
import 'download_stats_card.dart';

/// A song that is always there, used by the connection check.
const String debugCheckVideoId = '4NRXx6U8ABQ';

enum _Tab { overview, logs, requests }

/// What is going on inside the app: whether YouTube lets requests through, a
/// connection check that says where a song's route breaks, the live log and the
/// requests YouTube answered or refused.
class DebugScreen extends StatefulWidget {
  const DebugScreen({
    super.key,
    this.checks,
    this.monitor,
    this.logs,
    this.share,
    this.downloadStats,
  });

  /// Replaces the shared download numbers. For tests.
  final DownloadStats? downloadStats;

  /// Hands the report to the phone's share sheet. For tests, which pass their
  /// own and read what was sent.
  final Future<void> Function(String fileName, String text)? share;

  /// Replaces the real connection check. For tests.
  final DebugChecks? checks;

  /// Replaces the shared access monitor. For tests.
  final YoutubeAccessMonitor? monitor;

  /// Replaces the shared log. For tests.
  final DebugLogService? logs;

  static Future<void> open(BuildContext context) => Navigator.of(
    context,
  ).push(MaterialPageRoute<void>(builder: (_) => const DebugScreen()));

  @override
  State<DebugScreen> createState() => _DebugScreenState();
}

class _DebugScreenState extends State<DebugScreen> {
  _Tab _tab = _Tab.overview;

  late final YoutubeAccessMonitor _monitor =
      widget.monitor ?? YoutubeAccessMonitor.instance;
  late final DebugLogService _log = widget.logs ?? DebugLogService();

  List<CheckResult> _results = const [];
  bool _running = false;
  bool _disposed = false;

  // Logs
  String _query = '';
  _LogFilter _filter = _LogFilter.all;
  final Set<LogEntry> _open = {};

  int? _cacheBytes;

  @override
  void initState() {
    super.initState();
    unawaited(_loadCache());
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  Future<void> _loadCache() async {
    try {
      final bytes = await StorageService().getCacheSizeBytes();
      if (!_disposed && mounted) setState(() => _cacheBytes = bytes);
    } catch (_) {}
  }

  Future<void> _runChecks() async {
    if (_running) return;
    setState(() {
      _running = true;
      _results = [for (final n in DebugChecks.names) CheckResult(name: n)];
    });
    final checks = widget.checks ?? DebugChecks.live();
    final done = await checks.run(
      debugCheckVideoId,
      onUpdate: (r) {
        if (!_disposed && mounted) setState(() => _results = r);
      },
    );
    if (_disposed || !mounted) return;
    setState(() {
      _results = done;
      _running = false;
    });
  }

  static Future<void> _shareFile(String fileName, String text) =>
      shareTextFile(fileName, text, subject: 'KURO debug report');

  /// Sends a report of what the app knows: version, phone, YouTube access, the
  /// last check, recent requests and the log, with secrets hidden.
  Future<void> _shareReport() async {
    final now = DateTime.now();
    final text = DebugReport.build(
      version: kuroVersionLabel,
      platform:
          '${Platform.operatingSystem} ${Platform.operatingSystemVersion}',
      at: now,
      monitor: _monitor,
      checks: _results,
      logs: _log.logs,
      downloads: (widget.downloadStats ?? DownloadStats.shared).reportLines(),
    );
    try {
      await (widget.share ?? _shareFile)(DebugReport.fileName(now), text);
    } catch (_) {
      if (!mounted) return;
      // No share sheet: the text goes to the clipboard instead.
      await Clipboard.setData(ClipboardData(text: text));
      if (!mounted) return;
      LiquidGlassToast.show(
        context,
        message: 'Report copied',
        subtitle: 'Sharing is not available here',
        icon: Icons.copy_rounded,
      );
    }
  }

  void _copyLogs() {
    final text = _log.exportLogsAsString();
    Clipboard.setData(ClipboardData(text: text.isEmpty ? '(no logs)' : text));
    LiquidGlassToast.show(
      context,
      message: 'Logs copied',
      icon: Icons.copy_rounded,
    );
  }

  @override
  Widget build(BuildContext context) {
    final kuro = context.kuro;
    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 8, 14, 0),
              child: Row(
                children: [
                  GlassBackButton(onTap: () => Navigator.of(context).pop()),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Text(
                      'Debug',
                      style: TextStyle(
                        fontSize: 34,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -1.3,
                        color: kuro.ink,
                      ),
                    ),
                  ),
                  GlassIconButton(
                    icon: Icons.ios_share_rounded,
                    label: 'Share report',
                    size: 40,
                    iconSize: 20,
                    onTap: _shareReport,
                  ),
                  if (_tab == _Tab.logs) ...[
                    const SizedBox(width: 8),
                    GlassIconButton(
                      icon: Icons.copy_rounded,
                      label: 'Copy logs',
                      size: 40,
                      iconSize: 20,
                      onTap: _copyLogs,
                    ),
                    const SizedBox(width: 8),
                    GlassIconButton(
                      icon: Icons.delete_outline_rounded,
                      label: 'Clear logs',
                      size: 40,
                      iconSize: 20,
                      onTap: () {
                        _log.clear();
                        setState(_open.clear);
                      },
                    ),
                  ],
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 4),
              child: PillChoice<_Tab>(
                options: const [
                  (_Tab.overview, 'Overview'),
                  (_Tab.logs, 'Logs'),
                  (_Tab.requests, 'Requests'),
                ],
                selected: _tab,
                onChanged: (t) => setState(() => _tab = t),
              ),
            ),
            Expanded(
              child: switch (_tab) {
                _Tab.overview => _buildOverview(context),
                _Tab.logs => _buildLogs(context),
                _Tab.requests => _buildRequests(context),
              },
            ),
          ],
        ),
      ),
    );
  }

  // ---------------------------------------------------------------- Overview

  Widget _buildOverview(BuildContext context) {
    final connectivity = context.watch<ConnectivityProvider?>();
    final player = context.watch<PlayerProvider?>();
    final account = context.watch<YtAccountProvider?>();
    final feed = context.watch<AccountFeedProvider?>();
    final librarySync = context.watch<LibrarySyncProvider?>();
    final options = context.watch<AccountOptions?>();
    final bridge = context.read<AccountBridge?>();
    return ListenableBuilder(
      listenable: _monitor,
      builder: (context, _) {
        return ListView(
          physics: const AlwaysScrollableScrollPhysics(
            parent: BouncingScrollPhysics(),
          ),
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 60),
          children: [
            const SettingsCaption('YOUTUBE ACCESS'),
            _AccessCard(monitor: _monitor),
            const SettingsCaption('CONNECTION CHECK'),
            SettingsCard(
              padding: const EdgeInsets.symmetric(vertical: 6),
              children: [
                for (final r in _results)
                  _CheckRow(result: r, key: ValueKey('check-${r.name}')),
                if (_results.isEmpty)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                    child: Text(
                      'Follows the route a song takes to play and shows where '
                      'it breaks, and whether YouTube is refusing.',
                      style: TextStyle(
                        color: context.kuro.inkSecondary,
                        fontSize: 14,
                        height: 1.35,
                      ),
                    ),
                  ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 8, 12, 6),
                  child: GlassButton(
                    label: _running ? 'Checking…' : 'Run check',
                    icon: Icons.network_check_rounded,
                    primary: true,
                    expand: true,
                    onTap: _running ? null : _runChecks,
                  ),
                ),
              ],
            ),
            const SettingsCaption('THIS PHONE'),
            SettingsCard(
              children: [
                SettingsRow(
                  title: 'Network',
                  icon: Icons.wifi_rounded,
                  value: _networkText(connectivity),
                  chevron: false,
                ),
                SettingsRow(
                  title: 'Now playing',
                  icon: Icons.music_note_rounded,
                  value: _playerText(player),
                  chevron: false,
                ),
                SettingsRow(
                  title: 'Saved songs',
                  icon: Icons.download_done_rounded,
                  value: _cacheBytes == null ? '…' : _size(_cacheBytes!),
                  chevron: false,
                ),
              ],
            ),
            const SettingsCaption('DOWNLOADS'),
            DownloadStatsCard(stats: widget.downloadStats ?? DownloadStats.shared),
            if (account != null) ...[
              const SettingsCaption('YOUTUBE MUSIC ACCOUNT'),
              SettingsCard(
                children: [
                  SettingsRow(
                    title: 'Signed in',
                    icon: Icons.account_circle_outlined,
                    value: account.signedIn
                        ? (account.info?.name ?? 'Yes')
                        : 'No',
                    chevron: false,
                  ),
                  SettingsRow(
                    title: 'YouTube session',
                    icon: Icons.cookie_outlined,
                    detail: account.cookieNames.isEmpty
                        ? (NativeAccountCookies.lastProblem ??
                              'No YouTube cookies in the web view')
                        : account.cookieNames.join(', '),
                    value: account.signedIn ? 'Found' : 'None',
                    chevron: false,
                  ),
                  SettingsRow(
                    title: 'Google session',
                    icon: Icons.verified_user_outlined,
                    value: account.googleSession ? 'Found' : 'None',
                    chevron: false,
                  ),
                  if (feed != null)
                    SettingsRow(
                      title: 'Recommendations',
                      icon: Icons.auto_awesome_outlined,
                      detail: feed.status,
                      value: feed.loading ? 'Loading' : null,
                      chevron: false,
                    ),
                  if (librarySync != null)
                    SettingsRow(
                      title: 'Library sync',
                      icon: Icons.sync_rounded,
                      detail: switch (librarySync.state) {
                        LibrarySyncState.idle => 'Not synced yet',
                        LibrarySyncState.syncing => librarySync.progress,
                        LibrarySyncState.done =>
                          librarySync.summary.isEmpty
                              ? 'Done'
                              : librarySync.summary,
                        LibrarySyncState.failed =>
                          'Failed: ${librarySync.error ?? 'unknown'}',
                      },
                      chevron: false,
                    ),
                  if (feed != null)
                    SettingsRow(
                      title: 'YouTube history',
                      icon: Icons.history_rounded,
                      detail: feed.historyStatus,
                      chevron: false,
                    ),
                  if (options != null)
                    SettingsRow(
                      title: 'Account options',
                      icon: Icons.tune_rounded,
                      detail:
                          'Age-restricted with account: ${options.ageWithAccount ? 'on' : 'off'}. '
                          'Stream fallback: ${options.streamFallbackWithAccount ? 'on' : 'off'}. '
                          'Use history: ${options.useHistory ? 'on' : 'off'}. '
                          'Send likes: ${options.sendLikes ? 'on' : 'off'}'
                          '${bridge == null ? '' : ' (${bridge.sent} sent${bridge.lastError == null ? '' : ', last failed: ${bridge.lastError}'})'}',
                      chevron: false,
                    ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
                    child: GlassButton(
                      label: 'Check again',
                      icon: Icons.refresh_rounded,
                      expand: true,
                      onTap: () async {
                        await account.refresh();
                        await account.loadInfo();
                        await feed?.refresh(account);
                      },
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
                    child: GlassButton(
                      label: 'Clear the web sign-in',
                      icon: Icons.logout_rounded,
                      expand: true,
                      onTap: () async {
                        // Works even when the cookies cannot be read, so a
                        // stuck sign-in can always be wiped and started again.
                        await account.signOut();
                        await feed?.refresh(account);
                      },
                    ),
                  ),
                ],
              ),
            ],
          ],
        );
      },
    );
  }

  static String _networkText(ConnectivityProvider? c) {
    if (c == null) return 'Unknown';
    if (c.isOffline) return 'Offline';
    return switch (c.speed) {
      ConnectionSpeed.good => 'Online',
      ConnectionSpeed.slow => 'Slow',
      ConnectionSpeed.weak => 'Very weak',
    };
  }

  static String _playerText(PlayerProvider? p) {
    final song = p?.currentSong;
    if (song == null) return 'Nothing';
    final state = p!.isLoading
        ? 'starting'
        : p.isBuffering
        ? 'buffering'
        : p.isPlaying
        ? 'playing'
        : 'paused';
    return '${song.title} · $state';
  }

  static String _size(int bytes) {
    if (bytes < 1024 * 1024) return '${(bytes / 1024).round()} KB';
    final mb = bytes / (1024 * 1024);
    return mb < 1024
        ? '${mb.toStringAsFixed(mb < 10 ? 1 : 0)} MB'
        : '${(mb / 1024).toStringAsFixed(1)} GB';
  }

  // -------------------------------------------------------------------- Logs

  Widget _buildLogs(BuildContext context) {
    final kuro = context.kuro;
    return StreamBuilder<List<LogEntry>>(
      stream: _log.logStream,
      initialData: _log.logs,
      builder: (context, snapshot) {
        final all = snapshot.data ?? const <LogEntry>[];
        final q = _query.trim().toLowerCase();
        final shown = [
          for (final e in all.reversed)
            if (_filter.matches(e) &&
                (q.isEmpty ||
                    e.message.toLowerCase().contains(q) ||
                    e.tag.toLowerCase().contains(q) ||
                    (e.details?.toLowerCase().contains(q) ?? false)))
              e,
        ];
        final problems = all.where((e) => e.level == LogLevel.error).length;
        return Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 6),
              child: TextField(
                onChanged: (v) => setState(() => _query = v),
                style: TextStyle(color: kuro.ink, fontSize: 14),
                cursorColor: kuro.accent,
                decoration: InputDecoration(
                  hintText: 'Search the log',
                  hintStyle: TextStyle(color: kuro.inkMuted, fontSize: 14),
                  prefixIcon: Icon(
                    Icons.search_rounded,
                    size: 20,
                    color: kuro.inkMuted,
                  ),
                  filled: true,
                  fillColor: kuro.tint(0.08),
                  isDense: true,
                  contentPadding: const EdgeInsets.symmetric(vertical: 10),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: BorderSide.none,
                  ),
                ),
              ),
            ),
            SizedBox(
              height: 40,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                children: [
                  for (final f in _LogFilter.values)
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: _FilterChip(
                        label: f == _LogFilter.problems && problems > 0
                            ? '${f.label} $problems'
                            : f.label,
                        selected: _filter == f,
                        onTap: () => setState(() => _filter = f),
                      ),
                    ),
                ],
              ),
            ),
            Expanded(
              child: shown.isEmpty
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(32),
                        child: Text(
                          all.isEmpty
                              ? 'Nothing logged yet. Play a song and it appears here.'
                              : 'Nothing matches.',
                          textAlign: TextAlign.center,
                          style: TextStyle(color: kuro.inkMuted, fontSize: 14),
                        ),
                      ),
                    )
                  : ListView.builder(
                      padding: const EdgeInsets.fromLTRB(16, 4, 16, 60),
                      itemCount: shown.length,
                      itemBuilder: (context, i) {
                        final e = shown[i];
                        return _LogRow(
                          entry: e,
                          open: _open.contains(e),
                          onTap: () => setState(() {
                            if (!_open.remove(e)) _open.add(e);
                          }),
                        );
                      },
                    ),
            ),
          ],
        );
      },
    );
  }

  // ---------------------------------------------------------------- Requests

  Widget _buildRequests(BuildContext context) {
    return ListenableBuilder(
      listenable: _monitor,
      builder: (context, _) {
        final events = _monitor.events.reversed.toList();
        final kuro = context.kuro;
        if (events.isEmpty) {
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(32),
              child: Text(
                'No requests to YouTube yet. Each answer, and each refusal, '
                'is listed here.',
                textAlign: TextAlign.center,
                style: TextStyle(color: kuro.inkMuted, fontSize: 14),
              ),
            ),
          );
        }
        return ListView(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 60),
          children: [
            SettingsCaption(
              '${_monitor.okCount} ANSWERED · ${_monitor.blockCount} REFUSED',
            ),
            SettingsCard(
              children: [for (final e in events) _EventRow(event: e)],
            ),
            Padding(
              padding: const EdgeInsets.only(top: 14),
              child: Align(
                alignment: Alignment.centerLeft,
                child: FlatTextButton(
                  label: 'Clear this list',
                  fontSize: 15,
                  color: kuro.danger,
                  onTap: _monitor.clear,
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

// ---------------------------------------------------------------- Pieces

/// A dev colour that stays readable on both looks.
Color _tone(BuildContext context, Color dark, Color light) =>
    context.kuro.isLight ? light : dark;

Color _good(BuildContext c) =>
    _tone(c, const Color(0xFF34D399), const Color(0xFF047857));
Color _warn(BuildContext c) =>
    _tone(c, const Color(0xFFFBBF24), const Color(0xFFB45309));

class _AccessCard extends StatelessWidget {
  const _AccessCard({required this.monitor});

  final YoutubeAccessMonitor monitor;

  @override
  Widget build(BuildContext context) {
    final kuro = context.kuro;
    final state = monitor.state;
    final (
      Color color,
      IconData icon,
      String title,
      String line,
    ) = switch (state) {
      YoutubeAccess.blocked => (
        kuro.danger,
        Icons.block_rounded,
        'YouTube is blocking requests',
        monitor.currentKind?.advice ?? '',
      ),
      YoutubeAccess.suspected => (
        _warn(context),
        Icons.warning_amber_rounded,
        'A request was refused',
        '${monitor.currentKind?.title ?? 'Refused'}. One refusal can be a '
            'one-off; if it repeats this turns to blocked.',
      ),
      YoutubeAccess.working => (
        _good(context),
        Icons.check_circle_outline_rounded,
        'YouTube is answering',
        'Requests are getting through.',
      ),
      YoutubeAccess.unknown => (
        kuro.inkMuted,
        Icons.help_outline_rounded,
        'Not tested yet',
        'Play a song or run the check to find out.',
      ),
    };
    return SettingsCard(
      padding: const EdgeInsets.all(16),
      children: [
        Semantics(
          container: true,
          label: 'YouTube access: $title',
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(icon, color: color, size: 30),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        color: kuro.ink,
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    if (line.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(
                        line,
                        style: TextStyle(
                          color: kuro.inkSecondary,
                          fontSize: 14,
                          height: 1.35,
                        ),
                      ),
                    ],
                    const SizedBox(height: 8),
                    Text(
                      '${monitor.okCount} answered · ${monitor.blockCount} refused'
                      '${monitor.lastBlock == null ? '' : ' · last refusal ${_ago(monitor.lastBlock!.at)}'}',
                      style: TextStyle(color: kuro.inkMuted, fontSize: 12.5),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _CheckRow extends StatelessWidget {
  const _CheckRow({super.key, required this.result});

  final CheckResult result;

  @override
  Widget build(BuildContext context) {
    final kuro = context.kuro;
    final (Color color, Widget icon) = switch (result.state) {
      CheckState.waiting => (
        kuro.inkMuted,
        Icon(Icons.circle_outlined, size: 20, color: kuro.inkMuted),
      ),
      CheckState.running => (
        kuro.accent,
        KuroLoader(size: 20, color: kuro.accent, semanticLabel: null),
      ),
      CheckState.passed => (
        _good(context),
        Icon(Icons.check_circle_rounded, size: 20, color: _good(context)),
      ),
      CheckState.failed => (
        kuro.danger,
        Icon(Icons.cancel_rounded, size: 20, color: kuro.danger),
      ),
      CheckState.blocked => (
        kuro.danger,
        Icon(Icons.block_rounded, size: 20, color: kuro.danger),
      ),
    };
    final ms = result.elapsed?.inMilliseconds;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Row(
        children: [
          SizedBox(width: 24, height: 24, child: Center(child: icon)),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  result.name,
                  style: TextStyle(
                    color: kuro.ink,
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                if (result.detail != null)
                  Text(
                    result.detail!,
                    style: TextStyle(
                      color: result.state == CheckState.passed
                          ? kuro.inkSecondary
                          : color,
                      fontSize: 13,
                    ),
                  ),
                if (result.state == CheckState.blocked && result.block != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(
                      result.block!.advice,
                      style: TextStyle(
                        color: kuro.inkSecondary,
                        fontSize: 12.5,
                        height: 1.3,
                      ),
                    ),
                  ),
              ],
            ),
          ),
          if (ms != null)
            Text(
              ms >= 1000 ? '${(ms / 1000).toStringAsFixed(1)} s' : '$ms ms',
              style: TextStyle(color: kuro.inkMuted, fontSize: 13),
            ),
        ],
      ),
    );
  }
}

enum _LogFilter {
  all('All'),
  problems('Problems'),
  stream('Stream'),
  player('Player'),
  network('Network'),
  storage('Storage');

  const _LogFilter(this.label);
  final String label;

  bool matches(LogEntry e) => switch (this) {
    _LogFilter.all => true,
    _LogFilter.problems => e.level == LogLevel.error,
    _LogFilter.stream => e.level == LogLevel.stream,
    _LogFilter.player => e.level == LogLevel.exoplayer,
    _LogFilter.network => e.level == LogLevel.network,
    _LogFilter.storage =>
      e.level == LogLevel.storage || e.level == LogLevel.download,
  };
}

class _FilterChip extends StatelessWidget {
  const _FilterChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final kuro = context.kuro;
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      excludeSemantics: true,
      child: GestureDetector(
        onTap: onTap,
        behavior: HitTestBehavior.opaque,
        child: Container(
          alignment: Alignment.center,
          padding: const EdgeInsets.symmetric(horizontal: 14),
          decoration: BoxDecoration(
            color: selected ? kuro.accent : kuro.tint(0.08),
            borderRadius: BorderRadius.circular(20),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: selected ? kuro.onAccent : kuro.inkSecondary,
            ),
          ),
        ),
      ),
    );
  }
}

class _LogRow extends StatelessWidget {
  const _LogRow({required this.entry, required this.open, required this.onTap});

  final LogEntry entry;
  final bool open;
  final VoidCallback onTap;

  static String _name(LogLevel l) => switch (l) {
    LogLevel.info => 'Info',
    LogLevel.stream => 'Stream',
    LogLevel.download => 'Download',
    LogLevel.exoplayer => 'Player',
    LogLevel.network => 'Network',
    LogLevel.storage => 'Storage',
    LogLevel.error => 'Error',
  };

  @override
  Widget build(BuildContext context) {
    final kuro = context.kuro;
    final dot = switch (entry.level) {
      LogLevel.error => kuro.danger,
      LogLevel.network => _warn(context),
      LogLevel.stream => _good(context),
      _ => kuro.accent,
    };
    final hasDetails = (entry.details ?? '').isNotEmpty;
    return GestureDetector(
      onTap: hasDetails ? onTap : null,
      behavior: HitTestBehavior.opaque,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 7),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 5, right: 10),
              child: Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(color: dot, shape: BoxShape.circle),
              ),
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${entry.formattedTime}  ${_name(entry.level)} · ${entry.tag}',
                    style: TextStyle(
                      color: kuro.inkMuted,
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    entry.message,
                    maxLines: open ? null : 3,
                    overflow: open ? null : TextOverflow.ellipsis,
                    style: TextStyle(
                      color: kuro.ink,
                      fontSize: 14,
                      height: 1.3,
                    ),
                  ),
                  if (hasDetails)
                    open
                        ? Container(
                            width: double.infinity,
                            margin: const EdgeInsets.only(top: 6),
                            padding: const EdgeInsets.all(10),
                            decoration: BoxDecoration(
                              color: kuro.tint(0.07),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: SelectableText(
                              entry.details!,
                              style: TextStyle(
                                color: kuro.inkSecondary,
                                fontSize: 12,
                                fontFamily: 'monospace',
                                height: 1.35,
                              ),
                            ),
                          )
                        : Padding(
                            padding: const EdgeInsets.only(top: 2),
                            child: Text(
                              'Tap for details',
                              style: TextStyle(
                                color: kuro.inkMuted,
                                fontSize: 12,
                              ),
                            ),
                          ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _EventRow extends StatelessWidget {
  const _EventRow({required this.event});

  final AccessEvent event;

  @override
  Widget build(BuildContext context) {
    final kuro = context.kuro;
    final ok = event.ok;
    final color = ok ? _good(context) : kuro.danger;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      child: Row(
        children: [
          Icon(
            ok ? Icons.check_circle_rounded : Icons.block_rounded,
            size: 20,
            color: color,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  ok ? event.source : '${event.source} · ${event.block!.title}',
                  style: TextStyle(
                    color: kuro.ink,
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                if (!ok)
                  Text(
                    event.detail,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: kuro.inkSecondary, fontSize: 13),
                  ),
              ],
            ),
          ),
          Text(
            _ago(event.at),
            style: TextStyle(color: kuro.inkMuted, fontSize: 13),
          ),
        ],
      ),
    );
  }
}

String _ago(DateTime at) {
  final d = DateTime.now().difference(at);
  if (d.inSeconds < 5) return 'just now';
  if (d.inSeconds < 60) return '${d.inSeconds} s ago';
  if (d.inMinutes < 60) return '${d.inMinutes} min ago';
  return '${d.inHours} h ago';
}
