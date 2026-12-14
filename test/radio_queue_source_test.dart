// Tests for the radio source chain: fallback order, de-duplication and paging.
import 'package:flutter_test/flutter_test.dart';
import 'package:kuro_music/models/radio_page.dart';
import 'package:kuro_music/models/song_model.dart';
import 'package:kuro_music/models/track_info.dart';
import 'package:kuro_music/services/radio_queue_source.dart';

SongModel _song(String id, {Duration duration = const Duration(minutes: 3)}) => SongModel(
      id: id,
      title: 'Song $id',
      artist: 'Artist $id',
      thumbnailUrl: '',
      duration: duration,
    );

/// A source that plays back scripted pages, or throws when told to.
class _ScriptedSource implements RadioQueueSource {
  _ScriptedSource({this.initialPage, this.pages = const [], this.failInitial = false});

  final RadioPage? initialPage;
  final List<RadioPage> pages;
  final bool failInitial;
  int initialCalls = 0;
  int pageCalls = 0;

  @override
  bool get hasNext => pageCalls < pages.length;

  @override
  Future<RadioPage> initial(SongModel seed) async {
    initialCalls++;
    if (failInitial) throw Exception('boom');
    return initialPage ?? const RadioPage(songs: []);
  }

  @override
  Future<RadioPage> nextPage() async {
    if (!hasNext) return const RadioPage(songs: []);
    return pages[pageCalls++];
  }
}

RadioPage _page(List<String> ids, {String? next}) =>
    RadioPage(songs: ids.map(_song).toList(), continuation: next);

List<String> _ids(RadioPage page) => page.songs.map((s) => s.id).toList();

void main() {
  final seed = _song('seed');

  group('ChainedRadioSource.initial', () {
    test('uses the first source and removes the seed from its list', () async {
      final primary = _ScriptedSource(initialPage: _page(['seed', 'a', 'b']));
      final backup = _ScriptedSource(initialPage: _page(['z']));
      final chain = ChainedRadioSource([primary, backup]);

      final page = await chain.initial(seed);

      expect(_ids(page), ['a', 'b']);
      expect(backup.initialCalls, 0);
    });

    test('falls through when the first source throws', () async {
      final chain = ChainedRadioSource([
        _ScriptedSource(failInitial: true),
        _ScriptedSource(initialPage: _page(['x', 'y'])),
      ]);
      expect(_ids(await chain.initial(seed)), ['x', 'y']);
    });

    test('falls through when the first source only returns the seed', () async {
      final chain = ChainedRadioSource([
        _ScriptedSource(initialPage: _page(['seed'])),
        _ScriptedSource(initialPage: _page(['x'])),
      ]);
      expect(_ids(await chain.initial(seed)), ['x']);
    });

    test('returns an empty page when every source fails', () async {
      final chain = ChainedRadioSource([
        _ScriptedSource(failInitial: true),
        _ScriptedSource(initialPage: _page([])),
      ]);
      final page = await chain.initial(seed);
      expect(page.isEmpty, isTrue);
      expect(chain.hasNext, isFalse);
    });

    test('keeps the info of the songs it keeps and drops the rest', () async {
      const official = TrackInfo(kind: TrackKind.officialAudio, artistOfficial: true, artistId: 'UC1');
      final chain = ChainedRadioSource([
        _ScriptedSource(
          initialPage: RadioPage(
            songs: [_song('a'), _song('a'), _song('b', duration: Duration.zero), _song('c')],
            info: const {'a': official, 'b': official, 'c': TrackInfo(kind: TrackKind.userUpload)},
          ),
        ),
      ]);

      final page = await chain.initial(seed);

      expect(_ids(page), ['a', 'c']);
      expect(page.infoFor('a'), same(official));
      expect(page.infoFor('c')!.kind, TrackKind.userUpload);
      expect(page.infoFor('b'), isNull);
    });

    test('later pages keep their info too', () async {
      final chain = ChainedRadioSource([
        _ScriptedSource(
          initialPage: _page(['a']),
          pages: [
            RadioPage(songs: [_song('b')], info: const {'b': TrackInfo(kind: TrackKind.officialVideo)}),
          ],
        ),
      ]);
      await chain.initial(seed);

      final next = await chain.nextPage();

      expect(next.infoFor('b')!.kind, TrackKind.officialVideo);
    });

    test('drops duplicates and songs without a duration', () async {
      final chain = ChainedRadioSource([
        _ScriptedSource(
          initialPage: RadioPage(songs: [
            _song('a'),
            _song('a'),
            _song('', duration: const Duration(minutes: 3)),
            _song('b', duration: Duration.zero),
            _song('c'),
          ]),
        ),
      ]);
      expect(_ids(await chain.initial(seed)), ['a', 'c']);
    });
  });

  group('ChainedRadioSource.nextPage', () {
    test('keeps paging from the source that worked and never repeats a song', () async {
      final primary = _ScriptedSource(
        initialPage: _page(['a', 'b'], next: 't1'),
        pages: [
          _page(['b', 'c'], next: 't2'),
          _page(['d']),
        ],
      );
      final chain = ChainedRadioSource([primary, _ScriptedSource(initialPage: _page(['z']))]);

      await chain.initial(seed);
      expect(chain.hasNext, isTrue);
      expect(_ids(await chain.nextPage()), ['c']);
      expect(_ids(await chain.nextPage()), ['d']);
      expect(chain.hasNext, isFalse);
      expect((await chain.nextPage()).isEmpty, isTrue);
    });

    test('skips a page made only of repeats and returns the next one', () async {
      final primary = _ScriptedSource(
        initialPage: _page(['a', 'b']),
        pages: [
          _page(['a', 'b']),
          _page(['c']),
        ],
      );
      final chain = ChainedRadioSource([primary]);

      await chain.initial(seed);
      expect(_ids(await chain.nextPage()), ['c']);
    });

    test('gives up after a few all-repeat pages instead of looping forever', () async {
      final primary = _ScriptedSource(
        initialPage: _page(['a']),
        pages: List.generate(10, (_) => _page(['a'])),
      );
      final chain = ChainedRadioSource([primary]);

      await chain.initial(seed);
      final page = await chain.nextPage();

      expect(page.isEmpty, isTrue);
      expect(primary.pageCalls, 3);
      expect(chain.hasNext, isTrue, reason: 'more pages exist, a later call may find new songs');
    });

    test('is empty before initial() has run', () async {
      final chain = ChainedRadioSource([_ScriptedSource(initialPage: _page(['a']))]);
      expect((await chain.nextPage()).isEmpty, isTrue);
    });

    test('starting a new session forgets the old one', () async {
      final chain = ChainedRadioSource([
        _ScriptedSource(initialPage: _page(['a'])),
      ]);
      expect(_ids(await chain.initial(seed)), ['a']);
      expect(_ids(await chain.initial(seed)), ['a']);
    });
  });

  group('SimilarSongsRadioSource', () {
    test('returns the loaded list once and has no more pages', () async {
      final source = SimilarSongsRadioSource(loader: (s) async => [_song('p'), _song('q')]);
      expect(_ids(await source.initial(seed)), ['p', 'q']);
      expect(source.hasNext, isFalse);
      expect((await source.nextPage()).isEmpty, isTrue);
    });
  });
}
