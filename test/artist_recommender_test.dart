import 'package:flutter_test/flutter_test.dart';
import 'package:kuro_music/models/artist_profile.dart';
import 'package:kuro_music/models/artist_suggestion.dart';
import 'package:kuro_music/models/followed_artist.dart';
import 'package:kuro_music/models/song_model.dart';
import 'package:kuro_music/services/artist_key.dart';
import 'package:kuro_music/services/artist_recommend_weights.dart';
import 'package:kuro_music/services/artist_recommender.dart';
import 'package:kuro_music/services/taste_profile.dart';

SongModel _song(String id, String artist) => SongModel(
      id: id,
      title: 'Song $id',
      artist: artist,
      thumbnailUrl: '',
      duration: const Duration(minutes: 3),
    );

SimilarArtist _sim(String name, {String? id}) => SimilarArtist(name: name, browseId: id ?? 'UC_$name');

TasteProfile _taste(Map<String, double> affinity, {Map<String, int> skips = const {}}) =>
    TasteProfile(artistAffinity: affinity, artistSkips: skips);

ListenedArtist _seed(String name, double weight) =>
    ListenedArtist(key: name.toLowerCase(), name: name, songId: 'song_$name', weight: weight);

List<String> _names(List<ArtistSuggestion> s) => s.map((e) => e.name).toList();

