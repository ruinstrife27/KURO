import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

/// Spatial height-field geometry rendered by `shaders/wrapped_aura.frag`.
enum WrappedContourForm {
  arcs,
  diagonal,
  glows,
  rings,
  portal,
  starburst,
  orb,
}

/// Ordered 3-channel color anchors fed into KURO's stepped contour-band LUT.
class WrappedChapterPalette {
  const WrappedChapterPalette({
    required this.colorA,
    required this.colorB,
    required this.colorC,
    required this.accent,
    this.form = WrappedContourForm.arcs,
    this.energy = 0.94,
  });

  final Color colorA;
  final Color colorB;
  final Color colorC;
  final Color accent;
  final WrappedContourForm form;
  final double energy;

  static const opener = WrappedChapterPalette(
    colorA: Color(0xFF282032),
    colorB: Color(0xFF47C7A5),
    colorC: Color(0xFFE5A48E),
    accent: Color(0xFFE5A48E),
    form: WrappedContourForm.arcs,
    energy: 0.92,
  );

  static const firstSong = WrappedChapterPalette(
    colorA: Color(0xFF3E1F2A),
    colorB: Color(0xFFE07A5F),
    colorC: Color(0xFFF3C677),
    accent: Color(0xFFF2A694),
    form: WrappedContourForm.glows,
    energy: 0.90,
  );

  static const minutes = WrappedChapterPalette(
    colorA: Color(0xFF173A2E),
    colorB: Color(0xFF2DD4BF),
    colorC: Color(0xFF93E8FF),
    accent: Color(0xFF8AECC6),
    form: WrappedContourForm.diagonal,
    energy: 0.94,
  );

  static const peakTimeline = WrappedChapterPalette(
    colorA: Color(0xFF272245),
    colorB: Color(0xFF60A5FA),
    colorC: Color(0xFFE5A48E),
    accent: Color(0xFFA7D8FF),
    form: WrappedContourForm.arcs,
    energy: 0.90,
  );

  static const rhythm = WrappedChapterPalette(
    colorA: Color(0xFF1F2248),
    colorB: Color(0xFFF59E0B),
    colorC: Color(0xFF7FD5E5),
    accent: Color(0xFFFFD18A),
    form: WrappedContourForm.orb,
    energy: 0.94,
  );

  static const phases = WrappedChapterPalette(
    colorA: Color(0xFF331D38),
    colorB: Color(0xFFEC4899),
    colorC: Color(0xFF6AF688),
    accent: Color(0xFFF5B4D2),
    form: WrappedContourForm.rings,
    energy: 0.94,
  );

  static const topSongs = WrappedChapterPalette(
    colorA: Color(0xFF3C1D24),
    colorB: Color(0xFFE05D76),
    colorC: Color(0xFFE5A48E),
    accent: Color(0xFFEBA897),
    form: WrappedContourForm.arcs,
    energy: 0.84,
  );

  static const albums = WrappedChapterPalette(
    colorA: Color(0xFF1B2E42),
    colorB: Color(0xFF38BDF8),
    colorC: Color(0xFFD6E4F0),
    accent: Color(0xFF9ADDFB),
    form: WrappedContourForm.diagonal,
    energy: 0.92,
  );

  static const topGenres = WrappedChapterPalette(
    colorA: Color(0xFF231D22),
    colorB: Color(0xFF3FA662),
    colorC: Color(0xFFE07A5F),
    accent: Color(0xFFE5A48E),
    form: WrappedContourForm.arcs,
    energy: 0.95,
  );

  static const favoritePlaylist = WrappedChapterPalette(
    colorA: Color(0xFF1F2B38),
    colorB: Color(0xFF38BDF8),
    colorC: Color(0xFFE5A48E),
    accent: Color(0xFFA7D8FF),
    form: WrappedContourForm.glows,
    energy: 0.94,
  );

  static const soundDna = WrappedChapterPalette(
    colorA: Color(0xFF2B1C44),
    colorB: Color(0xFF8B5CF6),
    colorC: Color(0xFF7FD5E5),
    accent: Color(0xFFD6C9FF),
    form: WrappedContourForm.portal,
    energy: 0.92,
  );

  static const tradingCards = WrappedChapterPalette(
    colorA: Color(0xFF2D1E26),
    colorB: Color(0xFF5FB8D4),
    colorC: Color(0xFFE5A48E),
    accent: Color(0xFFEBC0A8),
    form: WrappedContourForm.diagonal,
    energy: 0.96,
  );

  static const timeMachine = WrappedChapterPalette(
    colorA: Color(0xFF1E264C),
    colorB: Color(0xFF818CF8),
    colorC: Color(0xFF7FD5E5),
    accent: Color(0xFFB4C0FF),
    form: WrappedContourForm.starburst,
    energy: 0.92,
  );

  static const finale = WrappedChapterPalette(
    colorA: Color(0xFF1D332D),
    colorB: Color(0xFF47C7A5),
    colorC: Color(0xFFE5A48E),
    accent: Color(0xFFE5A48E),
    form: WrappedContourForm.arcs,
    energy: 0.94,
  );

  static const homeHero = WrappedChapterPalette(
    colorA: Color(0xFF4F46E5),
    colorB: Color(0xFF22D3EE),
    colorC: Color(0xFF84CC16),
    accent: Color(0xFFA5B8FF),
    form: WrappedContourForm.arcs,
    energy: 0.96,
  );

