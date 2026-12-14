import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../models/listening_stats.dart';
import '../../models/year_wrapped.dart';
import '../../providers/library_provider.dart';
import '../../providers/player_provider.dart';
import '../../services/wrapped_artist_resolver.dart';
import '../../theme/kuro_colors.dart';
import '../home/see_all/see_all_scaffold.dart';
import '../widgets/bouncing_widget.dart';
import 'profile_insights.dart';
import 'profile_parts.dart';
import 'wrapped_poster_card.dart';
import 'wrapped_story_screen.dart';

const _monthNames = [
  'January',
  'February',
  'March',
  'April',
  'May',
  'June',
  'July',
  'August',
  'September',
  'October',
  'November',
  'December',
];

const _weekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

/// "March 2026".
String recapMonth(DateTime d) => '${_monthNames[d.month - 1]} ${d.year}';

/// "Sat 14 March".
String recapDay(DateTime d) =>
    '${_weekdays[d.weekday - 1]} ${d.day} ${_monthNames[d.month - 1]}';

/// Full scrollable breakdown of the listener's year (time listened, songs,
/// days, longest streak, busiest day and month, artist portraits, and top
/// songs). When [recap] is omitted, reads live/archived Year Wrapped data and
/// hydrates artist portraits automatically.
class RecapScreen extends StatefulWidget {
  const RecapScreen({
    super.key,
    this.recap,
    this.wrapped,
    this.resolver,
  });

  /// A summary to show instead of the library's. For tests.
  final RecapSummary? recap;

  /// Optional pre-built Year Wrapped summary to display.
  final YearWrappedSummary? wrapped;

  /// Portrait resolver override for tests.
  final WrappedArtistResolver? resolver;

  @override
  State<RecapScreen> createState() => _RecapScreenState();
}

class _RecapScreenState extends State<RecapScreen> {
  late final WrappedArtistResolver _resolver =
      widget.resolver ?? WrappedArtistResolver();

  int? _selectedYear;
  String? _hydratedKey;
  Map<String, String> _resolvedImages = const {};

  Future<void> _hydrateArtists(
    List<ArtistTime> artists,
    LibraryProvider? library,
  ) async {
    if (artists.isEmpty) return;
    final key = artists.map((a) => a.name).join('|');
    if (_hydratedKey == key) return;
    _hydratedKey = key;

    final map = await _resolver.resolveForNames(
      [for (final a in artists) a.name],
      followed: library?.followedArtists ?? const [],
    );
    if (!mounted || map.isEmpty) return;
    library?.rememberArtistPortraits(map);
    setState(() {
      _resolvedImages = {
        for (final e in map.entries)
          if (e.value.hasPhoto) e.key: e.value.photoUrl!,
      };
    });
  }

  RecapSummary _asRecap(YearWrappedSummary w) => RecapSummary(
    minutes: w.minutes,
    plays: w.plays,
    activeDays: w.activeDays,
    longestStreak: w.longestStreak,
    busiestDay: w.busiestDay,
    busiestDayMinutes: w.busiestDayMinutes,
    months: w.months,
    topArtists: [
      for (final a in w.topArtists)
        ArtistTime(name: a.name, seconds: a.seconds, plays: a.plays),
    ],
    since: w.since,
  );

  @override
  Widget build(BuildContext context) {
    final fixedRecap = widget.recap;
    final library = fixedRecap != null ? null : context.watch<LibraryProvider>();

    final YearWrappedSummary? wrappedSummary;
    final RecapSummary summary;
    final Map<String, String> artistImages = {..._resolvedImages};

    if (fixedRecap != null) {
      wrappedSummary = null;
      summary = fixedRecap;
    } else if (widget.wrapped != null &&
        (_selectedYear == null || _selectedYear == widget.wrapped!.year)) {
      wrappedSummary = widget.wrapped!;
      summary = _asRecap(wrappedSummary);
      for (final a in wrappedSummary.topArtists) {
        final img = a.displayImageUrl;
        if (img != null && img.isNotEmpty) {
          artistImages.putIfAbsent(a.key, () => img);
        }
      }
    } else {
      final years = library!.wrappedYears;
      final year = _selectedYear ??
          (years.isNotEmpty ? years.first : DateTime.now().year);
      wrappedSummary = library.wrappedForYear(year);
      summary = wrappedSummary.isEmpty ? library.recap : _asRecap(wrappedSummary);
      for (final a in wrappedSummary.topArtists) {
        final img = a.displayImageUrl;
        if (img != null && img.isNotEmpty) {
          artistImages.putIfAbsent(a.key, () => img);
        }
      }
      if (!summary.isEmpty) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) unawaited(_hydrateArtists(summary.topArtists, library));
        });
      }
    }

    final years = library?.wrappedYears ?? const <int>[];
    final title = wrappedSummary != null && !wrappedSummary.isRolling
        ? '${wrappedSummary.year} recap'
        : 'Your recap';

    return SeeAllScaffold(
      title: title,
      subtitle: summary.since == null
          ? null
          : 'Since ${recapMonth(summary.since!)}',
      extra: years.length > 1
          ? Padding(
              padding: const EdgeInsets.only(top: 10),
              child: SizedBox(
                height: 34,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: years.length,
                  separatorBuilder: (_, _) => const SizedBox(width: 8),
                  itemBuilder: (context, i) {
                    final y = years[i];
                    final on = y == (wrappedSummary?.year ?? years.first);
                    final kuro = context.kuro;
                    return ChoiceChip(
                      label: Text('$y'),
                      selected: on,
                      onSelected: (_) => setState(() {
                        _selectedYear = y;
                        _hydratedKey = null;
                      }),
                      selectedColor: kuro.accent.withOpacity(0.18),
                      labelStyle: TextStyle(
                        color: on ? kuro.accent : kuro.inkSecondary,
                        fontWeight: FontWeight.w700,
                      ),
                    );
                  },
                ),
              ),
            )
          : null,
      slivers: [
        if (summary.isEmpty)
          const SeeAllEmpty(
            icon: Icons.insights_rounded,
            message: 'Listen for a few days and your recap shows here.',
          )
        else
          SliverToBoxAdapter(
            child: RecapBody(
              recap: summary,
              wrapped: wrappedSummary,
              artistImages: artistImages,
            ),
          ),
      ],
    );
  }
}

