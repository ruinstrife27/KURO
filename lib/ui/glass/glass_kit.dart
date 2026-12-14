import 'dart:ui';

import 'package:flutter/material.dart';

import '../../theme/kuro_colors.dart';
import '../../utils/haptics.dart';
import '../widgets/bouncing_widget.dart';
import '../widgets/kuro_glass_surface.dart';
import 'liquid_mode.dart';
import 'liquid_surface.dart';

/// The glass pieces every page builds from, so buttons, chips, sheets and top
/// bars look and move the same everywhere, in Midnight and in Linen.
///
/// Small pieces are flat frosted fills (translucent colour, thin rim, soft
/// highlight) with no live blur; only sheets blur what is behind them.

/// The frame of a sheet as real liquid glass: one glass surface that reaches
/// below the screen edge (so only the top corners show), with [content] over it.
Widget _liquidSheetFrame(BuildContext context, Widget content) {
  final kuro = context.kuro;
  return Stack(
    clipBehavior: Clip.none,
    children: [
      Positioned(
        left: 0,
        right: 0,
        top: 0,
        bottom: -40,
        child: LiquidSurface(
          borderRadius: 30,
          thickness: 18,
          // Dense enough for text, thin enough to see the glass.
          tint: kuro.sheetFill.withOpacity(kuro.isLight ? 0.72 : 0.64),
          child: const SizedBox.expand(),
        ),
      ),
      content,
    ],
  );
}

/// [onTap] with a small tick before it; null stays null (a disabled control).
VoidCallback? _felt(VoidCallback? onTap) => onTap == null
    ? null
    : () {
        KuroHaptics.tick();
        onTap();
      };

/// A flat icon button: the bare icon, no circle or box around it. [size] is the
/// room it takes (the touch target is at least 48). Kept under its old name so
/// every screen that used the round glass button is flat at once.
class GlassIconButton extends StatelessWidget {
  const GlassIconButton({
    super.key,
    required this.icon,
    required this.onTap,
    this.label,
    this.size = 42,
    this.iconSize = 24,
    this.selected = false,
    this.color,
    this.liquid = true,
  });

  final IconData icon;
  final VoidCallback? onTap;

  /// With real liquid glass on, the icon sits on a small glass disc. Pass false
  /// for a button repeated down a list, which stays flat so scrolling is light.
  final bool liquid;

  /// Spoken label and tooltip.
  final String? label;
  final double size;
  final double iconSize;

  /// Drawn in the accent, for a toggle that is on.
  final bool selected;

  /// Icon colour; defaults to the main text colour (accent when [selected]).
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final kuro = context.kuro;
    final box = size < 48 ? 48.0 : size;
    final glyph = Icon(
      icon,
      size: iconSize,
      color: color ?? (selected ? kuro.accent : kuro.ink),
    );
    final disc = liquid && LiquidGlassMode.of(context);

    Widget button = Opacity(
      opacity: onTap == null ? 0.4 : 1,
      child: BouncingWidget(
        onTap: _felt(onTap),
        scaleFactor: 0.86,
        child: SizedBox(
          width: box,
          height: box,
          child: Center(
            child: disc
                ? LiquidSurface(
                    isCircle: true,
                    width: box - 6,
                    height: box - 6,
                    child: Center(child: glyph),
                  )
                : glyph,
          ),
        ),
      ),
    );
    if (label != null) button = Tooltip(message: label!, child: button);
    return Semantics(
      button: true,
      enabled: onTap != null,
      label: label,
      child: ExcludeSemantics(child: button),
    );
  }
}

/// A button that is only its words: no fill, no outline. For every action that
/// is not the one main thing on a screen.
class FlatTextButton extends StatelessWidget {
  const FlatTextButton({
    super.key,
    required this.label,
    required this.onTap,
    this.color,
    this.bold = true,
    this.fontSize = 16,
  });

  final String label;
  final VoidCallback? onTap;