  /// Softly blends [colorB] with the listener's album ambient hue while keeping
  /// header & accent text readable over any thermal wave crest.
  WrappedChapterPalette tintedWith(Color? ambient, Color? primaryOverride) {
    final blendedB = ambient == null ? colorB : Color.lerp(colorB, ambient, 0.30)!;
    final candidateAccent = primaryOverride ?? accent;
    final safeAccent = adaptiveHeaderInk(
      candidateAccent,
      backdropColors: [const Color(0xFF0B0A0C), colorA, blendedB, colorC],
    );
    return WrappedChapterPalette(
      colorA: colorA,
      colorB: blendedB,
      colorC: colorC,
      accent: safeAccent,
      form: form,
      energy: energy,
    );
  }

  /// Ensures header & HUD foreground ink stays crisp against dark canvas and
  /// passing top/edge thermal wave bands without clashing or blending in.
  static Color adaptiveHeaderInk(
    Color candidate, {
    required List<Color> backdropColors,
  }) {
    double contrast(Color a, Color b) {
      final la = a.computeLuminance();
      final lb = b.computeLuminance();
      final hi = math.max(la, lb);
      final lo = math.min(la, lb);
      return (hi + 0.05) / (lo + 0.05);
    }

    double minRatio(Color ink) {
      var minVal = double.infinity;
      for (final bg in backdropColors) {
        final effective = Color.alphaBlend(bg.withOpacity(0.55), const Color(0xFF0B0A0C));
        final r = contrast(ink, effective);
        if (r < minVal) minVal = r;
      }
      return minVal;
    }

    // Guard against both low luminance contrast and blending into matching wave hues.
    var result = candidate;
    final hsl = HSLColor.fromColor(result);
    if (result.computeLuminance() < 0.48 || minRatio(result) < 4.8) {
      result = hsl
          .withLightness(math.max(hsl.lightness, 0.84))
          .withSaturation((hsl.saturation * 0.65).clamp(0.18, 0.80))
          .toColor();
    }
    double hueDistance(Color a, Color b) {
      final ha = HSLColor.fromColor(a).hue;
      final hb = HSLColor.fromColor(b).hue;
      final d = (ha - hb).abs();
      return d > 180 ? 360 - d : d;
    }

    final closeToWave = backdropColors.skip(1).any(
      (bg) =>
          hueDistance(result, bg) < 38 &&
          contrast(result, Color.alphaBlend(bg.withOpacity(0.75), const Color(0xFF0B0A0C))) < 3.6,
    );
    if (closeToWave || minRatio(result) < 4.5) {
      result = Color.lerp(result, Colors.white, 0.68)!;
    }
    return result;
  }

  /// Soft halo shadow keeping text sharp over luminous wave crests without any
  /// dark header stripe or rectangular container.
  static const List<Shadow> headerShadows = [
    Shadow(
      color: Color(0x9906070C),
      blurRadius: 10,
      offset: Offset(0, 1),
    ),
  ];

  /// Chooses light or dark foreground ink that guarantees strong contrast over
  /// any chapter card or top scrim surface.
  static Color contrastingInkOn(Color surface) =>
      surface.computeLuminance() > 0.44 ? const Color(0xFF0A0B0E) : Colors.white;
}

/// GPU-accelerated ordered contour-band + 12-fps monochrome grain stage powered
/// by `shaders/wrapped_aura.frag`, with a stepped contour fallback painter.
class WrappedShaderStage extends StatefulWidget {
  const WrappedShaderStage({
    super.key,
    required this.palette,
    required this.phaseIndex,
    required this.motion,
    this.formOverride,
  });

  final WrappedChapterPalette palette;
  final int phaseIndex;
  final Animation<double> motion;
  final WrappedContourForm? formOverride;

  /// Pre-compiles and caches the GLSL fragment program so newly pushed story
  /// stages render with their live shader on frame 1.
  static Future<void> warmUp() => _WrappedShaderStageState.ensureProgram();

  @override
  State<WrappedShaderStage> createState() => _WrappedShaderStageState();
}

class _WrappedShaderStageState extends State<WrappedShaderStage> {
  static Future<ui.FragmentProgram?>? _programFuture;
  static ui.FragmentProgram? _cachedProgram;
  ui.FragmentShader? _shader;

  static Future<ui.FragmentProgram?> ensureProgram() async {
    _programFuture ??= _compileProgram();
    final program = await _programFuture;
    _cachedProgram = program;
    return program;
  }

  @override
  void initState() {
    super.initState();
    final cached = _cachedProgram;
    if (cached != null) {
      _shader = cached.fragmentShader();
    } else {
      unawaited(_loadProgram());
    }
  }

  Future<void> _loadProgram() async {
    final program = await ensureProgram();
    if (!mounted || program == null || _shader != null) return;
    setState(() {
      _shader = program.fragmentShader();
    });
  }

  static Future<ui.FragmentProgram?> _compileProgram() async {
    try {
      return await ui.FragmentProgram.fromAsset('shaders/wrapped_aura.frag');
    } catch (_) {
      return null;
    }
  }

  @override
  void dispose() {
    _shader?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final form = widget.formOverride ?? widget.palette.form;
    return RepaintBoundary(
      child: AnimatedBuilder(
        animation: widget.motion,
        builder: (context, _) => CustomPaint(
          painter: _WrappedStagePainter(
            shader: _shader,
            time: widget.motion.value * 14.0,
            formIndex: form.index.toDouble(),
            palette: widget.palette,
          ),
          size: Size.infinite,
        ),
      ),
    );
  }
}

class _WrappedStagePainter extends CustomPainter {
  const _WrappedStagePainter({
    required this.shader,
    required this.time,
    required this.formIndex,
    required this.palette,
  });

