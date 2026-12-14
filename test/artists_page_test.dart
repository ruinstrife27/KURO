// The "Artists you might like" page: more artists than Home shows, grouped
// with a hero and Follow buttons, and "Find more artists" going a step further
// out. The service is tested against a fake HTTP client, the page against fake
// providers.

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:kuro_music/models/artist_hit.dart';
import 'package:kuro_music/models/artist_profile.dart';
import 'package:kuro_music/models/artist_suggestion.dart';
import 'package:kuro_music/models/followed_artist.dart';
import 'package:kuro_music/models/onboarding_profile.dart';
import 'package:kuro_music/models/song_model.dart';
import 'package:kuro_music/providers/artists_for_you_provider.dart';
import 'package:kuro_music/providers/library_provider.dart';
import 'package:kuro_music/providers/player_provider.dart';
import 'package:kuro_music/services/artist_discovery_service.dart';
import 'package:kuro_music/services/artist_groups.dart';
import 'package:kuro_music/services/artist_recommend_weights.dart';
import 'package:kuro_music/services/artist_recommender.dart';
import 'package:kuro_music/services/storage_service.dart';
import 'package:kuro_music/services/taste_profile.dart';
import 'package:kuro_music/services/yt_music_next_client.dart';
import 'package:kuro_music/ui/artist/follow_artist_chip.dart';
import 'package:kuro_music/ui/home/artists_for_you_section.dart';
import 'package:kuro_music/ui/screens/artists_for_you_screen.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

ArtistSuggestion _s(
  String name, {
  String because = 'Rex',
  bool related = false,
  String? topic,
  String? audience,
  int supporters = 1,
}) => ArtistSuggestion(
  name: name,
  browseId: 'UC_$name',
  becauseOf: because,
  related: related,
  topic: topic,
  audience: audience,
  supporters: supporters,
);

SongModel _song(String id, String artist) => SongModel(
  id: id,
  title: 'Song $id',
  artist: artist,
  thumbnailUrl: '',
  duration: const Duration(minutes: 3),
);

String _fixtureText(String name) =>
    File('test/fixtures/$name').readAsStringSync();

const _htmlPage = '''
<html><script>ytcfg.set({"INNERTUBE_API_KEY":"test-key","INNERTUBE_CONTEXT_CLIENT_VERSION":"1.20260101.00.00","VISITOR_DATA":"visitor-1"});</script></html>
''';

http.Response _json(String body, [int status = 200]) => http.Response.bytes(
  utf8.encode(body),
  status,
  headers: {'content-type': 'application/json'},
);

/// Every artist page answers with the same fixture: an artist whose list of
/// similar artists is known.
MockClient _fakeHttp({bool offline = false}) => MockClient((request) async {
  if (offline) throw const SocketException('offline');
  if (request.method == 'GET') return http.Response(_htmlPage, 200);
  final body = jsonDecode(request.body) as Map<String, dynamic>;
  if (body.containsKey('browseId')) {
    return _json(_fixtureText('yt_browse_artist_full.json'));
  }
  return _json(_fixtureText('yt_next_seed.json'));
});

