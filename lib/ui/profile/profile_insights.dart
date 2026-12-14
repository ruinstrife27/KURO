import 'package:flutter/material.dart';

import '../../models/listening_stats.dart';
import '../../models/song_model.dart';
import '../../services/artist_key.dart';
import '../../theme/kuro_colors.dart';
import '../widgets/artist_avatar.dart';
import '../widgets/kuro_image.dart';
import 'profile_parts.dart';

/// The last seven days as bars of minutes listened, today last and in the
/// accent, with the listening streak beside the title.
class WeekChart extends StatelessWidget {
  const WeekChart({
    super.key,
    required this.minutes,
    required this.streak,
    required this.todayWeekday,
  });

  /// Minutes per day, the oldest first and today last (seven values).
  final List<int> minutes;

  /// Days in a row something was played.
  final int streak;

  /// [DateTime.weekday] of today (1 = Monday), to letter the bars.
  final int todayWeekday;

  static const _letters = ['M', 'T', 'W', 'T', 'F', 'S', 'S'];

  @override
  Widget build(BuildContext context) {
    final kuro = context.kuro;
    final most = minutes.fold<int>(0, (a, b) => a > b ? a : b);
    const barArea = 64.0;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 18, 16, 0),
      child: Semantics(
        label:
            'Minutes listened each day this week${streak > 1 ? ', $streak day streak' : ''}',
        child: ExcludeSemantics(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'DAY BY DAY',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.6,
                        color: kuro.inkMuted,
                      ),
                    ),
                  ),
                  if (streak >= 2) ...[
                    Icon(
                      Icons.local_fire_department_rounded,
                      size: 17,
                      color: kuro.accent,
                    ),
                    const SizedBox(width: 4),
                    Text(
                      '$streak day streak',
                      key: const ValueKey('listening_streak'),
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                        color: kuro.ink,
                      ),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 12),
              SizedBox(
                height: barArea + 30,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    for (var i = 0; i < minutes.length; i++)
                      Expanded(
                        child: _Bar(
                          minutes: minutes[i],
                          fraction: most == 0 ? 0 : minutes[i] / most,
                          area: barArea,
                          letter:
                              _letters[(todayWeekday - 1 - (minutes.length - 1 - i)) %
                                  7],
                          today: i == minutes.length - 1,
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

class _Bar extends StatelessWidget {
  const _Bar({
    required this.minutes,
    required this.fraction,
    required this.area,
    required this.letter,
    required this.today,
  });

  final int minutes;
  final double fraction;
  final double area;
  final String letter;
  final bool today;

  @override
  Widget build(BuildContext context) {
    final kuro = context.kuro;
    // A day with nothing listened is a thin stub, so the row still reads as a
    // row.
    final height = minutes == 0 ? 3.0 : (6 + (area - 6) * fraction);
    return Column(
      mainAxisAlignment: MainAxisAlignment.end,
      children: [
        Container(
          key: ValueKey('bar_$letter$minutes'),
          width: 14,
          height: height,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(5),
            color: today ? kuro.accent : kuro.tint(minutes == 0 ? 0.08 : 0.28),
          ),
        ),
        const SizedBox(height: 6),
        Text(
          letter,
          style: TextStyle(
            fontSize: 12,
            fontWeight: today ? FontWeight.w800 : FontWeight.w500,
            color: today ? kuro.ink : kuro.inkMuted,
          ),
        ),
      ],
    );
  }
}

/// The artists listened to longest, with circular portraits and a bar for how long.
class TopArtistsList extends StatelessWidget {
  const TopArtistsList({
    super.key,
    required this.artists,
    this.artistImages = const {},
    this.onTapArtist,
  });

  final List<ArtistTime> artists;

  /// Portrait URLs keyed by [primaryArtistKey].
  final Map<String, String> artistImages;
  final void Function(ArtistTime artist)? onTapArtist;

  @override
  Widget build(BuildContext context) {
    final kuro = context.kuro;
    if (artists.length < 2) return const SizedBox.shrink();
    final longest = artists.first.seconds;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 22, 16, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'TOP ARTISTS',
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.6,
              color: kuro.inkMuted,
            ),
          ),
          const SizedBox(height: 8),
          for (var i = 0; i < artists.length; i++)
            _TopArtistRow(
              rank: i + 1,
              artist: artists[i],
              longestSeconds: longest,
              imageUrl: artistImages[primaryArtistKey(artists[i].name)],
              onTap: onTapArtist == null
                  ? null
                  : () => onTapArtist!(artists[i]),
            ),
        ],
      ),
    );
  }
}