  /// Defaults to the main text colour.
  final Color? color;
  final bool bold;
  final double fontSize;

  @override
  Widget build(BuildContext context) {
    final kuro = context.kuro;
    return Semantics(
      button: true,
      enabled: onTap != null,
      label: label,
      child: ExcludeSemantics(
        child: Opacity(
          opacity: onTap == null ? 0.4 : 1,
          child: BouncingWidget(
            onTap: _felt(onTap),
            scaleFactor: 0.94,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 48, minWidth: 48),
              child: Center(
                widthFactor: 1,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: color ?? kuro.ink,
                      fontSize: fontSize,
                      fontWeight: bold ? FontWeight.w700 : FontWeight.w500,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A pill button: [primary] is filled with the accent, otherwise it is glass.
class GlassButton extends StatelessWidget {
  const GlassButton({
    super.key,
    required this.label,
    required this.onTap,
    this.icon,
    this.primary = false,
    this.danger = false,
    this.expand = false,
    this.height = 48,
  });

  final String label;
  final VoidCallback? onTap;
  final IconData? icon;
  final bool primary;

  /// Destructive: the label and icon use the danger colour.
  final bool danger;

  /// Fills the width it is given.
  final bool expand;
  final double height;

  @override
  Widget build(BuildContext context) {
    final kuro = context.kuro;
    final fg = primary ? kuro.onAccent : (danger ? kuro.danger : kuro.ink);
    final content = Row(
      mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        if (icon != null) ...[
          Icon(icon, size: 19, color: fg),
          const SizedBox(width: 8),
        ],
        Flexible(
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: fg,
              fontWeight: FontWeight.w800,
              fontSize: 14.5,
              letterSpacing: -0.1,
            ),
          ),
        ),
      ],
    );

    return Semantics(
      button: true,
      enabled: onTap != null,
      label: label,
      child: ExcludeSemantics(
        child: Opacity(
          opacity: onTap == null ? 0.45 : 1,
          child: KuroGlassSurface(
            blurSigma: 0,
            hasShadow: false,
            height: height,
            borderRadius: height / 2,
            surfaceColor: primary ? kuro.accent : null,
            onTap: _felt(onTap),
            padding: const EdgeInsets.symmetric(horizontal: 22),
            child: Center(widthFactor: expand ? null : 1, child: content),
          ),
        ),
      ),
    );
  }
}

/// A small selectable pill (filters, tags). The selected one is filled solid
/// with the main text colour, like the chosen tab of the Library; the rest are quiet.
class GlassChip extends StatelessWidget {
  const GlassChip({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
    this.icon,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final kuro = context.kuro;
    final fg = selected ? kuro.background : kuro.inkSecondary;
    final content = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (icon != null) ...[
          Icon(icon, size: 16, color: fg),
          const SizedBox(width: 6),
        ],
        Text(
          label,
          style: TextStyle(
            color: fg,
            fontWeight: selected ? FontWeight.w800 : FontWeight.w700,
            fontSize: 13.5,
          ),
        ),
      ],
    );
    // The chosen chip stays solid so the choice is unmistakable; the others
    // become glass when real liquid glass is on.
    final glass = !selected && LiquidGlassMode.of(context);
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      child: ExcludeSemantics(
        child: BouncingWidget(
          onTap: _felt(onTap),
          scaleFactor: 0.95,
          child: glass
              ? LiquidSurface(
                  borderRadius: 20,
                  thickness: 16,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 9,
                  ),
                  child: content,
                )
              : AnimatedContainer(
                  duration: const Duration(milliseconds: 200),
                  constraints: const BoxConstraints(minHeight: 36),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: selected
                        ? kuro.ink
                        : kuro.tint(kuro.isLight ? 0.06 : 0.09),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: content,
                ),
        ),
      ),
    );
  }
}