ArtistDiscoveryService _service({
  bool offline = false,
  Future<List<ArtistHit>> Function(String query)? artistSearch,
}) => ArtistDiscoveryService(
  client: YtMusicNextClient(
    httpClient: _fakeHttp(offline: offline),
    timeout: const Duration(seconds: 2),
    retryDelay: Duration.zero,
  ),
  priority: const [],
  search: (_) async => const [],
  artistSearch: artistSearch ?? (_) async => const [],
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('ArtistSuggestion', () {
    test('words its reason by how it was found', () {
      expect(_s('A').reason, 'Because you listen to Rex');
      expect(_s('A', related: true).reason, 'Similar to Rex');
      expect(
        _s('A', because: '', topic: 'Jazz & Soul').reason,
        'Popular in Jazz & Soul',
      );
      expect(
        _s(
          'A',
          because: '',
          topic: 'Jazz & Soul',
          audience: '1M listeners',
        ).reason,
        '1M listeners',
      );
    });

    test('keeps related and topic when saved and read back', () {
      final related = ArtistSuggestion.fromMap(_s('A', related: true).toMap())!;
      expect(related.related, isTrue);
      expect(related.topic, isNull);
      final genre = ArtistSuggestion.fromMap(
        _s('B', because: '', topic: 'Pop & Hits').toMap(),
      )!;
      expect(genre.topic, 'Pop & Hits');
      expect(genre.related, isFalse);
    });

    test('a list saved before these fields existed still reads', () {
      final old = ArtistSuggestion.fromMap({
        'name': 'Old',
        'browseId': 'UC_Old',
        'becauseOf': 'Rex',
      })!;
      expect(old.related, isFalse);
      expect(old.topic, isNull);
    });

    test('asRelated keeps everything else', () {
      final base = _s('A', audience: '2M', supporters: 3);
      final related = base.asRelated();
      expect(related.related, isTrue);
      expect(related.name, 'A');
      expect(related.audience, '2M');
      expect(related.supporters, 3);
    });
  });

  group('the ranked pool is bigger than Home shows', () {
    test('the limit is 60, and Home still shows a dozen', () {
      expect(const ArtistRecommendWeights().limit, 60);
      expect(ArtistsForYouSection.homeLimit, 12);
    });

    test('rank returns more than twenty when there are that many', () {
      final seeds = [
        const ListenedArtist(key: 'rex', name: 'Rex', songId: 's', weight: 1),
      ];
      final similar = {
        'rex': [
          for (var i = 0; i < 50; i++)
            SimilarArtist(
              name: 'Artist ${i.toString().padLeft(2, '0')}',
              browseId: 'UC_$i',
            ),
        ],
      };
      final ranked = ArtistRecommender.rank(
        seeds: seeds,
        similarBySeed: similar,
        taste: const TasteProfile(artistAffinity: {'rex': 1}, artistSkips: {}),
      );
      expect(ranked.length, greaterThan(20));
      expect(ranked.length, lessThanOrEqualTo(60));
    });
  });

  group('ArtistGroups', () {
    test('the best suggestion is the hero, and is not in a group', () {
      final all = [_s('Top'), _s('B'), _s('C')];
      expect(ArtistGroups.hero(all)!.name, 'Top');
      final groups = ArtistGroups.build(all);
      expect(groups.expand((g) => g.items).map((s) => s.name), ['B', 'C']);
    });

    test('nothing, or only a hero, gives no groups', () {
      expect(ArtistGroups.hero(const []), isNull);
      expect(ArtistGroups.build(const []), isEmpty);
      expect(ArtistGroups.build([_s('Only')]), isEmpty);
    });

    test('an artist that brought two or more gets a group of its own', () {
      final groups = ArtistGroups.build([
        _s('Top', because: 'A'),
        _s('B1', because: 'B'),
        _s('B2', because: 'B'),
        _s('C1', because: 'C'),
      ]);
      expect(groups.first.title, 'Because you listen to B');
      expect(groups.first.seedName, 'B');
      expect(groups.first.items.map((s) => s.name), ['B1', 'B2']);
      final more = groups.firstWhere((g) => g.id == 'more');
      expect(more.title, 'More for you');
      expect(more.items.map((s) => s.name), ['C1']);
    });

    test('lone ones and priority artists share one group, in score order', () {
      final groups = ArtistGroups.build([
        _s('Top', because: 'A'),
        _s('Solo1', because: 'B'),
        _s('Prio', because: ''),
        _s('Solo2', because: 'C'),
      ]);
      expect(groups, hasLength(1));
      expect(groups.single.title, 'Artists for you');
      expect(groups.single.items.map((s) => s.name), [
        'Solo1',
        'Prio',
        'Solo2',
      ]);
    });

    test('found-by-search and genre artists come after, each in their own', () {
      final groups = ArtistGroups.build([
        _s('Top'),
        _s('Near', related: true),
        _s('J1', because: '', topic: 'Jazz & Soul'),
        _s('P1', because: '', topic: 'Pop & Hits'),
        _s('J2', because: '', topic: 'Jazz & Soul'),
      ]);
      expect(groups.map((g) => g.title), [
        'More to explore',
        'Popular in Jazz & Soul',
        'Popular in Pop & Hits',
      ]);
      expect(groups[1].items.map((s) => s.name), ['J1', 'J2']);
    });
  });

  group('ArtistDiscoveryService.expand', () {
    setUp(() {
      SharedPreferences.setMockInitialValues({});
      StorageService().resetForTesting();
    });

    final current = [_s('Someone Else', because: 'Rex')];

    test(
      'adds the artists similar to the suggestions, marked as related',
      () async {
        final more = await _service().expand(
          current: current,
          favorites: const [],
          history: [_song('r1', 'Rex Orange County')],
        );
        expect(more, isNotEmpty);
        expect(more.every((s) => s.related), isTrue);
        expect(more.every((s) => s.becauseOf == 'Someone Else'), isTrue);
        expect(more.map((s) => s.name), contains('The Walters'));
      },
    );

    test(
      'leaves out artists already suggested, followed or played a lot',
      () async {
        final more = await _service().expand(
          current: [_s('Someone Else'), _s('The Walters')],
          favorites: const [],
          history: [for (var i = 0; i < 6; i++) _song('o$i', 'Omar Apollo')],
          followed: const [
            FollowedArtist(browseId: 'UC_F', name: 'Bruno Major'),
          ],
        );
        final names = more.map((s) => s.name).toList();
        expect(names, isNot(contains('The Walters')), reason: 'already shown');
        expect(names, isNot(contains('Omar Apollo')), reason: 'played a lot');
        expect(names, isNot(contains('Bruno Major')), reason: 'followed');
      },
    );

    test('adds a few artists from each genre the listener picked', () async {
      await StorageService().saveOnboardingProfile(
        const OnboardingProfile(genres: ['Jazz & Soul']),
      );
      final asked = <String>[];
      final more = await _service(
        artistSearch: (query) async {
          asked.add(query);
          return [
            for (var i = 0; i < 9; i++)
              ArtistHit(
                name: 'Jazzer $i',
                browseId: 'UC_J$i',
                photoUrl: 'https://img/$i',
                audience: '$i listeners',
              ),
          ];
        },
      ).expand(current: const [], favorites: const [], history: const []);

      expect(asked, ['Jazz & Soul artists']);
      expect(more, hasLength(ArtistDiscoveryService.perGenre));
      expect(more.every((s) => s.topic == 'Jazz & Soul'), isTrue);
      expect(more.every((s) => !s.related), isTrue);
      expect(more.first.thumbnailUrl, 'https://img/0');
      expect(more.first.reason, '0 listeners');
    });

    test('with no connection it adds nothing and does not throw', () async {
      final more = await _service(offline: true).expand(
        current: current,
        favorites: const [],
        history: [_song('r1', 'Rex Orange County')],
      );
      expect(more, isEmpty);
    });

    test('a failing genre search is skipped', () async {
      await StorageService().saveOnboardingProfile(
        const OnboardingProfile(genres: ['Jazz & Soul', 'Pop & Hits']),
      );
      final more = await _service(
        artistSearch: (query) async {
          if (query.startsWith('Jazz')) throw StateError('offline');
          return [const ArtistHit(name: 'Poppy', browseId: 'UC_P')];
        },
      ).expand(current: const [], favorites: const [], history: const []);
      expect(more.map((s) => s.name), ['Poppy']);
      expect(more.single.topic, 'Pop & Hits');
    });
  });

  group('what Find more found is kept', () {
    setUp(() {
      SharedPreferences.setMockInitialValues({});
      StorageService().resetForTesting();
    });

    final history = [_song('r1', 'Rex Orange County')];

    test(
      'saveExtras adds them to the saved list, which keeps its signature',
      () async {
        final service = _service();
        final loaded = await service.load(
          favorites: const [],
          history: history,
        );
        final before = (await StorageService().loadArtistSuggestions())!;
        expect(loaded, isNotEmpty);

        await service.saveExtras([
          _s('Near', related: true),
          _s('Jazzer', because: '', topic: 'Jazz & Soul'),
        ]);
        final after = (await StorageService().loadArtistSuggestions())!;
        expect(after.signature, before.signature);
        expect(after.savedAt, before.savedAt);
        expect(after.items.length, before.items.length + 2);
        final near = after.items.firstWhere((s) => s.name == 'Near');
        expect(near.related, isTrue);
        expect(
          after.items.firstWhere((s) => s.name == 'Jazzer').topic,
          'Jazz & Soul',
        );
      },
    );

    test('the next read of the list brings them back', () async {
      final service = _service();
      await service.load(favorites: const [], history: history);
      await service.saveExtras([_s('Near', related: true)]);

      final again = await _service().load(
        favorites: const [],
        history: history,
      );
      expect(again.map((s) => s.name), contains('Near'));
      expect(again.firstWhere((s) => s.name == 'Near').related, isTrue);
    });

    test(
      'nothing saved yet, nothing to add, or only repeats: it changes nothing',
      () async {
        final service = _service();
        await service.saveExtras([_s('Near', related: true)]);
        expect(await StorageService().loadArtistSuggestions(), isNull);

        final loaded = await service.load(
          favorites: const [],
          history: history,
        );
        final saved = (await StorageService().loadArtistSuggestions())!;
        await service.saveExtras(const []);
        await service.saveExtras([loaded.first]);
        final after = (await StorageService().loadArtistSuggestions())!;
        expect(after.items.length, saved.items.length);
      },
    );
  });

  group('ArtistsForYouProvider.findMore', () {
    late LibraryProvider library;
    late _Scripted service;
    late ArtistsForYouProvider provider;

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      StorageService().resetForTesting();
      library = LibraryProvider();
      await pumpEventQueue();
      service = _Scripted();
      provider = ArtistsForYouProvider(service: service);
      addTearDown(() {
        provider.dispose();
        library.dispose();
      });
      await library.addToHistory(_song('r1', 'Rex'));
      await library.addToHistory(_song('r2', 'Rex'));
      provider.onLibraryChanged(library);
      await pumpEventQueue();
    });

    test('adds the new artists after the list and says how many', () async {
      service.more = [_s('New 1', related: true), _s('New 2', related: true)];
      final before = provider.suggestions.map((s) => s.name).toList();
      expect(await provider.findMore(library), 2);
      expect(provider.suggestions.map((s) => s.name).toList(), [
        ...before,
        'New 1',
        'New 2',
      ]);
      expect(provider.isFindingMore, isFalse);
    });

    test('an artist already in the list is not added twice', () async {
      service.more = [_s('Base 1'), _s('New')];
      expect(await provider.findMore(library), 1);
      expect(
        provider.suggestions.where((s) => s.name == 'Base 1'),
        hasLength(1),
      );
    });

    test('Home does not change: its dozen come first', () async {
      service.base = [for (var i = 0; i < 12; i++) _s('Base $i')];
      await provider.refresh(library);
      final home = provider.suggestions
          .take(ArtistsForYouSection.homeLimit)
          .toList();
      service.more = [_s('Extra', related: true)];
      await provider.findMore(library);
      expect(
        provider.suggestions.take(ArtistsForYouSection.homeLimit).toList(),
        home,
      );
      expect(provider.suggestions.last.name, 'Extra');
    });

    test(
      'is busy while it looks, and a second call waits for the first',
      () async {
        final gate = Completer<List<ArtistSuggestion>>();
        service.gate = gate;
        final first = provider.findMore(library);
        expect(provider.isFindingMore, isTrue);
        expect(await provider.findMore(library), 0, reason: 'already looking');
        gate.complete([_s('Late', related: true)]);
        expect(await first, 1);
        expect(provider.isFindingMore, isFalse);
      },
    );

    test('what it finds is saved', () async {
      service.more = [_s('New 1', related: true)];
      await provider.findMore(library);
      await pumpEventQueue();
      expect(service.saved.single.map((s) => s.name), ['New 1']);
    });

    test('a new list keeps what Find more found', () async {
      service.more = [
        _s('New 1', related: true),
        _s('Jazzer', because: '', topic: 'Jazz & Soul'),
      ];
      await provider.findMore(library);
      service.saved.clear();
      service.base = [_s('Fresh 1'), _s('Fresh 2')];
      await provider.refresh(library);
      await pumpEventQueue();
      expect(provider.suggestions.map((s) => s.name), [
        'Fresh 1',
        'Fresh 2',
        'New 1',
        'Jazzer',
      ]);
      expect(service.saved.single.map((s) => s.name), [
        'New 1',
        'Jazzer',
      ], reason: 'saved again');
    });

    test('a new list that already has them does not repeat them', () async {
      service.more = [_s('New 1', related: true)];
      await provider.findMore(library);
      service.base = [_s('New 1'), _s('Fresh')];
      await provider.refresh(library);
      expect(provider.suggestions.map((s) => s.name), ['New 1', 'Fresh']);
    });

    test(
      'an artist the listener has come to know is not carried over',
      () async {
        service.more = [_s('Rex', related: true)];
        await provider.findMore(library);
        service.base = [_s('Fresh')];
        for (var i = 0; i < 6; i++) {
          await library.addToHistory(_song('rex$i', 'Rex'));
        }
        await provider.refresh(library);
        expect(provider.suggestions.map((s) => s.name), ['Fresh']);
      },
    );

    test('a failure adds nothing and the list stays', () async {
      service.fail = true;
      final before = provider.suggestions.length;
      expect(await provider.findMore(library), 0);
      expect(provider.suggestions, hasLength(before));
      expect(provider.isFindingMore, isFalse);
    });

    test('a new list fetched meanwhile wins', () async {
      final gate = Completer<List<ArtistSuggestion>>();
      service.gate = gate;
      final looking = provider.findMore(library);
      service.base = [_s('Fresh')];
      await provider.refresh(library);
      gate.complete([_s('Stale', related: true)]);
      expect(await looking, 0);
      expect(provider.suggestions.map((s) => s.name), ['Fresh']);
    });
  });

  group('the page', () {
    late LibraryProvider library;
    late PlayerProvider player;

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      StorageService().resetForTesting();
      library = LibraryProvider();
      await pumpEventQueue();
      player = PlayerProvider();
      addTearDown(() {
        player.dispose();
        library.dispose();
      });
    });

    Future<_Fixed> pump(
      WidgetTester tester,
      List<ArtistSuggestion> items, {
      List<ArtistSuggestion> more = const [],
      Future<ArtistProfile> Function(String id)? profileLoader,
    }) async {
      tester.view.physicalSize = const Size(420, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final provider = _Fixed(items)..more = more;
      addTearDown(provider.dispose);
      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<LibraryProvider>.value(value: library),
            ChangeNotifierProvider<PlayerProvider>.value(value: player),
            ChangeNotifierProvider<ArtistsForYouProvider>.value(
              value: provider,
            ),
          ],
          child: MaterialApp(
            home: ArtistsForYouScreen(
              profileLoader:
                  profileLoader ?? (_) async => throw StateError('no page'),
            ),
          ),
        ),
      );
      await tester.pump();
      return provider;
    }

    testWidgets('a hero, then the groups, each artist with a Follow button', (
      tester,
    ) async {
      await pump(tester, [
        _s('Top', audience: '9M monthly audience', supporters: 3),
        _s('B1', because: 'Bee'),
        _s('B2', because: 'Bee'),
        _s('Near', related: true),
      ]);
      expect(find.text('Artists you might like'), findsOneWidget);
      expect(find.text('4 artists'), findsOneWidget);
      expect(find.byKey(const ValueKey('artists_hero')), findsOneWidget);
      expect(find.text('TOP PICK'), findsOneWidget);
      expect(find.text('Matches 3 of your artists'), findsOneWidget);
      expect(find.text('9M monthly audience'), findsOneWidget);
      expect(find.text('Because you listen to Bee'), findsOneWidget);
      expect(find.text('More to explore'), findsOneWidget);
      expect(find.text('B1'), findsOneWidget);
      expect(find.text('Near'), findsOneWidget);
      expect(find.byType(FollowArtistChip), findsNWidgets(4));
    });

    testWidgets('Follow follows the artist, and the button says so', (
      tester,
    ) async {
      await pump(tester, [_s('Top'), _s('B1'), _s('B2')]);
      expect(library.isFollowing('UC_B1'), isFalse);
      final chip = find.descendant(
        of: find.byKey(const ValueKey('artist_UC_B1')),
        matching: find.text('Follow'),
      );
      await tester.runAsync(() async {
        await tester.tap(chip);
        await Future<void>.delayed(const Duration(milliseconds: 50));
      });
      await tester.pump();
      expect(library.isFollowing('UC_B1'), isTrue);
      expect(find.text('Following'), findsOneWidget);
    });

    testWidgets('Find more artists adds them to the page', (tester) async {
      final provider = await pump(
        tester,
        [_s('Top'), _s('B1')],
        more: [_s('Fresh Face', related: true)],
      );
      expect(find.text('Fresh Face'), findsNothing);
      await tester.tap(find.text('Find more artists'));
      await tester.pumpAndSettle();
      expect(find.text('Fresh Face'), findsOneWidget);
      expect(find.text('More to explore'), findsOneWidget);
      expect(provider.findCalls, 1);
    });

    testWidgets('when there is nothing new it says so', (tester) async {
      await pump(tester, [_s('Top'), _s('B1')]);
      await tester.tap(find.text('Find more artists'));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('artists_find_more_note')),
        findsOneWidget,
      );
      expect(find.text('Find more artists'), findsOneWidget);
    });

    testWidgets('the top pick shows the banner of the artist page', (
      tester,
    ) async {
      final asked = <String>[];
      await pump(
        tester,
        [_s('Top'), _s('B1')],
        profileLoader: (id) async {
          asked.add(id);
          return ArtistProfile(
            browseId: id,
            name: 'Top',
            bannerUrl: 'https://img/banner',
          );
        },
      );
      await tester.pump();
      expect(asked, ['UC_Top']);
      expect(find.byKey(const ValueKey('artists_hero_banner')), findsOneWidget);
      expect(find.text('Top'), findsOneWidget);
      expect(find.text('Follow'), findsWidgets);
    });

    testWidgets(
      'without a banner, or when the page cannot load, it stays plain',
      (tester) async {
        await pump(
          tester,
          [_s('Top'), _s('B1')],
          profileLoader: (id) async => ArtistProfile(browseId: id, name: 'Top'),
        );
        await tester.pump();
        expect(find.byKey(const ValueKey('artists_hero_banner')), findsNothing);
        expect(find.text('TOP PICK'), findsOneWidget);

        await pump(tester, [_s('Top'), _s('B1')]);
        await tester.pump();
        expect(find.byKey(const ValueKey('artists_hero_banner')), findsNothing);
        expect(find.text('TOP PICK'), findsOneWidget);
      },
    );

    testWidgets('with no suggestions it explains', (tester) async {
      await pump(tester, const []);
      expect(
        find.text('Play some music and suggestions will show up here'),
        findsOneWidget,
      );
      expect(find.text('Find more artists'), findsNothing);
    });

    testWidgets('a tall list of artists fits (60 at three across)', (
      tester,
    ) async {
      await pump(tester, [
        for (var i = 0; i < 60; i++) _s('Artist $i', because: 'Bee'),
      ]);
      expect(find.text('60 artists'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('artists_group_because:Bee')),
        findsOneWidget,
      );
    });
  });
}

