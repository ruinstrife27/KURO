import 'package:flutter/material.dart';

import '../../services/download_stats.dart';
import '../glass/glass_kit.dart';
import '../settings/settings_widgets.dart';

/// The download numbers on the Debug screen: how many songs at once, how the
/// last run went, how long a song takes and why songs failed. Enough to tell,
/// on a real phone, whether a change made downloads faster.
class DownloadStatsCard extends StatelessWidget {
  const DownloadStatsCard({super.key, required this.stats});

  final DownloadStats stats;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: stats,
      builder: (context, _) {
        final run = stats.shownRun;
        final avgTime = stats.averageTime;
        final avgSpeed = stats.averageSpeed;
        return SettingsCard(
          children: [
            SettingsRow(
              title: 'Songs at once',
              icon: Icons.layers_outlined,
              value: stats.limit == 0 ? 'Not started' : '${stats.limit}',
              chevron: false,
            ),
            SettingsRow(
              title: stats.currentRun != null ? 'This run' : 'Last run',
              icon: Icons.timer_outlined,
              detail: run == null
                  ? 'Nothing downloaded yet'
                  : stats.runText(run),
              chevron: false,
            ),
            SettingsRow(
              title: 'Average song',
              icon: Icons.speed_rounded,
              value: avgTime == null
                  ? '-'
                  : '${DownloadStats.durationText(avgTime)}'
                        '${avgSpeed == null ? '' : ' · ${DownloadStats.speedText(avgSpeed)}'}',
              chevron: false,
            ),
            SettingsRow(
              title: 'Not fetched again',
              icon: Icons.recycling_rounded,
              detail:
                  '${stats.reusedCount} already on the phone, '
                  '${stats.resumedCount} carried on from a cut-off try',
              chevron: false,
            ),
            SettingsRow(
              title: 'Failures',
              icon: Icons.error_outline_rounded,
              detail: stats.failuresText,
              chevron: false,
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
              child: GlassButton(
                label: 'Clear download numbers',
                icon: Icons.restart_alt_rounded,
                expand: true,
                onTap: stats.clear,
              ),
            ),
          ],
        );
      },
    );
  }
}
