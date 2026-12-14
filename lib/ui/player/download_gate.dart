import 'package:flutter/material.dart';

import '../../models/song_model.dart';
import '../../services/free_space.dart';
import '../../services/network_kind.dart';
import '../../services/storage_service.dart';
import '../widgets/liquid_glass_toast.dart';

/// Asks whether a download may start now, and says why when it may not.
///
/// * On Wi-Fi (or when the connection cannot be told): yes, without a word.
/// * On mobile data with "Download over Wi-Fi only" on (the default): no, with
///   a toast that the download waits for Wi-Fi.
/// * On mobile data with that switch off: the listener is asked first, since
///   the song will use their data; yes only if they agree.
///
/// Never keeps [context] across an await without checking it is mounted.
Future<bool> mayDownloadNow(BuildContext context) async {
  final gate = await StorageService().downloadGate();
  if (!context.mounted) return false;
  switch (gate) {
    case DownloadGate.go:
      return true;
    case DownloadGate.waitForWifi:
      LiquidGlassToast.show(
        context,
        message: 'Waiting for Wi-Fi',
        subtitle: 'Downloads are set to Wi-Fi only. Change it in Settings.',
        icon: Icons.wifi_off_rounded,
      );
      return false;
    case DownloadGate.askCellular:
      final sure = await showDialog<bool>(
        context: context,
        builder: (dialog) => AlertDialog(
          title: const Text('Download using mobile data?'),
          content: const Text(
            'You are not on Wi-Fi, so this song will download over your '
            'mobile data.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialog).pop(false),
              child: const Text('Cancel'),
            ),
            TextButton(
              onPressed: () => Navigator.of(dialog).pop(true),
              child: const Text('Download'),
            ),
          ],
        ),
      );
      return sure == true;
  }
}

/// Checks the phone has room for [songs] before they are queued. Says nothing
/// when there is (or when the free space cannot be told). When there is not, it
/// says how much is needed and how much is free, and the listener may go ahead
/// anyway (songs that do not fit are reported as failed, never half-saved).
///
/// Never keeps [context] across an await without checking it is mounted.
Future<bool> haveRoomFor(BuildContext context, List<SongModel> songs) async {
  final check = await FreeSpace.check(songs);
  if (!context.mounted) return false;
  if (!check.low) return true;
  final many = songs.length > 1;
  final go = await showDialog<bool>(
    context: context,
    builder: (dialog) => AlertDialog(
      title: const Text('Not much space left'),
      content: Text(
        '${many ? 'These ${songs.length} songs need' : 'This song needs'} '
        'about ${check.neededText}, and this phone has ${check.freeText} free '
        '(some room is kept for the phone itself).',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialog).pop(false),
          child: const Text('Cancel'),
        ),
        TextButton(
          onPressed: () => Navigator.of(dialog).pop(true),
          child: const Text('Download anyway'),
        ),
      ],
    ),
  );
  return go == true;
}
