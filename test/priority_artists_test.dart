// The priority artists: the list itself, how the boost fades with listening,
// who is picked for the feed and the row, and how they mix with real suggestions.

import 'package:flutter_test/flutter_test.dart';
import 'package:kuro_music/models/artist_profile.dart';
import 'package:kuro_music/models/artist_suggestion.dart';
import 'package:kuro_music/services/artist_recommend_weights.dart';
import 'package:kuro_music/services/artist_recommender.dart';
import 'package:kuro_music/services/priority_artists.dart';
import 'package:kuro_music/services/taste_profile.dart';

ArtistSuggestion _s(String name, {String because = ''}) => ArtistSuggestion(name: name, browseId: 'UC_$name', becauseOf: because);

List<String> _names(List<PriorityArtist> a) => [for (final x in a) x.name];

void main() {
  group('the list', () {
    test('has the seven named artists first, in the order given', () {
      final named = [for (final a in PriorityArtists.all) if (a.tier == PriorityTier.named) a.name];
      expect(named, ['Joji', 'Laufey', 'Daniel Caesar', 'Arthur Nery', 'Adie', 'FitterKarma', 'Dionela']);
      expect(PriorityArtists.all.take(7).every((a) => a.tier == PriorityTier.named), isTrue);
    });

    test('ships every artist with a page id, none shared', () {
      final ids = [for (final a in PriorityArtists.all) a.browseId];
      expect(ids.every((id) => id != null && id.startsWith('UC') && id.length >= 20), isTrue, reason: 'ids: $ids');
      expect(ids.toSet(), hasLength(ids.length));
    });

    test('has no artist twice (ignoring case)', () {
      final keys = [for (final a in PriorityArtists.all) a.key];
      expect(keys.toSet(), hasLength(keys.length));
    });

    test('uses the spelling of the artist page for the one the source list shortened', () {
      final names = _names(PriorityArtists.all);
      expect(names, contains('Janine Berdin'));
      expect(names, isNot(contains('Janine')));
    });

    test('puts the artists with only a small channel page last', () {
      final names = _names(PriorityArtists.all);
      expect(names.skip(names.length - 4), ['ambo dolores', 'UDS', 'Jayson Sia', 'Mico Salazar']);
    });
  });

  group('fade', () {
    test('is whole for a new listener, falls in a straight line, then is gone', () {
      const w = PriorityArtists.weights;
      expect(PriorityArtists.fade(0), 1);
      expect(PriorityArtists.fade(w.fullUntil), 1);
      expect(PriorityArtists.fade(w.zeroAt), 0);
      expect(PriorityArtists.fade(w.zeroAt + 500), 0);
      final mid = (w.fullUntil + w.zeroAt) ~/ 2;
      expect(PriorityArtists.fade(mid), closeTo(0.5, 0.01));
    });

    test('is gone before the history cap, so a listener who never favourites anything outgrows it', () {
      // The history holds 50 songs.
      expect(PriorityArtists.fade(50), 0);
      expect(PriorityArtists.bucket(50), 0);
    });

    test('never rises as the listener plays more', () {
      var last = 2.0;
      for (var plays = 0; plays <= 100; plays++) {
        final f = PriorityArtists.fade(plays);
        expect(f, lessThanOrEqualTo(last));
        last = f;
      }
    });

    test('bucket steps from 4 down to 0', () {
      expect(PriorityArtists.bucket(0), 4);
      expect(PriorityArtists.bucket(PriorityArtists.weights.zeroAt), 0);
      expect(PriorityArtists.bucket(30), inInclusiveRange(1, 3));
    });
  });

  group('boostsByKey', () {
    test('named artists get more than trending ones, both scaled by the fade', () {
      final fresh = PriorityArtists.boostsByKey(0);
      expect(fresh['joji'], 1.0);
      expect(fresh['sb19'], 0.6);

      final mid = PriorityArtists.boostsByKey(34);
      expect(mid['joji']!, lessThan(1.0));
      expect(mid['joji']!, greaterThan(mid['sb19']!));
    });

    test('is empty once the listener has enough history', () {
      expect(PriorityArtists.boostsByKey(PriorityArtists.weights.zeroAt), isEmpty);
    });
  });

  group('matches', () {
    const adie = PriorityArtist('Adie', PriorityTier.named);
    const caesar = PriorityArtist('Daniel Caesar', PriorityTier.named);
    const benben = PriorityArtist('Ben&Ben', PriorityTier.trending);

    test('ignores case, punctuation and spacing, and takes the first credited artist', () {
      expect(PriorityArtists.matches(caesar, 'daniel caesar'), isTrue);
      expect(PriorityArtists.matches(caesar, 'Daniel Caesar, H.E.R.'), isTrue);
      expect(PriorityArtists.matches(benben, 'Ben & Ben'), isTrue);
    });

    test('a short name must match whole, so another artist is not taken for them', () {
      expect(PriorityArtists.matches(adie, 'Adie'), isTrue);
      expect(PriorityArtists.matches(adie, 'Adie Beats'), isFalse);
      expect(PriorityArtists.matches(adie, 'Eddie'), isFalse);
    });

    test('a longer name may carry extra words, but not a different person', () {
      expect(PriorityArtists.matches(caesar, 'Daniel Caesar Official'), isTrue);
      expect(PriorityArtists.matches(caesar, 'Daniel Radcliffe'), isFalse);
    });

    test('lookup finds the priority artist for a name', () {
      expect(PriorityArtists.lookup('JOJI')?.name, 'Joji');
      expect(PriorityArtists.lookup('Rex Orange County'), isNull);
    });
  });

  group('forOnboarding', () {
    test('lists every named artist first, then trending ones, up to the limit', () {
      final out = _names(PriorityArtists.forOnboarding());
      expect(out, hasLength(12));
      expect(out.take(7), ['Joji', 'Laufey', 'Daniel Caesar', 'Arthur Nery', 'Adie', 'FitterKarma', 'Dionela']);
      expect(out[7], 'Cup of Joe');
    });

    test('a short limit keeps the named ones', () {
      expect(_names(PriorityArtists.forOnboarding(limit: 3)), ['Joji', 'Laufey', 'Daniel Caesar']);
    });
  });

  group('feedPicks', () {
    test('a new listener gets one named and one trending artist', () {
      final picks = PriorityArtists.feedPicks(plays: 0, day: 0);
      expect(picks, hasLength(2));
      expect(PriorityArtists.lookup(picks[0])!.tier, PriorityTier.named);
      expect(PriorityArtists.lookup(picks[1])!.tier, PriorityTier.trending);
    });

    test('turns with the day, so the feed is not the same every time', () {
      final today = PriorityArtists.feedPicks(plays: 0, day: 0);
      final tomorrow = PriorityArtists.feedPicks(plays: 0, day: 1);
      expect(tomorrow, isNot(today));
      // Seven named artists: a week later the first comes round again.
      expect(PriorityArtists.feedPicks(plays: 0, day: 7).first, today.first);
    });

    test('fewer as the listener plays, none once the boost is gone', () {
      expect(PriorityArtists.feedPicks(plays: 30, day: 0), hasLength(1));
      expect(PriorityArtists.feedPicks(plays: 40, day: 0), isEmpty);
    });

    test('leaves out artists the listener already plays or picked', () {
      final picks = PriorityArtists.feedPicks(plays: 0, day: 0, exclude: {'joji', 'cup of joe'});
      expect(picks, isNot(contains('Joji')));
      expect(picks, isNot(contains('Cup of Joe')));
      expect(picks, hasLength(2));
    });
  });

  group('rowPicks', () {
    test('fills the row with named and trending artists in turn', () {
      final picks = PriorityArtists.rowPicks(plays: 0, day: 0);
      expect(picks, hasLength(PriorityArtists.weights.rowSlots));
      expect([for (final a in picks.take(4)) a.tier], [PriorityTier.named, PriorityTier.trending, PriorityTier.named, PriorityTier.trending]);
    });

    test('shrinks with the fade and excludes who is left out', () {
      expect(PriorityArtists.rowPicks(plays: 34, day: 0).length, lessThan(PriorityArtists.weights.rowSlots));
      expect(PriorityArtists.rowPicks(plays: 60, day: 0), isEmpty);
      final picks = PriorityArtists.rowPicks(plays: 0, day: 0, exclude: {'joji'});
      expect(_names(picks), isNot(contains('Joji')));
    });
  });

  group('blend', () {
    test('puts one priority artist after each real one, then the rest', () {
      final out = PriorityArtists.blend([_s('A', because: 'x'), _s('B', because: 'x')], [_s('P1'), _s('P2'), _s('P3')]);
      expect([for (final s in out) s.name], ['A', 'P1', 'B', 'P2', 'P3']);
    });

    test('with no real suggestions the priority ones are the row', () {
      expect([for (final s in PriorityArtists.blend(const [], [_s('P1'), _s('P2')])) s.name], ['P1', 'P2']);
    });

    test('drops a repeated artist and respects the limit', () {
      final out = PriorityArtists.blend([_s('A')], [_s('a'), _s('P1'), _s('P2')], limit: 2);
      expect([for (final s in out) s.name], ['A', 'P1']);
    });
  });

  group('the boost in the artist ranking', () {
    final seed = ListenedArtist(key: 'seed', name: 'Seed', songId: 's', weight: 0.5);
    final similar = {
      'seed': [
        const SimilarArtist(name: 'Plain', browseId: 'UC_plain'),
        const SimilarArtist(name: 'Priority', browseId: 'UC_priority'),
      ],
    };
    const taste = TasteProfile(artistAffinity: {'seed': 0.5});

    test('without it the first listed leads', () {
      final out = ArtistRecommender.rank(seeds: [seed], similarBySeed: similar, taste: taste);
      expect(out.first.name, 'Plain');
    });

    test('a boosted artist rises above one listed before them', () {
      final out = ArtistRecommender.rank(
        seeds: [seed],
        similarBySeed: similar,
        taste: taste,
        boosts: const {'priority': 1.0},
      );
      expect(out.first.name, 'Priority');
    });

    test('a half boost lifts less than a whole one', () {
      const weights = ArtistRecommendWeights();
      final whole = ArtistRecommender.rank(seeds: [seed], similarBySeed: similar, taste: taste, boosts: const {'priority': 1.0});
      final half = ArtistRecommender.rank(seeds: [seed], similarBySeed: similar, taste: taste, boosts: const {'priority': 0.5});
      double score(List<ArtistSuggestion> l) => l.firstWhere((s) => s.name == 'Priority').score;
      expect(score(whole) - score(half), closeTo(0.5 * weights.priorityBoost, 0.001));
    });
  });
}