void main() {
  group('pickSeeds', () {
    List<ListenedArtist> pick(
      List<SongModel> history, {
      List<SongModel> favorites = const [],
      Map<String, int> skips = const {},
      ArtistRecommendWeights weights = const ArtistRecommendWeights(),
    }) =>
        ArtistRecommender.pickSeeds(
          favorites: favorites,
          history: history,
          taste: TasteProfile.fromLibrary(favorites: favorites, history: history, skips: skips),
          weights: weights,
        );

    test('is empty with no listening', () {
      expect(pick(const []), isEmpty);
    });

    test('ranks by affinity, then by how recently the artist was played', () {
      final seeds = pick([
        _song('1', 'Newer'), // 1 play, most recent
        _song('2', 'Often'),
        _song('3', 'Often'),
        _song('4', 'Older'), // 1 play, oldest
      ]);
      expect(seeds.map((s) => s.name), ['Often', 'Newer', 'Older']);
    });

    test('a favourite outweighs one play', () {
      final seeds = pick([_song('1', 'Played')], favorites: [_song('2', 'Loved')]);
      expect(seeds.first.name, 'Loved');
    });

    test('carries a song id of the newest play and the artist as first credited', () {
      final seeds = pick([_song('new', 'Duo One, Duo Two'), _song('old', 'Duo One')]);
      expect(seeds.single.name, 'Duo One');
      expect(seeds.single.key, 'duo one');
      expect(seeds.single.songId, 'new');
    });

    test('leaves out artists skipped too often', () {
      final seeds = pick([_song('1', 'Skipped'), _song('2', 'Fine')], skips: {'skipped': 3});
      expect(seeds.map((s) => s.name), ['Fine']);
    });

    test('leaves out artists below the minimum affinity and respects the seed count', () {
      final history = [for (var i = 0; i < 10; i++) _song('s$i', 'Artist $i')];
      expect(pick(history, weights: const ArtistRecommendWeights(seedCount: 3)).length, 3);
      expect(pick(history, weights: const ArtistRecommendWeights(minSeedAffinity: 0.9)), isEmpty);
    });

    test('ignores songs with no artist', () {
      expect(pick([_song('1', ''), _song('2', '  ')]), isEmpty);
    });

    group('seats for recent listening and a rotation', () {
      // Eight artists the listener loves: three favourites each, so every one
      // is at full affinity and would fill the seats for good.
      final loved = [
        for (var a = 0; a < 8; a++)
          for (var i = 0; i < 3; i++) _song('f${a}_$i', 'Loved $a'),
      ];

      List<ListenedArtist> seedsFor(
        List<SongModel> history, {
        int rotation = 0,
        Map<String, int> skips = const {},
      }) =>
          ArtistRecommender.pickSeeds(
            favorites: loved,
            history: history,
            taste: TasteProfile.fromLibrary(favorites: loved, history: history, skips: skips),
            rotation: rotation,
          );

      Set<String> names(List<ListenedArtist> seeds) => seeds.map((s) => s.name).toSet();

      test('an artist played just now gets a seat even though loved artists fill the rest', () {
        final seeds = seedsFor([_song('n1', 'Fresh')]);
        expect(seeds, hasLength(6));
        expect(names(seeds), contains('Fresh'));
      });

      test('the three played last each get a seat, newest first among equals', () {
        final seeds = seedsFor([
          _song('a', 'One'),
          _song('b', 'Two'),
          _song('c', 'Three'),
          _song('d', 'Four'),
        ]);
        expect(names(seeds), containsAll(['One', 'Two', 'Three']));
        expect(names(seeds), isNot(contains('Four')), reason: 'only three seats go to recent plays');
        expect(seeds, hasLength(6));
      });

      test('the same artist played again and again takes one seat, not three', () {
        final seeds = seedsFor([for (var i = 0; i < 5; i++) _song('p$i', 'Repeat')]);
        expect(seeds.where((s) => s.name == 'Repeat'), hasLength(1));
        expect(seeds, hasLength(6));
      });

      test('an artist skipped too often is not given a recent seat', () {
        final seeds = seedsFor([_song('n1', 'Fresh')], skips: {'fresh': 3});
        expect(names(seeds), isNot(contains('Fresh')));
      });

      test('the strongest artist keeps a seat every day, the others change', () {
        final days = [for (var d = 0; d < 7; d++) names(seedsFor([_song('n1', 'Fresh')], rotation: d))];
        // "Loved 0" comes first among the equals: it is the strongest.
        expect(days.every((d) => d.contains('Loved 0')), isTrue);
        expect(days.toSet().length, greaterThan(1), reason: 'not the same row every day');
      });

      test('the same day always gives the same seeds', () {
        final a = seedsFor([_song('n1', 'Fresh')], rotation: 41).map((s) => s.key).toList();
        final b = seedsFor([_song('n1', 'Fresh')], rotation: 41).map((s) => s.key).toList();
        expect(a, b);
      });

      test('a day number below zero still works', () {
        expect(seedsFor([_song('n1', 'Fresh')], rotation: -3), hasLength(6));
      });

      test('listening to somebody new changes the signature', () {
        final before = ArtistRecommender.signature(seedsFor([_song('n1', 'Fresh')]));
        final after = ArtistRecommender.signature(seedsFor([_song('n2', 'Another'), _song('n1', 'Fresh')]));
        expect(after, isNot(before));
      });

      test('with fewer artists than seats, all of them are used', () {
        final seeds = pick([_song('1', 'A'), _song('2', 'B')]);
        expect(names(seeds), {'A', 'B'});
      });
    });

    List<ListenedArtist> pickWith(List<FollowedArtist> followed, List<SongModel> history) =>
        ArtistRecommender.pickSeeds(
          favorites: const [],
          history: history,
          followed: followed,
          taste: TasteProfile.fromLibrary(
            history: history,
            followedKeys: [for (final f in followed) primaryArtistKey(f.name)],
          ),
        );

    test('a followed artist is a seed even with no songs, carrying their page id', () {
      final seeds = pickWith(const [FollowedArtist(browseId: 'UC_AIR', name: 'Air')], const []);
      expect(seeds, hasLength(1));
      expect(seeds.single.name, 'Air');
      expect(seeds.single.browseId, 'UC_AIR');
      expect(seeds.single.songId, isEmpty);
    });

    test('following an artist the listener plays keeps their song and adds the page id', () {
      final seeds = pickWith(
        const [FollowedArtist(browseId: 'UC_REX', name: 'Rex')],
        [_song('r1', 'Rex')],
      );
      expect(seeds.single.songId, 'r1');
      expect(seeds.single.browseId, 'UC_REX');
    });

    test('a followed artist outranks one that was only played twice', () {
      final seeds = pickWith(
        const [FollowedArtist(browseId: 'UC_AIR', name: 'Air')],
        [_song('r1', 'Rex'), _song('r2', 'Rex')],
      );
      expect(seeds.map((s) => s.name), ['Air', 'Rex']);
    });
  });

  group('samePerson', () {
    test('matches the same artist however it is written', () {
      expect(ArtistRecommender.samePerson('rex orange county', 'Rex Orange County'), isTrue);
      expect(ArtistRecommender.samePerson('the weeknd', 'Weeknd'), isTrue);
      expect(ArtistRecommender.samePerson('a\$ap rocky', 'A\$AP Rocky'), isTrue);
      expect(ArtistRecommender.samePerson('beyoncé', 'Beyoncé'), isTrue);
      expect(ArtistRecommender.samePerson('sigur rós', 'Sigur Rós'), isTrue);
    });

    test('does not match a different artist, such as a fan channel', () {
      expect(ArtistRecommender.samePerson('7clouds', 'Air Supply'), isFalse);
      expect(ArtistRecommender.samePerson('some uploader', 'Rex Orange County'), isFalse);
    });

    test('never matches empty names', () {
      expect(ArtistRecommender.samePerson('', 'Anyone'), isFalse);
      expect(ArtistRecommender.samePerson('anyone', '  '), isFalse);
      expect(ArtistRecommender.samePerson('!!!', '???'), isFalse);
    });
  });

  group('signature', () {
    test('does not depend on order and changes with the artists', () {
      final a = _seed('A', 0.5), b = _seed('B', 0.5), c = _seed('C', 0.5);
      expect(ArtistRecommender.signature([a, b]), ArtistRecommender.signature([b, a]));
      expect(ArtistRecommender.signature([a, b]), isNot(ArtistRecommender.signature([a, c])));
      expect(ArtistRecommender.signature(const []), '');
    });
  });

  group('rank', () {
    const weights = ArtistRecommendWeights();

    List<ArtistSuggestion> rank(
      List<ListenedArtist> seeds,
      Map<String, List<SimilarArtist>> similar, {
      TasteProfile? taste,
      ArtistRecommendWeights w = weights,
    }) =>
        ArtistRecommender.rank(
          seeds: seeds,
          similarBySeed: similar,
          taste: taste ?? _taste({for (final s in seeds) s.key: s.weight}),
          weights: w,
        );

    test('scores a candidate from the seed weight and its position', () {
      final out = rank([_seed('A', 0.6)], {
        'a': [_sim('First'), _sim('Second'), _sim('Third')],
      });
      expect(_names(out), ['First', 'Second', 'Third']);
      expect(out[0].score, closeTo(0.6, 1e-9));
      expect(out[2].score, closeTo(0.6 / (1 + 2 * weights.rankDecay), 1e-9));
    });

    test('a stronger seed counts for more', () {
      final out = rank([_seed('Weak', 0.2), _seed('Strong', 0.9)], {
        'weak': [_sim('FromWeak')],
        'strong': [_sim('FromStrong')],
      });
      expect(_names(out), ['FromStrong', 'FromWeak']);
    });

    test('an artist listed by several seeds beats one listed first by a single seed', () {
      final out = rank([_seed('A', 0.5), _seed('B', 0.5)], {
        'a': [_sim('Solo'), _sim('Shared')],
        'b': [_sim('Other'), _sim('Shared')],
      });
      expect(out.first.name, 'Shared');
      expect(out.first.supporters, 2);
    });

    test('the agreement bonus stops growing after maxAgreeing seeds', () {
      final seeds = [for (final n in ['A', 'B', 'C', 'D', 'E']) _seed(n, 0.5)];
      final shared = {for (final s in seeds) s.key: [_sim('Shared')]};
      final out = rank(seeds, shared);
      final expected = 5 * 0.5 + weights.agreementBonus * (weights.maxAgreeing - 1);
      expect(out.single.score, closeTo(expected, 1e-9));
    });

    test('names the seed that contributed most as the reason', () {
      final out = rank([_seed('Minor', 0.3), _seed('Major', 0.9)], {
        'minor': [_sim('X')],
        'major': [_sim('X')],
      });
      expect(out.single.becauseOf, 'Major');
    });

    test('never suggests a seed or an artist the listener already loves', () {
      final seeds = [_seed('A', 0.6), _seed('B', 0.6)];
      final out = rank(
        seeds,
        {
          'a': [_sim('B'), _sim('Loved'), _sim('New')],
        },
        taste: _taste({'a': 0.6, 'b': 0.6, 'loved': 0.8}),
      );
      expect(_names(out), ['New']);
    });

    test('lowers an artist the listener has only tried', () {
      final seeds = [_seed('A', 0.6)];
      final out = rank(
        seeds,
        {
          'a': [_sim('Tried'), _sim('Fresh')],
        },
        taste: _taste({'a': 0.6, 'tried': 0.3}),
      );
      expect(out.first.name, 'Fresh', reason: 'listed second but not yet listened to');
    });

    test('lowers artists the listener keeps skipping, and drops them when it reaches zero', () {
      final seeds = [_seed('A', 0.6)];
      final similar = {
        'a': [_sim('Skipped'), _sim('Clean')],
      };
      final some = rank(seeds, similar, taste: _taste({'a': 0.6}, skips: {'skipped': 2}));
      expect(some.first.name, 'Clean');
      expect(some.map((s) => s.name), contains('Skipped'));

      final weak = rank([_seed('A', 0.1)], similar, taste: _taste({'a': 0.1}, skips: {'skipped': 3}));
      expect(_names(weak), ['Clean'], reason: 'score at or below zero is dropped');
    });

    test('counts one artist listed twice under the same page once', () {
      final out = rank([_seed('A', 0.5), _seed('B', 0.5)], {
        'a': [_sim('Dup', id: 'UC_dup')],
        'b': [_sim('Dup', id: 'UC_dup')],
      });
      expect(out.length, 1);
    });

    test('keeps one reason from filling the row while others are available', () {
      final out = rank(
        [_seed('Big', 0.9), _seed('Small', 0.3)],
        {
          'big': [for (var i = 0; i < 8; i++) _sim('Big$i')],
          'small': [_sim('Small0'), _sim('Small1')],
        },
        w: const ArtistRecommendWeights(perReasonCap: 4),
      );
      final firstSix = out.take(6).map((s) => s.becauseOf).toList();
      expect(firstSix.where((r) => r == 'Big').length, 4);
      expect(firstSix.where((r) => r == 'Small').length, 2);
      expect(out.length, 10, reason: 'the held-back ones still follow');
    });

    test('respects the limit', () {
      final out = rank(
        [_seed('A', 0.9)],
        {
          'a': [for (var i = 0; i < 30; i++) _sim('S$i')],
        },
        w: const ArtistRecommendWeights(limit: 5, perReasonCap: 99),
      );
      expect(out.length, 5);
    });

    test('is empty for no seeds, no lists, or missing lists', () {
      expect(rank(const [], const {}), isEmpty);
      expect(rank([_seed('A', 0.5)], const {}), isEmpty);
      expect(rank([_seed('A', 0.5)], {'a': const []}), isEmpty);
    });

    test('carries the card details through', () {
      final out = rank([_seed('A', 0.5)], {
        'a': [
          const SimilarArtist(name: 'X', browseId: 'UCx', thumbnailUrl: 'https://img', audience: '1M monthly audience'),
        ],
      });
      expect(out.single.browseId, 'UCx');
      expect(out.single.thumbnailUrl, 'https://img');
      expect(out.single.audience, '1M monthly audience');
    });

    test('ties are broken by name, so the order is stable', () {
      final out = rank([_seed('A', 0.5), _seed('B', 0.5)], {
        'a': [_sim('Zed')],
        'b': [_sim('Amy')],
      });
      expect(_names(out), ['Amy', 'Zed']);
    });
  });

  group('ArtistSuggestionCache', () {
    final cache = ArtistSuggestionCache(
      signature: 'a|b',
      savedAt: DateTime.fromMillisecondsSinceEpoch(1700000000000),
      items: const [
        ArtistSuggestion(
          name: 'X',
          browseId: 'UCx',
          becauseOf: 'A',
          thumbnailUrl: 'https://img',
          audience: '1M monthly audience',
          supporters: 2,
          score: 0.75,
        ),
      ],
    );

    test('survives a round trip', () {
      final back = ArtistSuggestionCache.fromJson(cache.toJson())!;
      expect(back.signature, 'a|b');
      expect(back.savedAt, cache.savedAt);
      final item = back.items.single;
      expect(item.name, 'X');
      expect(item.browseId, 'UCx');
      expect(item.becauseOf, 'A');
      expect(item.thumbnailUrl, 'https://img');
      expect(item.audience, '1M monthly audience');
      expect(item.supporters, 2);
      expect(item.score, 0.75);
    });

    test('unreadable input gives null and unreadable items are skipped', () {
      expect(ArtistSuggestionCache.fromJson(null), isNull);
      expect(ArtistSuggestionCache.fromJson(''), isNull);
      expect(ArtistSuggestionCache.fromJson('not json'), isNull);
      expect(ArtistSuggestionCache.fromJson('[]'), isNull);
      expect(ArtistSuggestionCache.fromJson('{"signature":"s","savedAt":1,"items":[{"name":1},{"name":"Ok","browseId":"UC","becauseOf":"B"}]}')!.items.single.name, 'Ok');
    });
  });
}