/// Answers from a script instead of the network.
class _Scripted extends ArtistDiscoveryService {
  _Scripted() : super(priority: const []);

  List<ArtistSuggestion> base = [_s('Base 1'), _s('Base 2')];
  List<ArtistSuggestion> more = const [];
  Completer<List<ArtistSuggestion>>? gate;
  bool fail = false;

  /// Every list handed to [saveExtras].
  final List<List<ArtistSuggestion>> saved = [];

  @override
  Future<void> saveExtras(List<ArtistSuggestion> extras) async {
    saved.add(extras);
  }

  @override
  Future<List<ArtistSuggestion>> load({
    required Iterable<SongModel> favorites,
    required Iterable<SongModel> history,
    Iterable<FollowedArtist> followed = const [],
    bool force = false,
  }) async => base;

  @override
  Future<List<ArtistSuggestion>> expand({
    required List<ArtistSuggestion> current,
    required Iterable<SongModel> favorites,
    required Iterable<SongModel> history,
    Iterable<FollowedArtist> followed = const [],
  }) {
    if (fail) return Future.error(StateError('offline'));
    final g = gate;
    if (g != null) {
      gate = null;
      return g.future;
    }
    return Future.value(more);
  }
}

/// A provider holding a fixed list; "Find more" appends [more].
class _Fixed extends ArtistsForYouProvider {
  _Fixed(this._items);

  List<ArtistSuggestion> _items;
  List<ArtistSuggestion> more = const [];
  int findCalls = 0;

  @override
  List<ArtistSuggestion> get suggestions => _items;

  @override
  Future<int> findMore(LibraryProvider library) async {
    findCalls++;
    if (more.isEmpty) return 0;
    _items = [..._items, ...more];
    more = const [];
    notifyListeners();
    return 1;
  }
}
