import 'package:flutter_test/flutter_test.dart';
import 'package:kuro_music/models/onboarding_profile.dart';
import 'package:kuro_music/services/genre_catalog.dart';
import 'package:kuro_music/services/mood_catalog.dart';
import 'package:kuro_music/services/onboarding_rules.dart';

void main() {
  group('what each step needs', () {
    test('only genres need three; artists are asked for but never block', () {
      expect(OnboardingRules.canContinue(OnboardingStep.welcome, genres: 0, artists: 0), isTrue);
      expect(OnboardingRules.canContinue(OnboardingStep.moments, genres: 0, artists: 0), isTrue);
      expect(OnboardingRules.canContinue(OnboardingStep.genres, genres: 2, artists: 9), isFalse);
      expect(OnboardingRules.canContinue(OnboardingStep.genres, genres: 3, artists: 0), isTrue);
      expect(OnboardingRules.canContinue(OnboardingStep.artists, genres: 9, artists: 0), isTrue);
      expect(OnboardingRules.canContinue(OnboardingStep.artists, genres: 0, artists: 3), isTrue);
      expect(OnboardingRules.canContinue(OnboardingStep.permissions, genres: 0, artists: 0), isTrue);
    });

    test('the steps run welcome, you, sounds, artists, moments, permissions, building', () {
      expect(OnboardingStep.values, [
        OnboardingStep.welcome,
        OnboardingStep.profile,
        OnboardingStep.genres,
        OnboardingStep.artists,
        OnboardingStep.moments,
        OnboardingStep.permissions,
        OnboardingStep.building,
      ]);
    });

    test('the profile step never blocks', () {
      expect(OnboardingRules.canContinue(OnboardingStep.profile, genres: 0, artists: 0), isTrue);
    });

    test('says how many artists are short of the hoped-for three', () {
      expect(OnboardingRules.artistsShort(0), 3);
      expect(OnboardingRules.artistsShort(2), 1);
      expect(OnboardingRules.artistsShort(3), 0);
      expect(OnboardingRules.artistsShort(9), 0);
    });

    test('says how many are still missing, never below zero', () {
      expect(OnboardingRules.missing(OnboardingStep.genres, genres: 0, artists: 0), 3);
      expect(OnboardingRules.missing(OnboardingStep.genres, genres: 1, artists: 0), 2);
      expect(OnboardingRules.missing(OnboardingStep.genres, genres: 8, artists: 0), 0);
      expect(OnboardingRules.missing(OnboardingStep.artists, genres: 0, artists: 1), 0, reason: 'artists never block');
    });
  });

  group('moments', () {
    test('every moment leads to a mood that exists', () {
      final titles = MoodCatalog.items.map((m) => m['title']).toSet();
      for (final moment in OnboardingRules.moments) {
        expect(titles, contains(moment.moodTitle), reason: moment.id);
      }
    });

    test('ids and moods are not repeated', () {
      final moments = OnboardingRules.moments;
      expect(moments.map((m) => m.id).toSet(), hasLength(moments.length));
      expect(moments.map((m) => m.moodTitle).toSet(), hasLength(moments.length));
    });

    test('moods for the chosen moments come out in the order of the list, ignoring unknown ids', () {
      expect(OnboardingRules.moodsFor({'night', 'focus', 'nope'}), ['Focus Mode', 'Late Night Drive']);
      expect(OnboardingRules.moodsFor(const {}), isEmpty);
    });

    test('can be found by id', () {
      expect(OnboardingRules.momentById('workout')!.moodTitle, 'Workout Energy');
      expect(OnboardingRules.momentById('x'), isNull);
    });
  });

  group('feedQueries', () {
    OnboardingProfile profile({List<String> genres = const [], List<String> artists = const [], List<String> moods = const []}) =>
        OnboardingProfile(genres: genres, artists: artists, moods: moods);

    test('a listener with no history and no picks gets the general search', () {
      expect(OnboardingRules.feedQueries(profile: null), ['popular music songs 2026']);
      expect(OnboardingRules.feedQueries(profile: OnboardingProfile.empty), ['popular music songs 2026']);
    });

    test('listening alone behaves as before: their top artists, up to three', () {
      final q = OnboardingRules.feedQueries(profile: null, listenedArtists: ['A', 'B', 'C', 'D']);
      expect(q, ['A popular songs', 'B popular songs', 'C popular songs']);
    });

    test('every picked genre and artist is searched, not only the first', () {
      final q = OnboardingRules.feedQueries(
        profile: profile(genres: ['Pop & Hits', 'Jazz & Soul', 'Pinoy R&B'], artists: ['Rex Orange County', 'Air']),
      );
      expect(q, contains('Rex Orange County popular songs'));
      expect(q, contains('Air popular songs'));
      expect(q, contains(GenreCatalog.byName('Pop & Hits')!.query));
      expect(q, contains(GenreCatalog.byName('Jazz & Soul')!.query));
      expect(q, contains(GenreCatalog.byName('Pinoy R&B')!.query));
    });

    test('artists and genres take turns', () {
      final q = OnboardingRules.feedQueries(profile: profile(genres: ['Pop & Hits', 'Jazz & Soul'], artists: ['A', 'B']));
      expect(q, ['A popular songs', GenreCatalog.byName('Pop & Hits')!.query, 'B popular songs', GenreCatalog.byName('Jazz & Soul')!.query]);
    });

    test('what the listener has played comes first, and leaves room for the picks', () {
      final q = OnboardingRules.feedQueries(
        profile: profile(genres: ['Pop & Hits']),
        listenedArtists: ['A', 'B', 'C'],
      );
      expect(q.take(2), ['A popular songs', 'B popular songs']);
      expect(q, contains(GenreCatalog.byName('Pop & Hits')!.query));
      expect(q, isNot(contains('C popular songs')));
    });

    test('priority artists come right after what was listened to, before the picks', () {
      final q = OnboardingRules.feedQueries(
        profile: profile(genres: ['Pop & Hits'], artists: ['Air']),
        listenedArtists: ['A', 'B'],
        priorityArtists: ['Joji', 'Cup of Joe'],
      );
      expect(q.take(4), ['A popular songs', 'B popular songs', 'Joji popular songs', 'Cup of Joe popular songs']);
      expect(q, contains('Air popular songs'));
    });

    test('they keep their place even when the picks would fill every slot', () {
      final q = OnboardingRules.feedQueries(
        profile: profile(
          genres: [for (final g in GenreCatalog.items) g.name],
          artists: ['A', 'B', 'C', 'D', 'E', 'F'],
        ),
        priorityArtists: ['Joji', 'Laufey'],
      );
      expect(q.length, OnboardingRules.maxFeedQueries);
      expect(q.take(2), ['Joji popular songs', 'Laufey popular songs']);
    });

    test('one the listener picked themselves is not searched twice', () {
      final q = OnboardingRules.feedQueries(profile: profile(artists: ['Joji']), priorityArtists: ['Joji']);
      expect(q.where((e) => e.toLowerCase() == 'joji popular songs'), hasLength(1));
    });

    test('never more than the limit, and nothing twice', () {
      final q = OnboardingRules.feedQueries(
        profile: profile(
          genres: [for (final g in GenreCatalog.items) g.name],
          artists: ['A', 'a', 'B', 'C', 'D', 'E'],
        ),
        listenedArtists: ['A'],
      );
      expect(q.length, OnboardingRules.maxFeedQueries);
      expect(q.map((e) => e.toLowerCase()).toSet(), hasLength(q.length));
    });

    test('moods fill in what is left, and unknown names are ignored', () {
      final q = OnboardingRules.feedQueries(profile: profile(genres: ['Not A Genre'], moods: ['Focus Mode', 'Nope']));
      expect(q, [MoodCatalog.byTitle('Focus Mode')['query']]);
    });
  });

  group('OnboardingProfile', () {
    test('round trips through a map', () {
      const original = OnboardingProfile(genres: ['Pop & Hits'], moods: ['Focus Mode'], artists: ['Air']);
      final back = OnboardingProfile.fromMap(original.toMap())!;
      expect(back.genres, original.genres);
      expect(back.moods, original.moods);
      expect(back.artists, original.artists);
    });

    test('anything unreadable is null, and bad entries are dropped', () {
      expect(OnboardingProfile.fromMap('x'), isNull);
      expect(OnboardingProfile.fromMap(null), isNull);
      final p = OnboardingProfile.fromMap({'genres': ['Pop & Hits', 3, '', null], 'moods': 'nope'})!;
      expect(p.genres, ['Pop & Hits']);
      expect(p.moods, isEmpty);
    });

    test('vibes lists genres then moods, the shape the earlier introduction saved', () {
      const p = OnboardingProfile(genres: ['A', 'B'], moods: ['C']);
      expect(p.vibes, ['A', 'B', 'C']);
    });

    test('the earlier single list is split into genres and moods, dropping what is unknown', () {
      final p = OnboardingProfile.fromVibes(['Pop & Hits', 'Chill & Relax', 'Pinoy R&B', 'Chill & Relax', 'Gone Genre']);
      expect(p.genres, ['Pop & Hits', 'Pinoy R&B']);
      expect(p.moods, ['Chill & Relax']);
      expect(p.artists, isEmpty);
    });
  });
}