  final ui.FragmentShader? shader;
  final double time;
  final double formIndex;
  final WrappedChapterPalette palette;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final effect = shader;
    if (effect != null) {
      effect
        ..setFloat(0, size.width)
        ..setFloat(1, size.height)
        ..setFloat(2, time)
        ..setFloat(3, formIndex)
        ..setFloat(4, palette.energy)
        ..setFloat(5, palette.colorA.r)
        ..setFloat(6, palette.colorA.g)
        ..setFloat(7, palette.colorA.b)
        ..setFloat(8, palette.colorA.a)
        ..setFloat(9, palette.colorB.r)
        ..setFloat(10, palette.colorB.g)
        ..setFloat(11, palette.colorB.b)
        ..setFloat(12, palette.colorB.a)
        ..setFloat(13, palette.colorC.r)
        ..setFloat(14, palette.colorC.g)
        ..setFloat(15, palette.colorC.b)
        ..setFloat(16, palette.colorC.a);
      canvas.drawRect(rect, Paint()..shader = effect);
      return;
    }

    // Fallback matte-obsidian & contour-band painter when GLSL shaders are
    // unavailable (tests / software renderers).
    canvas.drawRect(rect, Paint()..color = const Color(0xFF0B0A0C));

    final p = time * 0.25 + formIndex * 0.55;
    final topCenter = Offset(size.width * 0.5, size.height * 0.04);
    final botCenter = Offset(size.width * 0.5, size.height * 0.96);

    for (final center in [topCenter, botCenter]) {
      for (var i = 4; i >= 1; i--) {
        final radiusX = size.width * (0.24 * i + 0.02 * math.sin(p + i));
        final radiusY = size.height * (0.065 * i);
        final bandColor = switch (i) {
          1 => palette.colorC,
          2 => palette.colorB,
          3 => palette.colorA,
          _ => Color.lerp(const Color(0xFF0B0A0C), palette.colorA, 0.45)!,
        };
        canvas.drawOval(
          Rect.fromCenter(center: center, width: radiusX * 2, height: radiusY * 2),
          Paint()..color = bandColor.withOpacity(0.28 + (4 - i) * 0.08),
        );
      }
    }

    if (formIndex.round() == WrappedContourForm.starburst.index) {
      final center = Offset(size.width * 0.5, size.height * 0.5);
      final rayPaint = Paint()
        ..strokeWidth = 1.4
        ..color = palette.colorB.withOpacity(0.22);
      for (var i = 0; i < 16; i++) {
        final a = (i / 16) * math.pi * 2 + p * 0.1;
        canvas.drawLine(
          center + Offset(math.cos(a) * 60, math.sin(a) * 60),
          center + Offset(math.cos(a) * size.longestSide * 0.65, math.sin(a) * size.longestSide * 0.65),
          rayPaint,
        );
      }
    }
  }

  @override
  bool shouldRepaint(_WrappedStagePainter old) =>
      old.shader != shader ||
      old.time != time ||
      old.formIndex != formIndex ||
      old.palette != palette;
}

/// Top & bottom iridescent thermal contour-arc + monochrome grain backdrop
/// used inside Home's hero Wrapped banner and subtle Home ambient wash.
class WrappedHomeContourPainter extends CustomPainter {
  const WrappedHomeContourPainter({
    required this.colorA,
    required this.colorB,
    required this.colorC,
    this.isScreenBackdrop = false,
    this.screenCanvasColor,
    this.isLight = false,
    this.phase = 0.0,
  });

  final Color colorA;
  final Color colorB;
  final Color colorC;
  final bool isScreenBackdrop;
  final Color? screenCanvasColor;
  final bool isLight;
  final double phase;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final canvasColor = isScreenBackdrop
        ? (screenCanvasColor ?? const Color(0xFF0B0A0C))
        : const Color(0xFF0B0A0C);
    if (!isScreenBackdrop) {
      canvas.drawRect(rect, Paint()..color = canvasColor);
    }

    final theta = phase * math.pi * 2;
    final driftX = size.width * 0.08 * math.sin(theta);
    final driftY = size.height * 0.03 * math.cos(theta * 0.85);
    final topFocal = isScreenBackdrop
        ? Offset(size.width * 0.5 + driftX, size.height * 0.08 + driftY)
        : Offset(size.width * 0.5 + driftX, -size.height * 0.06 + driftY);
    final botFocal = isScreenBackdrop
        ? Offset(size.width * 0.5 - driftX, size.height * 0.34 - driftY)
        : Offset(size.width * 0.5 - driftX, size.height * 1.06 - driftY);
    final palette = [
      colorC,
      const Color(0xFF2DD4BF),
      colorB,
      colorA,
      canvasColor,
    ];

    final focals = isScreenBackdrop ? [topFocal] : [topFocal, botFocal];
    for (var fi = 0; fi < focals.length; fi++) {
      final focal = focals[fi];
      final baseBlur = isScreenBackdrop ? 38.0 : 12.0;
      for (var ring = 5; ring >= 1; ring--) {
        final wave = math.sin(theta + ring * 0.9 + fi * 1.7);
        final rx = size.width * (0.18 + ring * 0.14 + 0.028 * wave);
        final ry = isScreenBackdrop
            ? size.height * (0.05 + ring * 0.055 + 0.008 * wave)
            : size.height * (0.10 + ring * 0.09 + 0.018 * wave);
        final c = palette[(ring - 1).clamp(0, palette.length - 1)];
        final alpha = isScreenBackdrop
            ? (isLight
                ? (ring == 1 ? 0.09 : (0.075 - ring * 0.011 + 0.008 * wave))
                    .clamp(0.018, 0.11)
                : (ring == 1 ? 0.17 : (0.14 - ring * 0.02 + 0.015 * wave))
                    .clamp(0.03, 0.24))
            : (ring == 1 ? 0.64 : (0.45 - ring * 0.06 + 0.03 * wave))
                .clamp(0.10, 0.72);
        canvas.drawOval(
          Rect.fromCenter(center: focal, width: rx * 2, height: ry * 2),
          Paint()
            ..maskFilter = MaskFilter.blur(BlurStyle.normal, baseBlur)
            ..color = c.withValues(alpha: alpha),
        );
      }
    }

