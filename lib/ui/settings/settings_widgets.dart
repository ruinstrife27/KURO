import 'package:flutter/material.dart';

import '../../theme/kuro_colors.dart';
import '../../utils/haptics.dart';
import '../glass/glass_kit.dart';
import '../glass/liquid_mode.dart';
import '../glass/liquid_surface.dart';
import '../widgets/bouncing_widget.dart';

/// The page frame of every settings page: a back arrow, a big title, then the
/// content as a scrolling list.
class SettingsFrame extends StatelessWidget {
  const SettingsFrame({
    super.key,
    required this.title,
    this.onBack,
    required this.children,
  });

  final String title;

  /// Called by the back arrow in the header. Null leaves the header without one
  /// (the root Settings page: the dock or the system back gesture leaves it).
  final VoidCallback? onBack;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      body: CustomScrollView(
        physics: const AlwaysScrollableScrollPhysics(
          parent: BouncingScrollPhysics(),
        ),
        slivers: [
          SliverAppBar(
            backgroundColor: Colors.transparent,
            elevation: 0,
            pinned: true,
            automaticallyImplyLeading: false,
            leading: onBack == null
                ? null
                : Padding(
                    padding: const EdgeInsets.only(left: 14),
                    child: Center(child: GlassBackButton(onTap: onBack)),
                  ),
            title: Text(
              title,
              style: TextStyle(
                fontSize: 34,
                fontWeight: FontWeight.w800,
                letterSpacing: -1.3,
                color: context.kuro.ink,
              ),
            ),
            toolbarHeight: 72,
            centerTitle: false,
          ),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 80),
            sliver: SliverList(delegate: SliverChildListDelegate(children)),
          ),
        ],
      ),
    );
  }
}

/// A small caption over a card.
class SettingsCaption extends StatelessWidget {
  const SettingsCaption(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 22, 16, 8),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w700,
          letterSpacing: 0.6,
          color: context.kuro.inkMuted,
        ),
      ),
    );
  }
}

/// A line of small text under a card, saying more about it.
class SettingsFooter extends StatelessWidget {
  const SettingsFooter(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 13,
          height: 1.35,
          color: context.kuro.inkMuted,
        ),
      ),
    );
  }
}

/// An inset card: rows with a hairline between them, on a soft flat fill.
class SettingsCard extends StatelessWidget {
  const SettingsCard({super.key, required this.children, this.padding});

  final List<Widget> children;
  final EdgeInsetsGeometry? padding;

  @override
  Widget build(BuildContext context) {
    final kuro = context.kuro;
    final rows = Padding(
      padding: padding ?? EdgeInsets.zero,
      child: Column(
        children: [
          for (var i = 0; i < children.length; i++) ...[
            if (i > 0 && padding == null)
              Divider(
                height: 0.8,
                thickness: 0.8,
                indent: 58,
                endIndent: 0,
                color: kuro.divider,
              ),
            children[i],
          ],
        ],
      ),
    );
    // With real liquid glass on, the card is a glass panel; the rows inside
    // stay plain, so a long list scrolls as lightly as before.
    if (LiquidGlassMode.of(context)) {
      return Padding(
        padding: const EdgeInsets.only(top: 8),
        child: LiquidSurface(
          borderRadius: 18,
          thickness: 14,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(18),
            child: rows,
          ),
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: kuro.card,
          borderRadius: BorderRadius.circular(18),
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(18),
          child: rows,
        ),
      ),
    );
  }
}

/// One row: a bare icon, the title (with a line of detail under it), and
/// whatever sits at the right. A row with [onTap] shows a chevron unless it has
/// a [trailing] of its own.
class SettingsRow extends StatelessWidget {
  const SettingsRow({
    super.key,
    required this.title,
    this.icon,
    this.detail,
    this.value,
    this.trailing,
    this.onTap,
    this.chevron,
    this.semanticsToggled,
    this.leading,
  });

  final String title;
  final IconData? icon;

  /// A widget at the left in place of [icon] (a picture, for instance).
  final Widget? leading;
  final String? detail;

  /// A short value shown at the right, quiet.
  final String? value;
  final Widget? trailing;
  final VoidCallback? onTap;
  final bool? chevron;
  final bool? semanticsToggled;