/// The figures of a recap.
class RecapBody extends StatelessWidget {
  const RecapBody({
    super.key,
    required this.recap,
    this.wrapped,
    this.artistImages = const {},
  });

  final RecapSummary recap;
  final YearWrappedSummary? wrapped;
  final Map<String, String> artistImages;

  @override
  Widget build(BuildContext context) {
    final kuro = context.kuro;
    final busiestMonth = recap.busiestMonth;
    final wrappedData = wrapped;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (wrappedData != null && !wrappedData.isEmpty) ...[
            _StoryLaunchBanner(wrapped: wrappedData),
            const SizedBox(height: 20),
          ],
          Text(
            'YOU LISTENED FOR',
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.6,
              color: kuro.inkMuted,
            ),
          ),
          const SizedBox(height: 6),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              listenTimeText(recap.minutes * 60),
              key: const ValueKey('recap_total'),
              style: TextStyle(
                fontSize: 46,
                fontWeight: FontWeight.w800,
                letterSpacing: -1.6,
                color: kuro.ink,
              ),
            ),
          ),
          const SizedBox(height: 18),
          Row(
            children: [
              Expanded(
                child: _Figure(label: 'Songs played', value: '${recap.plays}'),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _Figure(
                  label: 'Days listened',
                  value: '${recap.activeDays}',
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: _Figure(
                  label: 'Longest streak',
                  value: recap.longestStreak == 1
                      ? '1 day'
                      : '${recap.longestStreak} days',
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _Figure(
                  label: 'Busiest day',
                  value: recap.busiestDay == null
                      ? '-'
                      : recapDay(recap.busiestDay!),
                  note: recap.busiestDay == null
                      ? null
                      : listenTimeText(recap.busiestDayMinutes * 60),
                ),
              ),
            ],
          ),
          const SizedBox(height: 26),
          Text(
            'MONTH BY MONTH',
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.6,
              color: kuro.inkMuted,
            ),
          ),
          const SizedBox(height: 12),
          _MonthChart(months: recap.months),
          if (busiestMonth != null) ...[
            const SizedBox(height: 12),
            Text(
              '${_monthNames[busiestMonth.month.month - 1]} was your biggest '
              'month, with ${listenTimeText(busiestMonth.minutes * 60)}.',
              key: const ValueKey('recap_busiest_month'),
              style: TextStyle(fontSize: 14.5, color: kuro.inkSecondary),
            ),
          ],
          TopArtistsList(
            artists: recap.topArtists,
            artistImages: artistImages,
          ),
          if (wrappedData != null && wrappedData.topSongs.isNotEmpty) ...[
            TopSongsList(
              title: 'TOP SONGS OF ${wrappedData.year}',
              songs: [for (final s in wrappedData.topSongs) s.song],
              playsOf: (id) {
                for (final s in wrappedData.topSongs) {
                  if (s.song.id == id) return s.plays;
                }
                return 0;
              },
              onPlay: (song) => context.read<PlayerProvider>().playSong(
                song,
                newQueue: [for (final s in wrappedData.topSongs) s.song],
                label: '${wrappedData.year} Top Songs',
              ),
            ),
            const SizedBox(height: 12),
            _SaveWrappedPlaylistRow(wrapped: wrappedData),
          ],
          const SizedBox(height: 8),
        ],
      ),
    );
  }
}

class _StoryLaunchBanner extends StatelessWidget {
  const _StoryLaunchBanner({required this.wrapped});

  final YearWrappedSummary wrapped;

