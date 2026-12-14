import 'dart:io';

import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

/// Writes [text] to a file called [fileName] and offers it to the phone's share
/// sheet (save to Files, send to a chat, mail). Throws when the phone cannot
/// share; callers decide what to do then.
Future<void> shareTextFile(
  String fileName,
  String text, {
  required String subject,
  String mimeType = 'text/plain',
}) async {
  final dir = await getTemporaryDirectory();
  final file = File('${dir.path}/$fileName');
  await file.writeAsString(text, flush: true);
  await SharePlus.instance.share(
    ShareParams(
      files: [XFile(file.path, mimeType: mimeType)],
      subject: subject,
    ),
  );
}