  @override
  Widget build(BuildContext context) {
    final kuro = context.kuro;
    final showChevron = chevron ?? (onTap != null && trailing == null);
    final row = ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 56),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        child: Row(
          children: [
            if (leading != null) ...[
              leading!,
              const SizedBox(width: 14),
            ] else if (icon != null) ...[
              SizedBox(
                width: 28,
                child: Icon(icon, size: 24, color: kuro.inkSecondary),
              ),
              const SizedBox(width: 14),
            ],
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      color: kuro.ink,
                      fontWeight: FontWeight.w600,
                      fontSize: 17,
                    ),
                  ),
                  if (detail != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Text(
                        detail!,
                        style: TextStyle(
                          color: kuro.inkMuted,
                          fontSize: 14,
                          height: 1.25,
                        ),
                      ),
                    ),
                ],
              ),
            ),
            if (value != null)
              Padding(
                padding: const EdgeInsets.only(left: 12),
                // A long value (a font name, a device name) shortens instead of
                // pushing the title out of the row.
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 150),
                  child: Text(
                    value!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.end,
                    style: TextStyle(color: kuro.inkMuted, fontSize: 16),
                  ),
                ),
              ),
            if (trailing != null)
              Padding(
                padding: const EdgeInsets.only(left: 12),
                child: trailing,
              ),
            if (showChevron)
              Padding(
                padding: const EdgeInsets.only(left: 4),
                child: Icon(
                  Icons.chevron_right_rounded,
                  size: 22,
                  color: kuro.inkMuted,
                ),
              ),
          ],
        ),
      ),
    );
    if (onTap == null) return row;
    return Semantics(
      button: semanticsToggled == null,
      toggled: semanticsToggled,
      label: title,
      child: ExcludeSemantics(
        child: InkWell(
          onTap: () {
            KuroHaptics.tick();
            onTap!();
          },
          child: row,
        ),
      ),
    );
  }
}

/// A row with a switch at its right.
class SettingsSwitchRow extends StatelessWidget {
  const SettingsSwitchRow({
    super.key,
    required this.title,
    required this.value,
    required this.onChanged,
    this.icon,
    this.detail,
  });

  final String title;
  final bool value;
  final ValueChanged<bool> onChanged;
  final IconData? icon;
  final String? detail;

  @override
  Widget build(BuildContext context) {
    return SettingsRow(
      title: title,
      icon: icon,
      detail: detail,
      semanticsToggled: value,
      trailing: KuroSwitch(value: value),
      onTap: () => onChanged(!value),
    );
  }
}

/// A switch in the usual phone shape: a long pill with a round knob that slides.
/// On, the pill takes the accent; off, it is a quiet tint.
class KuroSwitch extends StatelessWidget {
  const KuroSwitch({super.key, required this.value});

  final bool value;

  static const double width = 51;
  static const double height = 31;
  static const double knob = 27;

  @override
  Widget build(BuildContext context) {
    final kuro = context.kuro;
    if (LiquidGlassMode.of(context)) {
      // A glass track (accent-tinted when on) with the same round knob.
      return SizedBox(
        width: width,
        height: height,
        child: LiquidSurface(
          borderRadius: height / 2,
          thickness: 10,
          tint: value ? kuro.accent.withOpacity(0.9) : null,
          child: AnimatedAlign(
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeOutCubic,
            alignment: value ? Alignment.centerRight : Alignment.centerLeft,
            child: Padding(
              padding: const EdgeInsets.all(2),
              child: Container(
                width: knob,
                height: knob,
                decoration: BoxDecoration(
                  color: value ? kuro.onAccent : kuro.ink,
                  shape: BoxShape.circle,
                ),
              ),
            ),
          ),
        ),
      );
    }
    return AnimatedContainer(
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
      width: width,
      height: height,
      padding: const EdgeInsets.all(2),
      alignment: value ? Alignment.centerRight : Alignment.centerLeft,
      decoration: BoxDecoration(
        color: value ? kuro.accent : kuro.tint(0.22),
        borderRadius: BorderRadius.circular(height / 2),
      ),
      child: Container(
        width: knob,
        height: knob,
        decoration: BoxDecoration(
          color: value ? kuro.onAccent : kuro.ink,
          shape: BoxShape.circle,
        ),
      ),
    );
  }
}

/// A choice between a few words, as a pill: the chosen word sits on a lit thumb
/// that slides to it.
class PillChoice<T> extends StatelessWidget {
  const PillChoice({
    super.key,
    required this.options,
    required this.selected,
    required this.onChanged,
  });

