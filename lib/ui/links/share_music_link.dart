import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';

import '../../models/artist_profile.dart';
import '../../services/music_link.dart';
import '../widgets/liquid_glass_toast.dart';

/// Hands [text] to the phone's share sheet, with [subject] for mail.
typedef ShareSender = Future<void> Function(String text, String subject);

/// Replaces the phone's share sheet in tests.
@visibleForTesting
ShareSender? debugShareSender;

Future<void> _systemShare(String text, String subject) async {
  await SharePlus.instance.share(ShareParams(text: text, subject: subject));
}

/// Hands [text] to the phone's share sheet. Throws when the phone cannot.
Future<void> shareText(String text, String subject) =>
    (debugShareSender ?? _systemShare)(text, subject);

/// What is sent: the name (and who made it), then the link on its own line,
/// so chat apps show a preview of it.
String shareMessage(MusicLink link, {required String title, String? by}) {
  final name = title.trim();
  final maker = by?.trim() ?? '';
  final heading = name.isEmpty
      ? ''
      : maker.isEmpty
      ? name
      : '$name by $maker';
  return heading.isEmpty ? link.url : '$heading\n${link.url}';
}

/// The link an album is shared by: its track list when the page gave one
/// (what YouTube Music itself shares), else the album page.
MusicLink albumShareLink(AlbumPage album) {
  final list = album.playlistId;
  if (list != null) {
    final link = MusicLink.playlist(list);
    if (link != null) return link;
  }
  return AlbumLink(album.browseId);
}

/// Opens the phone's share sheet with [link]. When the phone cannot share,
/// the link is copied instead and a note says so.
Future<void> shareMusicLink(
  BuildContext context,
  MusicLink link, {
  required String title,
  String? by,
}) async {
  final text = shareMessage(link, title: title, by: by);
  try {
    await shareText(text, title.trim().isEmpty ? 'KURO' : title.trim());
  } catch (_) {
    await Clipboard.setData(ClipboardData(text: link.url));
    if (!context.mounted) return;
    LiquidGlassToast.show(
      context,
      message: 'Link copied',
      subtitle: 'Paste it in a chat to share it',
      icon: Icons.link_rounded,
    );
  }
}