    if (isScreenBackdrop) {
      canvas.drawRect(
        rect,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              canvasColor.withValues(alpha: 0.0),
              canvasColor.withValues(alpha: isLight ? 0.94 : 0.88),
            ],
            stops: const [0.0, 0.58],
          ).createShader(rect),
      );
      return;
    }

    // Soft center quiet vignette preserves headline legibility while keeping
    // iridescent top and bottom thermal contour lobes bright.
    canvas.drawRect(
      rect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Colors.transparent,
            const Color(0xFF0B0A0C).withOpacity(0.76),
            Colors.transparent,
          ],
          stops: const [0.14, 0.50, 0.86],
        ).createShader(rect),
    );

    // Matte film-grain texture matching Wrapped slides.
    final grain = Paint()..color = Colors.white.withOpacity(0.06);
    for (var i = 0; i < 180; i++) {
      final x =
          ((math.sin(i * 12.9898) * 43758.5453).abs() % 1.0) * size.width;
      final y =
          ((math.cos(i * 78.233) * 19341.123).abs() % 1.0) * size.height;
      canvas.drawCircle(Offset(x, y), 0.75, grain);
    }
  }

  @override
  bool shouldRepaint(WrappedHomeContourPainter old) =>
      old.colorA != colorA ||
      old.colorB != colorB ||
      old.colorC != colorC ||
      old.isScreenBackdrop != isScreenBackdrop ||
      old.screenCanvasColor != screenCanvasColor ||
      old.isLight != isLight ||
      old.phase != phase;
}

/// Smooth rising reveal (`600ms` cubic-out, zero overshoot bounce) matching
/// disciplined editorial text entrances.
class WrappedKineticEntry extends StatelessWidget {
  const WrappedKineticEntry({
    super.key,
    required this.child,
    this.delayMs = 0,
    this.offsetY = 44,
    this.durationMs = 600,
    this.instant = false,
  });

  final Widget child;
  final int delayMs;
  final double offsetY;
  final int durationMs;
  final bool instant;

  @override
  Widget build(BuildContext context) {
    if (instant ||
        durationMs <= 0 ||
        (MediaQuery.maybeDisableAnimationsOf(context) ?? false)) {
      return child;
    }
    final total = delayMs + durationMs;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: Duration(milliseconds: total),
      builder: (context, raw, builtChild) {
        final start = delayMs / total;
        final t = ((raw - start) / (1 - start)).clamp(0.0, 1.0);
        final eased = const Cubic(0.16, 1.0, 0.3, 1.0).transform(t);
        return Opacity(
          opacity: eased,
          child: Transform.translate(
            offset: Offset(0, offsetY * (1 - eased)),
            child: builtChild,
          ),
        );
      },
      child: child,
    );
  }
}

/// Staggered bottom-up per-glyph roll for crisp dates, clocks, and numbers.
class WrappedOdometerText extends StatelessWidget {
  const WrappedOdometerText(
    this.text, {
    super.key,
    required this.style,
    this.instant = false,
  });

  final String text;
  final TextStyle style;
  final bool instant;

  @override
  Widget build(BuildContext context) {
    final reduce = instant || (MediaQuery.maybeDisableAnimationsOf(context) ?? false);
    if (reduce) {
      return Text(text, style: style);
    }
    return ClipRect(
      child: TweenAnimationBuilder<double>(
        tween: Tween(begin: 0.0, end: 1.0),
        duration: const Duration(milliseconds: 520),
        curve: const Cubic(0.16, 1.0, 0.3, 1.0),
        builder: (context, v, child) => Opacity(
          opacity: v,
          child: Transform.translate(
            offset: Offset(0, 26 * (1 - v)),
            child: child,
          ),
        ),
        child: Text(text, style: style),
      ),
    );
  }
}

/// Coordinates a 2-beat story cadence: opens with an editorial statement teaser
/// before revealing the interactive payoff object.
class WrappedCadenceStage extends StatefulWidget {
  const WrappedCadenceStage({
    super.key,
    required this.instantReveal,
    required this.teaser,
    required this.reveal,
    this.delay = const Duration(milliseconds: 1450),
    this.onReveal,
  });

  final bool instantReveal;
  final WidgetBuilder teaser;
  final WidgetBuilder reveal;
  final Duration delay;
  final VoidCallback? onReveal;

  @override
  State<WrappedCadenceStage> createState() => _WrappedCadenceStageState();
}

class _WrappedCadenceStageState extends State<WrappedCadenceStage> {
  late bool _revealed = widget.instantReveal;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    if (!_revealed) {
      _timer = Timer(widget.delay, _showReveal);
    }
  }

  void _showReveal() {
    _timer?.cancel();
    if (!mounted || _revealed) return;
    setState(() => _revealed = true);
    widget.onReveal?.call();
  }

  @override
  void didUpdateWidget(WrappedCadenceStage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.instantReveal && !_revealed) {
      _showReveal();
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final disableAnim = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final showReveal = _revealed || disableAnim;

    return GestureDetector(
      excludeFromSemantics: true,
      behavior: HitTestBehavior.translucent,
      onTap: showReveal ? null : _showReveal,
      child: AnimatedSwitcher(
        duration: disableAnim
            ? Duration.zero
            : const Duration(milliseconds: 280),
        switchInCurve: const Cubic(0.16, 1.0, 0.3, 1.0),
        switchOutCurve: Curves.easeInCubic,
        transitionBuilder: (child, anim) => FadeTransition(
          opacity: anim,
          child: SlideTransition(
            position: Tween<Offset>(
              begin: const Offset(0, 0.06),
              end: Offset.zero,
            ).animate(anim),
            child: child,
          ),
        ),
        child: KeyedSubtree(
          key: ValueKey<bool>(showReveal),
          child: showReveal ? widget.reveal(context) : widget.teaser(context),
        ),
      ),
    );
  }
}

