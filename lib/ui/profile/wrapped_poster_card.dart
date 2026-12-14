import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../models/year_wrapped.dart';
import '../../theme/app_theme.dart';
import '../../theme/kuro_colors.dart';
import '../brand/kuro_logo.dart';
import '../widgets/artist_avatar.dart';
import '../widgets/bouncing_widget.dart';
import '../widgets/kuro_image.dart';
import 'wrapped_stage.dart';

/// Designer collector print editions available in the finale card deck.
enum WrappedPosterVariant {
  iridescent('Prism'),
  chrome('Chrome'),
  editorial('Acid'),
  glacier('Glacier');

  const WrappedPosterVariant(this.label);

  final String label;
}

/// Overlapping circular portraits for up to 3 top artists, used on Home,
/// Profile, and Wrapped entry points without fallback Material icons.
class WrappedAvatarStack extends StatelessWidget {
  const WrappedAvatarStack({
    super.key,
    required this.artists,
    this.avatarSize = 38,
    this.borderColor = const Color(0xFF101116),
  });

  final List<WrappedArtist> artists;
  final double avatarSize;
  final Color borderColor;

  @override
  Widget build(BuildContext context) {
    final shown = artists.take(3).toList();
    if (shown.isEmpty) {
      final accent = Theme.of(context).colorScheme.primary;
      return Container(
        width: avatarSize,
        height: avatarSize,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: accent.withOpacity(0.14),
          border: Border.all(color: accent.withOpacity(0.55), width: 0.9),
        ),
        child: Center(
          child: Text(
            'K',
            style: TextStyle(
              color: accent,
              fontSize: avatarSize * 0.42,
              fontWeight: FontWeight.w900,
            ),
          ),
        ),
      );
    }

    final step = avatarSize * 0.66;
    final totalWidth = avatarSize + (shown.length - 1) * step;

