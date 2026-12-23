import '../../theme/kuro_motion.dart';
import '../widgets/kuro_image.dart';
import 'dart:io';
import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';

import '../../services/artist_page_rules.dart';
import '../../services/yt_image.dart';

/// The artist page's header: a full-bleed portrait that moves slower than the
/// page (parallax), the artist's name in large type, and a compact bar that
/// takes over when the header has collapsed.
class ArtistHeaderDelegate extends SliverPersistentHeaderDelegate {
  ArtistHeaderDelegate({
    required this.name,
    required this.expandedHeight,
    required this.topInset,
    required this.tint,
    required this.background,
    required this.textPrimary,
    this.imageUrl,
    this.imagePath,
    this.audience,
    this.onBack,
    this.onAction,
    this.actionLabel = 'More',
    this.actionIcon = Icons.more_horiz_rounded,
    this.onSecondaryAction,
    this.secondaryActionLabel = 'Artist options',
    this.secondaryActionIcon = Icons.more_horiz_rounded,
    this.nameColor = Colors.white,
    this.audienceColor = Colors.white70,
  });

  final String name;
  final String? imageUrl;

  /// A picture kept on the phone; used in place of [imageUrl] when given.
  final String? imagePath;

  /// When given, one button at the top right of the bar that calls it (the
  /// profile page opens its menu with it).
  final VoidCallback? onAction;
  final String actionLabel;
  final IconData actionIcon;

  /// Optional second action button beside [onAction] in the top bar.
  final VoidCallback? onSecondaryAction;
  final String secondaryActionLabel;
  final IconData secondaryActionIcon;

  /// The big name and the line under it. White over a picture; a page with no
  /// picture passes its ink colours, since the header then melts into the page.
  final Color nameColor;
  final Color audienceColor;
  final String? audience;
  final double expandedHeight;
  final double topInset;

  /// Colour taken from the portrait; tints the lower part of the image.
  final Color tint;
  final Color background;
  final Color textPrimary;
  final VoidCallback? onBack;

  static const barHeight = 56.0;

  @override
  double get maxExtent => expandedHeight;

  @override
  double get minExtent => topInset + barHeight;

