import 'dart:async';

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../models/app_update.dart';
import '../../services/update_rules.dart';
import '../../services/update_watch.dart';
import '../../services/whats_new.dart';
import '../../theme/kuro_colors.dart';
import '../glass/glass_kit.dart';
import '../widgets/liquid_glass_toast.dart';
import 'release_notes_view.dart';

/// Opens a release outside the app. Tests put their own in place of [open].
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

/// Says a newer KURO is out, with what changed and a way to get it.
Future<void> showUpdateSheet(
  BuildContext context, {
  required AppUpdate update,
  required String current,
  UpdateWatch? watch,
}) => showGlassSheet<void>(
  context,
  title: 'Update available',
  builder: (_) =>
      UpdateSheetBody(update: update, current: current, watch: watch),
);

/// The body of the update sheet: the new version, what changed, and the three
/// ways out — get it, never ask about this one again, or not now.
class UpdateSheetBody extends StatelessWidget {
  const UpdateSheetBody({
    super.key,
    required this.update,
    required this.current,
    this.watch,
  });

  final AppUpdate update;

  /// The running version, shown so the jump is clear.
  final String current;

  final UpdateWatch? watch;

  UpdateWatch get _watch => watch ?? UpdateWatch.shared;

  Future<void> _get(BuildContext context) async {
    // Kept before the browser takes over: the new build shows these words
    // once it runs, so there is no changelog to write twice.
    await WhatsNew().remember(update);
    final link = ReleaseOpener.linkFor(update);
    var opened = false;
    if (link != null) {
      try {
        opened = await ReleaseOpener.open(link);
      } catch (_) {
        opened = false;
      }
    }
    if (!context.mounted) return;
    if (!opened) {
      LiquidGlassToast.show(
        context,
        message: 'Could not open the download page',
        subtitle: 'Find the newest release on GitHub',
        icon: Icons.cloud_off_rounded,
      );
      return;
    }
    _watch.dismissAvailable(update.version);
    _watch.clear();
    Navigator.of(context).pop();
  }

  Future<void> _skip(BuildContext context) async {
    await _watch.skip(update.version);
    _watch.clear();
    if (context.mounted) Navigator.of(context).pop();
  }

  void _later(BuildContext context) {
    _watch.noteAvailable(update);
    _watch.clear();
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final kuro = context.kuro;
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
            'You have $current',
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
        GlassButton(
          label: 'Update',
          icon: Icons.download_rounded,
          primary: true,
          expand: true,
          onTap: () => _get(context),
        ),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            FlatTextButton(
              label: 'Skip this version',
              fontSize: 14,
              bold: false,
              color: kuro.inkMuted,
              onTap: () => _skip(context),
            ),
            FlatTextButton(
              label: 'Later',
              fontSize: 14,
              onTap: () => _later(context),
            ),
          ],
        ),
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
