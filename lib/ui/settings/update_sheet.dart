import 'dart:async';

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../models/app_update.dart';
import '../../services/apk_updater.dart';
import '../../services/update_rules.dart';
import '../../services/update_watch.dart';
import '../../services/whats_new.dart';
import '../../theme/kuro_colors.dart';
import '../glass/glass_kit.dart';
import '../widgets/liquid_glass_toast.dart';
import 'release_notes_view.dart';

/// Opens a release outside the app when running on a non-Android platform, when
/// a release has no attached `.apk`, or when the listener chooses the browser
/// fallback. Tests put their own in place of [open].
class ReleaseOpener {
  const ReleaseOpener._();

  /// Hands [url] to the browser. True when something took it.
  static Future<bool> Function(Uri url) open = _launch;

  static Future<bool> _launch(Uri url) =>
      launchUrl(url, mode: LaunchMode.externalApplication);

  /// The link for [update]: the APK itself when the release carries one, so
  /// the listener does not have to find it among the release's other files.
  static Uri? linkFor(AppUpdate update) =>
      Uri.tryParse(update.apkUrl ?? update.pageUrl);
}

/// Says a newer KURO is out, with what changed and an in-app way to install it.
Future<void> showUpdateSheet(
  BuildContext context, {
  required AppUpdate update,
  required String current,
  UpdateWatch? watch,
  ApkUpdater? updater,
}) => showGlassSheet<void>(
  context,
  title: 'Update available',
  builder: (_) => UpdateSheetBody(
    update: update,
    current: current,
    watch: watch,
    updater: updater,
  ),
);

enum _UpdateStage {
  idle,
  downloading,
  needsPermission,
  failed,
}

/// The body of the update sheet: the new version, what changed, a live in-app
/// APK download progress bar on Android (handing straight to the system
/// package installer), and fallbacks when offline or waiting on permission.
class UpdateSheetBody extends StatefulWidget {
  const UpdateSheetBody({
    super.key,
    required this.update,
    required this.current,
    this.watch,
    this.updater,
  });

  final AppUpdate update;

  /// The running version, shown so the jump is clear.
  final String current;

  final UpdateWatch? watch;
  final ApkUpdater? updater;

  @override
  State<UpdateSheetBody> createState() => _UpdateSheetBodyState();
}

