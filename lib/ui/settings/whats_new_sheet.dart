import 'package:flutter/material.dart';

import '../../theme/kuro_colors.dart';
import '../glass/glass_kit.dart';
import 'release_notes_view.dart';

/// Says what the build that has just been installed brought with it. [notes]
/// are the release's own words, kept from when it was fetched.
Future<void> showWhatsNewSheet(
  BuildContext context, {
  required String version,
  required String notes,
}) => showGlassSheet<void>(
  context,
  title: "What's new",
  builder: (_) => WhatsNewSheetBody(version: version, notes: notes),
);

class WhatsNewSheetBody extends StatelessWidget {
  const WhatsNewSheetBody({
    super.key,
    required this.version,
    required this.notes,
  });

  final String version;
  final String notes;

  @override
  Widget build(BuildContext context) {
    final kuro = context.kuro;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 0, 4, 0),
          child: Text(
            'Version $version',
            style: TextStyle(color: kuro.inkMuted, fontSize: 14),
          ),
        ),
        Flexible(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(4, 14, 4, 0),
            child: SingleChildScrollView(
              child: ReleaseNotesView(notes: notes),
            ),
          ),
        ),
        const SizedBox(height: 18),
        GlassButton(
          label: 'Done',
          primary: true,
          expand: true,
          onTap: () => Navigator.of(context).pop(),
        ),
        const SizedBox(height: 4),
      ],
    );
  }
}
