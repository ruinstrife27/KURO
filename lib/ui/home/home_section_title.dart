import 'package:flutter/material.dart';

import '../glass/glass_kit.dart';
import 'home_palette.dart';

/// A section heading, with an optional "See all" action.
class HomeSectionTitle extends StatelessWidget {
  const HomeSectionTitle(this.title, {super.key, this.onSeeAll});

  final String title;
  final VoidCallback? onSeeAll;

  @override
  Widget build(BuildContext context) {
    final palette = HomePalette.of(context);
    return Padding(
      padding: const EdgeInsets.only(left: 22, right: 10, top: 4),
      child: Row(
        children: [
          Expanded(
            child: Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 22,
                fontWeight: FontWeight.w800,
                letterSpacing: -0.7,
                color: palette.textPrimary,
              ),
            ),
          ),
          if (onSeeAll != null)
            FlatTextButton(
              label: 'See all',
              onTap: onSeeAll,
              color: palette.textMuted,
              fontSize: 15,
            ),
        ],
      ),
    );
  }
}