    return SizedBox(
      width: totalWidth,
      height: avatarSize,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          for (var i = shown.length - 1; i >= 0; i--)
            Positioned(
              left: i * step,
              child: Container(
                width: avatarSize,
                height: avatarSize,
                padding: const EdgeInsets.all(2),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: borderColor,
                ),
                child: ArtistAvatar(
                  name: shown[i].name,
                  size: avatarSize - 4,
                  imageUrl: shown[i].displayImageUrl,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Shareable KURO Split-Obi Collector Card featuring a 1px catalog masthead,
/// asymmetric portrait + liquid wave hero block, pure typographic rotation
/// ledger, and high-contrast vertical Obi telemetry spine.
class WrappedPosterCard extends StatelessWidget {
  const WrappedPosterCard({
    super.key,
    required this.summary,
    this.boundaryKey,
    this.ambientTop = const Color(0xFF212B25),
    this.ambientBottom = const Color(0xFF0A0B0E),
    this.accent = const Color(0xFF6AF688),
    this.variant = WrappedPosterVariant.iridescent,
  });

  final YearWrappedSummary summary;
  final GlobalKey? boundaryKey;
  final Color ambientTop;
  final Color ambientBottom;
  final Color accent;
  final WrappedPosterVariant variant;

  @override
  Widget build(BuildContext context) {
    final topArtist =
        summary.topArtists.isNotEmpty ? summary.topArtists.first : null;
    final topSong = summary.topSongs.isNotEmpty ? summary.topSongs.first : null;
    final portraitUrl =
        topArtist?.displayImageUrl ?? topSong?.song.thumbnailUrl;
    final shownArtists = summary.topArtists.take(5).toList();
    final shownSongs = summary.topSongs.take(5).toList();

    final palette = switch (variant) {
      WrappedPosterVariant.iridescent => const _PosterPalette(
        cardBg: Color(0xFF141315),
        ink: Color(0xFFF3ECE8),
        mutedInk: Color(0xFFA6948E),
        spineBg: Color(0xFFE5A48E),
        spineInk: Color(0xFF090A0D),
        cipherInk: Color(0xFFE5A48E),
        waveColors: [
          Color(0xFF22C55E),
          Color(0xFF38BDF8),
          Color(0xFFF43F5E),
          Color(0xFFE5A48E),
        ],
      ),
      WrappedPosterVariant.chrome => const _PosterPalette(
        cardBg: Color(0xFFEAEFF5),
        ink: Color(0xFF0B0D12),
        mutedInk: Color(0xFF4B5566),
        spineBg: Color(0xFF0B0D12),
        spineInk: Color(0xFFEAEFF5),
        cipherInk: Color(0xFF0B0D12),
        waveColors: [
          Color(0xFF0EA5E9),
          Color(0xFF818CF8),
          Color(0xFFEC4899),
          Color(0xFF06B6D4),
        ],
      ),
      WrappedPosterVariant.editorial => const _PosterPalette(
        cardBg: Color(0xFF0E1014),
        ink: Color(0xFFF2F8F3),
        mutedInk: Color(0xFF7B9B82),
        spineBg: Color(0xFF6AF688),
        spineInk: Color(0xFF07090B),
        cipherInk: Color(0xFF6AF688),
        waveColors: [
          Color(0xFF6AF688),
          Color(0xFF06B6D4),
          Color(0xFFEC4899),
          Color(0xFFFDE047),
        ],
      ),
      WrappedPosterVariant.glacier => const _PosterPalette(
        cardBg: Color(0xFF0B0E15),
        ink: Color(0xFFEAF4FF),
        mutedInk: Color(0xFF7B9CC0),
        spineBg: Color(0xFF38BDF8),
        spineInk: Color(0xFF070B12),
        cipherInk: Color(0xFF38BDF8),
        waveColors: [
          Color(0xFF38BDF8),
          Color(0xFF818CF8),
          Color(0xFF2DD4BF),
          Color(0xFFE2E8F0),
        ],
      ),
    };

    final card = ClipRRect(
      borderRadius: BorderRadius.circular(4),
      child: Container(
        decoration: BoxDecoration(
          color: palette.cardBg,
          border: Border.all(color: palette.ink.withOpacity(0.14), width: 0.75),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withOpacity(0.52),
              blurRadius: 28,
              offset: const Offset(0, 14),
            ),
          ],
        ),
        child: CustomPaint(
          painter: _KuroPosterThermalWavePainter(
            waveColors: palette.waveColors,
            cardBg: palette.cardBg,
            grainColor: palette.ink,
          ),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(18, 18, 18, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                // Centered square hero cover floating over the top thermal wave
                Center(
                  child: SizedBox(
                    width: 156,
                    height: 156,
                    child: portraitUrl != null && portraitUrl.isNotEmpty
                        ? KuroImage(
                            portraitUrl,
                            fit: BoxFit.cover,
                            fallback: _SquareInitialFallback(
                              name: topArtist?.name ?? 'KURO',
                              ink: palette.ink,
                              bg: palette.cardBg,
                            ),
                          )
                        : _SquareInitialFallback(
                            name: topArtist?.name ?? 'KURO',
                            ink: palette.ink,
                            bg: palette.cardBg,
                          ),
                  ),
                ),
                const SizedBox(height: 18),

                // Unboxed 2-column ledger: Top Artists | Top Songs
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: shownArtists.isNotEmpty
                          ? _PosterColumn(
                              caption: 'Top Artists',
                              labelColor: palette.mutedInk,
                              children: [
                                for (var i = 0; i < shownArtists.length; i++)
                                  _PosterTypedLine(
                                    rank: i + 1,
                                    text: shownArtists[i].name,
                                    color: palette.cipherInk,
                                  ),
                              ],
                            )
                          : const SizedBox.shrink(),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: shownSongs.isNotEmpty
                          ? _PosterColumn(
                              caption: 'Top Songs',
                              labelColor: palette.mutedInk,
                              children: [
                                for (var i = 0; i < shownSongs.length; i++)
                                  _PosterTypedLine(
                                    rank: i + 1,
                                    text: shownSongs[i].song.title,
                                    color: palette.cipherInk,
                                  ),
                              ],
                            )
                          : const SizedBox.shrink(),
                    ),
                  ],
                ),
                const SizedBox(height: 14),

                // Unboxed 2-column footer metrics: Minutes Listened | Top Genre
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: _PosterStat(
                        label: 'Minutes Listened',
                        value: formatWrappedCount(summary.minutes),
                        labelColor: palette.mutedInk,
                        valueColor: palette.cipherInk,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            summary.topGenres.isNotEmpty
                                ? 'Top Genre'
                                : 'Top Vibe',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: palette.mutedInk,
                              fontSize: 9.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 2),
                          FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: Alignment.centerLeft,
                            child: Text(
                              summary.topSoundLabel,
                              maxLines: 1,
                              style: TextStyle(
                                color: palette.cipherInk,
                                fontSize: 19,
                                fontWeight: FontWeight.w900,
                                letterSpacing: -0.6,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),

                // Quiet minimal brand footer (zero Obi box)
                Row(
                  children: [
                    KuroLogo(
                      height: 11,
                      color: palette.cipherInk,
                      dotColor: palette.spineBg == palette.ink
                          ? palette.waveColors.first
                          : palette.cipherInk,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        summary.isRolling
                            ? 'KURO.MUSIC'
                            : 'KURO.MUSIC // ${summary.year}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.end,
                        style: TextStyle(
                          color: palette.cipherInk.withOpacity(0.92),
                          fontSize: 9.5,
                          fontWeight: FontWeight.w900,
                          letterSpacing: 1.0,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );

    if (boundaryKey == null) return card;
    return RepaintBoundary(key: boundaryKey, child: card);
  }
}

class _PosterPalette {
  const _PosterPalette({
    required this.cardBg,
    required this.ink,
    required this.mutedInk,
    required this.spineBg,
    required this.spineInk,
    required this.cipherInk,
    required this.waveColors,
  });

  final Color cardBg;
  final Color ink;
  final Color mutedInk;
  final Color spineBg;
  final Color spineInk;
  final Color cipherInk;
  final List<Color> waveColors;
}

class _SquareInitialFallback extends StatelessWidget {
  const _SquareInitialFallback({
    required this.name,
    required this.ink,
    required this.bg,
  });

  final String name;
  final Color ink;
  final Color bg;

  @override
  Widget build(BuildContext context) {
    final letter = name.trim().isEmpty
        ? 'K'
        : String.fromCharCode(name.trim().runes.first).toUpperCase();
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [ink.withOpacity(0.16), bg],
        ),
      ),
      child: Center(
        child: Text(
          letter,
          style: TextStyle(
            color: ink,
            fontSize: 48,
            fontWeight: FontWeight.w900,
            letterSpacing: -2,
          ),
        ),
      ),
    );
  }
}

class _KuroPosterThermalWavePainter extends CustomPainter {
  const _KuroPosterThermalWavePainter({
    required this.waveColors,
    required this.cardBg,
    required this.grainColor,
  });

  final List<Color> waveColors;
  final Color cardBg;
  final Color grainColor;

  @override
  void paint(Canvas canvas, Size size) {
    final topBand = Rect.fromLTWH(0, 0, size.width, size.height * 0.50);
    final centers = [
      Offset(size.width * 0.14, size.height * 0.24),
      Offset(size.width * 0.52, size.height * 0.14),
      Offset(size.width * 0.86, size.height * 0.26),
    ];
    for (var i = 0; i < centers.length; i++) {
      final r = size.width * 0.56;
      canvas.drawCircle(
        centers[i],
        r,
        Paint()
          ..shader = RadialGradient(
            colors: [
              waveColors[i % waveColors.length].withOpacity(0.45),
              waveColors[(i + 1) % waveColors.length].withOpacity(0.24),
              Colors.transparent,
            ],
            stops: const [0.0, 0.45, 1.0],
          ).createShader(Rect.fromCircle(center: centers[i], radius: r)),
      );
    }

    // Organic ribbon arcs sweeping behind the centered portrait.
    final arc = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 10;
    for (var i = 0; i < 4; i++) {
      arc.color = waveColors[i % waveColors.length].withOpacity(0.22);
      final y = size.height * (0.08 + i * 0.08);
      final path = Path()
        ..moveTo(-16, y + 36)
        ..cubicTo(
          size.width * 0.30,
          y - 34,
          size.width * 0.70,
          y + 42,
          size.width + 16,
          y - 18,
        );
      canvas.drawPath(path, arc);
    }

    // Smooth fade into solid matte lower half so columns read effortlessly.
    canvas.drawRect(
      Rect.fromLTWH(0, size.height * 0.28, size.width, size.height * 0.72),
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Colors.transparent, cardBg.withOpacity(0.95), cardBg],
          stops: const [0.0, 0.34, 0.55],
        ).createShader(topBand.expandToInclude(
          Rect.fromLTWH(0, size.height * 0.28, size.width, size.height * 0.72),
        )),
    );

    final grain = Paint()..color = grainColor.withOpacity(0.05);
    for (var i = 0; i < 120; i++) {
      final x =
          ((math.sin(i * 12.9898) * 43758.5453).abs() % 1.0) * size.width;
      final y =
          ((math.cos(i * 78.233) * 19341.123).abs() % 1.0) * size.height;
      canvas.drawCircle(Offset(x, y), 0.7, grain);
    }
  }

  @override
  bool shouldRepaint(_KuroPosterThermalWavePainter old) =>
      old.waveColors != waveColors ||
      old.cardBg != cardBg ||
      old.grainColor != grainColor;
}

class _PosterColumn extends StatelessWidget {
  const _PosterColumn({
    required this.caption,
    required this.labelColor,
    required this.children,
  });

  final String caption;
  final Color labelColor;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          caption,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: labelColor,
            fontSize: 9.5,
            fontWeight: FontWeight.w800,
            letterSpacing: 1.0,
          ),
        ),
        const SizedBox(height: 4),
        ...children,
      ],
    );
  }
}

