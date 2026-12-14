// Ranking of radio candidates: the score's parts, the weighted draw (strong
// first, never identical every time, no artist twice in a row) and that caps
// keep the better songs. Randomness is seeded, so every run is repeatable.
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:kuro_music/models/radio_page.dart';
import 'package:kuro_music/models/song_model.dart';
import 'package:kuro_music/models/track_info.dart';
import 'package:kuro_music/services/curated_radio_source.dart';
import 'package:kuro_music/services/curation_policy.dart';
import 'package:kuro_music/services/radio_queue_source.dart';
import 'package:kuro_music/services/radio_score_weights.dart';
import 'package:kuro_music/services/radio_scorer.dart';
import 'package:kuro_music/services/taste_profile.dart';

SongModel _song(String id, {String? artist}) => SongModel(
      id: id,
      title: 'Song $id',
      artist: artist ?? 'Artist $id',
      thumbnailUrl: '',
      duration: const Duration(minutes: 3),
    );

TrackInfo _info({double radio = 0, double similar = 0}) => TrackInfo(
      kind: TrackKind.officialAudio,
      artistOfficial: true,
      radioSignal: radio,
      similarSignal: similar,
    );

RadioPage _page(Map<SongModel, TrackInfo> entries) =>
    RadioPage(songs: entries.keys.toList(), info: {for (final e in entries.entries) e.key.id: e.value});

List<String> _ids(RadioPage page) => page.songs.map((s) => s.id).toList();

class _Inner implements RadioQueueSource {
  _Inner(this.first);
  final RadioPage first;

  @override
  bool get hasNext => false;

  @override
  Future<RadioPage> initial(SongModel seed) async => first;

  @override
  Future<RadioPage> nextPage() async => const RadioPage(songs: []);
}

