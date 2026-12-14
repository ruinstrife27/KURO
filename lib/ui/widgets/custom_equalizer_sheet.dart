// Renders the five-band equalizer controls and preset selector.
// It delegates DSP state to PlayerProvider and must not own audio processing or persistence logic.
import '../glass/glass_kit.dart';
import '../../theme/kuro_colors.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../providers/player_provider.dart';
import 'bouncing_widget.dart';

class CustomEqualizerSheet extends StatefulWidget {
  const CustomEqualizerSheet({super.key});

  static void show(BuildContext context) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => const CustomEqualizerSheet(),
    );
  }

  @override
  State<CustomEqualizerSheet> createState() => _CustomEqualizerSheetState();
}

class _CustomEqualizerSheetState extends State<CustomEqualizerSheet> {
  static const List<String> _presets = [
    'Flat',
    'Bass Boost',
    'Vocal Accent',
    'Electronic',
    'Rock',
    'Acoustic',
  ];

  static const List<String> _bandLabels = [
    '60Hz',
    '230Hz',
    '910Hz',
    '3.6kHz',
    '14kHz',
  ];

  @override
  Widget build(BuildContext context) {
    final player = context.watch<PlayerProvider>();
    final theme = Theme.of(context);
    final primary = theme.colorScheme.primary;

    final textPrimary = context.kuro.ink;
    final textMuted = context.kuro.inkMuted;
    final cardBg = context.kuro.tint(0.07);

    final bands = player.equalizerBands;
    final supported = player.equalizerSupported;
    final isEnabled = player.isEqualizerEnabled && supported;
    final activePreset = player.equalizerPreset;

    return GlassSheetShell(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 32),
      child: SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Drag Handle
            Center(
              child: Container(
                width: 38,
                height: 4,
                decoration: BoxDecoration(
                  color: context.kuro.tint(0.22),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 16),

            // Header Title & Toggle
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Equalizer',
                      style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w900,
                        letterSpacing: -0.4,
                        color: textPrimary,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      !supported
                          ? 'Not available on this device'
                          : isEnabled
                          ? 'Shaping the sound'
                          : 'Off',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: isEnabled ? primary : textMuted,
                      ),
                    ),
                  ],
                ),
                Switch(
                  value: isEnabled,
                  onChanged: supported
                      ? (val) {
                          player.setEqualizerEnabled(val);
                        }
                      : null,
                ),
              ],
            ),
            const SizedBox(height: 20),

            // Presets Horizontal Carousel
            SizedBox(
              height: 38,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                physics: const BouncingScrollPhysics(),
                itemCount: _presets.length,
                separatorBuilder: (_, _) => const SizedBox(width: 8),
                itemBuilder: (context, index) {
                  final preset = _presets[index];
                  final isSelected = activePreset == preset;

                  return BouncingWidget(
                    onTap: isEnabled
                        ? () {
                            player.setEqualizerPreset(preset);
                          }
                        : null,
                    scaleFactor: 0.95,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                      decoration: BoxDecoration(
                        color: isSelected ? primary : cardBg,
                        borderRadius: BorderRadius.circular(19),
                      ),
                      child: Center(
                        child: Text(
                          preset,
                          style: TextStyle(
                            color: isSelected
                                ? (context.kuro.background)
                                : (isEnabled ? textPrimary : textMuted),
                            fontSize: 12.5,
                            fontWeight: isSelected ? FontWeight.w800 : FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
            const SizedBox(height: 24),

            // 5-Band Vertical Equalizer Sliders
            Container(
              padding: const EdgeInsets.symmetric(vertical: 20, horizontal: 8),
              decoration: BoxDecoration(
                color: cardBg,
                borderRadius: BorderRadius.circular(24),
              ),
              child: Opacity(
                opacity: isEnabled ? 1.0 : 0.40,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: List.generate(5, (index) {
                    final gain = index < bands.length ? bands[index] : 0.0;
                    final label = index < _bandLabels.length ? _bandLabels[index] : '';

                    return Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        // dB Readout
                        Text(
                          '${gain >= 0 ? "+" : ""}${gain.toStringAsFixed(1)}dB',
                          style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.w700,
                            color: gain != 0.0 ? primary : textMuted,
                          ),
                        ),
                        const SizedBox(height: 12),

                        // Vertical Slider (-10 dB to +10 dB)
                        SizedBox(
                          height: 140,
                          child: RotatedBox(
                            quarterTurns: -1,
                            child: SliderTheme(
                              data: SliderTheme.of(context).copyWith(
                                trackHeight: 4,
                                activeTrackColor: primary,
                                inactiveTrackColor: context.kuro.tint(0.12),
                                thumbColor: primary,
                                overlayColor: primary.withOpacity(0.2),
                                thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
                              ),
                              child: Slider(
                                min: -10.0,
                                max: 10.0,
                                value: gain.clamp(-10.0, 10.0),
                                onChanged: isEnabled
                                    ? (newGain) {
                                        player.setEqualizerBandGain(index, newGain);
                                      }
                                    : null,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 12),

                        // Frequency Label
                        Text(
                          label,
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: textPrimary,
                          ),
                        ),
                      ],
                    );
                  }),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
