import 'package:flutter/material.dart';

import '../../models/listening_habits.dart';
import '../../models/song_model.dart';
import '../../theme/kuro_colors.dart';
import '../widgets/bouncing_widget.dart';
import 'profile_insights.dart';

/// Words for the habits sections. Pure, so they can be tested.
abstract final class HabitWords {
  static const months = [
    'January', 'February', 'March', 'April', 'May', 'June', //
    'July', 'August', 'September', 'October', 'November', 'December',
  ];

  static const parts = ['Night', 'Morning', 'Afternoon', 'Evening'];

  /// "November", or "November 2025" for a month of another year.
  static String month(DateTime month, DateTime now) {
    final name = months[month.month - 1];
    return month.year == now.year ? name : '$name ${month.year}';
  }

  /// "9 AM", "12 PM", "11 PM", "12 AM".
  static String hour(int hour) {
    final h = hour % 12 == 0 ? 12 : hour % 12;
    return '$h ${hour < 12 ? 'AM' : 'PM'}';
  }

  static String minutes(int minutes) {
    if (minutes < 60) return '$minutes min';
    final h = minutes ~/ 60, m = minutes % 60;
    return m == 0 ? '$h hr' : '$h hr $m min';
  }
}

/// The listener's top songs, month by month: the months as plain words to
/// choose from, and the chosen month's most played songs.
class TopSongsByMonth extends StatefulWidget {
  const TopSongsByMonth({
    super.key,
    required this.habits,
    required this.onPlay,
    this.now,
  });

  final ListeningHabits habits;
  final void Function(SongModel song, List<SongModel> month) onPlay;

  /// For tests; the clock otherwise.
  final DateTime? now;

  @override
  State<TopSongsByMonth> createState() => _TopSongsByMonthState();
}

class _TopSongsByMonthState extends State<TopSongsByMonth> {
  int _chosen = 0;

  @override
  Widget build(BuildContext context) {
    final kuro = context.kuro;
    final months = widget.habits.topByMonth();
    if (months.isEmpty) return const SizedBox.shrink();
    final now = widget.now ?? DateTime.now();
    final index = _chosen.clamp(0, months.length - 1);
    final (_, top) = months[index];
    final songs = [for (final m in top) m.song];
    final plays = {for (final m in top) m.song.id: m.plays};
    return Column(
      key: const ValueKey('top_songs_by_month'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 22, 16, 0),
          child: Text(
            'TOP SONGS BY MONTH',
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.6,
              color: kuro.inkMuted,
            ),
          ),
        ),
        SizedBox(
          height: 44,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            physics: const BouncingScrollPhysics(),
            padding: const EdgeInsets.symmetric(horizontal: 16),
            itemCount: months.length,
            separatorBuilder: (_, _) => const SizedBox(width: 20),
            itemBuilder: (context, i) {
              final on = i == index;
              final label = HabitWords.month(months[i].$1, now);
              return Semantics(
                button: true,
                selected: on,
                label: label,
                child: ExcludeSemantics(
                  child: BouncingWidget(
                    onTap: () => setState(() => _chosen = i),
                    scaleFactor: 0.94,
                    child: Container(
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        border: Border(
                          bottom: BorderSide(
                            color: on ? kuro.ink : Colors.transparent,
                            width: 2,
                          ),
                        ),
                      ),
                      child: Text(
                        label,
                        style: TextStyle(
                          color: on ? kuro.ink : kuro.inkMuted,
                          fontSize: 15,
                          fontWeight: on ? FontWeight.w800 : FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
        TopSongsList(
          title: null,
          songs: songs,
          playsOf: (id) => plays[id] ?? 0,
          onPlay: (song) => widget.onPlay(song, songs),
        ),
      ],
    );
  }
}

/// When in the day music is played: four bars (night, morning, afternoon,
/// evening) and the busiest hour. It counts from when it was added, and says
/// so until there is something to show.
class ListeningClock extends StatelessWidget {
  const ListeningClock({super.key, required this.habits});

  final ListeningHabits habits;

  @override
  Widget build(BuildContext context) {
    final kuro = context.kuro;
    final parts = habits.partMinutes();
    final most = parts.fold<int>(0, (a, b) => a > b ? a : b);
    final busiest = habits.busiestHour;
    final caption = TextStyle(
      fontSize: 13,
      fontWeight: FontWeight.w700,
      letterSpacing: 0.6,
      color: kuro.inkMuted,
    );
    if (most == 0) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(16, 22, 16, 0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('WHEN YOU LISTEN', style: caption),
            const SizedBox(height: 6),
            Text(
              'Counting from today. Play some music and the times of day show here.',
              style: TextStyle(color: kuro.inkMuted, fontSize: 14),
            ),
          ],
        ),
      );
    }
    return Padding(
      key: const ValueKey('listening_clock'),
      padding: const EdgeInsets.fromLTRB(16, 22, 16, 0),
      child: Semantics(
        label: [
          'When you listen',
          for (var i = 0; i < 4; i++)
            '${HabitWords.parts[i]} ${HabitWords.minutes(parts[i])}',
          if (busiest != null) 'most around ${HabitWords.hour(busiest)}',
        ].join(', '),
        child: ExcludeSemantics(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('WHEN YOU LISTEN', style: caption),
              if (busiest != null) ...[
                const SizedBox(height: 4),
                Text(
                  'Most around ${HabitWords.hour(busiest)}',
                  style: TextStyle(
                    color: kuro.ink,
                    fontSize: 17,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ],
              const SizedBox(height: 10),
              for (var i = 0; i < 4; i++)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Row(
                    children: [
                      SizedBox(
                        width: 84,
                        child: Text(
                          HabitWords.parts[i],
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: kuro.inkSecondary,
                            fontSize: 13.5,
                          ),
                        ),
                      ),
                      Expanded(
                        child: LayoutBuilder(
                          builder: (context, box) {
                            final share = parts[i] / most;
                            return Align(
                              alignment: Alignment.centerLeft,
                              child: Container(
                                height: 10,
                                width: (box.maxWidth * share).clamp(
                                  4.0,
                                  box.maxWidth,
                                ),
                                decoration: BoxDecoration(
                                  color: parts[i] == most
                                      ? kuro.accent
                                      : kuro.tint(0.16),
                                  borderRadius: BorderRadius.circular(5),
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                      const SizedBox(width: 10),
                      SizedBox(
                        width: 64,
                        child: Text(
                          HabitWords.minutes(parts[i]),
                          textAlign: TextAlign.end,
                          maxLines: 1,
                          style: TextStyle(color: kuro.inkMuted, fontSize: 13),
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