class _TopArtistRow extends StatelessWidget {
  const _TopArtistRow({
    required this.rank,
    required this.artist,
    required this.longestSeconds,
    this.imageUrl,
    this.onTap,
  });

  final int rank;
  final ArtistTime artist;
  final int longestSeconds;
  final String? imageUrl;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final kuro = context.kuro;
    final row = Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: Row(
        children: [
          SizedBox(
            width: 22,
            child: Text(
              '$rank',
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w800,
                color: rank == 1 ? kuro.accent : kuro.inkMuted,
              ),
            ),
          ),
          ArtistAvatar(
            name: artist.name,
            size: 36,
            imageUrl: imageUrl,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  artist.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 15.5,
                    fontWeight: FontWeight.w600,
                    color: kuro.ink,
                  ),
                ),
                const SizedBox(height: 5),
                ClipRRect(
                  borderRadius: BorderRadius.circular(3),
                  child: LinearProgressIndicator(
                    value: longestSeconds > 0
                        ? (artist.seconds / longestSeconds).clamp(0.0, 1.0)
                        : 0,
                    minHeight: 4,
                    color: rank == 1 ? kuro.accent : kuro.tint(0.4),
                    backgroundColor: kuro.tint(0.08),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Text(
            artist.seconds > 0
                ? listenTimeText(artist.seconds)
                : (artist.plays == 1
                      ? '1 play'
                      : '${artist.plays} plays'),
            style: TextStyle(fontSize: 13, color: kuro.inkMuted),
          ),
        ],
      ),
    );
    if (onTap == null) return row;
    return InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: onTap,
      child: row,
    );
  }
}

/// The songs played most, with how many times; a tap plays them in that order.
class TopSongsList extends StatelessWidget {
  const TopSongsList({
    super.key,
    required this.songs,
    required this.playsOf,
    required this.onPlay,
    this.title = 'MOST PLAYED SONGS',
  });

  /// The caption over the list; null for none.
  final String? title;
  final List<SongModel> songs;
  final int Function(String songId) playsOf;
  final void Function(SongModel song) onPlay;

  @override
  Widget build(BuildContext context) {
    final kuro = context.kuro;
    if (songs.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: EdgeInsets.fromLTRB(16, title == null ? 4 : 22, 16, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (title != null) ...[
            Text(
              title!,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.6,
                color: kuro.inkMuted,
              ),
            ),
            const SizedBox(height: 6),
          ],
          for (final song in songs)
            InkWell(
              key: ValueKey('top_song_${song.id}'),
              borderRadius: BorderRadius.circular(10),
              onTap: () => onPlay(song),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Row(
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(6),
                      child: KuroImage(
                        song.thumbnailUrl,
                        width: 46,
                        height: 46,
                        fallback: ColoredBox(color: kuro.tint(0.10)),
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            song.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 15.5,
                              fontWeight: FontWeight.w600,
                              color: kuro.ink,
                            ),
                          ),
                          Text(
                            song.artist,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 13,
                              color: kuro.inkMuted,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 10),
                    Text(
                      '${playsOf(song.id)} plays',
                      style: TextStyle(fontSize: 13.5, color: kuro.inkMuted),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}
