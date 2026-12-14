import 'package:flutter/material.dart';

import '../../services/update_rules.dart';
import '../../theme/kuro_colors.dart';
import '../glass/glass_kit.dart';

/// Renders structured GitHub release notes inside KURO's glass update and
/// "What's new" sheets: clean section headings, aligned bullet rows, inline
/// bold/code emphasis without raw Markdown symbols, and an expandable toggle
/// when a release has more than [collapsedLimit] items.
class ReleaseNotesView extends StatefulWidget {
  const ReleaseNotesView({
    super.key,
    required this.notes,
    this.collapsedLimit = UpdateRules.maxNoteLines,
  });

  final String notes;
  final int collapsedLimit;

  @override
  State<ReleaseNotesView> createState() => _ReleaseNotesViewState();
}

class _ReleaseNotesViewState extends State<ReleaseNotesView> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final blocks = UpdateRules.parseNotes(widget.notes);
    if (blocks.isEmpty) return const SizedBox.shrink();

    final kuro = context.kuro;
    final canExpand = blocks.length > widget.collapsedLimit;
    final shown = (!_expanded && canExpand)
        ? blocks.take(widget.collapsedLimit).toList(growable: false)
        : blocks;

    final baseBodyStyle = DefaultTextStyle.of(context).style.copyWith(
      color: kuro.inkSecondary,
      fontSize: 14.5,
      height: 1.45,
      fontWeight: FontWeight.w400,
    );
    final boldBodyStyle = baseBodyStyle.copyWith(
      color: kuro.ink,
      fontWeight: FontWeight.w600,
    );
    final headingStyle = baseBodyStyle.copyWith(
      color: kuro.ink,
      fontSize: 14.5,
      fontWeight: FontWeight.w700,
    );

    TextSpan buildSpan(List<ReleaseNoteSpan> spans, {required bool isHeading}) {
      if (spans.length == 1 && !spans.first.bold) {
        return TextSpan(
          text: spans.first.text,
          style: isHeading ? headingStyle : baseBodyStyle,
        );
      }
      return TextSpan(
        style: isHeading ? headingStyle : baseBodyStyle,
        children: [
          for (final span in spans)
            TextSpan(
              text: span.text,
              style: isHeading
                  ? headingStyle
                  : (span.bold ? boldBodyStyle : null),
            ),
        ],
      );
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (var i = 0; i < shown.length; i++) ...[
          if (i > 0)
            SizedBox(
              height: shown[i].kind == ReleaseNoteKind.heading ? 10 : 6,
            ),
          switch (shown[i].kind) {
            ReleaseNoteKind.heading => Text.rich(
              buildSpan(shown[i].spans, isHeading: true),
            ),
            ReleaseNoteKind.paragraph => Text.rich(
              buildSpan(shown[i].spans, isHeading: false),
            ),
            ReleaseNoteKind.bullet => Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: Text('•', style: baseBodyStyle),
                ),
                Expanded(
                  child: Text.rich(
                    buildSpan(shown[i].spans, isHeading: false),
                  ),
                ),
              ],
            ),
          },
        ],
        if (canExpand)
          Align(
            alignment: Alignment.centerLeft,
            child: FlatTextButton(
              label: _expanded ? 'Show less' : 'Show full notes',
              fontSize: 13.5,
              color: kuro.ink,
              onTap: () => setState(() => _expanded = !_expanded),
            ),
          ),
      ],
    );
  }
}
