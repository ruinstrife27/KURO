import '../../theme/kuro_colors.dart';
import 'package:flutter/material.dart';

import '../../services/onboarding_rules.dart';
import '../../theme/kuro_motion.dart';
import '../glass/glass_kit.dart';

/// The introduction's page: the theme's plain background, and nothing that
/// changes with what is picked.
class OnboardingBackdrop extends StatelessWidget {
  const OnboardingBackdrop({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final kuro = context.kuro;
    return ColoredBox(color: kuro.background, child: child);
  }
}

/// The one row every choice in the introduction uses: flat, with a hairline
/// under it and a round tick at its right that fills when picked. Colour comes
/// only from the theme, never from the thing being picked.
class ChoiceCard extends StatelessWidget {
  const ChoiceCard({
    super.key,
    required this.selected,
    required this.onTap,
    required this.label,
    required this.child,
    this.padding = const EdgeInsets.symmetric(vertical: 14),
    this.radius = 0,
  });

  final bool selected;
  final VoidCallback onTap;

  /// What a screen reader says.
  final String label;
  final Widget child;
  final EdgeInsetsGeometry padding;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final kuro = context.kuro;
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      child: ExcludeSemantics(
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(radius),
          child: DecoratedBox(
            decoration: BoxDecoration(
              border: Border(
                bottom: BorderSide(color: kuro.divider, width: 0.8),
              ),
            ),
            child: Padding(
              padding: padding,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Expanded(child: child),
                  const SizedBox(width: 10),
                  ChoiceMark(selected: selected),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A round tick: an empty ring until picked, then filled with a check.
class ChoiceMark extends StatelessWidget {
  const ChoiceMark({super.key, required this.selected});

  final bool selected;

  @override
  Widget build(BuildContext context) {
    final kuro = context.kuro;
    return AnimatedContainer(
      duration: KuroMotion.fast,
      width: 22,
      height: 22,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: selected ? kuro.ink : Colors.transparent,
        border: Border.all(
          color: selected ? kuro.ink : kuro.inkMuted.withOpacity(0.55),
          width: 1.4,
        ),
      ),
      child: AnimatedScale(
        scale: selected ? 1 : 0,
        duration: KuroMotion.fast,
        curve: Curves.easeOutBack,
        child: Icon(Icons.check_rounded, size: 14, color: kuro.background),
      ),
    );
  }
}

/// The steps as a row of dots along the top: done ones are small solid dots,
/// the current one is a longer bar, and the ones to come are faint dots.
class OnboardingProgress extends StatelessWidget {
  const OnboardingProgress({super.key, required this.step});

  final OnboardingStep step;

  /// The steps shown (the building step is the end, not a step).
  static final steps = [
    for (final s in OnboardingStep.values)
      if (s != OnboardingStep.building) s,
  ];

  @override
  Widget build(BuildContext context) {
    final kuro = context.kuro;
    final at = step == OnboardingStep.building ? steps.length : step.index;
    return Semantics(
      label: 'Step ${(at + 1).clamp(1, steps.length)} of ${steps.length}',
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          for (final s in steps) ...[
            AnimatedContainer(
              duration: KuroMotion.slow,
              curve: KuroMotion.standard,
              width: s.index == at ? 24 : 7,
              height: 7,
              decoration: BoxDecoration(
                color: s.index <= at ? kuro.ink : kuro.tint(0.18),
                borderRadius: BorderRadius.circular(4),
              ),
            ),
            if (s != steps.last) const SizedBox(width: 6),
          ],
        ],
      ),
    );
  }
}

/// The bottom of every step, in reach of the thumb: a big primary button across
/// the width (with Back beside it after the first step), and a quiet text button
/// under it for passing the step. While the step is not ready the button says
/// what is missing, and rests.
class OnboardingBottomBar extends StatelessWidget {
  const OnboardingBottomBar({
    super.key,
    required this.label,
    required this.onPrimary,
    this.onBack,
    this.quietLabel,
    this.onQuiet,
  });

  final String label;

  /// Null while the step is not ready.
  final VoidCallback? onPrimary;
  final VoidCallback? onBack;
  final String? quietLabel;
  final VoidCallback? onQuiet;

  @override
  Widget build(BuildContext context) {
    final kuro = context.kuro;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 6, 20, 8),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              if (onBack != null) ...[
                GlassIconButton(
                  icon: Icons.arrow_back_rounded,
                  label: 'Back',
                  size: 56,
                  onTap: onBack,
                ),
                const SizedBox(width: 12),
              ],
              Expanded(
                child: AnimatedSwitcher(
                  duration: KuroMotion.fast,
                  child: GlassButton(
                    key: ValueKey(label),
                    label: label,
                    primary: true,
                    expand: true,
                    height: 56,
                    onTap: onPrimary,
                  ),
                ),
              ),
            ],
          ),
          // Always the same height, so the page above does not jump between steps.
          SizedBox(
            height: 48,
            child: quietLabel == null
                ? null
                : Center(
                    child: FlatTextButton(
                      label: quietLabel!,
                      onTap: onQuiet,
                      color: kuro.inkSecondary,
                      fontSize: 15,
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}

/// A small numbered label, a big title and a line of help.
class OnboardingHeader extends StatelessWidget {
  const OnboardingHeader({
    super.key,
    required this.kicker,
    required this.title,
    required this.subtitle,
  });

  final String kicker;
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          kicker,
          style: TextStyle(
            color: context.kuro.inkMuted,
            fontSize: 12.5,
            fontWeight: FontWeight.w700,
            letterSpacing: 1.4,
          ),
        ),
        const SizedBox(height: 8),
        Text(
          title,
          style: TextStyle(
            color: context.kuro.ink,
            fontSize: 34,
            height: 1.04,
            fontWeight: FontWeight.w800,
            letterSpacing: -1.3,
          ),
        ),
        const SizedBox(height: 10),
        Text(
          subtitle,
          style: TextStyle(
            color: context.kuro.inkSecondary,
            fontSize: 16,
            height: 1.35,
          ),
        ),
      ],
    );
  }
}
