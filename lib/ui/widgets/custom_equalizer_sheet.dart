// Renders the five-band equalizer controls, pre-amp / anti-clipping headroom,
// and built-in + custom headphone preset selector.
// Delegates DSP state to PlayerProvider.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../providers/player_provider.dart';
import '../../theme/kuro_colors.dart';
import '../glass/glass_kit.dart';
import 'bouncing_widget.dart';
import 'liquid_glass_toast.dart';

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
  static const List<String> _builtInPresets = [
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

  Future<void> _promptSavePreset(
    BuildContext context,
    PlayerProvider player,
  ) async {
    final name = await showDialog<String>(
      context: context,
      builder: (_) => const _SavePresetDialog(),
    );
    if (name == null || name.trim().isEmpty) return;
    final saved = await player.saveCustomEqualizerPreset(name);
    if (!context.mounted) return;
    LiquidGlassToast.show(
      context,
      message: saved
          ? 'Saved profile "${name.trim()}"'
          : 'Choose a name different from built-in presets',
      icon: saved ? Icons.check_circle_outline_rounded : Icons.info_outline,
    );
  }

  Future<void> _deletePreset(
    BuildContext context,
    PlayerProvider player,
    String preset,
  ) async {
    await player.deleteCustomEqualizerPreset(preset);
    if (!context.mounted) return;
    LiquidGlassToast.show(
      context,
      message: 'Removed profile "$preset"',
      icon: Icons.delete_outline_rounded,
    );
  }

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
    final customNames = player.customEqualizerPresets.keys.toList();
    final presets = [..._builtInPresets, ...customNames];
    final preampDb = player.equalizerPreampDb;
    final netPreampDb = player.effectiveEqualizerPreampDb;
    final preventClipping = player.equalizerPreventClipping;

    return GlassSheetShell(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
      child: SafeArea(
        child: SingleChildScrollView(
          physics: const BouncingScrollPhysics(),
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
                              ? 'Shaping the sound · $activePreset'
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
                const SizedBox(height: 18),

                // Presets Horizontal Carousel + "+ Save" Profile Button
                SizedBox(
                  height: 38,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    physics: const BouncingScrollPhysics(),
                    itemCount: presets.length + 1,
                    separatorBuilder: (_, _) => const SizedBox(width: 8),
                    itemBuilder: (context, index) {
                      if (index == presets.length) {
                        return BouncingWidget(
                          onTap: () => unawaited(
                            _promptSavePreset(context, player),
                          ),
                          scaleFactor: 0.95,
                          child: Container(
                            key: const ValueKey('eq_save_preset_chip'),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 8,
                            ),
                            decoration: BoxDecoration(
                              color: cardBg,
                              borderRadius: BorderRadius.circular(19),
                              border: Border.all(
                                color: context.kuro.tint(0.18),
                                width: 0.8,
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.add_rounded,
                                  size: 16,
                                  color: textPrimary,
                                ),
                                const SizedBox(width: 4),
                                Text(
                                  'Save profile',
                                  style: TextStyle(
                                    color: textPrimary,
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        );
                      }

                      final preset = presets[index];
                      final isSelected = activePreset == preset;
                      final isCustom = customNames.contains(preset);

                      return BouncingWidget(
                        onTap: isEnabled
                            ? () {
                                player.setEqualizerPreset(preset);
                              }
                            : null,
                        onLongPress: isCustom
                            ? () => unawaited(
                                _deletePreset(context, player, preset),
                              )
                            : null,
                        scaleFactor: 0.95,
                        child: Container(
                          padding: EdgeInsets.only(
                            left: 16,
                            right: isCustom ? 10 : 16,
                            top: 8,
                            bottom: 8,
                          ),
                          decoration: BoxDecoration(
                            color: isSelected ? primary : cardBg,
                            borderRadius: BorderRadius.circular(19),
                          ),
                          child: Center(
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  preset,
                                  style: TextStyle(
                                    color: isSelected
                                        ? context.kuro.background
                                        : (isEnabled ? textPrimary : textMuted),
                                    fontSize: 12.5,
                                    fontWeight: isSelected
                                        ? FontWeight.w800
                                        : FontWeight.w600,
                                  ),
                                ),
                                if (isCustom) ...[
                                  const SizedBox(width: 6),
                                  GestureDetector(
                                    behavior: HitTestBehavior.opaque,
                                    onTap: () => unawaited(
                                      _deletePreset(context, player, preset),
                                    ),
                                    child: Icon(
                                      Icons.close_rounded,
                                      size: 14,
                                      color: isSelected
                                          ? context.kuro.background
                                          : textMuted,
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
                const SizedBox(height: 20),

                // 5-Band Vertical Equalizer Sliders
                Container(
                  padding: const EdgeInsets.symmetric(
                    vertical: 18,
                    horizontal: 8,
                  ),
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
                        final label = index < _bandLabels.length
                            ? _bandLabels[index]
                            : '';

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
                                    thumbShape: const RoundSliderThumbShape(
                                      enabledThumbRadius: 6,
                                    ),
                                  ),
                                  child: Slider(
                                    min: -10.0,
                                    max: 10.0,
                                    value: gain.clamp(-10.0, 10.0),
                                    onChanged: isEnabled
                                        ? (newGain) {
                                            player.setEqualizerBandGain(
                                              index,
                                              newGain,
                                            );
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
                const SizedBox(height: 14),

                // Pre-amp & Anti-Clipping Headroom Card
                Container(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 10),
                  decoration: BoxDecoration(
                    color: cardBg,
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Opacity(
                    opacity: isEnabled ? 1.0 : 0.45,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              'Pre-amp gain',
                              style: TextStyle(
                                color: textPrimary,
                                fontSize: 13.5,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            Text(
                              '${preampDb >= 0 ? "+" : ""}${preampDb.toStringAsFixed(1)} dB'
                              '${(isEnabled && preventClipping && (netPreampDb - preampDb).abs() >= 0.1) ? " (net ${netPreampDb >= 0 ? "+" : ""}${netPreampDb.toStringAsFixed(1)} dB)" : ""}',
                              style: TextStyle(
                                color: preampDb != 0.0 ? primary : textMuted,
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                        SliderTheme(
                          data: SliderTheme.of(context).copyWith(
                            trackHeight: 4,
                            activeTrackColor: primary,
                            inactiveTrackColor: context.kuro.tint(0.12),
                            thumbColor: primary,
                            overlayColor: primary.withOpacity(0.2),
                            thumbShape: const RoundSliderThumbShape(
                              enabledThumbRadius: 6,
                            ),
                          ),
                          child: Slider(
                            key: const ValueKey('eq_preamp_slider'),
                            min: -6.0,
                            max: 6.0,
                            divisions: 24,
                            value: preampDb.clamp(-6.0, 6.0),
                            onChanged: isEnabled
                                ? player.setEqualizerPreampDb
                                : null,
                          ),
                        ),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'Prevent clipping',
                                    style: TextStyle(
                                      color: textPrimary,
                                      fontSize: 13.5,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  Text(
                                    'Auto-cut headroom when bands boost above 0 dB',
                                    style: TextStyle(
                                      color: textMuted,
                                      fontSize: 11.5,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            Switch(
                              key: const ValueKey('eq_prevent_clipping_switch'),
                              value: preventClipping,
                              onChanged: isEnabled
                                  ? player.setEqualizerPreventClipping
                                  : null,
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
        ),
      ),
    );
  }
}

class _SavePresetDialog extends StatefulWidget {
  const _SavePresetDialog();

  @override
  State<_SavePresetDialog> createState() => _SavePresetDialogState();
}

class _SavePresetDialogState extends State<_SavePresetDialog> {
  final TextEditingController _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final kuro = context.kuro;
    return AlertDialog(
      backgroundColor: kuro.card,
      title: Text(
        'Save EQ profile',
        style: TextStyle(color: kuro.ink, fontWeight: FontWeight.w800),
      ),
      content: TextField(
        controller: _controller,
        autofocus: true,
        textCapitalization: TextCapitalization.words,
        style: TextStyle(color: kuro.ink),
        decoration: InputDecoration(
          hintText: 'e.g. IEMs, Studio Headphones, Car',
          hintStyle: TextStyle(color: kuro.inkMuted),
        ),
        onSubmitted: (val) => Navigator.of(context).pop(val),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(_controller.text),
          child: const Text('Save'),
        ),
      ],
    );
  }
}