/// Clean divider-free 2x2 tabular stat block (`label` over `bold wide value`).
class WrappedFactGrid extends StatelessWidget {
  const WrappedFactGrid({
    super.key,
    required this.facts,
    required this.ink,
  });

  final List<({String label, String value})> facts;
  final Color ink;

  @override
  Widget build(BuildContext context) {
    if (facts.isEmpty) return const SizedBox.shrink();
    final rows = <List<({String label, String value})>>[];
    for (var i = 0; i < facts.length; i += 2) {
      rows.add(facts.sublist(i, math.min(i + 2, facts.length)));
    }
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var r = 0; r < rows.length; r++) ...[
          if (r > 0) const SizedBox(height: 16),
          Row(
            children: [
              for (final cell in rows[r])
                Expanded(
                  child: Column(
                    children: [
                      Text(
                        cell.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: ink.withOpacity(0.75),
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 4),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          cell.value,
                          maxLines: 1,
                          style: TextStyle(
                            color: ink,
                            fontSize: 16,
                            fontWeight: FontWeight.w900,
                            letterSpacing: -0.3,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ],
      ],
    );
  }
}

/// Subtle horizontal hairline divider (`0.75px`).
class WrappedHairlineRule extends StatelessWidget {
  const WrappedHairlineRule({
    super.key,
    this.color,
    this.thickness = 0.75,
  });

  final Color? color;
  final double thickness;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      height: thickness,
      color: color ?? Colors.white.withOpacity(0.18),
    );
  }
}

/// Sharp-corner generative contour artwork tile used when song/album cover art
/// is unavailable (zero Material icons).
class WrappedCoverFallback extends StatelessWidget {
  const WrappedCoverFallback({
    super.key,
    required this.title,
    required this.accent,
    this.tag,
  });

