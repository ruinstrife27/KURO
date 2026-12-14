import 'dart:async';

import 'package:flutter/material.dart';

import '../../models/app_update.dart';
import '../../services/apk_updater.dart';
import '../../services/update_watch.dart';
import '../../theme/kuro_colors.dart';
import '../screens/settings_screen.dart' show kuroVersion;
import '../settings/update_sheet.dart';
import 'home_palette.dart';

/// Shown near the top of Home whenever a newer KURO release is available (for
/// example, after the listener tapped "Later" on the startup update modal).
/// Tapping it opens the Update Sheet directly from Home.
class UpdateAvailableBanner extends StatelessWidget {
  const UpdateAvailableBanner({
    super.key,
    this.watch,
    this.currentVersion = kuroVersion,
    this.updater,
  });

  final UpdateWatch? watch;
  final String currentVersion;
  final ApkUpdater? updater;

  UpdateWatch get _watch => watch ?? UpdateWatch.shared;

  @override
  Widget build(BuildContext context) {
    final palette = HomePalette.of(context);
    final kuro = context.kuro;

    return ValueListenableBuilder<AppUpdate?>(
      valueListenable: _watch.available,
      builder: (context, pendingUpdate, _) {
        return AnimatedSize(
          duration: const Duration(milliseconds: 250),
          curve: Curves.easeOutCubic,
          alignment: Alignment.topCenter,
          child: pendingUpdate == null
              ? const SizedBox(width: double.infinity)
              : Padding(
                  padding: const EdgeInsets.fromLTRB(22, 0, 22, 18),
                  child: Material(
                    color: Colors.transparent,
                    child: InkWell(
                      borderRadius: BorderRadius.circular(18),
                      onTap: () => unawaited(
                        showUpdateSheet(
                          context,
                          update: pendingUpdate,
                          current: currentVersion,
                          watch: _watch,
                          updater: updater,
                        ),
                      ),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 13,
                        ),
                        decoration: BoxDecoration(
                          color: kuro.tint(kuro.isLight ? 0.06 : 0.09),
                          borderRadius: BorderRadius.circular(18),
                          border: Border.all(
                            color: kuro.tint(kuro.isLight ? 0.12 : 0.16),
                            width: 0.8,
                          ),
                        ),
                        child: Row(
                          children: [
                            Icon(
                              Icons.system_update_alt_rounded,
                              size: 24,
                              color: palette.textPrimary,
                            ),
                            const SizedBox(width: 13),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'Update available · v${pendingUpdate.version}',
                                    style: TextStyle(
                                      color: palette.textPrimary,
                                      fontWeight: FontWeight.w700,
                                      fontSize: 15,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    "Tap to see what's new and install",
                                    style: TextStyle(
                                      color: palette.textMuted,
                                      fontSize: 13.5,
                                      height: 1.3,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 10),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 6,
                              ),
                              decoration: BoxDecoration(
                                color: kuro.accent,
                                borderRadius: BorderRadius.circular(999),
                              ),
                              child: Text(
                                'Update',
                                style: TextStyle(
                                  color: kuro.onAccent,
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
        );
      },
    );
  }
}
