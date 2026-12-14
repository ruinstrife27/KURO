import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../models/playback_notice.dart';
import '../../providers/player_provider.dart';
import 'liquid_glass_toast.dart';

/// Tells the listener what went wrong with playback (a song that cannot be
/// played, one skipped, one that plays from another upload) as a toast, on any
/// page, including the player. Each notice is shown once.
class PlaybackFeedback extends StatefulWidget {
  const PlaybackFeedback({super.key, required this.child});

  final Widget child;

  @override
  State<PlaybackFeedback> createState() => _PlaybackFeedbackState();
}

class _PlaybackFeedbackState extends State<PlaybackFeedback> {
  int _shown = 0;

  void _show(PlaybackNotice notice) {
    if (!mounted) return;
    final player = context.read<PlayerProvider>();
    // Another notice may have replaced this one while the frame was building.
    final latest = player.notice;
    if (latest == null || latest.id <= _shown) return;
    _shown = latest.id;
    player.clearNotice();
    LiquidGlassToast.show(
      context,
      message: latest.message,
      subtitle: latest.detail,
      icon: latest.problem
          ? Icons.error_outline_rounded
          : Icons.swap_horiz_rounded,
      duration: Duration(seconds: latest.problem ? 5 : 4),
    );
  }

  @override
  Widget build(BuildContext context) {
    final notice = context.select<PlayerProvider, PlaybackNotice?>(
      (p) => p.notice,
    );
    if (notice != null && notice.id > _shown) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _show(notice));
    }
    return widget.child;
  }
}