  @override
  Widget build(BuildContext context) {
    final kuro = context.kuro;
    return BouncingWidget(
      onTap: () => Navigator.of(context).push(
        WrappedStoryScreen.route(
          initialYear: wrapped.year,
          sourceRect: WrappedStoryScreen.rectForContext(context),
        ),
      ),
      scaleFactor: 0.98,
      child: Container(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
        decoration: BoxDecoration(
          color: kuro.card,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(
            color: kuro.accent.withOpacity(0.32),
            width: 0.9,
          ),
        ),
        child: Row(
          children: [
            WrappedAvatarStack(
              artists: wrapped.topArtists,
              avatarSize: 38,
              borderColor: kuro.card,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    wrapped.isRolling
                        ? 'Watch Your Wrapped Story'
                        : 'Watch ${wrapped.year} Wrapped Story',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: kuro.ink,
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '${wrapped.persona.title} · Shareable summary card',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: kuro.inkMuted, fontSize: 12.5),
                  ),
                ],
              ),
            ),
            Icon(Icons.play_circle_filled_rounded, color: kuro.accent, size: 30),
          ],
        ),
      ),
    );
  }
}

class _Figure extends StatelessWidget {
  const _Figure({required this.label, required this.value, this.note});

  final String label;
  final String value;
  final String? note;

  @override
  Widget build(BuildContext context) {
    final kuro = context.kuro;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: kuro.card,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 13, color: kuro.inkMuted),
            ),
            const SizedBox(height: 4),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                value,
                style: TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.5,
                  color: kuro.ink,
                ),
              ),
            ),
            if (note != null)
              Text(
                note!,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 12.5, color: kuro.inkMuted),
              ),
          ],
        ),
      ),
    );
  }
}

/// Twelve bars of minutes listened, this month last and in the accent.
class _MonthChart extends StatelessWidget {
  const _MonthChart({required this.months});

  final List<MonthMinutes> months;

  static const _letters = [
    'J', 'F', 'M', 'A', 'M', 'J', 'J', 'A', 'S', 'O', 'N', 'D', //
  ];

  @override
  Widget build(BuildContext context) {
    final kuro = context.kuro;
    final most = months.fold<int>(0, (a, m) => m.minutes > a ? m.minutes : a);
    const area = 76.0;
    // The month letters grow with the text size, and so does the room for them.
    final label = MediaQuery.textScalerOf(context).scale(12) * 1.4;
    return Semantics(
      label: 'Minutes listened each month over the last year',
      child: ExcludeSemantics(
        child: SizedBox(
          height: area + 6 + label,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              for (var i = 0; i < months.length; i++)
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      Container(
                        key: ValueKey('month_bar_$i'),
                        width: 12,
                        height: months[i].minutes == 0
                            ? 3
                            : 6 + (area - 6) * months[i].minutes / most,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(4),
                          color: i == months.length - 1
                              ? kuro.accent
                              : kuro.tint(months[i].minutes == 0 ? 0.08 : 0.28),
                        ),
                      ),
                      const SizedBox(height: 6),
                      SizedBox(
                        height: label,
                        child: Text(
                          _letters[months[i].month.month - 1],
                          style: TextStyle(
                            fontSize: 12,
                            height: 1.2,
                            fontWeight: i == months.length - 1
                                ? FontWeight.w800
                                : FontWeight.w500,
                            color: i == months.length - 1
                                ? kuro.ink
                                : kuro.inkMuted,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SaveWrappedPlaylistRow extends StatefulWidget {
  const _SaveWrappedPlaylistRow({required this.wrapped});

  final YearWrappedSummary wrapped;

  @override
  State<_SaveWrappedPlaylistRow> createState() =>
      _SaveWrappedPlaylistRowState();
}

class _SaveWrappedPlaylistRowState extends State<_SaveWrappedPlaylistRow> {
  bool _saving = false;
  bool _saved = false;

  @override
  Widget build(BuildContext context) {
    final library = context.read<LibraryProvider?>();
    if (library == null) return const SizedBox.shrink();
    final kuro = context.kuro;
    return BouncingWidget(
      onTap: _saving || _saved
          ? null
          : () async {
              setState(() => _saving = true);
              await library.saveWrappedPlaylist(
                year: widget.wrapped.year,
                songs: [for (final s in widget.wrapped.topSongs) s.song],
              );
              if (!mounted) return;
              setState(() {
                _saving = false;
                _saved = true;
              });
            },
      scaleFactor: 0.98,
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
        decoration: BoxDecoration(
          color: _saved ? kuro.accent.withOpacity(0.16) : kuro.card,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: _saved ? kuro.accent : kuro.divider,
            width: 0.9,
          ),
        ),
        child: Text(
          _saving
              ? 'Saving ${widget.wrapped.year} Top Songs…'
              : (_saved
                  ? 'Saved "${widget.wrapped.year} Top Songs" to Library'
                  : 'Save ${widget.wrapped.year} Top Songs Playlist'),
          textAlign: TextAlign.center,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: _saved ? kuro.accent : kuro.ink,
            fontSize: 13.5,
            fontWeight: FontWeight.w800,
          ),
        ),
      ),
    );
  }
}
