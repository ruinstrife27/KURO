import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../models/blocked_content.dart';
import '../../../models/song_model.dart';
import '../../../providers/library_provider.dart';
import '../../../providers/player_provider.dart';
import '../../widgets/song_tile.dart';
import 'see_all_scaffold.dart';

/// The songs in [first] followed by those of [more] that are not in it yet.
/// Order is kept, and so is the first copy of a repeated song.
List<SongModel> mergeSongs(List<SongModel> first, List<SongModel> more) {
  final seen = <String>{};
  return [
    for (final song in [...first, ...more])
      if (song.id.isNotEmpty && seen.add(song.id)) song,
  ];
}

/// A "See all" page that is a list of songs: Made for You, Trending Now, Fresh
/// Finds and the shelves of the YouTube account.
///
/// It opens at once with [initial] (the row seen on Home) and, when [loader] is
/// given, asks it for more. The answer is added after the row. Pulling the
/// page down asks again and the answer replaces what was added, so the page can
/// show something new.
class SongFeedScreen extends StatefulWidget {
  const SongFeedScreen({
    super.key,
    required this.title,
    required this.queueLabel,
    this.initial = const [],
    this.loader,
    this.emptyMessage = 'Nothing here yet',
  });

  final String title;

  /// The name the player shows for the queue made from this page.
  final String queueLabel;

  /// Songs known already; shown while [loader] works.
  final List<SongModel> initial;

  /// Finds the full list. Without it the page is just [initial].
  final Future<List<SongModel>> Function()? loader;

  final String emptyMessage;

  @override
  State<SongFeedScreen> createState() => _SongFeedScreenState();
}

class _SongFeedScreenState extends State<SongFeedScreen> {
  late List<SongModel> _songs = mergeSongs(widget.initial, const []);
  late bool _loading = widget.loader != null;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    if (widget.loader != null) unawaited(_load());
  }

  Future<void> _load() async {
    final loader = widget.loader;
    if (loader == null) return;
    if (mounted) {
      setState(() {
        _loading = true;
        _failed = false;
      });
    }
    try {
      final found = await loader();
      if (!mounted) return;
      setState(() {
        _songs = mergeSongs(widget.initial, found);
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _failed = _songs.isEmpty;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final blocked =
        context.select<LibraryProvider?, BlocklistSnapshot?>(
          (l) => l?.blocklist,
        ) ??
        BlocklistSnapshot.empty;
    final songs = blocked.isEmpty
        ? _songs
        : [
            for (final s in _songs)
              if (!blocked.isSongBlocked(s)) s,
          ];
    final player = context.read<PlayerProvider>();
    final hasSongs = songs.isNotEmpty;
    return SeeAllScaffold(
      title: widget.title,
      subtitle: hasSongs
          ? (songs.length == 1 ? '1 song' : '${songs.length} songs')
          : null,
      onPlay: hasSongs
          ? () => player.playSong(
              songs.first,
              newQueue: songs,
              label: widget.queueLabel,
            )
          : null,
      onShuffle: hasSongs
          ? () => player.playShuffled(songs, label: widget.queueLabel)
          : null,
      onRefresh: widget.loader == null ? null : _load,
      slivers: [
        if (hasSongs)
          SliverList(
            delegate: SliverChildBuilderDelegate((context, i) {
              return SongTile(
                key: ValueKey('see_all_${songs[i].id}'),
                song: songs[i],
                queueContext: songs,
                queueLabel: widget.queueLabel,
                showAdd: true,
                showDownload: true,
              );
            }, childCount: songs.length),
          )
        else if (_loading)
          const SeeAllLoading()
        else if (_failed)
          SeeAllError(onRetry: () => unawaited(_load()))
        else
          SeeAllEmpty(message: widget.emptyMessage),
      ],
    );
  }
}
