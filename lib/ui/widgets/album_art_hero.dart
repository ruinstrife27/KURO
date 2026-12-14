import 'package:flutter/material.dart';
import '../../utils/constants.dart';
import 'kuro_image.dart';

class AlbumArtHero extends StatelessWidget {
  final String imageUrl;
  final double size;
  final double borderRadius;
  final bool showShadow;

  const AlbumArtHero({
    super.key,
    required this.imageUrl,
    this.size = 56,
    this.borderRadius = 12,
    this.showShadow = true,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(borderRadius),
        boxShadow: showShadow
            ? [
                BoxShadow(
                  color: Colors.black.withOpacity(0.35),
                  blurRadius: 10,
                  offset: const Offset(0, 4),
                )
              ]
            : null,
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(borderRadius),
        child: KuroImage(
          imageUrl.isNotEmpty ? imageUrl : AppConstants.defaultArtUrl,
          width: size,
          height: size,
        ),
      ),
    );
  }
}