  /// Each choice and the word for it.
  final List<(T, String)> options;
  final T selected;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) {
    final kuro = context.kuro;
    final index = options.indexWhere((o) => o.$1 == selected);
    final at = index < 0 ? 0 : index;
    final slot = options.length <= 1 ? 0.0 : at * 2 / (options.length - 1) - 1;
    return Container(
      height: 40,
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: kuro.tint(0.10),
        borderRadius: BorderRadius.circular(20),
      ),
      child: PillTrack(
        child: Stack(
          children: [
            AnimatedAlign(
              duration: const Duration(milliseconds: 260),
              curve: Curves.easeOutCubic,
              alignment: Alignment(slot, 0),
              child: FractionallySizedBox(
                widthFactor: 1 / options.length,
                heightFactor: 1,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: kuro.ink,
                    borderRadius: BorderRadius.circular(17),
                  ),
                ),
              ),
            ),
            Row(
              children: [
                for (final option in options)
                  Expanded(
                    child: Semantics(
                      button: true,
                      selected: option.$1 == selected,
                      label: option.$2,
                      child: ExcludeSemantics(
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: () {
                            if (option.$1 == selected) return;
                            KuroHaptics.tick();
                            onChanged(option.$1);
                          },
                          child: Center(
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 2,
                              ),
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                child: AnimatedDefaultTextStyle(
                                  duration: const Duration(milliseconds: 200),
                                  style: DefaultTextStyle.of(context).style
                                      .merge(
                                        TextStyle(
                                          fontSize: 15,
                                          fontWeight: option.$1 == selected
                                              ? FontWeight.w800
                                              : FontWeight.w600,
                                          color: option.$1 == selected
                                              ? kuro.background
                                              : kuro.inkSecondary,
                                        ),
                                      ),
                                  child: Text(
                                    option.$2,
                                    maxLines: 1,
                                    softWrap: false,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Marks the sliding thumb and the words on it, which paint their own backdrop
/// (the words on the lit thumb are the page colour on the ink colour).
class PillTrack extends StatelessWidget {
  const PillTrack({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => child;
}

/// A row with a title and a pill of choices under it.
class SettingsChoiceRow<T> extends StatelessWidget {
  const SettingsChoiceRow({
    super.key,
    required this.title,
    required this.options,
    required this.selected,
    required this.onChanged,
    this.icon,
  });

  final String title;
  final IconData? icon;
  final List<(T, String)> options;
  final T selected;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) {
    final kuro = context.kuro;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              if (icon != null) ...[
                SizedBox(
                  width: 28,
                  child: Icon(icon, size: 24, color: kuro.inkSecondary),
                ),
                const SizedBox(width: 14),
              ],
              Expanded(
                child: Text(
                  title,
                  style: TextStyle(
                    color: kuro.ink,
                    fontWeight: FontWeight.w600,
                    fontSize: 17,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          PillChoice<T>(
            options: options,
            selected: selected,
            onChanged: onChanged,
          ),
        ],
      ),
    );
  }
}

/// A page of one-of-many choices: each a row, the chosen one ticked.
class SettingsChoicePage<T> extends StatelessWidget {
  const SettingsChoicePage({
    super.key,
    required this.title,
    required this.options,
    required this.selected,
    required this.onChosen,
    this.footer,
  });

  final String title;
  final List<(T, String)> options;
  final T Function() selected;
  final ValueChanged<T> onChosen;
  final String? footer;

  @override
  Widget build(BuildContext context) {
    final kuro = context.kuro;
    return StatefulBuilder(
      builder: (context, setState) {
        final current = selected();
        return SettingsFrame(
          title: title,
          onBack: () => Navigator.of(context).maybePop(),
          children: [
            SettingsCard(
              children: [
                for (final option in options)
                  SettingsRow(
                    title: option.$2,
                    semanticsToggled: option.$1 == current,
                    trailing: option.$1 == current
                        ? Icon(Icons.check_rounded, size: 22, color: kuro.ink)
                        : const SizedBox(width: 22),
                    onTap: () {
                      onChosen(option.$1);
                      setState(() {});
                    },
                  ),
              ],
            ),
            if (footer != null) SettingsFooter(footer!),
          ],
        );
      },
    );
  }
}

/// Makes a settings row bouncy when pressed (used for the big preview cards).
class SettingsPress extends StatelessWidget {
  const SettingsPress({super.key, required this.onTap, required this.child});

  final VoidCallback onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) =>
      BouncingWidget(onTap: onTap, scaleFactor: 0.96, child: child);
}
