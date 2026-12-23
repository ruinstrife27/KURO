import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../providers/library_provider.dart';
import '../../../services/home_extras_rules.dart';
import '../../library/library_mixes.dart';
import '../skip_counts.dart';
import 'see_all_scaffold.dart';

/// "See all" of Your mixes: a one-tap radio for each of the artists the
/// listener plays most, a dozen of them, two to a row.
class MixesScreen extends StatefulWidget {
  const MixesScreen({super.key});

  @override
  State<MixesScreen> createState() => _MixesScreenState();
}

class _MixesScreenState extends State<MixesScreen> with SkipCountsState {
  @override
  Widget build(BuildContext context) {
    final library = context.watch<LibraryProvider>();
    watchSkips(library);
    final mixes = HomeExtrasRules.mixes(
      favorites: library.favorites,
      history: library.history,
      skips: skipCounts,
      limit: HomeExtrasRules.pageMixLimit,
      blocklist: library.blocklist,
    );
    return SeeAllScaffold(
      title: 'Your mixes',
      subtitle: mixes.isEmpty
          ? null
          : 'A radio for each artist you play · ${mixes.length}',
      slivers: [
        if (mixes.isEmpty)
          const SeeAllEmpty(
            icon: Icons.sensors_rounded,
            message:
                'Play a few songs and the mixes made from them show up here.',
          )
        else
          SeeAllGrid(
            itemCount: mixes.length,
            textHeight: 56,
            itemBuilder: (context, i) =>
                MixCard(key: ValueKey('see_all_mix_$i'), mix: mixes[i]),
          ),
      ],
    );
  }
}