class _UpdateSheetBodyState extends State<UpdateSheetBody>
    with WidgetsBindingObserver {
  _UpdateStage _stage = _UpdateStage.idle;
  ApkDownloadProgress _progress = const ApkDownloadProgress(receivedBytes: 0);
  ApkDownloadToken? _token;
  String? _downloadedApkPath;
  bool _installingCached = false;

  UpdateWatch get _watch => widget.watch ?? UpdateWatch.shared;
  ApkUpdater get _updater => widget.updater ?? ApkUpdater.shared;

  bool get _canDownloadInApp {
    final apkUrl = widget.update.apkUrl?.trim();
    return _updater.isSupported && apkUrl != null && apkUrl.isNotEmpty;
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _token?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // When returning from Android's "Install unknown apps" screen after
    // allowing KURO, MainActivity.onResume triggers the pending package
    // installer automatically; close the waiting sheet once permission is on.
    if (state == AppLifecycleState.resumed &&
        _stage == _UpdateStage.needsPermission) {
      unawaited(_checkPermissionAfterResume());
    }
  }

  Future<void> _checkPermissionAfterResume() async {
    final allowed = await _updater.canInstallPackages();
    if (!mounted || !allowed) return;
    _markUpdateHandled();
    Navigator.of(context).pop();
  }

  void _markUpdateHandled() {
    _watch.dismissAvailable(widget.update.version);
    _watch.clear();
  }

  Future<void> _startUpdate() async {
    if (!_canDownloadInApp) {
      await _openInBrowser();
      return;
    }

    // Save release notes locally first so the newly installed APK can show
    // "What's new" immediately on its first launch, even offline.
    await WhatsNew().remember(widget.update);
    if (!mounted) return;

    _token?.cancel();
    final token = ApkDownloadToken();
    _token = token;

    setState(() {
      _stage = _UpdateStage.downloading;
      _progress = ApkDownloadProgress(
        receivedBytes: 0,
        totalBytes: widget.update.apkSizeBytes,
      );
    });

    final result = await _updater.downloadAndInstall(
      widget.update,
      token: token,
      onProgress: (p) {
        if (!mounted || token.isCancelled) return;
        setState(() => _progress = p);
      },
    );

    if (!mounted) return;
    if (identical(_token, token)) _token = null;

    switch (result.outcome) {
      case ApkInstallOutcome.launched:
        _markUpdateHandled();
        Navigator.of(context).pop();
      case ApkInstallOutcome.needsPermission:
        setState(() {
          _downloadedApkPath = result.apkPath;
          _stage = _UpdateStage.needsPermission;
        });
      case ApkInstallOutcome.cancelled:
        setState(() => _stage = _UpdateStage.idle);
      case ApkInstallOutcome.failed:
        setState(() => _stage = _UpdateStage.failed);
    }
  }

  void _cancelDownload() {
    final active = _token;
    _token = null;
    active?.cancel();
    if (mounted) {
      setState(() => _stage = _UpdateStage.idle);
    }
  }

  Future<void> _installCached() async {
    final path = _downloadedApkPath;
    if (path == null || _installingCached) {
      await _startUpdate();
      return;
    }
    setState(() => _installingCached = true);
    final outcome = await _updater.installDownloadedApk(path);
    if (!mounted) return;
    setState(() => _installingCached = false);

    switch (outcome) {
      case ApkInstallOutcome.launched:
        _markUpdateHandled();
        Navigator.of(context).pop();
      case ApkInstallOutcome.needsPermission:
        setState(() => _stage = _UpdateStage.needsPermission);
      case ApkInstallOutcome.cancelled:
        setState(() => _stage = _UpdateStage.idle);
      case ApkInstallOutcome.failed:
        setState(() => _stage = _UpdateStage.failed);
    }
  }

  Future<void> _openInBrowser() async {
    await WhatsNew().remember(widget.update);
    final link = ReleaseOpener.linkFor(widget.update);
    var opened = false;
    if (link != null) {
      try {
        opened = await ReleaseOpener.open(link);
      } catch (_) {
        opened = false;
      }
    }
    if (!mounted) return;
    if (!opened) {
      LiquidGlassToast.show(
        context,
        message: 'Could not open the download page',
        subtitle: 'Find the newest release on GitHub',
        icon: Icons.cloud_off_rounded,
      );
      return;
    }
    _markUpdateHandled();
    Navigator.of(context).pop();
  }

  Future<void> _skip() async {
    await _watch.skip(widget.update.version);
    _watch.clear();
    if (mounted) Navigator.of(context).pop();
  }

  void _later() {
    _watch.noteAvailable(widget.update);
    _watch.clear();
    Navigator.of(context).pop();
  }

  Widget _buildDownloadingSection(KuroColors kuro) {
    final fraction = _progress.fraction;
    final percent = _progress.percent;
    final total = _progress.totalBytes;
    final sizeLine = (total != null && total > 0)
        ? '${UpdateRules.formatSize(_progress.receivedBytes)} of ${UpdateRules.formatSize(total)}'
        : '${UpdateRules.formatSize(_progress.receivedBytes)} downloaded';

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
          decoration: BoxDecoration(
            color: kuro.tint(0.08),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: kuro.tint(0.12), width: 0.8),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Text(
                      'Downloading update…',
                      style: TextStyle(
                        color: kuro.ink,
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  if (percent != null)
                    Text(
                      '$percent%',
                      style: TextStyle(
                        color: kuro.ink,
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 10),
              ClipRRect(
                borderRadius: BorderRadius.circular(999),
                child: Container(
                  height: 8,
                  width: double.infinity,
                  color: kuro.tint(0.16),
                  alignment: Alignment.centerLeft,
                  child: FractionallySizedBox(
                    widthFactor: (fraction ?? 0.0).clamp(0.0, 1.0),
                    child: Container(
                      height: 8,
                      decoration: BoxDecoration(
                        color: kuro.accent,
                        borderRadius: BorderRadius.circular(999),
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                sizeLine,
                style: TextStyle(
                  color: kuro.inkMuted,
                  fontSize: 12.5,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 6),
        Center(
          child: FlatTextButton(
            label: 'Cancel',
            fontSize: 14,
            bold: false,
            color: kuro.inkMuted,
            onTap: _cancelDownload,
          ),
        ),
      ],
    );
  }

  Widget _buildPermissionSection(KuroColors kuro) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
          margin: const EdgeInsets.only(bottom: 12),
          decoration: BoxDecoration(
            color: kuro.tint(0.08),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: kuro.tint(0.12), width: 0.8),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Update downloaded',
                style: TextStyle(
                  color: kuro.ink,
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'Allow "Install unknown apps" for KURO in system settings, then tap Install update.',
                style: TextStyle(
                  color: kuro.inkSecondary,
                  fontSize: 13,
                  height: 1.4,
                ),
              ),
            ],
          ),
        ),
        GlassButton(
          label: 'Install update',
          icon: Icons.system_update_rounded,
          primary: true,
          expand: true,
          onTap: _installingCached ? null : _installCached,
        ),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            FlatTextButton(
              label: 'Open in browser',
              fontSize: 14,
              bold: false,
              color: kuro.inkMuted,
              onTap: _openInBrowser,
            ),
            FlatTextButton(
              label: 'Later',
              fontSize: 14,
              onTap: _later,
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildFailedSection(KuroColors kuro) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
          margin: const EdgeInsets.only(bottom: 12),
          decoration: BoxDecoration(
            color: kuro.tint(0.08),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: kuro.tint(0.12), width: 0.8),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Could not download update',
                style: TextStyle(
                  color: kuro.ink,
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'Check your connection and try again, or grab the APK in your browser.',
                style: TextStyle(
                  color: kuro.inkSecondary,
                  fontSize: 13,
                  height: 1.4,
                ),
              ),
            ],
          ),
        ),
        GlassButton(
          label: 'Try again',
          icon: Icons.refresh_rounded,
          primary: true,
          expand: true,
          onTap: _startUpdate,
        ),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            FlatTextButton(
              label: 'Open in browser',
              fontSize: 14,
              bold: false,
              color: kuro.inkMuted,
              onTap: _openInBrowser,
            ),
            FlatTextButton(
              label: 'Later',
              fontSize: 14,
              onTap: _later,
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildIdleActions(KuroColors kuro) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        GlassButton(
          label: 'Update',
          icon: Icons.download_rounded,
          primary: true,
          expand: true,
          onTap: _startUpdate,
        ),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            FlatTextButton(
              label: 'Skip this version',
              fontSize: 14,
              bold: false,
              color: kuro.inkMuted,
              onTap: _skip,
            ),
            FlatTextButton(
              label: 'Later',
              fontSize: 14,
              onTap: _later,
            ),
          ],
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final kuro = context.kuro;
    final update = widget.update;
    final hasNotes = UpdateRules.parseNotes(update.notes).isNotEmpty;
    final subtitle = UpdateRules.distinctTitle(
      title: update.title,
      version: update.version,
    );
    final metaParts = <String>[
      if (update.publishedAt != null)
        UpdateRules.formatDate(update.publishedAt!),
      if (update.apkSizeBytes != null)
        '${UpdateRules.formatSize(update.apkSizeBytes!)} APK',
    ];

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 0, 4, 2),
          child: Text(
            'Version ${update.version}',
            style: TextStyle(
              color: kuro.ink,
              fontSize: 17,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        if (subtitle != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 0, 4, 2),
            child: Text(
              subtitle,
              style: TextStyle(
                color: kuro.inkSecondary,
                fontSize: 14.5,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 0, 4, 0),
          child: Text(
            'You have ${widget.current}',
            style: TextStyle(color: kuro.inkMuted, fontSize: 14),
          ),
        ),
        if (metaParts.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 2, 4, 0),
            child: Text(
              metaParts.join(' · '),
              style: TextStyle(color: kuro.inkMuted, fontSize: 13),
            ),
          ),
        if (hasNotes)
          Flexible(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(4, 14, 4, 0),
              child: SingleChildScrollView(
                child: ReleaseNotesView(notes: update.notes),
              ),
            ),
          ),
        const SizedBox(height: 18),
        switch (_stage) {
          _UpdateStage.idle => _buildIdleActions(kuro),
          _UpdateStage.downloading => _buildDownloadingSection(kuro),
          _UpdateStage.needsPermission => _buildPermissionSection(kuro),
          _UpdateStage.failed => _buildFailedSection(kuro),
        },
      ],
    );
  }
}

/// The check the listener asked for, and what it found: the sheet when a newer
/// release is out, or a line saying this build is the newest or that the check
/// did not get through. Returns once the answer is in; the sheet, when there is
/// one, outlives the call.
Future<void> runUpdateCheck(
  BuildContext context, {
  required String current,
  UpdateWatch? watch,
  ApkUpdater? updater,
}) async {
  final (outcome, update) = await (watch ?? UpdateWatch.shared).checkNow(
    current: current,
  );
  if (!context.mounted) return;

  switch (outcome) {
    case UpdateCheckOutcome.found:
      unawaited(
        showUpdateSheet(
          context,
          update: update!,
          current: current,
          watch: watch,
          updater: updater,
        ),
      );
    case UpdateCheckOutcome.upToDate:
      LiquidGlassToast.show(
        context,
        message: 'KURO is up to date',
        subtitle: 'Version $current is the newest build',
        icon: Icons.check_rounded,
      );
    case UpdateCheckOutcome.failed:
      LiquidGlassToast.show(
        context,
        message: 'Could not check for updates',
        subtitle: 'Try again when you are online',
        icon: Icons.cloud_off_rounded,
      );
  }
}