class _PosterTypedLine extends StatelessWidget {
  const _PosterTypedLine({
    required this.rank,
    required this.text,
    required this.color,
  });

  final int rank;
  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 1.5),
      child: Text(
        '$rank $text',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          color: color,
          fontSize: 12,
          height: 1.24,
          fontWeight: FontWeight.w800,
          letterSpacing: -0.2,
        ),
      ),
    );
  }
}

class _PosterStat extends StatelessWidget {
  const _PosterStat({
    required this.label,
    required this.value,
    required this.labelColor,
    required this.valueColor,
  });

  final String label;
  final String value;
  final Color labelColor;
  final Color valueColor;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: labelColor,
            fontSize: 9,
            fontWeight: FontWeight.w800,
            letterSpacing: 0.9,
          ),
        ),
        const SizedBox(height: 1),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(
            value,
            style: TextStyle(
              color: valueColor,
              fontSize: 20,
              fontWeight: FontWeight.w900,
              letterSpacing: -0.7,
            ),
          ),
        ),
      ],
    );
  }
}

/// Captures [boundaryKey] as a high-DPI PNG in temp storage and opens the
/// system share sheet. Returns false if the boundary could not be captured.
Future<bool> shareWrappedPoster(
  GlobalKey boundaryKey, {
  required int year,
  bool isRolling = false,
  String? fileTag,
  String? shareText,
}) async {
  try {
    final renderObject = boundaryKey.currentContext?.findRenderObject();
    if (renderObject is! RenderRepaintBoundary) return false;
    final image = await renderObject.toImage(pixelRatio: 3.0);
    final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    if (byteData == null) return false;

    final dir = await getTemporaryDirectory();
    final safeTag = fileTag == null || fileTag.isEmpty
        ? ''
        : '_${fileTag.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_')}';
    final baseName = isRolling ? 'kuro_wrapped_recent' : 'kuro_wrapped_$year';
    final file = File('${dir.path}/$baseName$safeTag.png');
    await file.writeAsBytes(byteData.buffer.asUint8List());
    await SharePlus.instance.share(
      ShareParams(
        files: [XFile(file.path)],
        text:
            shareText ??
            (isRolling ? 'My Year in KURO' : 'My $year KURO Wrapped'),
      ),
    );
    return true;
  } catch (_) {
    return false;
  }
}