/// A round glass back button for screens that sit on top of art or have no app bar.
class GlassBackButton extends StatelessWidget {
  const GlassBackButton({
    super.key,
    this.icon = Icons.arrow_back_ios_new_rounded,
    this.onTap,
  });

  final IconData icon;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => GlassIconButton(
    icon: icon,
    label: 'Back',
    iconSize: 18,
    onTap: onTap ?? () => Navigator.of(context).maybePop(),
  );
}

/// The frosted frame of a bottom sheet with nothing in it: rounded top, blur,
/// translucent fill and a thin rim. For sheets that lay out their own content.
class GlassSheetShell extends StatelessWidget {
  const GlassSheetShell({
    super.key,
    required this.child,
    this.height,
    this.padding,
  });

  final Widget child;
  final double? height;
  final EdgeInsetsGeometry? padding;

  @override
  Widget build(BuildContext context) {
    final kuro = context.kuro;
    const radius = BorderRadius.vertical(top: Radius.circular(30));
    if (LiquidGlassMode.of(context)) {
      return _liquidSheetFrame(
        context,
        SizedBox(
          height: height,
          child: Padding(padding: padding ?? EdgeInsets.zero, child: child),
        ),
      );
    }
    return ClipRRect(
      borderRadius: radius,
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 26, sigmaY: 26),
        child: Container(
          height: height,
          padding: padding,
          decoration: BoxDecoration(
            color: kuro.sheetFill,
            borderRadius: radius,
            border: Border(
              top: BorderSide(
                color: kuro.tint(kuro.isLight ? 0.10 : 0.16),
                width: 0.8,
              ),
            ),
          ),
          child: child,
        ),
      ),
    );
  }
}

/// The body of a bottom sheet: frosted, with a handle and room for the system bar.
/// The only live blur on a screen that shows one.
class GlassSheet extends StatelessWidget {
  const GlassSheet({
    super.key,
    required this.child,
    this.title,
    this.padding = const EdgeInsets.fromLTRB(16, 10, 16, 8),
  });

  final Widget child;
  final String? title;
  final EdgeInsetsGeometry padding;

  /// The handle, the title and the content, with room for the system bar.
  Widget _body(KuroColors kuro) => SafeArea(
    top: false,
    child: Padding(
      padding: padding,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Center(
            child: Container(
              margin: const EdgeInsets.only(bottom: 12),
              width: 38,
              height: 4,
              decoration: BoxDecoration(
                color: kuro.tint(0.22),
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
          if (title != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 0, 4, 10),
              child: Text(
                title!,
                style: TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w900,
                  color: kuro.ink,
                  letterSpacing: -0.7,
                ),
              ),
            ),
          Flexible(child: child),
        ],
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final kuro = context.kuro;
    const radius = BorderRadius.vertical(top: Radius.circular(30));
    if (LiquidGlassMode.of(context)) {
      return _liquidSheetFrame(context, _body(kuro));
    }
    return ClipRRect(
      borderRadius: radius,
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 26, sigmaY: 26),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: kuro.sheetFill,
            borderRadius: radius,
            border: Border(
              top: BorderSide(
                color: kuro.tint(kuro.isLight ? 0.10 : 0.16),
                width: 0.8,
              ),
            ),
          ),
          child: _body(kuro),
        ),
      ),
    );
  }
}

/// Opens a glass bottom sheet. [builder] gives the content; the frame is [GlassSheet].
Future<T?> showGlassSheet<T>(
  BuildContext context, {
  required WidgetBuilder builder,
  String? title,
  bool scrollControlled = true,
  EdgeInsetsGeometry? padding,
}) {
  return showModalBottomSheet<T>(
    context: context,
    backgroundColor: Colors.transparent,
    elevation: 0,
    isScrollControlled: scrollControlled,
    useSafeArea: true,
    builder: (ctx) => GlassSheet(
      title: title,
      padding: padding ?? const EdgeInsets.fromLTRB(16, 10, 16, 8),
      child: builder(ctx),
    ),
  );
}