  final String title;
  final Color accent;
  final String? tag;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Color.alphaBlend(accent.withOpacity(0.28), const Color(0xFF141720)),
            const Color(0xFF0A0B0F),
          ],
        ),
      ),
      child: CustomPaint(
        painter: _CoverFallbackPainter(accent: accent, seed: title.hashCode),
        child: LayoutBuilder(
          builder: (context, box) {
            final compact = box.maxHeight < 64 || box.maxWidth < 64;
            if (compact) {
              final trimmed = title.trim();
              final initial = trimmed.isEmpty
                  ? 'K'
                  : String.fromCharCode(trimmed.runes.first).toUpperCase();
              return Padding(
                padding: const EdgeInsets.all(4),
                child: Center(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      initial,
                      maxLines: 1,
                      style: TextStyle(
                        color: Colors.white.withOpacity(0.92),
                        fontSize: 16,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ),
                ),
              );
            }
            return Padding(
              padding: const EdgeInsets.all(10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  if (tag != null)
                    Text(
                      tag!.toUpperCase(),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: Colors.white.withOpacity(0.88),
                        fontSize: 9.5,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 1.0,
                      ),
                    )
                  else
                    const SizedBox.shrink(),
                  Flexible(
                    child: Align(
                      alignment: Alignment.bottomLeft,
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.bottomLeft,
                        child: ConstrainedBox(
                          constraints: BoxConstraints(
                            maxWidth: math.max(16.0, box.maxWidth - 20),
                          ),
                          child: Text(
                            title.toUpperCase(),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: Colors.white.withOpacity(0.92),
                              fontSize: 13.5,
                              height: 1.05,
                              fontWeight: FontWeight.w900,
                              letterSpacing: -0.4,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

class _CoverFallbackPainter extends CustomPainter {
  const _CoverFallbackPainter({required this.accent, required this.seed});

  final Color accent;
  final int seed;

  @override
  void paint(Canvas canvas, Size size) {
    for (var b = 0; b < 3; b++) {
      final h = ((seed + b * 31) & 0xFF) / 255.0;
      final cx = size.width * (0.2 + 0.6 * ((h * (b + 1)) % 1.0));
      final cy = size.height * (0.2 + 0.6 * (((1 - h) * (b + 2)) % 1.0));
      final r = size.shortestSide * (0.38 + b * 0.14);
      canvas.drawCircle(
        Offset(cx, cy),
        r,
        Paint()
          ..shader = RadialGradient(
            colors: [accent.withOpacity(0.36 - b * 0.08), Colors.transparent],
          ).createShader(Rect.fromCircle(center: Offset(cx, cy), radius: r)),
      );
    }
  }

  @override
  bool shouldRepaint(_CoverFallbackPainter old) =>
      old.accent != accent || old.seed != seed;
}

/// Animated 3-bar active equalizer shown beside currently playing tracks.
class WrappedEqualizerBars extends StatefulWidget {
  const WrappedEqualizerBars({
    super.key,
    required this.active,
    this.animate = true,
    this.color = Colors.white,
    this.size = 16,
  });

  final bool active;
  final bool animate;
  final Color color;
  final double size;

  @override
  State<WrappedEqualizerBars> createState() => _WrappedEqualizerBarsState();
}

class _WrappedEqualizerBarsState extends State<WrappedEqualizerBars>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 850),
  );

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (widget.active &&
          widget.animate &&
          !(MediaQuery.maybeDisableAnimationsOf(context) ?? false)) {
        _controller.repeat();
      }
    });
  }

  @override
  void didUpdateWidget(WrappedEqualizerBars oldWidget) {
    super.didUpdateWidget(oldWidget);
    final shouldRun =
        widget.active &&
        widget.animate &&
        !(MediaQuery.maybeDisableAnimationsOf(context) ?? false);
    if (shouldRun && !_controller.isAnimating) {
      _controller.repeat();
    } else if (!shouldRun && _controller.isAnimating) {
      _controller.stop();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: widget.size,
      height: widget.size,
      child: AnimatedBuilder(
        animation: _controller,
        builder: (context, _) {
          final t = _controller.value * math.pi * 2;
          return Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              for (var i = 0; i < 3; i++)
                Container(
                  width: widget.size * 0.22,
                  height: widget.active
                      ? widget.size *
                            (0.28 + 0.72 * (0.5 + 0.5 * math.sin(t + i * 2.1)))
                      : widget.size * 0.25,
                  decoration: BoxDecoration(
                    color: widget.color,
                    borderRadius: BorderRadius.circular(1),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

/// Soft iridescent holographic thermal wave painter rendered behind focal covers
/// and hero portraits (matching the organic thermal bloom without harsh boxes).
class WrappedThermalAuraPainter extends CustomPainter {
  const WrappedThermalAuraPainter({required this.accent, required this.phase});

  final Color accent;
  final double phase;

  @override
  void paint(Canvas canvas, Size size) {
    final colors = [
      const Color(0xFF47C7A5),
      const Color(0xFF38BDF8),
      const Color(0xFFEC4899),
      accent,
    ];
    for (var i = 0; i < 4; i++) {
      final cx = size.width * (0.22 + 0.56 * ((i + 0.45) / 4));
      final cy = size.height * (0.42 + 0.16 * math.sin(phase + i * 1.35));
      final r = size.width * (0.30 + 0.06 * i);
      canvas.drawCircle(
        Offset(cx, cy),
        r,
        Paint()
          ..shader = RadialGradient(
            colors: [colors[i].withOpacity(0.32), Colors.transparent],
          ).createShader(Rect.fromCircle(center: Offset(cx, cy), radius: r)),
      );
    }
  }

  @override
  bool shouldRepaint(WrappedThermalAuraPainter old) =>
      old.accent != accent || old.phase != phase;
}

/// Custom-drawn directional arrow or chevron glyph (zero Material `Icon` widgets).
class WrappedGestureArrowPainter extends CustomPainter {
  const WrappedGestureArrowPainter({
    required this.direction,
    this.color = Colors.white,
    this.strokeWidth = 2.0,
    this.withStem = true,
  });

  final AxisDirection direction;
  final Color color;
  final double strokeWidth;
  final bool withStem;

  @override
  void paint(Canvas canvas, Size size) {
    final cx = size.width * 0.5;
    final cy = size.height * 0.5;
    final r = math.min(size.width, size.height) * 0.28;
    final p = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    switch (direction) {
      case AxisDirection.down:
        if (withStem) {
          canvas.drawLine(Offset(cx, cy - r), Offset(cx, cy + r), p);
        }
        canvas.drawPath(
          Path()
            ..moveTo(cx - r * 0.78, cy + r * 0.18)
            ..lineTo(cx, cy + r)
            ..lineTo(cx + r * 0.78, cy + r * 0.18),
          p,
        );
      case AxisDirection.left:
        canvas.drawPath(
          Path()
            ..moveTo(cx + r * 0.35, cy - r * 0.75)
            ..lineTo(cx - r * 0.45, cy)
            ..lineTo(cx + r * 0.35, cy + r * 0.75),
          p,
        );
      case AxisDirection.right:
        canvas.drawPath(
          Path()
            ..moveTo(cx - r * 0.35, cy - r * 0.75)
            ..lineTo(cx + r * 0.45, cy)
            ..lineTo(cx - r * 0.35, cy + r * 0.75),
          p,
        );
      case AxisDirection.up:
        if (withStem) {
          canvas.drawLine(Offset(cx, cy + r), Offset(cx, cy - r), p);
        }
        canvas.drawPath(
          Path()
            ..moveTo(cx - r * 0.78, cy - r * 0.18)
            ..lineTo(cx, cy - r)
            ..lineTo(cx + r * 0.78, cy - r * 0.18),
          p,
        );
    }
  }

  @override
  bool shouldRepaint(WrappedGestureArrowPainter old) =>
      old.direction != direction ||
      old.color != color ||
      old.strokeWidth != strokeWidth ||
      old.withStem != withStem;
}

/// Custom-drawn ripple ring + minimal pointer hand + "Swipe up for more" cue
/// matching editorial story navigation without Material Icons.
class WrappedSwipeUpPrompt extends StatelessWidget {
  const WrappedSwipeUpPrompt({
    super.key,
    required this.pulse,
    required this.visible,
  });

  final Animation<double> pulse;
  final bool visible;

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: AnimatedOpacity(
        duration: const Duration(milliseconds: 360),
        curve: Curves.easeOutCubic,
        opacity: visible ? 1.0 : 0.0,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              width: 72,
              height: 68,
              child: AnimatedBuilder(
                animation: pulse,
                builder: (context, _) => CustomPaint(
                  painter: _SwipeUpHandPainter(phase: pulse.value),
                ),
              ),
            ),
            const SizedBox(height: 6),
            const Text(
              'Swipe up for more',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: Colors.white,
                fontSize: 15,
                fontWeight: FontWeight.w800,
                letterSpacing: -0.2,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SwipeUpHandPainter extends CustomPainter {
  const _SwipeUpHandPainter({required this.phase});

  final double phase;

  @override
  void paint(Canvas canvas, Size size) {
    final eased = const Cubic(0.35, 0.0, 0.25, 1.0).transform(phase);
    final travel = (1.0 - eased) * 10.0 - 5.0;
    final circleCenter = Offset(size.width * 0.44, size.height * 0.40 + travel);
    final ringR = 16.0 + eased * 11.0;
    final ringOpacity = (1.0 - eased) * 0.45;

    // Expanding outer ripple
    canvas.drawCircle(
      circleCenter,
      ringR,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4
        ..color = Colors.white.withOpacity(ringOpacity),
    );
    // Frosted touch disc
    canvas.drawCircle(
      circleCenter,
      16.0,
      Paint()..color = Colors.white.withOpacity(0.16),
    );
    canvas.drawCircle(
      circleCenter,
      16.0,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6
        ..color = Colors.white.withOpacity(0.88),
    );

    // Clean minimal pointer silhouette (index finger + palm) drawn via Path
    final hx = circleCenter.dx + 4.0;
    final hy = circleCenter.dy + 1.0;
    final hand = Path()
      ..moveTo(hx - 2.4, hy)
      ..lineTo(hx - 2.4, hy + 9.0)
      ..lineTo(hx - 6.0, hy + 7.2)
      ..quadraticBezierTo(hx - 7.8, hy + 8.6, hx - 6.2, hy + 11.2)
      ..lineTo(hx - 1.5, hy + 18.0)
      ..lineTo(hx + 10.2, hy + 18.0)
      ..quadraticBezierTo(hx + 13.0, hy + 17.8, hx + 13.4, hy + 13.6)
      ..lineTo(hx + 13.4, hy + 8.6)
      ..quadraticBezierTo(hx + 13.4, hy + 6.4, hx + 11.2, hy + 6.6)
      ..lineTo(hx + 11.2, hy + 5.6)
      ..quadraticBezierTo(hx + 11.2, hy + 3.8, hx + 9.0, hy + 4.2)
      ..lineTo(hx + 7.8, hy + 4.2)
      ..lineTo(hx + 7.8, hy + 2.8)
      ..quadraticBezierTo(hx + 7.8, hy + 1.0, hx + 5.6, hy + 1.4)
      ..lineTo(hx + 2.8, hy + 1.8)
      ..lineTo(hx + 2.8, hy)
      ..arcToPoint(
        Offset(hx - 2.4, hy),
        radius: const Radius.circular(2.6),
        clockwise: false,
      )
      ..close();

    canvas.drawPath(
      hand,
      Paint()
        ..color = Colors.white
        ..style = PaintingStyle.fill,
    );
  }

  @override
  bool shouldRepaint(_SwipeUpHandPainter old) => old.phase != phase;
}

/// Luminous animated perimeter glow border used around Home's Wrapped banner.
class WrappedGlowBorderPainter extends CustomPainter {
  const WrappedGlowBorderPainter({
    required this.phase,
    required this.radius,
    required this.colors,
    this.strokeWidth = 1.6,
  });

  final double phase;
  final double radius;
  final List<Color> colors;
  final double strokeWidth;

  @override
  void paint(Canvas canvas, Size size) {
    final inset = strokeWidth * 0.5;
    final rrect = RRect.fromRectAndRadius(
      Rect.fromLTWH(
        inset,
        inset,
        math.max(0.0, size.width - strokeWidth),
        math.max(0.0, size.height - strokeWidth),
      ),
      Radius.circular(radius),
    );
    final sweepColors = [...colors, colors.first];
    final shader = SweepGradient(
      colors: sweepColors,
      transform: GradientRotation(phase * math.pi * 2),
    ).createShader(Offset.zero & size);
    final bloomShader = SweepGradient(
      colors: [for (final c in sweepColors) c.withOpacity(0.55)],
      transform: GradientRotation(phase * math.pi * 2),
    ).createShader(Offset.zero & size);

    // Subtle soft bloom stroke + crisp inner border
    canvas.drawRRect(
      rrect,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = strokeWidth + 3.0
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4.5)
        ..shader = bloomShader,
    );
    canvas.drawRRect(
      rrect,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = strokeWidth
        ..shader = shader,
    );
  }

  @override
  bool shouldRepaint(WrappedGlowBorderPainter old) =>
      old.phase != phase ||
      old.radius != radius ||
      old.strokeWidth != strokeWidth;
}

/// Current horizontal sub-slide availability reported by chapters that
/// support left/right swiping, so idle `<` / `>` indicators stay exact.
class WrappedHorizontalNavState {
  const WrappedHorizontalNavState({
    this.hasPrev = false,
    this.hasNext = false,
    this.onPrev,
    this.onNext,
  });

  final bool hasPrev;
  final bool hasNext;
  final VoidCallback? onPrev;
  final VoidCallback? onNext;

  bool get hasAny => hasPrev || hasNext;
}

/// Centers slide body vertically when spare viewport height exists while
/// remaining scrollable on narrow/compact viewports (`320px @ 1.5x`).
class WrappedCenteredScroll extends StatelessWidget {
  const WrappedCenteredScroll({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.fromLTRB(24, 14, 24, 90),
    this.reservedVertical = 104,
  });

  final Widget child;
  final EdgeInsets padding;
  final double reservedVertical;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) => SingleChildScrollView(
        physics: const ClampingScrollPhysics(),
        padding: padding,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            minHeight: math.max(0.0, constraints.maxHeight - reservedVertical),
          ),
          child: Center(child: child),
        ),
      ),
    );
  }
}

/// Formats large integers with commas cleanly across platforms.
String formatWrappedCount(int n) {
  final s = '$n';
  if (s.length <= 3) return s;
  final buf = StringBuffer();
  for (var i = 0; i < s.length; i++) {
    if (i > 0 && (s.length - i) % 3 == 0) buf.write(',');
    buf.write(s[i]);
  }
  return buf.toString();
}

/// Poster-weight geometric sans helpers for Year Wrapped chapters, wrapped
/// safely for offline/test environments.
class WrappedTypography {
  const WrappedTypography._();

  static TextStyle display(TextStyle base) {
    try {
      return GoogleFonts.outfit(textStyle: base);
    } catch (_) {
      return base;
    }
  }

  static TextStyle editorialTitle(
    Color color, {
    double fontSize = 23,
    List<Shadow>? shadows,
  }) => display(
    TextStyle(
      color: color,
      fontSize: fontSize,
      fontWeight: FontWeight.w800,
      letterSpacing: -0.5,
      height: 1.14,
      shadows: shadows ?? WrappedChapterPalette.headerShadows,
    ),
  );

  static TextStyle heroStatement(
    Color color, {
    double fontSize = 32,
  }) => display(
    TextStyle(
      color: color,
      fontSize: fontSize,
      fontWeight: FontWeight.w900,
      letterSpacing: -0.85,
      height: 1.06,
    ),
  );
}

/// Custom-drawn right-pointing play triangle (`▶`) with zero Material icons.
class WrappedPlayTriangle extends StatelessWidget {
  const WrappedPlayTriangle({
    super.key,
    required this.color,
    this.size = 13,
  });

  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      size: Size.square(size),
      painter: _PlayTrianglePainter(color: color),
    );
  }
}

class _PlayTrianglePainter extends CustomPainter {
  const _PlayTrianglePainter({required this.color});

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final path = Path()
      ..moveTo(size.width * 0.16, size.height * 0.10)
      ..lineTo(size.width * 0.88, size.height * 0.50)
      ..lineTo(size.width * 0.16, size.height * 0.90)
      ..close();
    canvas.drawPath(
      path,
      Paint()
        ..color = color
        ..style = PaintingStyle.fill,
    );
  }

  @override
  bool shouldRepaint(_PlayTrianglePainter old) => old.color != color;
}

/// One selectable item inside [WrappedEditorialRankList].
class WrappedEditorialEntry {
  const WrappedEditorialEntry({
    required this.title,
    this.activeCue = 'Tap to change tracks',
    this.subtitle,
  });

  final String title;
  final String activeCue;
  final String? subtitle;
}

/// Minimal hairline-separated editorial rank list: centered theme title, crisp
/// rule, bold white active selection with equalizer bars, and bold theme-tinted
/// rows with custom-drawn play triangles.
class WrappedEditorialRankList extends StatelessWidget {
  const WrappedEditorialRankList({
    super.key,
    required this.headerTitle,
    required this.entries,
    required this.activeIndex,
    required this.accent,
    required this.onSelect,
    this.animate = true,
    this.leadingHeader,
  });

  final String headerTitle;
  final List<WrappedEditorialEntry> entries;
  final int activeIndex;
  final Color accent;
  final ValueChanged<int> onSelect;
  final bool animate;
  final Widget? leadingHeader;

  @override
  Widget build(BuildContext context) {
    if (entries.isEmpty) return const SizedBox.shrink();
    final safeActive = activeIndex.clamp(0, entries.length - 1);
    final ruleColor = accent.withValues(alpha: 0.44);

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (leadingHeader != null) ...[
          Center(child: leadingHeader!),
          const SizedBox(height: 16),
        ],
        WrappedKineticEntry(
          instant: !animate,
          delayMs: 40,
          offsetY: 20,
          durationMs: 480,
          child: Text(
            headerTitle,
            textAlign: TextAlign.center,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: WrappedTypography.editorialTitle(accent, fontSize: 22.5),
          ),
        ),
        const SizedBox(height: 18),
        WrappedHairlineRule(
          color: Colors.white.withValues(alpha: 0.42),
          thickness: 0.8,
        ),
        for (var i = 0; i < entries.length; i++) ...[
          WrappedKineticEntry(
            instant: !animate,
            delayMs: 90 + i * 55,
            offsetY: 22,
            durationMs: 480,
            child: _WrappedEditorialRow(
              rank: i + 1,
              entry: entries[i],
              active: i == safeActive,
              accent: accent,
              animate: animate,
              onTap: () => onSelect(i),
            ),
          ),
          WrappedHairlineRule(color: ruleColor, thickness: 0.8),
        ],
      ],
    );
  }
}