/// Shared dark editorial launch card rendered on ProfileScreen and Home.
class WrappedLaunchCard extends StatelessWidget {
  const WrappedLaunchCard({
    super.key,
    required this.summary,
    required this.headline,
    required this.subtitle,
    required this.accent,
    required this.onTap,
    this.onDismiss,
    this.badgeOverride,
    this.ctaLabel = 'Let\'s go',
    this.warmingUp = false,
    this.progressFraction,
  });

  final YearWrappedSummary summary;
  final String headline;
  final String subtitle;
  final Color accent;
  final VoidCallback onTap;
  final VoidCallback? onDismiss;
  final String? badgeOverride;
  final String ctaLabel;
  final bool warmingUp;
  final double? progressFraction;

  @override
  Widget build(BuildContext context) {
    final badge =
        badgeOverride ??
        (summary.isRolling ? 'YOUR YEAR IN SOUND' : '${summary.year} WRAPPED');
    final kuro = context.kuro;
    return Theme(
      data: AppTheme.darkTheme.copyWith(
        colorScheme: AppTheme.darkTheme.colorScheme.copyWith(primary: accent),
      ),
      child: BouncingWidget(
        onTap: onTap,
        scaleFactor: 0.98,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(18),
          child: Container(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  Color.alphaBlend(
                    accent.withOpacity(0.24),
                    const Color(0xFF141620),
                  ),
                  const Color(0xFF0C0D12),
                ],
              ),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withOpacity(0.32),
                  blurRadius: 20,
                  offset: const Offset(0, 10),
                ),
              ],
            ),
            child: CustomPaint(
              painter: WrappedHomeContourPainter(
                colorA: const Color(0xFF1E324B),
                colorB: const Color(0xFF38BDF8),
                colorC: accent,
              ),
              child: Padding(
                padding: EdgeInsets.fromLTRB(
                  16,
                  15,
                  onDismiss == null ? 16 : 8,
                  15,
                ),
                child: Row(
                  children: [
                    WrappedAvatarStack(
                      artists: summary.topArtists,
                      avatarSize: 44,
                      borderColor: const Color(0xFF101219),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            badge,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: Color.lerp(accent, Colors.white, 0.35),
                              fontSize: 10.5,
                              fontWeight: FontWeight.w900,
                              letterSpacing: 1.3,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            headline,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 16.5,
                              fontWeight: FontWeight.w900,
                              letterSpacing: -0.4,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            subtitle,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: Colors.white70,
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          if (progressFraction != null) ...[
                            const SizedBox(height: 8),
                            ClipRRect(
                              borderRadius: BorderRadius.circular(2),
                              child: SizedBox(
                                height: 3,
                                child: Stack(
                                  fit: StackFit.expand,
                                  children: [
                                    ColoredBox(
                                      color: Colors.white.withOpacity(0.14),
                                    ),
                                    FractionallySizedBox(
                                      alignment: Alignment.centerLeft,
                                      widthFactor: progressFraction!.clamp(
                                        0.08,
                                        1.0,
                                      ),
                                      child: ColoredBox(color: accent),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(width: 6),
                    if (onDismiss != null)
                      Tooltip(
                        message: 'Dismiss Wrapped banner',
                        child: Semantics(
                          button: true,
                          label: 'Dismiss Wrapped banner',
                          child: InkWell(
                            borderRadius: BorderRadius.circular(24),
                            onTap: onDismiss,
                            child: const SizedBox(
                              width: 48,
                              height: 48,
                              child: Center(
                                child: Text(
                                  '×',
                                  style: TextStyle(
                                    color: Colors.white70,
                                    fontSize: 18,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      )
                    else
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 7,
                        ),
                        decoration: BoxDecoration(
                          color: warmingUp
                              ? Colors.white.withOpacity(0.12)
                              : accent,
                          borderRadius: BorderRadius.circular(2),
                        ),
                        child: Text(
                          ctaLabel,
                          style: TextStyle(
                            color: warmingUp ? Colors.white70 : kuro.onAccent,
                            fontSize: 12,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