void main() {
  const weights = RadioScoreWeights();

  group('weights', () {
    test('the three relevance weights add up to one', () {
      expect(weights.radio + weights.similarArtist + weights.taste, closeTo(1.0, 1e-9));
    });

    test('the rank signal starts at 1 and falls with position', () {
      expect(weights.rankSignal(0), 1.0);
      expect(weights.rankSignal(25), closeTo(0.5, 1e-9));
      expect(weights.rankSignal(10), greaterThan(weights.rankSignal(11)));
      expect(weights.rankSignal(500), greaterThan(0));
    });
  });

  group('score', () {
    final scorer = RadioScorer(random: Random(1));
    final song = _song('a');

    test('radio only, similar only', () {
      expect(scorer.baseScore(song, _info(radio: 1)), closeTo(0.50, 1e-9));
      expect(scorer.baseScore(song, _info(similar: 1)), closeTo(0.30, 1e-9));
    });

    test('a song both sources offer gets the agreement bonus', () {
      final both = scorer.baseScore(song, _info(radio: 1, similar: 1));
      expect(both, closeTo(0.50 + 0.30 + 0.15, 1e-9));
    });

    test('a liked artist adds to the score', () {
      final liked = RadioScorer(
        taste: const TasteProfile(artistAffinity: {'artist a': 1.0}),
        random: Random(1),
      );
      expect(liked.baseScore(song, _info(radio: 0.5)) - scorer.baseScore(song, _info(radio: 0.5)), closeTo(0.20, 1e-9));
    });

    test('skips and a recent play lower it; skips stop counting at the cap', () {
      const taste = TasteProfile(artistSkips: {'artist a': 10}, recentIds: {'a'});
      final penalised = RadioScorer(taste: taste, random: Random(1));
      final plain = scorer.baseScore(song, _info(radio: 1));

      expect(
        plain - penalised.baseScore(song, _info(radio: 1)),
        closeTo(weights.skipPenalty * weights.maxCountedSkips + weights.recentPenalty, 1e-9),
      );
    });

    test('jitter stays within its size', () {
      final noisy = RadioScorer(random: Random(3));
      for (var i = 0; i < 200; i++) {
        final delta = noisy.score(song, _info(radio: 1)) - 0.5;
        expect(delta.abs(), lessThanOrEqualTo(weights.jitter + 1e-9));
      }
    });
  });

  group('ranking a page', () {
    test('a page without any source rank is returned as it came', () {
      final page = RadioPage(songs: [_song('a'), _song('b'), _song('c')], info: {'a': _info(), 'b': _info()});
      expect(identical(RadioScorer(random: Random(1)).rank(page), page), isTrue);
    });

    test('keeps every song once, plus the page info and continuation', () {
      final page = RadioPage(
        songs: [for (var i = 0; i < 30; i++) _song('s$i')],
        continuation: 'next-token',
        info: {for (var i = 0; i < 30; i++) 's$i': _info(radio: weights.rankSignal(i))},
      );

      final ranked = RadioScorer(random: Random(2)).rank(page);

      expect(_ids(ranked).toSet(), _ids(page).toSet());
      expect(ranked.songs, hasLength(30));
      expect(ranked.continuation, 'next-token');
      expect(ranked.info, page.info);
    });

    test('is repeatable with the same random, and not always the same with another', () {
      final page = RadioPage(
        songs: [for (var i = 0; i < 25; i++) _song('s$i')],
        info: {for (var i = 0; i < 25; i++) 's$i': _info(radio: weights.rankSignal(i))},
      );

      final again = [for (var i = 0; i < 2; i++) _ids(RadioScorer(random: Random(7)).rank(page))];
      expect(again[0], again[1]);

      final orders = {for (var seed = 0; seed < 20; seed++) _ids(RadioScorer(random: Random(seed)).rank(page)).join(',')};
      expect(orders.length, greaterThan(10), reason: 'the same seed song must not always give one queue');
    });

    test('strong songs come first on average, weak ones last', () {
      final page = RadioPage(
        songs: [for (var i = 0; i < 20; i++) _song('s$i')],
        info: {for (var i = 0; i < 20; i++) 's$i': _info(radio: weights.rankSignal(i * 3))},
      );
      var topAverage = 0.0, bottomAverage = 0.0;
      const runs = 200;
      for (var seed = 0; seed < runs; seed++) {
        final order = _ids(RadioScorer(random: Random(seed)).rank(page));
        topAverage += [0, 1, 2].map((i) => order.indexOf('s$i')).reduce((a, b) => a + b) / 3;
        bottomAverage += [17, 18, 19].map((i) => order.indexOf('s$i')).reduce((a, b) => a + b) / 3;
      }
      expect(topAverage / runs, lessThan(8));
      expect(bottomAverage / runs, greaterThan(11));
    });

    test('songs both sources agree on rank ahead of equally ranked single-source songs', () {
      final page = RadioPage(
        songs: [for (var i = 0; i < 12; i++) _song('s$i')],
        info: {
          for (var i = 0; i < 12; i++) 's$i': i < 3 ? _info(radio: 0.5, similar: 0.5) : _info(radio: 0.5),
        },
      );
      var agreed = 0.0;
      for (var seed = 0; seed < 200; seed++) {
        final order = _ids(RadioScorer(random: Random(seed)).rank(page));
        agreed += [0, 1, 2].map((i) => order.indexOf('s$i')).reduce((a, b) => a + b) / 3;
      }
      expect(agreed / 200, lessThan(4.5), reason: 'mean slot of the agreed songs; an even draw gives 5.5');
    });

    test('a liked artist rises when everything else is equal', () {
      final page = RadioPage(
        songs: [for (var i = 0; i < 12; i++) _song('s$i')],
        info: {for (var i = 0; i < 12; i++) 's$i': _info(radio: 0.5)},
      );
      const taste = TasteProfile(artistAffinity: {'artist s11': 1.0});
      var slot = 0.0;
      for (var seed = 0; seed < 200; seed++) {
        slot += _ids(RadioScorer(taste: taste, random: Random(seed)).rank(page)).indexOf('s11');
      }
      expect(slot / 200, lessThan(4.5), reason: 'an even draw gives 5.5');
    });

    test('an artist is not played twice in a row while another remains', () {
      final songs = [
        for (var i = 0; i < 5; i++) _song('a$i', artist: 'A'),
        for (var i = 0; i < 5; i++) _song('b$i', artist: 'B'),
        for (var i = 0; i < 5; i++) _song('c$i', artist: 'C'),
      ];
      final page = RadioPage(songs: songs, info: {for (final s in songs) s.id: _info(radio: 0.5)});

      for (var seed = 0; seed < 100; seed++) {
        final ranked = RadioScorer(random: Random(seed)).rank(page).songs;
        for (var i = 1; i < ranked.length; i++) {
          expect(ranked[i].artist == ranked[i - 1].artist, isFalse, reason: 'seed $seed, slot $i');
        }
      }
    });

    test('when only one artist is left it still plays them', () {
      final songs = [for (var i = 0; i < 4; i++) _song('a$i', artist: 'Solo')];
      final page = RadioPage(songs: songs, info: {for (final s in songs) s.id: _info(radio: 0.5)});

      expect(RadioScorer(random: Random(1)).rank(page).songs, hasLength(4));
    });
  });

  group('inside the curated source', () {
    test('when an artist cap bites, the better scored songs are the ones kept', () async {
      final big = [for (var i = 0; i < 6; i++) _song('big$i', artist: 'Big')];
      final fillers = [for (var i = 0; i < 6; i++) _song('f$i')];
      final entries = <SongModel, TrackInfo>{
        // Three strong songs, then three weak ones, all by the same artist.
        for (var i = 0; i < 6; i++) big[i]: _info(radio: i < 3 ? 1.0 : 0.05),
        for (final f in fillers) f: _info(radio: 0.6),
      };

      var strongKept = 0;
      const runs = 60;
      for (var seed = 0; seed < runs; seed++) {
        final source = CuratedRadioSource(
          inner: _Inner(_page(entries)),
          policy: () async => const CurationPolicy(),
          random: Random(seed),
        );
        final ids = _ids(await source.initial(_song('seed')));
        final kept = ids.where((id) => id.startsWith('big')).toSet();
        expect(kept, hasLength(3), reason: 'the cap of three holds');
        if (kept.containsAll({'big0', 'big1', 'big2'})) strongKept++;
      }
      expect(strongKept, greaterThanOrEqualTo(runs * 0.9));
    });

    test('a source that gives no ranks keeps its own order', () async {
      final songs = [for (var i = 0; i < 8; i++) _song('s$i')];
      final source = CuratedRadioSource(
        inner: _Inner(RadioPage(songs: songs, info: {for (final s in songs) s.id: _info()})),
        policy: () async => const CurationPolicy(),
        random: Random(1),
      );

      expect(_ids(await source.initial(_song('seed'))), [for (var i = 0; i < 8; i++) 's$i']);
    });

    test('listening history decides ties', () async {
      final songs = [for (var i = 0; i < 12; i++) _song('s$i')];
      var likedSlot = 0.0;
      for (var seed = 0; seed < 100; seed++) {
        final source = CuratedRadioSource(
          inner: _Inner(RadioPage(songs: songs, info: {for (final s in songs) s.id: _info(radio: 0.5)})),
          policy: () async => const CurationPolicy(),
          taste: () async => TasteProfile.fromLibrary(favorites: [_song('x', artist: 'Artist s11')]),
          random: Random(seed),
        );
        likedSlot += _ids(await source.initial(_song('seed'))).indexOf('s11');
      }
      expect(likedSlot / 100, lessThan(5.5));
    });

    test('songs played a moment ago do not come back in the queue', () async {
      final songs = [for (var i = 0; i < 6; i++) _song('s$i')];
      final source = CuratedRadioSource(
        inner: _Inner(RadioPage(songs: songs, info: {for (final s in songs) s.id: _info(radio: 0.5)})),
        policy: () async => const CurationPolicy(),
        taste: () async => TasteProfile.fromLibrary(history: [songs[0], songs[3]]),
        random: Random(1),
      );

      final ids = _ids(await source.initial(_song('seed')));

      expect(ids, isNot(contains('s0')));
      expect(ids, isNot(contains('s3')));
      expect(ids, hasLength(4));
    });

    test('a taste lookup that fails does not stop the queue', () async {
      final songs = [for (var i = 0; i < 5; i++) _song('s$i')];
      final source = CuratedRadioSource(
        inner: _Inner(RadioPage(songs: songs, info: {for (final s in songs) s.id: _info(radio: 0.5)})),
        policy: () async => const CurationPolicy(),
        taste: () async => throw StateError('storage unavailable'),
        random: Random(1),
      );

      expect(_ids(await source.initial(_song('seed'))), hasLength(5));
    });
  });

  group('taste profile', () {
    test('favourites count a point, plays half a point, three points is full', () {
      final profile = TasteProfile.fromLibrary(
        favorites: [_song('1', artist: 'Laufey'), _song('2', artist: 'Laufey'), _song('3', artist: 'Laufey')],
        history: [_song('4', artist: 'keshi'), _song('5', artist: 'Keshi')],
      );

      expect(profile.affinityFor(_song('x', artist: 'laufey')), 1.0);
      expect(profile.affinityFor(_song('x', artist: 'KESHI')), closeTo(1.0 / 3.0, 1e-9));
      expect(profile.affinityFor(_song('x', artist: 'Nobody')), 0);
    });

    test('a credited second artist does not count for the first', () {
      final profile = TasteProfile.fromLibrary(favorites: [_song('1', artist: 'Daniel Caesar, H.E.R.')]);

      expect(profile.affinityFor(_song('x', artist: 'daniel caesar')), greaterThan(0));
      expect(profile.affinityFor(_song('x', artist: 'H.E.R.')), 0);
    });

    test('the very newest plays are kept out of a radio, in play order', () {
      final history = [for (var i = 0; i < 40; i++) _song('h$i')];
      final profile = TasteProfile.fromLibrary(history: history);

      expect(profile.avoidIds, {for (var i = 0; i < TasteProfile.avoidWindow; i++) 'h$i'});
      expect(profile.avoidIds.length, lessThan(profile.recentIds.length));
    });

    test('only the newest history entries count as recent', () {
      final history = [for (var i = 0; i < 40; i++) _song('h$i')];
      final profile = TasteProfile.fromLibrary(history: history);

      expect(profile.playedRecently(history.first), isTrue);
      expect(profile.playedRecently(history.last), isFalse);
    });
  });
}
