import 'package:flutter/material.dart';

import '../../models/artist_profile.dart';
import '../../theme/kuro_colors.dart';
import '../widgets/album_art_hero.dart';
import '../widgets/bouncing_widget.dart';

/// A banner for the artist's newest release, shown only when it came out this
/// year. The service gives a release's year, not its day, so "new" means
/// this calendar year.
class LatestReleaseBanner extends StatelessWidget {
  const LatestReleaseBanner({
    super.key,
    required this.profile,
    required this.onOpen,
    this.now,
  });

  final ArtistProfile profile;
  final void Function(AlbumSummary release) onOpen;

  /// For tests; the clock otherwise.
  final DateTime? now;

  /// The newest release from [year]: singles and EPs first (the service lists
  /// each kind newest first, and singles come out most often), then albums.
  static AlbumSummary? pick(
    List<AlbumSummary> singles,
    List<AlbumSummary> albums,
    int year,
  ) {
    for (final r in [...singles, ...albums]) {
      if (r.year == year) return r;
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final year = (now ?? DateTime.now()).year;
    final release = pick(profile.singles, profile.albums, year);
    if (release == null) return const SizedBox.shrink();
    final kuro = context.kuro;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 28),
      child: Semantics(
        button: true,
        label: 'Latest release: ${release.title}, ${release.label}. Open it',
        excludeSemantics: true,
        child: BouncingWidget(
          key: const ValueKey('latest_release'),
          onTap: () => onOpen(release),
          scaleFactor: 0.97,
          child: Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: kuro.tint(0.06),
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: kuro.glassRim),
            ),
            child: Row(
              children: [
                AlbumArtHero(
                  imageUrl: release.thumbnailUrl,
                  size: 76,
                  borderRadius: 12,
                  showShadow: false,
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'LATEST RELEASE',
                        style: TextStyle(
                          color: kuro.accent,
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 1.2,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        release.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: kuro.ink,
                          fontSize: 17,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -0.3,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        release.label,
                        style: TextStyle(color: kuro.inkMuted, fontSize: 13),
                      ),
                    ],
                  ),
                ),
                Icon(Icons.chevron_right_rounded, color: kuro.inkMuted),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
