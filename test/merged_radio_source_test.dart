// MergedRadioSource: alternating songs, agreement between the sources, and the
// rank each source gave. Scripted sources stand in for the network.
import 'package:flutter_test/flutter_test.dart';
import 'package:kuro_music/models/radio_page.dart';
import 'package:kuro_music/models/song_model.dart';
import 'package:kuro_music/models/track_info.dart';
import 'package:kuro_music/services/merged_radio_source.dart';
import 'package:kuro_music/services/radio_queue_source.dart';
import 'package:kuro_music/services/radio_score_weights.dart';

SongModel _song(String id) => SongModel(
      id: id,
      title: 'Song $id',
      artist: 'Artist $id',
      thumbnailUrl: '',
      duration: const Duration(minutes: 3),
    );

List<SongModel> _songs(Iterable<String> ids) => ids.map(_song).toList();

class _Scripted implements RadioQueueSource {
  _Scripted(this.pages, {this.failFirst = false});

  final List<RadioPage> pages;
  final bool failFirst;
  int served = 0;

  @override
  bool get hasNext => served < pages.length;

  @override
  Future<RadioPage> initial(SongModel seed) async {
    if (failFirst) throw StateError('down');
    return pages[served++];
  }

  @override
  Future<RadioPage> nextPage() async => hasNext ? pages[served++] : const RadioPage(songs: []);
}

List<String> _ids(RadioPage page) => page.songs.map((s) => s.id).toList();

void main() {
  const weights = RadioScoreWeights();
  final seed = _song('seed');

  test('alternates between the sources and lists a shared song once', () async {
    final merged = MergedRadioSource(
      primary: _Scripted([RadioPage(songs: _songs(['a', 'b', 'c']))]),
      secondary: _Scripted([RadioPage(songs: _songs(['x', 'b', 'y']))]),
    );

    final page = await merged.initial(seed);

    expect(_ids(page), ['a', 'x', 'b', 'c', 'y']);
  });

  test('each song carries the rank its source gave it', () async {
    final merged = MergedRadioSource(
      primary: _Scripted([RadioPage(songs: _songs(['a', 'b']))]),
      secondary: _Scripted([RadioPage(songs: _songs(['x', 'y']))]),
    );

    final page = await merged.initial(seed);

    expect(page.infoFor('a')!.radioSignal, weights.rankSignal(0));
    expect(page.infoFor('b')!.radioSignal, weights.rankSignal(1));
    expect(page.infoFor('x')!.similarSignal, weights.rankSignal(0));
    expect(page.infoFor('a')!.similarSignal, 0, reason: 'a was not offered by the second source');
    expect(page.infoFor('x')!.radioSignal, 0);
  });

  test('a song both sources offer carries both ranks', () async {
    final merged = MergedRadioSource(
      primary: _Scripted([RadioPage(songs: _songs(['a', 'b']))]),
      secondary: _Scripted([RadioPage(songs: _songs(['x', 'b']))]),
    );

    final info = (await merged.initial(seed)).infoFor('b')!;

    expect(info.inBothSources, isTrue);
    expect(info.radioSignal, weights.rankSignal(1));
    expect(info.similarSignal, weights.rankSignal(1));
  });

  test('ranks keep counting across pages', () async {
    final merged = MergedRadioSource(
      primary: _Scripted([
        RadioPage(songs: _songs(['a', 'b'])),
        RadioPage(songs: _songs(['c', 'd'])),
      ]),
      secondary: _Scripted([RadioPage(songs: _songs(['x']))]),
    );

    await merged.initial(seed);
    final second = await merged.nextPage();

    expect(second.infoFor('c')!.radioSignal, weights.rankSignal(2));
    expect(second.infoFor('d')!.radioSignal, weights.rankSignal(3));
  });

  test('ranks start over when a new radio begins', () async {
    final merged = MergedRadioSource(
      primary: _Scripted([
        RadioPage(songs: _songs(['a', 'b'])),
        RadioPage(songs: _songs(['c'])),
      ]),
      secondary: _Scripted(const [], failFirst: true),
    );

    await merged.initial(seed);
    final again = await merged.initial(seed);

    expect(again.infoFor('c')!.radioSignal, weights.rankSignal(0));
  });

  test('facts from the primary win; the ranks of both sources are kept', () async {
    const labelled = TrackInfo(kind: TrackKind.officialAudio, artistOfficial: true, artistId: 'UC1');
    const other = TrackInfo(kind: TrackKind.officialVideo, artistOfficial: true);
    final merged = MergedRadioSource(
      primary: _Scripted([RadioPage(songs: _songs(['a']), info: const {'a': labelled})]),
      secondary: _Scripted([RadioPage(songs: _songs(['a']), info: const {'a': other})]),
    );

    final info = (await merged.initial(seed)).infoFor('a')!;

    expect(info.kind, TrackKind.officialAudio);
    expect(info.artistId, 'UC1');
    expect(info.inBothSources, isTrue);
  });

  test('a failing second source leaves the first one ranked on its own', () async {
    final merged = MergedRadioSource(
      primary: _Scripted([RadioPage(songs: _songs(['a', 'b']))]),
      secondary: _Scripted(const [], failFirst: true),
    );

    final page = await merged.initial(seed);

    expect(_ids(page), ['a', 'b']);
    expect(page.infoFor('a')!.radioSignal, greaterThan(0));
    expect(page.infoFor('a')!.similarSignal, 0);
  });

  test('a song with no label gets a plain record so it can still be ranked', () async {
    final merged = MergedRadioSource(
      primary: _Scripted([RadioPage(songs: _songs(['a']))]),
      secondary: _Scripted(const [], failFirst: true),
    );

    final info = (await merged.initial(seed)).infoFor('a')!;

    expect(info.kind, TrackKind.unknown);
    expect(info.durationKnown, isTrue);
  });
}