class _WrappedEditorialRow extends StatelessWidget {
  const _WrappedEditorialRow({
    required this.rank,
    required this.entry,
    required this.active,
    required this.accent,
    required this.animate,
    required this.onTap,
  });

  final int rank;
  final WrappedEditorialEntry entry;
  final bool active;
  final Color accent;
  final bool animate;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 15),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            SizedBox(
              width: 28,
              child: Text(
                '$rank',
                style: WrappedTypography.display(
                  TextStyle(
                    color: Colors.white.withValues(alpha: active ? 0.82 : 0.62),
                    fontSize: 17,
                    fontWeight: FontWeight.w500,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    entry.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: WrappedTypography.display(
                      TextStyle(
                        color: active ? Colors.white : accent,
                        fontSize: active ? 26 : 23,
                        fontWeight: FontWeight.w800,
                        letterSpacing: active ? -0.65 : -0.5,
                        height: 1.08,
                      ),
                    ),
                  ),
                  if (active) ...[
                    const SizedBox(height: 5),
                    Text(
                      entry.activeCue,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: WrappedTypography.display(
                        TextStyle(
                          color: Colors.white.withValues(alpha: 0.86),
                          fontSize: 12.5,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                  ] else if (entry.subtitle != null &&
                      entry.subtitle!.isNotEmpty) ...[
                    const SizedBox(height: 3),
                    Text(
                      entry.subtitle!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: WrappedTypography.display(
                        TextStyle(
                          color: Colors.white.withValues(alpha: 0.54),
                          fontSize: 12,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 12),
            if (active)
              WrappedEqualizerBars(
                active: true,
                animate: animate,
                color: Colors.white,
                size: 16,
              )
            else
              WrappedPlayTriangle(color: accent, size: 13),
          ],
        ),
      ),
    );
  }
}
