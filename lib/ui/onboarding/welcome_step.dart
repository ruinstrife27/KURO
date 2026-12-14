import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../theme/kuro_colors.dart';
import '../brand/kuro_logo.dart';

/// The first step: a small "Welcome to" above the KURO logo, and nothing else.
/// Everything the app asks comes on the steps after it.
class WelcomeStep extends StatelessWidget {
  const WelcomeStep({super.key});

  @override
  Widget build(BuildContext context) {
    final kuro = context.kuro;
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'Welcome to',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: kuro.inkSecondary,
                fontSize: 17,
                height: 1.2,
                fontWeight: FontWeight.w600,
                letterSpacing: 0.4,
              ),
            ),
            const SizedBox(height: 14),
            KuroLogo(height: 64, dotColor: kuro.accent),
          ],
        ),
      ),
    );
  }
}

/// A row of bars shaped like a waveform that rise into place once, one after
/// another from the middle outwards, then rest. It never loops.
class SignalBars extends StatelessWidget {
  const SignalBars({super.key, this.height = 96, this.count = 29});

  final double height;
  final int count;

  /// The bar's height as a fraction (0.12 to 1): a few sine waves added, with
  /// the middle the tallest. Always the same for the same position.
  static double shape(int i, int count) {
    final x = i / (count - 1);
    final envelope = math.sin(math.pi * x).clamp(0.0, 1.0);
    final wave = 0.55 + 0.25 * math.sin(i * 1.7) + 0.2 * math.sin(i * 0.6 + 1);
    return (0.12 + 0.88 * envelope * wave.clamp(0.2, 1.0)).clamp(0.12, 1.0);
  }

  @override
  Widget build(BuildContext context) {
    final kuro = context.kuro;
    final reduce = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    return Semantics(
      excludeSemantics: true,
      child: TweenAnimationBuilder<double>(
        tween: Tween(begin: reduce ? 1 : 0, end: 1),
        duration: reduce ? Duration.zero : const Duration(milliseconds: 1500),
        curve: Curves.linear,
        builder: (context, t, _) {
          return SizedBox(
            height: height,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                for (var i = 0; i < count; i++)
                  () {
                    // Bars start from the middle one outwards.
                    final distance =
                        (i - (count - 1) / 2).abs() / ((count - 1) / 2);
                    final local = Curves.easeOutCubic.transform(
                      ((t * 1.6 - distance * 0.6)).clamp(0.0, 1.0),
                    );
                    final strength = 1 - distance * 0.55;
                    return Container(
                      width: 4.5,
                      height: math.max(4, height * shape(i, count) * local),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(3),
                        color: kuro.accent.withOpacity(
                          (0.25 + 0.75 * strength) * (0.4 + 0.6 * local),
                        ),
                      ),
                    );
                  }(),
              ],
            ),
          );
        },
      ),
    );
  }
}
