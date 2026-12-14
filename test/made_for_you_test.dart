// Home's "Made for You" row: made fresh from what the listener plays, with no
// songs built in. The planner is pure; the engine is tested with the radio and
// the search replaced, so nothing is fetched.

import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:kuro_music/models/onboarding_profile.dart';
import 'package:kuro_music/models/play_counts.dart';
import 'package:kuro_music/models/song_model.dart';
import 'package:kuro_music/services/made_for_you_planner.dart';
import 'package:kuro_music/services/priority_artists.dart';
import 'package:kuro_music/services/recommendation_engine_service.dart';
import 'package:kuro_music/services/storage_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

SongModel _song(String id, String artist, {int seconds = 180}) => SongModel(
  id: id,
  title: 'Song $id',
  artist: artist,
  thumbnailUrl: '',
  duration: Duration(seconds: seconds),
);

List<String> _ids(Iterable<SongModel> songs) => [for (final s in songs) s.id];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('picking the songs to start from', () {
    test('nothing played means nothing to start from', () {
      expect(
        MadeForYouPlanner.pickSeeds(
          history: const [],
          favorites: const [],
          random: Random(1),
        ),
        isEmpty,
      );
    });

    test(
      'up to three, each by a different artist while there are enough artists',
      () {
        final history = [
          _song('a1', 'A'),
          _song('a2', 'A'),
          _song('a3', 'A'),
          _song('b1', 'B'),
          _song('b2', 'B'),
          _song('c1', 'C'),
          _song('d1', 'D'),
        ];
        for (var seed = 0; seed < 25; seed++) {
          final seeds = MadeForYouPlanner.pickSeeds(
            history: history,
            favorites: const [],
            random: Random(seed),
          );
          expect(seeds, hasLength(3));
          expect(
            {for (final s in seeds) s.artist},
            hasLength(3),
            reason: 'seed $seed',
          );
        }
      },
    );

    test('one artist with many songs still gives three starting songs', () {
      final history = [for (var i = 0; i < 6; i++) _song('a$i', 'Only')];
      final seeds = MadeForYouPlanner.pickSeeds(
        history: history,
        favorites: const [],
        random: Random(3),
      );
      expect(seeds, hasLength(3));
      expect(_ids(seeds).toSet(), hasLength(3));
    });

    test('fewer songs than seats gives what there is', () {
      final seeds = MadeForYouPlanner.pickSeeds(
        history: [_song('a', 'A'), _song('b', 'B')],
        favorites: const [],
        random: Random(1),
      );
      expect(_ids(seeds).toSet(), {'a', 'b'});
    });

    test(
      'the same random numbers give the same songs, different ones give different songs',
      () {
        final history = [
          for (var i = 0; i < 20; i++) _song('s$i', 'Artist $i'),
        ];
        List<String> pick(int seed) => _ids(
          MadeForYouPlanner.pickSeeds(
            history: history,
            favorites: const [],
            random: Random(seed),
          ),
        );
        expect(pick(7), pick(7));
        expect(
          {for (var s = 0; s < 12; s++) pick(s).join(',')}.length,
          greaterThan(3),
        );
      },
    );

    test('songs played lately and often come up more than old, rare ones', () {
      final history = [for (var i = 0; i < 20; i++) _song('s$i', 'Artist $i')];
      final counts = <String, int>{'s0': 9};
      var newest = 0, oldest = 0;
      for (var seed = 0; seed < 400; seed++) {
        final ids = _ids(
          MadeForYouPlanner.pickSeeds(
            history: history,
            favorites: const [],
            random: Random(seed),
            playCount: (id) => counts[id] ?? 1,
          ),
        );
        if (ids.contains('s0')) newest++;
        if (ids.contains('s19')) oldest++;
      }
      expect(newest, greaterThan(oldest * 2));
    });

    test(
      'a song played often but gone from the short history can still start a row',
      () {
        final seeds = <String>{};
        for (var seed = 0; seed < 60; seed++) {
          seeds.addAll(
            _ids(
              MadeForYouPlanner.pickSeeds(
                history: [_song('h', 'H')],
                favorites: const [],
                mostPlayed: [_song('old', 'Old')],
                playCount: (id) => id == 'old' ? 10 : 1,
                random: Random(seed),
              ),
            ),
          );
        }
        expect(seeds, containsAll(['h', 'old']));
      },
    );

    test('songs with no id or title are never used', () {
      final seeds = MadeForYouPlanner.pickSeeds(
        history: [
          _song('', 'A'),
          SongModel(
            id: 'x',
            title: '  ',
            artist: 'B',
            thumbnailUrl: '',
            duration: const Duration(minutes: 3),
          ),
        ],
        favorites: const [],
        random: Random(1),
      );
      expect(seeds, isEmpty);
    });
  });

  group('weaving the radios together', () {
    test('one song from each in turn', () {
      final picks = MadeForYouPlanner.compose(
        sources: [
          [_song('a1', 'A1'), _song('a2', 'A2')],
          [_song('b1', 'B1'), _song('b2', 'B2')],
          [_song('c1', 'C1')],
        ],
      );
      expect(_ids(picks), ['a1', 'b1', 'c1', 'a2', 'b2']);
    });

    test('leaves out what is excluded, repeats and songs that cannot play', () {
      final picks = MadeForYouPlanner.compose(
        sources: [
          [_song('seed', 'S'), _song('x', 'X'), _song('y', 'Y')],
          [_song('x', 'X'), _song('z', 'Z', seconds: 0), _song('w', 'W')],
        ],
        exclude: {'seed'},
        isUsable: (s) => s.duration.inSeconds > 0,
      );
      expect(_ids(picks), ['x', 'y', 'w']);
    });

    test('no more than two by one artist, and no more than the limit', () {
      final one = [for (var i = 0; i < 8; i++) _song('a$i', 'Same, Guest $i')];
      final picks = MadeForYouPlanner.compose(
        sources: [
          one,
          [for (var i = 0; i < 20; i++) _song('b$i', 'Artist $i')],
        ],
      );
      expect(picks.where((s) => s.artist.startsWith('Same')), hasLength(2));
      expect(picks, hasLength(MadeForYouPlanner.limit));
    });

    test('no sources gives nothing', () {
      expect(MadeForYouPlanner.compose(sources: const []), isEmpty);
      expect(MadeForYouPlanner.compose(sources: [const []]), isEmpty);
    });
  });

  group('the searches that fill up', () {
    test('nothing for a listener with no plays and no introduction picks', () {
      expect(
        MadeForYouPlanner.fallbackQueries(seeds: const [], profile: null),
        isEmpty,
      );
      expect(
        MadeForYouPlanner.fallbackQueries(
          seeds: const [],
          profile: OnboardingProfile.empty,
        ),
        isEmpty,
      );
    });

    test(
      'the picks from the introduction are searched when there are no plays',
      () {
        final queries = MadeForYouPlanner.fallbackQueries(
          seeds: const [],
          profile: const OnboardingProfile(
            genres: [],
            artists: ['Air'],
            moods: [],
          ),
        );
        expect(queries, contains('Air popular songs'));
      },
    );

    test(
      'the artists of the starting songs come first, none of them built in',
      () {
        final queries = MadeForYouPlanner.fallbackQueries(
          seeds: [
            _song('1', 'Rex, Guest'),
            _song('2', 'Mira'),
            _song('3', 'rex'),
          ],
          profile: const OnboardingProfile(
            genres: [],
            artists: ['Air'],
            moods: [],
          ),
        );
        expect(queries.take(2), ['Rex popular songs', 'Mira popular songs']);
        final builtIn = {
          for (final a in PriorityArtists.all) '${a.name} popular songs',
        };
        expect(queries.where(builtIn.contains), isEmpty);
        expect(queries, isNot(contains('popular music songs 2026')));
      },
    );
  });

  group('RecommendationEngineService.getQuickPicks', () {
    late RecommendationEngineService engine;
    late List<String> radioCalls;
    late List<String> searchCalls;

    Future<void> listener({
      List<SongModel> history = const [],
      List<SongModel> favorites = const [],
    }) async {
      final storage = StorageService();
      await storage.saveHistory(history);
      await storage.saveFavorites(favorites);
      final counts = PlayCounts();
      for (final s in history) {
        counts.record(s);
      }
      await storage.savePlayCounts(counts);
    }

    setUp(() {
      SharedPreferences.setMockInitialValues({});
      StorageService().resetForTesting();
      engine = RecommendationEngineService();
      radioCalls = [];
      searchCalls = [];
      engine.radioSongsOverride = (id) async {
        radioCalls.add(id);
        return [
          _song(id, 'Seed of $id'),
          for (var i = 0; i < 6; i++) _song('$id-r$i', 'Radio ${id}_$i'),
        ];
      };
      engine.searchOverride = (query) async {
        searchCalls.add(query);
        return [
          for (var i = 0; i < 4; i++)
            _song(
              'q${searchCalls.length}-$i',
              'Found ${searchCalls.length}_$i',
            ),
        ];
      };
      addTearDown(() {
        engine.radioSongsOverride = null;
        engine.searchOverride = null;
      });
    });

    test(
      'a listener with nothing yet gets an empty row and nothing is fetched',
      () async {
        expect(await engine.getQuickPicks(), isEmpty);
        expect(radioCalls, isEmpty);
        expect(searchCalls, isEmpty);
      },
    );

    test('is made from the radios of songs the listener plays', () async {
      await listener(
        history: [for (var i = 0; i < 8; i++) _song('h$i', 'Artist $i')],
      );
      final picks = await engine.getQuickPicks();

      expect(radioCalls, hasLength(MadeForYouPlanner.seedCount));
      expect(radioCalls.every((id) => id.startsWith('h')), isTrue);
      expect(picks, isNotEmpty);
      expect(picks.length, lessThanOrEqualTo(MadeForYouPlanner.limit));
      expect(
        picks.every((s) => radioCalls.any((id) => s.id.startsWith('$id-'))),
        isTrue,
        reason:
            'only what the radios gave, none of the starting songs themselves',
      );
      expect(searchCalls, isEmpty, reason: 'the radios gave enough');
    });

    test('leaves out what was just heard and what is already liked', () async {
      final history = [for (var i = 0; i < 4; i++) _song('h$i', 'Artist $i')];
      await listener(
        history: history,
        favorites: [_song('h0-r0', 'Liked one')],
      );
      engine.radioSongsOverride = (id) async => [
        _song(id, 'Seed'),
        _song('h0-r0', 'Liked one'),
        _song('h1', 'Artist 1'),
        _song('fresh-$id', 'Fresh $id'),
      ];
      final picks = await engine.getQuickPicks();
      final ids = _ids(picks);
      expect(ids, isNot(contains('h0-r0')), reason: 'already liked');
      expect(
        ids.where((id) => id.startsWith('h') && !id.startsWith('h0-')),
        isEmpty,
        reason: 'just heard, or a starting song',
      );
      expect(ids.where((id) => id.startsWith('fresh-')), isNotEmpty);
    });

    test('differs between visits for a listener with many songs', () async {
      await listener(
        history: [for (var i = 0; i < 30; i++) _song('h$i', 'Artist $i')],
      );
      final seen = <String>{};
      for (var i = 0; i < 8; i++) {
        radioCalls.clear();
        await engine.getQuickPicks();
        seen.add(([...radioCalls]..sort()).join(','));
      }
      expect(seen.length, greaterThan(1));
    });

    test('searches the artists when the radios give too little', () async {
      await listener(history: [_song('h0', 'Rex'), _song('h1', 'Mira')]);
      engine.radioSongsOverride = (id) async => throw StateError('offline');
      final picks = await engine.getQuickPicks();
      expect(searchCalls, isNotEmpty);
      expect(
        searchCalls.first,
        anyOf('Rex popular songs', 'Mira popular songs'),
      );
      expect(picks, isNotEmpty);
      expect(_ids(picks), everyElement(startsWith('q')));
    });

    test(
      'when nothing can be fetched the row is empty, not filled with built-in songs',
      () async {
        await listener(
          history: [
            _song('h0', 'Rex'),
            _song('h1', 'Mira'),
            _song('h2', 'Air'),
          ],
        );
        engine.radioSongsOverride = (id) async => throw StateError('offline');
        engine.searchOverride = (query) async => throw StateError('offline');
        expect(await engine.getQuickPicks(), isEmpty);
      },
    );

    test(
      'a listener who only made introduction picks gets those searched',
      () async {
        await StorageService().saveOnboardingProfile(
          const OnboardingProfile(genres: [], artists: ['Air'], moods: []),
        );
        final picks = await engine.getQuickPicks();
        expect(radioCalls, isEmpty);
        expect(searchCalls, contains('Air popular songs'));
        expect(picks, isNotEmpty);
      },
    );
  });
}
