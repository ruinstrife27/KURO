import 'dart:async';

import '../models/radio_page.dart';
import '../models/song_model.dart';
import '../models/track_info.dart';
import 'debug_log_service.dart';
import 'radio_queue_source.dart';
import 'radio_score_weights.dart';

/// Combines two sources into one. Songs alternate between them, each source's
/// own order kept, and a song that both offer appears once.
///
/// Each song is also labelled with how highly each source ranked it (position
/// in that source's list, across pages) so the scorer can rank by relevance and
/// reward songs both sources agree on.
///
/// Either source may fail without failing the merge. The secondary is also
/// dropped for a call if it takes longer than [secondaryTimeout], so a slow
/// extra source can never hold the queue back.
class MergedRadioSource implements RadioQueueSource {
  MergedRadioSource({
    required RadioQueueSource primary,
    required RadioQueueSource secondary,
    this.secondaryTimeout = const Duration(seconds: 6),
    this.weights = const RadioScoreWeights(),
  })  : _primary = primary,
        _secondary = secondary;

  final RadioQueueSource _primary;
  final RadioQueueSource _secondary;
  final Duration secondaryTimeout;
  final RadioScoreWeights weights;

  // Songs each source has delivered so far: the next one's position in its list.
  int _primaryCount = 0;
  int _secondaryCount = 0;

  @override
  bool get hasNext => _primary.hasNext || _secondary.hasNext;

  @override
  Future<RadioPage> initial(SongModel seed) async {
    _primaryCount = 0;
    _secondaryCount = 0;
    final results = await Future.wait([
      _guard(_primary, () => _primary.initial(seed)),
      _guard(_secondary, () => _secondary.initial(seed), limit: secondaryTimeout),
    ]);
    return _merge(results[0], results[1]);
  }

  @override
  Future<RadioPage> nextPage() async {
    final results = await Future.wait([
      _primary.hasNext ? _guard(_primary, _primary.nextPage) : Future.value(_empty),
      _secondary.hasNext
          ? _guard(_secondary, _secondary.nextPage, limit: secondaryTimeout)
          : Future.value(_empty),
    ]);
    return _merge(results[0], results[1]);
  }

  static const _empty = RadioPage(songs: []);

  /// Runs [call], turning a failure or a timeout into an empty page.
  Future<RadioPage> _guard(
    RadioQueueSource source,
    Future<RadioPage> Function() call, {
    Duration? limit,
  }) async {
    try {
      final pending = call();
      return await (limit == null ? pending : pending.timeout(limit));
    } catch (e) {
      DebugLogService().network('MergedRadio', '${source.runtimeType} skipped (${e.runtimeType})');
      return _empty;
    }
  }

  RadioPage _merge(RadioPage a, RadioPage b) {
    final signalsA = {
      for (var i = 0; i < a.songs.length; i++) a.songs[i].id: weights.rankSignal(_primaryCount + i),
    };
    final signalsB = {
      for (var i = 0; i < b.songs.length; i++) b.songs[i].id: weights.rankSignal(_secondaryCount + i),
    };
    _primaryCount += a.songs.length;
    _secondaryCount += b.songs.length;

    final songs = <SongModel>[];
    final seen = <String>{};
    final longest = a.songs.length > b.songs.length ? a.songs.length : b.songs.length;

    void take(SongModel song) {
      if (song.id.isNotEmpty && seen.add(song.id)) songs.add(song);
    }

    for (var i = 0; i < longest; i++) {
      if (i < a.songs.length) take(a.songs[i]);
      if (i < b.songs.length) take(b.songs[i]);
    }

    // The primary's facts win when both describe the same song; the ranks of
    // both sources are kept.
    final info = <String, TrackInfo>{};
    for (final song in songs) {
      final facts = a.info[song.id] ?? b.info[song.id] ?? TrackInfo(durationKnown: song.duration > Duration.zero);
      info[song.id] = facts.copyWith(
        radioSignal: signalsA[song.id] ?? 0,
        similarSignal: signalsB[song.id] ?? 0,
      );
    }
    return RadioPage(songs: songs, info: info);
  }
}
