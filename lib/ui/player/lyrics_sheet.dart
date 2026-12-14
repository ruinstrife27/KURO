import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../models/lyrics_result.dart';
import '../../providers/player_provider.dart';
import '../../theme/kuro_colors.dart';
import '../../utils/formatters.dart';
import '../glass/glass_kit.dart';

/// How far one press of the timing buttons moves the lyrics.
const lyricsTimingStep = Duration(milliseconds: 250);

/// "+0.50 s" or "-1.25 s": how far the lyrics are moved against the song.
String lyricsOffsetLabel(Duration offset) {
  final seconds = offset.inMilliseconds / 1000;
  if (offset == Duration.zero) return '0.00 s';
  return '${seconds > 0 ? '+' : '-'}${seconds.abs().toStringAsFixed(2)} s';
}

/// What a listing is, in a few words: "3:21 · Synced".
String lyricsListingDetail(LrcCandidate c) {
  final kind = c.instrumental
      ? 'Instrumental'
      : (c.hasSynced ? 'Synced' : (c.hasPlain ? 'Words only' : 'No lyrics'));
  return [
    if (c.duration != null) Formatters.formatDuration(c.duration!),
    kind,
  ].join(' · ');
}

/// Lets the listener fix the lyrics of the playing song: move their timing, or
/// pick another listing when they are the wrong ones.
Future<void> showLyricsSheet(BuildContext context) {
  return showGlassSheet<void>(
    context,
    title: 'Lyrics',
    builder: (_) => const LyricsSheetBody(),
  );
}

class LyricsSheetBody extends StatefulWidget {
  const LyricsSheetBody({super.key});

  @override
  State<LyricsSheetBody> createState() => _LyricsSheetBodyState();
}

class _LyricsSheetBodyState extends State<LyricsSheetBody> {
  late final TextEditingController _query;

  /// Listings found by hand; null shows the ones found automatically.
  List<LrcCandidate>? _found;
  bool _searching = false;
  bool _searchFailed = false;

