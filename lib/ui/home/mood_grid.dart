import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../providers/library_provider.dart';
import '../../services/mood_engine.dart';
import '../../services/storage_service.dart';
import '../widgets/adaptive_columns.dart';
import 'mood_tile.dart';

/// The two-column "Moods & Moments" grid, built for this listener by
/// [MoodEngine]: their artists, favourites, picks and the time of day.
class MoodGrid extends StatefulWidget {
  const MoodGrid({
    super.key,
    this.limit = MoodEngine.homeLimit,
    this.horizontalPadding = 22,
  });

  /// Most tiles shown.
  final int limit;
  final double horizontalPadding;

  @override
  State<MoodGrid> createState() => _MoodGridState();

  /// The height of a tile in a grid [gridWidth] wide: the usual 3:2 shape, but
  /// never shorter than its words need at this text size (a narrow phone, a big
  /// font or a system font with tall lines would otherwise cut them off).
  static double tileHeight(BuildContext context, double gridWidth) {
    final columns = adaptiveColumns(gridWidth, minTile: 140);
    final tile = (gridWidth - 10 * (columns - 1)) / columns;
    final scaler = MediaQuery.textScalerOf(context);
    final words =
        22 +
        scaler.scale(10) * 1.4 +
        scaler.scale(17) * 1.05 * 2 +
        3 +
        scaler.scale(12) * 1.4 +
        6;
    return tile / 1.5 > words ? tile / 1.5 : words;
  }
}

class _MoodGridState extends State<MoodGrid> {
  List<String> _picks = const [];
  Map<String, int> _skips = const {};
  Map<String, List<String>> _covers = const {};

  @override
  void initState() {
    super.initState();
    unawaited(_loadSignals());
  }

  /// What the engine needs that the library does not hold. Failing to read any
  /// of it only means fewer personal touches.
  Future<void> _loadSignals() async {
    final storage = StorageService();
    try {
      final picks = await storage.getUserPreferences();
      final skips = (await storage.loadSkipMemory()).activeCounts(
        DateTime.now(),
      );
      final covers = await storage.loadMoodCovers();
      if (!mounted) return;
      setState(() {
        _picks = picks;
        _skips = skips;
        _covers = covers;
      });
    } catch (_) {
      // The generic tiles are still shown.
    }
  }

  Future<void> _reloadCovers() async {
    try {
      final covers = await StorageService().loadMoodCovers();
      if (mounted) setState(() => _covers = covers);
    } catch (_) {
      // Keeps the covers it had.
    }
  }

  @override
  Widget build(BuildContext context) {
    final library = context.watch<LibraryProvider>();
    final moods = MoodEngine.build(
      favorites: library.favorites,
      history: library.history,
      followed: library.followedArtists,
      now: DateTime.now(),
      skips: _skips,
      picks: _picks,
      savedCovers: _covers,
      limit: widget.limit,
    );

    return Padding(
      padding: EdgeInsets.symmetric(horizontal: widget.horizontalPadding),
      child: LayoutBuilder(
        builder: (context, box) => GridView.builder(
          physics: const NeverScrollableScrollPhysics(),
          shrinkWrap: true,
          padding: EdgeInsets.zero,
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: adaptiveColumns(box.maxWidth, minTile: 140),
            crossAxisSpacing: 10,
            mainAxisSpacing: 10,
            mainAxisExtent: MoodGrid.tileHeight(context, box.maxWidth),
          ),
          itemCount: moods.length,
          itemBuilder: (context, index) => MoodTile(
            key: ValueKey(moods[index].id),
            mood: moods[index],
            onClosed: _reloadCovers,
          ),
        ),
      ),
    );
  }
}
