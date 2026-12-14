import '../widgets/kuro_loader.dart';
import '../../theme/kuro_colors.dart';
import 'package:flutter/material.dart';

/// The last step: the glass loader, large, while the first home is fetched
/// from the listener's picks. [phase] says what is happening now.
class BuildingStep extends StatelessWidget {
  const BuildingStep({super.key, required this.phase});

  final String phase;

  @override
  Widget build(BuildContext context) {
    return CustomScrollView(
      slivers: [
        SliverFillRemaining(
          hasScrollBody: false,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 32),
            child: _content(context),
          ),
        ),
      ],
    );
  }

  Widget _content(BuildContext context) {
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        const KuroLoader(size: 84),
        const SizedBox(height: 34),
        Text(
          'Building your home',
          textAlign: TextAlign.center,
          style: TextStyle(
            color: context.kuro.ink,
            fontSize: 28,
            fontWeight: FontWeight.w900,
            letterSpacing: -0.9,
          ),
        ),
        const SizedBox(height: 12),
        AnimatedSwitcher(
          duration: const Duration(milliseconds: 300),
          transitionBuilder: (child, animation) => FadeTransition(
            opacity: animation,
            child: SlideTransition(
              position: Tween(
                begin: const Offset(0, 0.4),
                end: Offset.zero,
              ).animate(animation),
              child: child,
            ),
          ),
          child: Text(
            phase,
            key: ValueKey(phase),
            textAlign: TextAlign.center,
            style: TextStyle(
              color: context.kuro.inkSecondary,
              fontSize: 14.5,
              height: 1.4,
            ),
          ),
        ),
      ],
    );
  }
}
