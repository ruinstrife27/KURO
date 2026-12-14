import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../services/library_backup.dart';
import '../../services/share_text_file.dart';
import '../widgets/liquid_glass_toast.dart';

/// The two things Settings > Storage > Backup does: write the library to a file
/// the listener can keep, and read one back. The phone's share sheet and file
/// picker are passed in so tests can stand in for them.
class BackupActions {
  const BackupActions._();

  /// Saves the library and settings to a file and offers it to the share sheet.
  static Future<void> backUp(
    BuildContext context, {
    required String version,
    Future<void> Function(String fileName, String text)? share,
    DateTime? now,
  }) async {
    final at = now ?? DateTime.now();
    try {
      final text = await LibraryBackup.export(appVersion: version, now: at);
      final name = LibraryBackup.fileName(at);
      await (share ?? (n, t) => shareTextFile(n, t, subject: 'KURO backup'))(
        name,
        text,
      );
    } catch (_) {
      if (!context.mounted) return;
      LiquidGlassToast.show(
        context,
        message: 'Could not make the backup',
        icon: Icons.error_outline_rounded,
      );
    }
  }

  /// Asks for a backup file, shows what is in it, and puts it back once the
  /// listener agrees. KURO has to close afterwards to read it.
  static Future<void> restore(
    BuildContext context, {
    Future<String?> Function()? pick,
    Future<void> Function()? close,
  }) async {
    String? text;
    try {
      text = await (pick ?? _pickText)();
    } catch (_) {
      if (!context.mounted) return;
      LiquidGlassToast.show(
        context,
        message: 'Could not open that file',
        icon: Icons.error_outline_rounded,
      );
      return;
    }
    if (text == null || !context.mounted) return;

    final summary = LibraryBackup.inspect(text);
    if (summary == null) {
      LiquidGlassToast.show(
        context,
        message: 'That is not a KURO backup',
        subtitle: 'Choose a file made by Back up library.',
        icon: Icons.error_outline_rounded,
      );
      return;
    }

    final sure = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('Restore this backup?'),
        content: Text(_describe(summary)),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialog).pop(false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialog).pop(true),
            child: const Text('Restore'),
          ),
        ],
      ),
    );
    if (sure != true || !context.mounted) return;

    try {
      await LibraryBackup.restore(text);
    } catch (_) {
      if (!context.mounted) return;
      LiquidGlassToast.show(
        context,
        message: 'Could not restore the backup',
        icon: Icons.error_outline_rounded,
      );
      return;
    }
    if (!context.mounted) return;
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (dialog) => AlertDialog(
        title: const Text('Backup restored'),
        content: const Text(
          'KURO closes now to load it. Open it again to continue.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialog).pop(),
            child: const Text('Close KURO'),
          ),
        ],
      ),
    );
    await (close ?? SystemNavigator.pop)();
  }

  static Future<String?> _pickText() async {
    final file = await FilePicker.pickFile(dialogTitle: 'Choose a KURO backup');
    final path = file?.path;
    if (path == null) return null;
    return File(path).readAsString();
  }

  /// "148 favourites, 12 playlists..." for the question before a restore.
  static String _describe(BackupSummary s) {
    String n(int count, String one, String many) =>
        count == 1 ? '1 $one' : '$count $many';
    final parts = [
      n(s.favorites, 'favourite', 'favourites'),
      n(s.playlists, 'playlist', 'playlists'),
      n(s.history, 'played song', 'played songs'),
      n(s.artists, 'followed artist', 'followed artists'),
      n(s.settings, 'setting', 'settings'),
    ];
    final made = s.createdAt == null
        ? ''
        : 'Made on ${_date(s.createdAt!.toLocal())}. ';
    return '$made${parts.join(', ')}.\n\n'
        'These replace what is on this phone. Downloaded songs are not part of '
        'a backup and stay as they are.';
  }

  static String _date(DateTime d) {
    String two(int n) => n.toString().padLeft(2, '0');
    return '${d.year}-${two(d.month)}-${two(d.day)}';
  }
}
