import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../providers/connectivity_provider.dart';
import '../../providers/library_provider.dart';
import '../../services/connection_speed.dart';
import '../../theme/kuro_colors.dart';
import 'home_palette.dart';
import 'offline_sections.dart';

/// Shown on the home screen while the device is offline: a small notice.
/// Tapping it checks the connection again.
class OfflineBanner extends StatelessWidget {
  const OfflineBanner({super.key});

  @override
  Widget build(BuildContext context) {
    final offline = context.select<ConnectivityProvider, bool>(
      (c) => c.isOffline,
    );
    final palette = HomePalette.of(context);
    final hasDownloads = context.select<LibraryProvider, bool>(
      (l) => l.downloadedSongs.isNotEmpty,
    );

    return AnimatedSize(
      duration: const Duration(milliseconds: 250),
      curve: Curves.easeOutCubic,
      alignment: Alignment.topCenter,
      child: !offline
          ? const SizedBox(width: double.infinity)
          : Padding(
              padding: const EdgeInsets.fromLTRB(22, 0, 22, 24),
              // Flat: a bare icon and two lines, with a hairline under it.
              child: Material(
                color: Colors.transparent,
                child: InkWell(
                  onTap: () => context.read<ConnectivityProvider>().check(),
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      border: Border(
                        bottom: BorderSide(
                          color: context.kuro.divider,
                          width: 0.8,
                        ),
                      ),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      child: Row(
                        children: [
                          Icon(
                            Icons.cloud_off_rounded,
                            size: 26,
                            color: palette.textPrimary,
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  "You're offline",
                                  style: TextStyle(
                                    color: palette.textPrimary,
                                    fontWeight: FontWeight.w700,
                                    fontSize: 16,
                                  ),
                                ),
                                Text(
                                  hasDownloads
                                      ? 'Showing the music saved on this device. Tap to retry.'
                                      : 'Connect to find new music. Tap to retry.',
                                  style: TextStyle(
                                    color: palette.textMuted,
                                    fontSize: 14,
                                    height: 1.3,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
    );
  }
}

/// Shown on the home screen while the connection is online but slow or weak:
/// a short notice that streaming still works. It is not shown for a good
/// connection or while offline (the offline notice covers that). Tapping it
/// looks at the connection again.
class SlowConnectionBanner extends StatelessWidget {
  const SlowConnectionBanner({super.key});

  @override
  Widget build(BuildContext context) {
    final speed = context.select<ConnectivityProvider, ConnectionSpeed>(
      (c) => c.speed,
    );
    final palette = HomePalette.of(context);
    final hasDownloads = context.select<LibraryProvider, bool>(
      (l) => l.downloadedSongs.isNotEmpty,
    );
    final weak = speed == ConnectionSpeed.weak;
    final detail = weak
        ? (hasDownloads
              ? 'Streaming may stall. Your downloads play without it. Tap to retry.'
              : 'Streaming may stall. Tap to retry.')
        : 'Songs may take a moment to start. Tap to retry.';

    return AnimatedSize(
      duration: const Duration(milliseconds: 250),
      curve: Curves.easeOutCubic,
      alignment: Alignment.topCenter,
      child: speed == ConnectionSpeed.good
          ? const SizedBox(width: double.infinity)
          : Padding(
              padding: const EdgeInsets.fromLTRB(22, 0, 22, 20),
              child: Material(
                color: Colors.transparent,
                child: InkWell(
                  onTap: () => context.read<ConnectivityProvider>().check(),
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      border: Border(
                        bottom: BorderSide(
                          color: context.kuro.divider,
                          width: 0.8,
                        ),
                      ),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      child: Row(
                        children: [
                          Icon(
                            weak
                                ? Icons.signal_wifi_bad_rounded
                                : Icons.network_check_rounded,
                            size: 26,
                            color: palette.textPrimary,
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  weak ? 'Very weak connection' : 'Slow connection',
                                  style: TextStyle(
                                    color: palette.textPrimary,
                                    fontWeight: FontWeight.w700,
                                    fontSize: 16,
                                  ),
                                ),
                                Text(
                                  detail,
                                  style: TextStyle(
                                    color: palette.textMuted,
                                    fontSize: 14,
                                    height: 1.3,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
    );
  }
}

/// What Home is while the device is offline: the notice, then the playlists
/// that can be played in full offline, then the downloads in a short card
/// (with "Show all"). Nothing that needs the network is shown.
class OfflineHomeSlivers extends StatelessWidget {
  const OfflineHomeSlivers({super.key});

  @override
  Widget build(BuildContext context) {
    return const SliverMainAxisGroup(
      slivers: [
        SliverToBoxAdapter(child: OfflineBanner()),
        SliverToBoxAdapter(child: OfflineSections()),
        SliverToBoxAdapter(child: SizedBox(height: 160)),
      ],
    );
  }
}