  @override
  Widget build(BuildContext context, double shrinkOffset, bool overlapsContent) {
    final t = ArtistPageRules.collapse(shrinkOffset, maxExtent, minExtent);
    final iconColor = Color.lerp(Colors.white, textPrimary, t)!;

    return ClipRect(
      child: Stack(
        fit: StackFit.expand,
        children: [
          // The portrait scrolls at about half the speed of the page.
          Positioned(
            left: 0,
            right: 0,
            top: shrinkOffset * 0.45,
            height: maxExtent,
            child: _Portrait(name: name, imageUrl: imageUrl, imagePath: imagePath, tint: tint),
          ),
          // Dark at the top for the back button, tinted and then page-coloured
          // at the bottom so the portrait melts into the page.
          Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  stops: const [0, 0.35, 0.78, 1],
                  colors: [
                    Colors.black.withOpacity(0.40),
                    Colors.transparent,
                    tint.withOpacity(0.45),
                    background,
                  ],
                ),
              ),
            ),
          ),
          Positioned(
            left: 22,
            right: 22,
            bottom: 18,
            child: Opacity(
              opacity: ArtistPageRules.nameOpacity(t),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: nameColor,
                      fontSize: 46,
                      height: 0.98,
                      fontWeight: FontWeight.w900,
                      letterSpacing: -1.6,
                      shadows: nameColor == Colors.white ? const [Shadow(color: Colors.black45, blurRadius: 18)] : null,
                    ),
                  ),
                  if (audience != null) ...[
                    const SizedBox(height: 8),
                    Text(
                      audience!,
                      style: TextStyle(
                        color: audienceColor,
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        shadows: nameColor == Colors.white ? const [Shadow(color: Colors.black54, blurRadius: 8)] : null,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          // Compact bar: fades in as the big name fades out.
          Positioned(
            left: 0,
            right: 0,
            top: 0,
            height: minExtent,
            child: ClipRect(
              child: BackdropFilter(
                filter: ImageFilter.blur(sigmaX: 14 * t + 0.001, sigmaY: 14 * t + 0.001),
                child: ColoredBox(
                  color: Color.alphaBlend(tint.withOpacity(0.22), background).withOpacity(t),
                  child: Padding(
                    padding: EdgeInsets.only(top: topInset),
                    child: Row(
                      children: [
                        const SizedBox(width: 6),
                        IconButton(
                          tooltip: 'Back',
                          onPressed: onBack ?? () => Navigator.of(context).maybePop(),
                          icon: Icon(Icons.arrow_back_rounded, color: iconColor),
                          style: IconButton.styleFrom(
                            minimumSize: const Size(48, 48),
                            backgroundColor: Colors.black.withOpacity(0.28 * (1 - t)),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Opacity(
                            opacity: ArtistPageRules.barOpacity(t),
                            child: Text(
                              name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: textPrimary,
                                fontSize: 17,
                                fontWeight: FontWeight.w800,
                                letterSpacing: -0.3,
                              ),
                            ),
                          ),
                        ),
                        if (onAction != null)
                          IconButton(
                            tooltip: actionLabel,
                            onPressed: onAction,
                            icon: Icon(actionIcon, color: iconColor),
                            style: IconButton.styleFrom(
                              minimumSize: const Size(48, 48),
                              backgroundColor: Colors.black.withOpacity(0.28 * (1 - t)),
                            ),
                          ),
                        if (onSecondaryAction != null) ...[
                          if (onAction != null) const SizedBox(width: 4),
                          IconButton(
                            tooltip: secondaryActionLabel,
                            onPressed: onSecondaryAction,
                            icon: Icon(secondaryActionIcon, color: iconColor),
                            style: IconButton.styleFrom(
                              minimumSize: const Size(48, 48),
                              backgroundColor: Colors.black.withOpacity(
                                0.28 * (1 - t),
                              ),
                            ),
                          ),
                        ],
                        const SizedBox(width: 12),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  bool shouldRebuild(ArtistHeaderDelegate old) =>
      name != old.name ||
      imageUrl != old.imageUrl ||
      imagePath != old.imagePath ||
      (onAction == null) != (old.onAction == null) ||
      actionIcon != old.actionIcon ||
      (onSecondaryAction == null) != (old.onSecondaryAction == null) ||
      secondaryActionIcon != old.secondaryActionIcon ||
      audience != old.audience ||
      expandedHeight != old.expandedHeight ||
      topInset != old.topInset ||
      tint != old.tint ||
      background != old.background ||
      textPrimary != old.textPrimary ||
      nameColor != old.nameColor ||
      audienceColor != old.audienceColor;
}

class _Portrait extends StatelessWidget {
  const _Portrait({required this.name, required this.imageUrl, required this.imagePath, required this.tint});

  final String name;
  final String? imageUrl;
  final String? imagePath;
  final Color tint;

  @override
  Widget build(BuildContext context) {
    final fallback = DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [tint.withOpacity(0.9), Colors.black],
        ),
      ),
    );
    final path = imagePath;
    if (path != null && path.isNotEmpty) {
      final pixels = (MediaQuery.sizeOf(context).width * MediaQuery.devicePixelRatioOf(context)).ceil().clamp(256, 1440);
      return Image(
        key: ValueKey(path),
        image: ResizeImage(FileImage(File(path)), width: pixels),
        fit: BoxFit.cover,
        alignment: Alignment.topCenter,
        gaplessPlayback: true,
        excludeFromSemantics: true,
        errorBuilder: (_, _, _) => fallback,
      );
    }
    final url = imageUrl;
    if (url == null || url.isEmpty) return fallback;

    // The host crops a square from the wide banner around the subject.
    return KuroImage(
      YtImage.square(url, 960),
      fit: BoxFit.cover,
      alignment: Alignment.topCenter,
      fade: KuroMotion.slow,
      fallback: fallback,
    );
  }
}
