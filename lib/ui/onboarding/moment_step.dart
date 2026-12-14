import '../../theme/kuro_colors.dart';
import 'package:flutter/material.dart';

import '../../services/onboarding_rules.dart';
import 'onboarding_chrome.dart';

/// Fourth step: the moments the listener plays music in. Each one stands for a
/// mood, which then leads their Moods & Moments. Optional.
class MomentStep extends StatelessWidget {
  const MomentStep({super.key, required this.selected, required this.onToggle});

  final Set<String> selected;
  final void Function(ListeningMoment moment) onToggle;

  @override
  Widget build(BuildContext context) {
    return ListView(
      physics: const BouncingScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
      children: [
        const OnboardingHeader(
          kicker: '04 · MOMENTS',
          title: 'When does\nit play?',
          subtitle: 'Choose any that fit. Your moods will start from these.',
        ),
        const SizedBox(height: 14),
        for (final moment in OnboardingRules.moments)
          MomentCard(
            moment: moment,
            selected: selected.contains(moment.id),
            onTap: () => onToggle(moment),
          ),
      ],
    );
  }
}

class MomentCard extends StatelessWidget {
  const MomentCard({
    super.key,
    required this.moment,
    required this.selected,
    required this.onTap,
  });

  final ListeningMoment moment;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final kuro = context.kuro;
    return ChoiceCard(
      selected: selected,
      onTap: onTap,
      label: moment.label,
      padding: const EdgeInsets.symmetric(vertical: 14),
      child: Row(
        children: [
          SizedBox(
            width: 44,
            child: Icon(
              moment.icon,
              size: 26,
              color: selected ? kuro.ink : kuro.inkSecondary,
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  moment.label,
                  style: TextStyle(
                    color: kuro.ink,
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.2,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  moment.blurb,
                  style: TextStyle(
                    color: kuro.inkSecondary,
                    fontSize: 14,
                    height: 1.25,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
