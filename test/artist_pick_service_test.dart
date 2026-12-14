import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:kuro_music/models/artist_profile.dart';
import 'package:kuro_music/models/onboarding_profile.dart';
import 'package:kuro_music/models/song_model.dart';
import 'package:kuro_music/services/artist_pick_service.dart';
import 'package:kuro_music/models/artist_hit.dart';
import 'package:kuro_music/services/genre_catalog.dart';
import 'package:kuro_music/services/priority_artists.dart';
import 'package:kuro_music/services/storage_service.dart';

SongModel _song(String id, String artist) => SongModel(
  id: id,
  title: 'Song $id',
  artist: artist,
  thumbnailUrl: '',
  duration: const Duration(minutes: 3),
);

List<String> _names(List<ArtistChoice> c) => c.map((a) => a.name).toList();

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('choicesFrom', () {
    test(
      'one choice per artist, in order, remembering a song to find the artist by',
      () {
        final out = ArtistPickService.choicesFrom([
          _song('1', 'Air'),
          _song('2', 'Bo'),
          _song('3', 'air'),
        ]);
        expect(_names(out), ['Air', 'Bo']);
        expect(out.first.sampleSongId, '1');
      },
    );

    test('uses the first credited artist', () {
      expect(
        _names(
          ArtistPickService.choicesFrom([_song('1', 'Daniel Caesar, H.E.R.')]),
        ),
        ['Daniel Caesar'],
      );
    });

    test('drops channel suffixes from names', () {
      expect(
        ArtistPickService.tidyName('Rex Orange County - Topic'),
        'Rex Orange County',
      );
      expect(ArtistPickService.tidyName('AdeleVEVO'), 'Adele');
      expect(ArtistPickService.tidyName('  Bo  '), 'Bo');
      expect(
        _names(
          ArtistPickService.choicesFrom([
            _song('1', 'Air - Topic'),
            _song('2', 'Air'),
          ]),
        ),
        ['Air'],
      );
    });

    test('skips songs without an id or an artist', () {
      expect(
        ArtistPickService.choicesFrom([
          _song('', 'Air'),
          _song('2', ' '),
          _song('3', 'Bo'),
        ]).length,
        1,
      );
    });

    test('artists whose name contains the search come first', () {
      final out = ArtistPickService.choicesFrom([
        _song('1', 'Lyric Channel'),
        _song('2', 'Rex Orange County'),
        _song('3', 'Another Rex Cover'),
      ], prefer: 'rex');
      expect(_names(out), [
        'Rex Orange County',
        'Another Rex Cover',
        'Lyric Channel',
      ]);
    });

    test('leaves out excluded artists and respects the limit', () {
      final songs = [for (var i = 0; i < 10; i++) _song('$i', 'Artist $i')];
      expect(ArtistPickService.choicesFrom(songs, limit: 3), hasLength(3));
      expect(
        _names(
          ArtistPickService.choicesFrom(songs, exclude: {'artist 0'}, limit: 2),
        ),
        ['Artist 1', 'Artist 2'],
      );
    });
  });

  group('search', () {
    test('finds artists for what was typed', () async {
      String? asked;
      final service = ArtistPickService(
        artistSearch: (_) async => const [],
        search: (q) async {
          asked = q;
          return [_song('1', 'Rex Orange County')];
        },
      );
      final out = await service.search('  rex ');
      expect(asked, 'rex');
      expect(_names(out), ['Rex Orange County']);
    });

    test('an empty search asks nothing', () async {
      var calls = 0;
      final service = ArtistPickService(
        artistSearch: (_) async => const [],
        search: (q) async {
          calls++;
          return const [];
        },
      );
      expect(await service.search('  '), isEmpty);
      expect(calls, 0);
    });

    test('a failing search gives an empty list, not an error', () async {
      final service = ArtistPickService(
        artistSearch: (_) async => const [],
        search: (q) async => throw StateError('offline'),
      );
      expect(await service.search('rex'), isEmpty);
    });
  });

  group('suggest', () {
    test('searches the picked genres and takes turns between them', () async {
      final asked = <String>[];
      final pop = GenreCatalog.byName('Pop & Hits')!.query;
      final jazz = GenreCatalog.byName('Jazz & Soul')!.query;
      final service = ArtistPickService(
        artistSearch: (_) async => const [],
        search: (q) async {
          asked.add(q);
          return q == pop
              ? [_song('p1', 'Pop One'), _song('p2', 'Pop Two')]
              : [_song('j1', 'Jazz One'), _song('j2', 'Jazz Two')];
        },
      );
      final out = await service.suggest(['Pop & Hits', 'Jazz & Soul']);
      expect(asked, [pop, jazz]);
      expect(_names(out), ['Pop One', 'Jazz One', 'Pop Two', 'Jazz Two']);
    });

    test('without usable genres it searches generally', () async {
      final asked = <String>[];
      final service = ArtistPickService(
        artistSearch: (_) async => const [],
        search: (q) async {
          asked.add(q);
          return [_song('1', 'Air')];
        },
      );
      await service.suggest(const ['Not A Genre']);
      expect(asked, ['popular music artists 2026']);
    });

    test('one genre failing leaves the others', () async {
      final pop = GenreCatalog.byName('Pop & Hits')!.query;
      final service = ArtistPickService(
        artistSearch: (_) async => const [],
        search: (q) async =>
            q == pop ? throw StateError('x') : [_song('j1', 'Jazz One')],
      );
      expect(_names(await service.suggest(['Pop & Hits', 'Jazz & Soul'])), [
        'Jazz One',
      ]);
    });
  });

  group('resolveId', () {
    const choice = ArtistChoice(name: 'Air', sampleSongId: 'v1');

    test('asks for the artist of the sample song', () async {
      String? asked;
      final service = ArtistPickService(
        artistSearch: (_) async => const [],
        artistId: (id) async {
          asked = id;
          return 'UC123';
        },
      );
      expect(await service.resolveId(choice), 'UC123');
      expect(asked, 'v1');
    });

    test('no id, an empty id or an error all give null', () async {
      expect(
        await ArtistPickService(
          artistSearch: (_) async => const [],
          artistId: (id) async => null,
        ).resolveId(choice),
        isNull,
      );
      expect(
        await ArtistPickService(
          artistSearch: (_) async => const [],
          artistId: (id) async => '',
        ).resolveId(choice),
        isNull,
      );
      expect(
        await ArtistPickService(
          artistSearch: (_) async => const [],
          artistId: (id) async => throw StateError('x'),
        ).resolveId(choice),
        isNull,
      );
    });
  });

  group('priority', () {
    const joji = PriorityArtist('Joji', PriorityTier.named);
    const laufey = PriorityArtist('Laufey', PriorityTier.named);
    const adie = PriorityArtist('Adie', PriorityTier.named);

    test(
      'finds each artist by name and keeps the song that is really theirs',
      () async {
        final service = ArtistPickService(
          artistSearch: (_) async => const [],
          priorityArtists: const [joji, laufey],
          search: (q) async => switch (q) {
            'Joji' => [_song('x1', 'Someone Else'), _song('j1', 'Joji')],
            'Laufey' => [_song('l1', 'Laufey, Beabadoobee')],
            _ => const [],
          },
        );
        final out = await service.priority();
        expect(out.map((c) => c.name), ['Joji', 'Laufey']);
        expect(
          out.first.sampleSongId,
          'j1',
          reason: 'not the first result, the first by Joji',
        );
        expect(out.last.sampleSongId, 'l1');
      },
    );

    test('leaves out an artist the search only finds look-alikes of', () async {
      final service = ArtistPickService(
        artistSearch: (_) async => const [],
        priorityArtists: const [joji, adie],
        search: (q) async => switch (q) {
          'Joji' => [_song('j1', 'Joji')],
          'Adie' => [_song('a1', 'Adie Beats'), _song('a2', 'Eddie')],
          _ => const [],
        },
      );
      expect((await service.priority()).map((c) => c.name), ['Joji']);
    });

    test('a failed search loses only that artist', () async {
      final service = ArtistPickService(
        artistSearch: (_) async => const [],
        priorityArtists: const [joji, laufey],
        search: (q) async =>
            q == 'Joji' ? throw StateError('offline') : [_song('l1', 'Laufey')],
      );
      expect((await service.priority()).map((c) => c.name), ['Laufey']);
    });

    test(
      'offers the named artists before the trending ones, up to the limit',
      () async {
        final service = ArtistPickService(
          artistSearch: (_) async => const [],
          search: (q) async => [_song('id-$q', q)],
        );
        final out = await service.priority(limit: 9);
        expect(out, hasLength(9));
        expect(out.take(7).map((c) => c.name), [
          'Joji',
          'Laufey',
          'Daniel Caesar',
          'Arthur Nery',
          'Adie',
          'FitterKarma',
          'Dionela',
        ]);
      },
    );

    test(
      'uses the artist search: the page id, portrait and audience come with it',
      () async {
        final songSearches = <String>[];
        final service = ArtistPickService(
          priorityArtists: const [adie],
          artistSearch: (q) async => const [
            ArtistHit(name: 'Adie Beats', browseId: 'UC_other'),
            ArtistHit(
              name: 'Adie',
              browseId: 'UC_adie',
              photoUrl: 'https://img/adie',
              audience: '1.2M monthly audience',
            ),
          ],
          search: (q) async {
            songSearches.add(q);
            return const [];
          },
        );
        final out = await service.priority();
        expect(out.map((c) => c.name), ['Adie']);
        expect(out.single.browseId, 'UC_adie');
        expect(await service.resolveId(out.single), 'UC_adie');

        final details = await service.details(out.single);
        expect(details.photoUrl, 'https://img/adie');
        expect(details.audience, '1.2M monthly listeners');
        expect(songSearches, isEmpty);
      },
    );

    test(
      'falls back to a song search when the artist search has no match or fails',
      () async {
        final service = ArtistPickService(
          priorityArtists: const [joji, laufey],
          artistSearch: (q) async => q == 'Joji'
              ? throw StateError('offline')
              : const [ArtistHit(name: 'Laufeys', browseId: 'UC_x')],
          search: (q) async => [_song('s-$q', q)],
        );
        final out = await service.priority();
        expect(out.map((c) => c.name), ['Joji', 'Laufey']);
        expect(out.map((c) => c.sampleSongId), ['s-Joji', 's-Laufey']);
        expect(out.every((c) => c.browseId == null), isTrue);
      },
    );

    test('withPriorityFirst puts them first and drops repeats', () {
      const air = ArtistChoice(name: 'Air', sampleSongId: 'a');
      const jojiChoice = ArtistChoice(name: 'Joji', sampleSongId: 'j');
      const jojiAgain = ArtistChoice(name: 'joji', sampleSongId: 'j2');
      final out = ArtistPickService.withPriorityFirst(
        [jojiChoice],
        [air, jojiAgain],
      );
      expect(out.map((c) => c.name), ['Joji', 'Air']);
    });
  });

  group('resolveId remembers', () {
    test('an id found once is not asked for again', () async {
      var asks = 0;
      final service = ArtistPickService(
        artistSearch: (_) async => const [],
        artistId: (id) async {
          asks++;
          return 'UC9';
        },
      );
      const choice = ArtistChoice(name: 'Air', sampleSongId: 'v1');
      expect(await service.resolveId(choice), 'UC9');
      expect(await service.resolveId(choice), 'UC9');
      expect(asks, 1);
    });
  });

  group('details', () {
    const air = ArtistChoice(name: 'Air', sampleSongId: 'v1');

    ArtistPickService serviceWith(
      Future<ArtistProfile> Function(String id) profile, {
      Future<String?> Function(String)? id,
    }) => ArtistPickService(
      artistSearch: (_) async => const [],
      artistId: id ?? (_) async => 'UC1',
      profile: profile,
    );

    test('gives the portrait and the audience as listeners', () async {
      final service = serviceWith(
        (id) async => ArtistProfile(
          browseId: id,
          name: 'Air',
          bannerUrl: 'https://img.example/p=w1200-h600',
          monthlyAudience: '68.1M monthly audience',
        ),
      );
      final details = await service.details(air);
      expect(details.photoUrl, 'https://img.example/p=w240-h240');
      expect(details.audience, '68.1M monthly listeners');
    });

    test('asks the artist page once however many times it is asked', () async {
      var calls = 0;
      final service = serviceWith((id) async {
        calls++;
        return ArtistProfile(browseId: id, name: 'Air');
      });
      await Future.wait([service.details(air), service.details(air)]);
      await service.details(air);
      expect(calls, 1);
    });

    test(
      'an artist with no page, or a page that fails, still gets details (empty)',
      () async {
        final noId = serviceWith(
          (id) async => ArtistProfile(browseId: id, name: 'x'),
          id: (_) async => null,
        );
        expect((await noId.details(air)).isEmpty, isTrue);

        final failing = serviceWith((id) async => throw StateError('offline'));
        expect((await failing.details(air)).isEmpty, isTrue);
      },
    );

    test('loads at most three artist pages at a time', () async {
      var running = 0;
      var most = 0;
      final gates = <Completer<void>>[];
      final service = serviceWith((id) async {
        running++;
        if (running > most) most = running;
        final gate = Completer<void>();
        gates.add(gate);
        await gate.future;
        running--;
        return ArtistProfile(browseId: id, name: id);
      }, id: (v) async => 'UC$v');

      final all = [
        for (var i = 0; i < 7; i++)
          service.details(ArtistChoice(name: 'Artist $i', sampleSongId: 'v$i')),
      ];
      // Let every waiting job reach its turn, releasing each page as it starts.
      for (var round = 0; round < 40; round++) {
        await Future<void>.delayed(Duration.zero);
        for (final gate in List.of(gates)) {
          if (!gate.isCompleted) gate.complete();
        }
      }
      await Future.wait(all);
      expect(most, lessThanOrEqualTo(3));
      expect(gates.length, 7);
    });
  });

  group('seeded', () {
    const list = [
      PriorityArtist('Joji', PriorityTier.named, 'UC_joji'),
      PriorityArtist('Maki', PriorityTier.trending, 'UC_maki'),
      PriorityArtist('Laufey', PriorityTier.named, 'UC_laufey'),
      PriorityArtist('Dilaw', PriorityTier.trending),
    ];

    ArtistPickService serviceWith({
      Future<List<ArtistHit>> Function(String q)? artistSearch,
      Future<ArtistProfile> Function(String id)? profile,
    }) => ArtistPickService(
      priorityArtists: list,
      artistSearch: artistSearch ?? (_) async => throw StateError('no network'),
      artistId: (_) async => null,
      profile: profile ?? (id) async => throw StateError('no network'),
      search: (_) async => throw StateError('no network'),
    );

    test('offers every artist at once with the id that shipped, named ones first', () {
      final seeded = serviceWith().seeded();
      expect(_names(seeded), ['Joji', 'Laufey', 'Maki', 'Dilaw']);
      expect(seeded.map((c) => c.browseId), ['UC_joji', 'UC_laufey', 'UC_maki', null]);
      expect(seeded.every((c) => c.seeded), isTrue);
    });

    test('can be limited to the first few', () {
      expect(_names(serviceWith().seeded(limit: 2)), ['Joji', 'Laufey']);
    });

    test('needs no lookup to be followed: the shipped id is the id', () async {
      final service = serviceWith();
      expect(await service.resolveId(service.seeded().first), 'UC_joji');
    });

    test('the portrait comes from the artist page', () async {
      final service = serviceWith(
        profile: (id) async => ArtistProfile(browseId: id, name: 'Joji', bannerUrl: 'https://img.example/p=w1200-h600'),
      );
      final details = await service.details(service.seeded().first);
      expect(details.photoUrl, 'https://img.example/p=w240-h240');
    });

    test('an id that went stale is replaced by finding the artist by name', () async {
      final asked = <String>[];
      final service = serviceWith(
        profile: (id) async => throw StateError('gone'),
        artistSearch: (q) async {
          asked.add(q);
          return [ArtistHit(name: 'Joji', browseId: 'UC_new', photoUrl: 'https://img.example/joji.jpg', audience: '5M monthly audience')];
        },
      );
      final joji = service.seeded().first;
      final details = await service.details(joji);
      expect(asked, ['Joji']);
      expect(details.photoUrl, 'https://img.example/joji.jpg');
      expect(details.audience, '5M monthly listeners');
      expect(await service.resolveId(joji), 'UC_new', reason: 'following uses the id that works');
    });

    test('an artist shipped without an id is found by name when followed', () async {
      final service = serviceWith(
        artistSearch: (q) async => [ArtistHit(name: 'Dilaw', browseId: 'UC_dilaw')],
      );
      final dilaw = service.seeded().last;
      expect(await service.resolveId(dilaw), 'UC_dilaw');
    });

    test('an artist who cannot be found anywhere has empty details and no id, without throwing', () async {
      final service = serviceWith();
      final dilaw = service.seeded().last;
      expect((await service.details(dilaw)).isEmpty, isTrue);
      expect(await service.resolveId(dilaw), isNull);
    });

    test('prefetch loads the first portraits and reports each address', () async {
      final service = serviceWith(
        profile: (id) async => ArtistProfile(browseId: id, name: 'x', bannerUrl: 'https://img.example/$id=w1200-h600'),
      );
      final urls = <String>[];
      await service.prefetch(service.seeded(limit: 2), onPortrait: urls.add);
      expect(urls, unorderedEquals(['https://img.example/UC_joji=w240-h240', 'https://img.example/UC_laufey=w240-h240']));
    });

    test('prefetch makes details ready, so the grid does not ask again', () async {
      var calls = 0;
      final service = serviceWith(
        profile: (id) async {
          calls++;
          return ArtistProfile(browseId: id, name: 'x');
        },
      );
      final joji = service.seeded().first;
      await service.prefetch([joji]);
      await service.details(joji);
      expect(calls, 1);
    });
  });

  group('audienceLabel', () {
    test('rewords the monthly audience as listeners', () {
      expect(
        ArtistPickService.audienceLabel('68.1M monthly audience'),
        '68.1M monthly listeners',
      );
      expect(
        ArtistPickService.audienceLabel('940K monthly audience'),
        '940K monthly listeners',
      );
      expect(
        ArtistPickService.audienceLabel('1,204 monthly audience'),
        '1,204 monthly listeners',
      );
    });

    test('leaves other wording as it came, and nothing for nothing', () {
      expect(
        ArtistPickService.audienceLabel('12M subscribers'),
        '12M subscribers',
      );
      expect(ArtistPickService.audienceLabel(null), isNull);
      expect(ArtistPickService.audienceLabel('   '), isNull);
    });
  });

  group('saved profile', () {
    setUp(() {
      SharedPreferences.setMockInitialValues({});
      StorageService().resetForTesting();
    });

    test('is saved with its genres and moods also in the older list', () async {
      final storage = StorageService();
      const profile = OnboardingProfile(
        genres: ['Pop & Hits'],
        moods: ['Focus Mode'],
        artists: ['Air'],
      );
      await storage.saveOnboardingProfile(profile);

      final back = await storage.loadOnboardingProfile();
      expect(back.genres, ['Pop & Hits']);
      expect(back.artists, ['Air']);
      expect(await storage.getUserPreferences(), ['Pop & Hits', 'Focus Mode']);
    });

    test('a listener from before is read from the older list', () async {
      SharedPreferences.setMockInitialValues({
        'kuro_user_vibes': ['Lo-Fi & Chill', 'Chill & Relax'],
      });
      StorageService().resetForTesting();
      final profile = await StorageService().loadOnboardingProfile();
      expect(profile.genres, ['Lo-Fi & Chill']);
      expect(profile.moods, ['Chill & Relax']);
    });

    test(
      'nothing saved is an empty profile, and a damaged one falls back to the older list',
      () async {
        expect(
          (await StorageService().loadOnboardingProfile()).isEmpty,
          isTrue,
        );
        SharedPreferences.setMockInitialValues({
          'kuro_onboarding_profile': '{oops',
          'kuro_user_vibes': ['Pop & Hits'],
        });
        StorageService().resetForTesting();
        expect((await StorageService().loadOnboardingProfile()).genres, [
          'Pop & Hits',
        ]);
      },
    );
  });
}