  @override
  void initState() {
    super.initState();
    final song = context.read<PlayerProvider>().currentSong;
    _query = TextEditingController(
      text: song == null ? '' : '${song.title} ${song.artist}',
    );
  }

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  Future<void> _search() async {
    final text = _query.text.trim();
    if (text.isEmpty || _searching) return;
    final player = context.read<PlayerProvider>();
    FocusScope.of(context).unfocus();
    setState(() {
      _searching = true;
      _searchFailed = false;
    });
    try {
      final found = await player.searchLyricsListings(text);
      if (mounted) setState(() => _found = found);
    } on Exception {
      if (mounted) setState(() => _searchFailed = true);
    } finally {
      if (mounted) setState(() => _searching = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final kuro = context.kuro;
    final player = context.watch<PlayerProvider>();
    final result = player.lyricsResult;
    final listings = _found ?? player.lyricsAlternatives;
    final hasLines = result.lines.isNotEmpty;

    return ListView(
      shrinkWrap: true,
      padding: const EdgeInsets.only(bottom: 12),
      children: [
        _Source(result: result, loading: player.isLoadingLyrics),
        if (hasLines && result.synced) ...[
          const _Heading('Timing'),
          _Timing(
            offset: player.lyricsOffset,
            onChange: (next) => player.setLyricsOffset(next),
          ),
        ],
        const _Heading('Wrong lyrics?'),
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Row(
            children: [
              Expanded(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: kuro.tint(kuro.isLight ? 0.07 : 0.10),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: TextField(
                    controller: _query,
                    textInputAction: TextInputAction.search,
                    onSubmitted: (_) => _search(),
                    style: TextStyle(color: kuro.ink, fontSize: 14.5),
                    cursorColor: kuro.ink,
                    decoration: InputDecoration(
                      filled: false,
                      hintText: 'Song and artist',
                      hintStyle: TextStyle(color: kuro.inkMuted),
                      border: InputBorder.none,
                      enabledBorder: InputBorder.none,
                      focusedBorder: InputBorder.none,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 18,
                        vertical: 14,
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              GlassIconButton(
                icon: _searching
                    ? Icons.hourglass_top_rounded
                    : Icons.search_rounded,
                label: 'Search lyrics',
                size: 48,
                onTap: _searching ? null : _search,
              ),
            ],
          ),
        ),
        if (_searchFailed)
          _Note(
            icon: Icons.cloud_off_rounded,
            text: 'Could not search right now. Try again in a moment.',
          )
        else if (listings.isEmpty)
          _Note(
            icon: Icons.search_off_rounded,
            text: _found == null
                ? 'No other versions were found. Search by hand above.'
                : 'Nothing matched. Try fewer words.',
          )
        else
          for (final c in listings)
            _ListingRow(
              listing: c,
              chosen: result.source?.id == c.id,
              onTap: c.hasLyrics && !c.instrumental
                  ? () async {
                      final nav = Navigator.of(context);
                      await player.chooseLyrics(c);
                      if (nav.mounted) nav.pop();
                    }
                  : null,
            ),
      ],
    );
  }
}

class _Heading extends StatelessWidget {
  const _Heading(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(4, 18, 4, 10),
    child: Text(
      text.toUpperCase(),
      style: TextStyle(
        color: context.kuro.inkMuted,
        fontSize: 11.5,
        fontWeight: FontWeight.w900,
        letterSpacing: 1.2,
      ),
    ),
  );
}

class _Source extends StatelessWidget {
  const _Source({required this.result, required this.loading});

  final LyricsResult result;
  final bool loading;

  @override
  Widget build(BuildContext context) {
    final kuro = context.kuro;
    final source = result.source;
    final label = loading
        ? 'Looking for lyrics'
        : result.isEmpty
        ? 'No lyrics for this song yet'
        : (source?.label ?? result.sourceNote ?? 'Lyrics');
    final detail = loading
        ? ''
        : result.isEmpty
        ? ''
        : (result.synced
              ? 'Synced, line by line'
              : 'No timings, so lines are shown without following the song');
    // Flat: the icon and two lines, with a hairline under them.
    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: kuro.divider, width: 0.8)),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 14),
        child: Row(
          children: [
            Icon(
              result.isEmpty ? Icons.lyrics_outlined : Icons.lyrics_rounded,
              color: kuro.ink,
              size: 26,
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    label,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: kuro.ink,
                      fontWeight: FontWeight.w800,
                      fontSize: 15,
                    ),
                  ),
                  if (detail.isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(
                      detail,
                      style: TextStyle(color: kuro.inkMuted, fontSize: 12.5),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Timing extends StatelessWidget {
  const _Timing({required this.offset, required this.onChange});

  final Duration offset;
  final ValueChanged<Duration> onChange;

  @override
  Widget build(BuildContext context) {
    final kuro = context.kuro;
    final limit = PlayerProvider.lyricsOffsetLimit;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            GlassIconButton(
              icon: Icons.remove_rounded,
              label: 'Show lines later',
              size: 48,
              onTap: offset > -limit
                  ? () => onChange(offset - lyricsTimingStep)
                  : null,
            ),
            Expanded(
              child: Column(
                children: [
                  Text(
                    lyricsOffsetLabel(offset),
                    key: const ValueKey('lyrics-offset'),
                    style: TextStyle(
                      color: kuro.ink,
                      fontSize: 24,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.5,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    offset == Duration.zero
                        ? 'In step with the song'
                        : (offset > Duration.zero
                              ? 'Lines show earlier'
                              : 'Lines show later'),
                    style: TextStyle(color: kuro.inkMuted, fontSize: 12.5),
                  ),
                ],
              ),
            ),
            GlassIconButton(
              icon: Icons.add_rounded,
              label: 'Show lines earlier',
              size: 48,
              onTap: offset < limit
                  ? () => onChange(offset + lyricsTimingStep)
                  : null,
            ),
          ],
        ),
        const SizedBox(height: 8),
        Align(
          alignment: Alignment.centerRight,
          child: FlatTextButton(
            label: 'Reset',
            onTap: offset == Duration.zero
                ? null
                : () => onChange(Duration.zero),
          ),
        ),
      ],
    );
  }
}

class _Note extends StatelessWidget {
  const _Note({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    final kuro = context.kuro;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 14),
      child: Row(
        children: [
          Icon(icon, color: kuro.inkMuted, size: 22),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              text,
              style: TextStyle(
                color: kuro.inkSecondary,
                fontSize: 13.5,
                height: 1.3,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ListingRow extends StatelessWidget {
  const _ListingRow({
    required this.listing,
    required this.chosen,
    required this.onTap,
  });

  final LrcCandidate listing;
  final bool chosen;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final kuro = context.kuro;
    return Opacity(
      opacity: onTap == null ? 0.5 : 1,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 60),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        listing.trackName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: chosen ? kuro.accent : kuro.ink,
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        [
                          listing.artistName,
                          if (listing.albumName.isNotEmpty) listing.albumName,
                          lyricsListingDetail(listing),
                        ].where((e) => e.isNotEmpty).join(' · '),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: kuro.inkMuted, fontSize: 12.5),
                      ),
                    ],
                  ),
                ),
                if (chosen)
                  Icon(
                    Icons.check_circle_rounded,
                    color: kuro.accent,
                    size: 22,
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
