import 'package:flutter/material.dart';

import '../../models/artist_profile.dart';
import '../../services/artist_page_rules.dart';
import '../home/home_palette.dart';

/// The artist's story and numbers, on a surface tinted from the portrait. The
/// text is shortened until the listener asks for more.
class ArtistAbout extends StatefulWidget {
  const ArtistAbout({super.key, required this.profile, required this.tint});

  final ArtistProfile profile;
  final Color tint;

  @override
  State<ArtistAbout> createState() => _ArtistAboutState();
}

class _ArtistAboutState extends State<ArtistAbout> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final profile = widget.profile;
    final stats = [
      if (profile.monthlyAudience != null) ArtistPageRules.stat(profile.monthlyAudience!),
      if (profile.totalViews != null) ArtistPageRules.stat(profile.totalViews!),
    ];
    final description = profile.description.trim();
    if (stats.isEmpty && description.isEmpty) return const SizedBox.shrink();
    final palette = HomePalette.of(context);

    return Padding(
      padding: const EdgeInsets.fromLTRB(22, 0, 22, 28),
      child: Container(
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(24),
          color: widget.tint.withOpacity(palette.isLight ? 0.16 : 0.22),
          border: Border.all(color: (palette.isLight ? Colors.black : Colors.white).withOpacity(0.06), width: 0.5),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'About',
              style: TextStyle(color: palette.textPrimary, fontSize: 21, fontWeight: FontWeight.w800, letterSpacing: -0.4),
            ),
            if (stats.isNotEmpty) ...[
              const SizedBox(height: 16),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (final stat in stats)
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            stat.value,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: palette.textPrimary,
                              fontSize: 24,
                              fontWeight: FontWeight.w900,
                              letterSpacing: -0.8,
                            ),
                          ),
                          if (stat.label.isNotEmpty)
                            Text(stat.label, style: TextStyle(color: palette.textMuted, fontSize: 12.5)),
                        ],
                      ),
                    ),
                ],
              ),
            ],
            if (description.isNotEmpty) ...[
              const SizedBox(height: 16),
              AnimatedSize(
                duration: const Duration(milliseconds: 250),
                curve: Curves.easeOutCubic,
                alignment: Alignment.topCenter,
                child: Text(
                  description,
                  maxLines: _expanded ? null : 4,
                  overflow: _expanded ? TextOverflow.visible : TextOverflow.ellipsis,
                  style: TextStyle(color: palette.textPrimary.withOpacity(0.88), fontSize: 14, height: 1.5),
                ),
              ),
              if (ArtistPageRules.needsMore(description))
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton(
                    onPressed: () => setState(() => _expanded = !_expanded),
                    style: TextButton.styleFrom(
                      minimumSize: const Size(48, 48),
                      padding: EdgeInsets.zero,
                      foregroundColor: palette.primary,
                    ),
                    child: Text(_expanded ? 'Less' : 'More', style: const TextStyle(fontWeight: FontWeight.w800)),
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }
}
