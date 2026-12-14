import 'dart:io';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import '../../services/offline_media.dart';
import '../../services/yt_image.dart';
import '../../theme/kuro_colors.dart';
import '../../theme/kuro_motion.dart';

/// The one widget for pictures from the network (cover art, artist photos).
///
/// It decodes the picture at the size it is shown (logical size times the
/// screen's pixel ratio, rounded up to a step so equal-sized pictures share a
/// cache entry), fades it in, and shows a flat placeholder meanwhile, so a list
/// of covers neither decodes huge images nor flashes.
class KuroImage extends StatelessWidget {
  const KuroImage(
    this.url, {
    super.key,
    this.width,
    this.height,
    this.fit = BoxFit.cover,
    this.alignment = Alignment.center,
    this.fallback,
    this.fade = KuroMotion.base,
    this.placeholder,
  });

  final String? url;

  /// Logical size. When null the size the parent allows is used.
  final double? width;
  final double? height;
  final BoxFit fit;
  final Alignment alignment;

  /// Shown when there is no picture or it fails; defaults to a flat block with a note.
  final Widget? fallback;
  final Duration fade;

  /// Shown while the picture loads; defaults to a flat block. Pass an empty box
  /// to let what is underneath show until the picture fades in over it.
  final Widget? placeholder;

  /// Pixels to decode for a picture shown [logical] wide on a screen with [pixelRatio].
  static int cachePixels(double logical, double pixelRatio) {
    const step = 64;
    // An unbounded or broken size (double.infinity, NaN) decodes at the largest step.
    final wanted = logical * pixelRatio;
    if (!wanted.isFinite) return 1536;
    final raw = wanted.ceil();
    final stepped = ((raw + step - 1) ~/ step) * step;
    return stepped.clamp(step, 1536);
  }

  @override
  Widget build(BuildContext context) {
    final address = url;
    final loading = placeholder ?? _Block(width: width, height: height);
    if (address == null || address.isEmpty) {
      return fallback ?? _Block(width: width, height: height, icon: true);
    }

    final ratio = MediaQuery.devicePixelRatioOf(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        // A width of double.infinity means "as wide as allowed", like no width.
        final fixed = width != null && width!.isFinite ? width : null;
        final logical = fixed ?? (constraints.hasBoundedWidth ? constraints.maxWidth : 360.0);
        final pixels = cachePixels(logical, ratio);
        final broken =
            fallback ?? _Block(width: width, height: height, icon: true);
        // A cover saved with a downloaded song is on the phone: it opens at
        // once and needs no network. A picture drawn larger than the saved one
        // asks the network first and falls back to the saved one.
        final saved = OfflineMedia.shared.coverFor(address);
        Widget savedPicture() => Image.file(
          File(saved!),
          width: width,
          height: height,
          fit: fit,
          alignment: alignment,
          cacheWidth: pixels,
          gaplessPlayback: true,
          errorBuilder: (_, _, _) => broken,
        );
        if (saved != null && pixels <= OfflineMedia.coverPixels + 64) {
          return savedPicture();
        }
        return CachedNetworkImage(
          // Ask the image host for the size that is drawn, not the small one
          // the lists carry.
          imageUrl: YtImage.atWidth(address, pixels),
          width: width,
          height: height,
          fit: fit,
          alignment: alignment,
          memCacheWidth: pixels,
          fadeInDuration: fade,
          fadeOutDuration: Duration.zero,
          placeholder: (_, _) => loading,
          errorWidget: (_, _, _) => saved != null ? savedPicture() : broken,
        );
      },
    );
  }
}

class _Block extends StatelessWidget {
  const _Block({this.width, this.height, this.icon = false});

  final double? width;
  final double? height;
  final bool icon;

  @override
  Widget build(BuildContext context) {
    final kuro = context.kuro;
    return SizedBox(
      width: width,
      height: height,
      child: ColoredBox(
        color: kuro.card,
        child: icon ? Center(child: Icon(Icons.music_note_rounded, size: 18, color: kuro.inkMuted)) : null,
      ),
    );
  }
}
