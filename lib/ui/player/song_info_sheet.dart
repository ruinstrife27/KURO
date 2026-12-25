import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../../models/audio_stream_spec.dart';
import '../../models/song_model.dart';
import '../../providers/library_provider.dart';
import '../../providers/player_provider.dart';
import '../../services/release_year.dart';
import '../../services/storage_service.dart';
import '../../theme/kuro_colors.dart';
import '../glass/glass_kit.dart';
import '../widgets/kuro_image.dart';

/// Looks up the year a song came out; tests pass their own.
typedef YearLoader = Future<int?> Function(String songId);

/// The Song info sheet: the album, the year it came out, its length, and the
/// listener's own numbers for it (how often, first and last time, whether it
/// is on the phone).
Future<void> showSongInfo(
  BuildContext context,
  SongModel song, {
  YearLoader? year,
}) {
  return showGlassSheet<void>(
    context,
    title: 'Song info',
    builder: (_) => SongInfoBody(song: song, year: year ?? ReleaseYear.lookUp),
  );
}

class SongInfoBody extends StatefulWidget {
  const SongInfoBody({super.key, required this.song, required this.year});

  final SongModel song;
  final YearLoader year;

  @override
  State<SongInfoBody> createState() => _SongInfoBodyState();
}

class _SongInfoBodyState extends State<SongInfoBody> {
  late final Future<int?> _year = widget.year(widget.song.id);
  late final Future<AudioStreamSpec?> _localSpec = StorageService()
      .resolveLocalStreamSpec(
        widget.song.id,
        duration: widget.song.duration,
      );

  @override
  Widget build(BuildContext context) {
    final kuro = context.kuro;
    final song = widget.song;
    final library = context.watch<LibraryProvider>();
    final player = context.watch<PlayerProvider?>();
    final activeSpec = player != null && player.currentSong?.id == song.id
        ? player.activeStreamSpec
        : null;
    final normalized = player?.volumeNormalization ?? false;
    final tally = library.playTallyOf(song.id);
    final saved = library.downloadedSongIds.contains(song.id);
    final plays = tally?.count ?? 0;

    return ListView(
      shrinkWrap: true,
      padding: const EdgeInsets.only(bottom: 12),
      children: [
        Row(
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: SizedBox(
                width: 60,
                height: 60,
                child: KuroImage(song.thumbnailUrl),
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    song.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: kuro.ink,
                      fontSize: 18,
                      height: 1.15,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    song.artist,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: kuro.inkSecondary, fontSize: 14),
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 18),
        if (song.album.trim().isNotEmpty) InfoRow('Album', song.album),
        FutureBuilder<int?>(
          future: _year,
          builder: (context, snap) => InfoRow(
            'Released',
            snap.connectionState != ConnectionState.done
                ? 'Looking it up'
                : (snap.data?.toString() ?? 'Unknown'),
          ),
        ),
        if (song.duration > Duration.zero)
          InfoRow('Length', SongInfoText.length(song.duration)),
        InfoRow('Your plays', SongInfoText.plays(plays)),
        if (tally != null) ...[
          InfoRow(
            'First played',
            tally.first == null
                ? 'Before KURO kept dates'
                : SongInfoText.date(tally.first!),
          ),
          if (tally.last != null)
            InfoRow('Last played', SongInfoText.date(tally.last!)),
        ],
        InfoRow('On this phone', saved ? 'Downloaded' : 'Not downloaded'),
        FutureBuilder<AudioStreamSpec?>(
          future: _localSpec,
          builder: (context, snap) {
            final spec = activeSpec ?? snap.data;
            if (spec == null) return const SizedBox.shrink();
            final quality = spec.qualityLabel;
            final loudness = spec.loudnessDb;
            final bytes = spec.fileSizeBytes;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (spec.codec.isNotEmpty || spec.container.isNotEmpty)
                  InfoRow('Format', spec.formatLabel),
                if (quality != null) InfoRow('Audio quality', quality),
                InfoRow('Source', spec.source),
                if (loudness != null)
                  InfoRow(
                    'Loudness',
                    SongInfoText.loudness(loudness, normalized: normalized),
                  ),
                if (bytes != null && bytes > 0)
                  InfoRow('File size', SongInfoText.fileSize(bytes)),
              ],
            );
          },
        ),
      ],
    );
  }
}

/// The words of the sheet, kept pure so they can be tested.
abstract final class SongInfoText {
  static String length(Duration d) {
    final h = d.inHours, m = d.inMinutes % 60, s = d.inSeconds % 60;
    final ss = s.toString().padLeft(2, '0');
    return h > 0 ? '$h:${m.toString().padLeft(2, '0')}:$ss' : '$m:$ss';
  }

  static String plays(int count) => switch (count) {
    0 => 'Not played yet',
    1 => 'Once',
    2 => 'Twice',
    _ => '$count times',
  };

  static String date(DateTime d) => DateFormat('d MMM y').format(d);

  static String fileSize(int bytes) {
    if (bytes < 1024) return '$bytes B';
    final kb = bytes / 1024;
    if (kb < 1024) return '${kb.toStringAsFixed(1)} KB';
    return '${(kb / 1024).toStringAsFixed(1)} MB';
  }

  static String loudness(double loudnessDb, {required bool normalized}) {
    final sign = loudnessDb >= 0 ? '+' : '';
    final raw = '$sign${loudnessDb.toStringAsFixed(1)} dB';
    if (!normalized || loudnessDb <= 0) return raw;
    return '$raw · Normalized -${loudnessDb.toStringAsFixed(1)} dB';
  }
}

/// One line of the sheet: what it is on the left, the answer on the right.
class InfoRow extends StatelessWidget {
  const InfoRow(this.label, this.value, {super.key});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final kuro = context.kuro;
    return MergeSemantics(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              flex: 2,
              child: Text(
                label,
                style: TextStyle(color: kuro.inkSecondary, fontSize: 15),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              flex: 3,
              child: Text(
                value,
                textAlign: TextAlign.end,
                style: TextStyle(
                  color: kuro.ink,
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
