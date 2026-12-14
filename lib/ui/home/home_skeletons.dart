import 'package:flutter/material.dart';

import '../widgets/skeleton.dart';

/// Placeholder for a titled row of square song cards while the feed loads.
class CarouselSkeleton extends StatelessWidget {
  const CarouselSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    return SkeletonPulse(
      child: Padding(
        padding: const EdgeInsets.only(bottom: 32),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Padding(
              padding: EdgeInsets.only(left: 22),
              child: SkeletonBlock(width: 150, height: 22),
            ),
            const SizedBox(height: 14),
            SizedBox(
              height: 200,
              child: ListView.separated(
                padding: const EdgeInsets.symmetric(horizontal: 22),
                scrollDirection: Axis.horizontal,
                physics: const NeverScrollableScrollPhysics(),
                itemCount: 5,
                separatorBuilder: (_, _) => const SizedBox(width: 14),
                itemBuilder: (_, _) => const SizedBox(
                  width: 140,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SkeletonBlock(width: 150, height: 150, radius: 8),
                      SizedBox(height: 10),
                      SkeletonBlock(width: 100, height: 12),
                      SizedBox(height: 6),
                      SkeletonBlock(width: 64, height: 10),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Placeholder for the "Artists you might like" row while it loads.
class ArtistRowSkeleton extends StatelessWidget {
  const ArtistRowSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    return SkeletonPulse(
      child: Padding(
        padding: const EdgeInsets.only(bottom: 32),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Padding(
              padding: EdgeInsets.only(left: 22),
              child: SkeletonBlock(width: 190, height: 22),
            ),
            const SizedBox(height: 14),
            SizedBox(
              height: 196,
              child: ListView.separated(
                padding: const EdgeInsets.symmetric(horizontal: 22),
                scrollDirection: Axis.horizontal,
                physics: const NeverScrollableScrollPhysics(),
                itemCount: 5,
                separatorBuilder: (_, _) => const SizedBox(width: 16),
                itemBuilder: (_, _) => const SizedBox(
                  width: 116,
                  child: Column(
                    children: [
                      SkeletonBlock(width: 112, height: 112, circle: true),
                      SizedBox(height: 12),
                      SkeletonBlock(width: 80, height: 12),
                      SizedBox(height: 6),
                      SkeletonBlock(width: 100, height: 10),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
