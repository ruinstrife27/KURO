// Community playlists on Home: lists other people made, searched from the
// listener's taste, kept for a few hours, shown as a row.

import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kuro_music/models/followed_artist.dart';
import 'package:kuro_music/models/onboarding_profile.dart';
import 'package:kuro_music/models/search_results.dart';
import 'package:kuro_music/models/song_model.dart';
import 'package:kuro_music/providers/community_playlists_provider.dart';
import 'package:kuro_music/providers/library_provider.dart';
import 'package:kuro_music/providers/player_provider.dart';
import 'package:kuro_music/services/community_playlists.dart';
import 'package:kuro_music/services/storage_service.dart';
import 'package:kuro_music/theme/app_theme.dart';
import 'package:kuro_music/ui/home/community_playlists_section.dart';
import 'package:kuro_music/ui/home/home_skeletons.dart';
import 'package:kuro_music/ui/screens/playlist_screen.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

PlaylistHit _hit(String id, [String? title, String owner = 'Someone']) =>
    PlaylistHit(
      playlistId: id,
      title: title ?? 'Playlist $id',
      owner: owner,
      detail: '40 songs',
      thumbnailUrl: 'https://img/$id',
    );

final _day = DateTime(2026, 11, 8, 10);

SongModel _song(String id, String artist) => SongModel(
  id: id,
  title: 'Song $id',
  artist: artist,
  thumbnailUrl: '',
  duration: const Duration(minutes: 3),
);

void main() {
  group('the searches', () {
    test('no taste, no searches', () {
      expect(
        CommunityPlaylistRules.queries(genres: [], artists: [], now: _day),
        isEmpty,
      );
    });

    test('two for the strongest artists, then genres fill the rest', () {
      final q = CommunityPlaylistRules.queries(
        genres: ['Pop & Hits', 'Jazz & Soul', 'Lo-Fi & Chill'],
        artists: ['Rex', 'Air', 'Bo'],
        now: _day,
      );
      expect(q, hasLength(CommunityPlaylistRules.maxQueries));
      expect(q.take(2), ['Rex playlist', 'Air playlist']);
      expect(q, isNot(contains('Bo playlist')));
      expect(q.skip(2).every((s) => s.endsWith(' playlist')), isTrue);
    });

    test('a new listener with only genres gets genre searches', () {
      final q = CommunityPlaylistRules.queries(
        genres: ['Pop & Hits', 'Jazz & Soul', 'Lo-Fi & Chill'],
        artists: [],
        now: _day,
      );
      expect(q.toSet(), {
        'Pop & Hits playlist',
        'Jazz & Soul playlist',
        'Lo-Fi & Chill playlist',
      });
    });

    test('the genres turn with the day, so the row is not always the same', () {
      final genres = ['A', 'B', 'C', 'D', 'E', 'F'];
      final today = CommunityPlaylistRules.queries(
        genres: genres,
        artists: ['Rex'],
        now: _day,
      );
      final tomorrow = CommunityPlaylistRules.queries(
        genres: genres,
        artists: ['Rex'],
        now: _day.add(const Duration(days: 1)),
      );
      expect(today, isNot(tomorrow));
      expect(today.first, tomorrow.first, reason: 'the artist stays');
      // Within one day the answer does not change.
      expect(
        CommunityPlaylistRules.queries(
          genres: genres,
          artists: ['Rex'],
          now: _day.add(const Duration(hours: 5)),
        ),
        today,
      );
    });

    test('blank names and repeats are left out', () {
      final q = CommunityPlaylistRules.queries(
        genres: ['', ' ', 'Pop'],
        artists: ['  ', 'Rex', 'rex'],
        now: _day,
      );
      expect(q, ['Rex playlist', 'Pop playlist']);
    });

    test('the signature changes with the searches', () {
      final a = CommunityPlaylistRules.signature([
        'Rex playlist',
        'Pop playlist',
      ]);
      expect(
        CommunityPlaylistRules.signature(['rex playlist', 'pop playlist']),
        a,
      );
      expect(
        CommunityPlaylistRules.signature(['Air playlist', 'Pop playlist']),
        isNot(a),
      );
    });
  });

  group('the row', () {
    test('takes one from each search in turn', () {
      final row = CommunityPlaylistRules.merge([
        [_hit('a1'), _hit('a2'), _hit('a3')],
        [_hit('b1'), _hit('b2')],
      ]);
      expect(row.map((h) => h.playlistId), ['a1', 'b1', 'a2', 'b2', 'a3']);
    });

    test('leaves out repeats, by id and by name, and what is unusable', () {
      final row = CommunityPlaylistRules.merge([
        [
          _hit('a1', 'Chill Mix'),
          _hit('a2'),
          _hit('', 'No id'),
          _hit('a3', ' '),
        ],
        [_hit('a1', 'Other name'), _hit('b2', 'chill mix'), _hit('b3')],
      ]);
      expect(row.map((h) => h.playlistId), ['a1', 'a2', 'b3']);
    });

    test('one search cannot fill the row, and the row has a limit', () {
      final row = CommunityPlaylistRules.merge([
        [for (var i = 0; i < 30; i++) _hit('a$i')],
      ]);
      expect(row, hasLength(CommunityPlaylistRules.perQueryLimit));

      final many = CommunityPlaylistRules.merge([
        for (var s = 0; s < 4; s++)
          [for (var i = 0; i < 6; i++) _hit('s$s-$i')],
      ]);
      expect(many, hasLength(CommunityPlaylistRules.homeLimit));
    });

    test('nothing in, nothing out', () {
      expect(CommunityPlaylistRules.merge([]), isEmpty);
      expect(CommunityPlaylistRules.merge([[], []]), isEmpty);
    });

    test('a playlist is saved and read back', () {
      final hit = _hit('x', 'Road trip', 'Ann');
      final again = PlaylistHit.fromMap(hit.toMap())!;
      expect(again.playlistId, 'x');
      expect(again.title, 'Road trip');
      expect(again.owner, 'Ann');
      expect(again.thumbnailUrl, 'https://img/x');
      expect(PlaylistHit.fromMap('bad'), isNull);
      expect(PlaylistHit.fromMap({'id': '', 'title': 'x'}), isNull);
    });
  });

  group('the provider', () {
    late LibraryProvider library;
    late List<String> asked;
    var now = _day;
    Map<String, Object> answers = {};

    Future<SearchResults> search(String query) async {
      asked.add(query);
      final answer = answers[query];
      if (answer is Exception) throw answer;
      return SearchResults(
        playlists: (answer as List<PlaylistHit>?) ?? const [],
      );
    }

    CommunityPlaylistsProvider make() {
      final provider = CommunityPlaylistsProvider(
        search: search,
        clock: () => now,
      );
      addTearDown(provider.dispose);
      return provider;
    }

    Future<void> taste(List<String> genres) => StorageService()
        .saveOnboardingProfile(OnboardingProfile(genres: genres));

    setUp(() async {
      SharedPreferences.setMockInitialValues({'kuro_smart_radio': false});
      StorageService().resetForTesting();
      asked = [];
      now = _day;
      answers = {
        'Rex playlist': [_hit('r1'), _hit('r2')],
        'Pop & Hits playlist': [_hit('p1'), _hit('p2')],
        'Jazz & Soul playlist': [_hit('j1')],
      };
      library = LibraryProvider(clock: () => now);
      await pumpEventQueue(times: 40);
    });

    tearDown(() => library.dispose());

    test('a listener with no taste gets no row', () async {
      final provider = make();
      await provider.ensureLoaded(library);
      expect(provider.picks, isEmpty);
      expect(provider.settled, isTrue);
      expect(asked, isEmpty);
    });

    test(
      'searches from the genres and the followed artists, and merges',
      () async {
        await taste(['Pop & Hits', 'Jazz & Soul']);
        await library.toggleFollow(
          const FollowedArtist(browseId: 'UC1', name: 'Rex'),
        );
        final provider = make();
        await provider.ensureLoaded(library);

        expect(asked.toSet(), {
          'Rex playlist',
          'Pop & Hits playlist',
          'Jazz & Soul playlist',
        });
        expect(provider.picks.map((h) => h.playlistId).toSet(), {
          'r1',
          'r2',
          'p1',
          'p2',
          'j1',
        });
        expect(provider.settled, isTrue);
        expect(provider.isLoading, isFalse);
      },
    );

    test('artists the listener plays count, the most played first', () async {
      await taste(['Pop & Hits']);
      for (final id in ['1', '2', '3']) {
        await library.addToHistory(_song('h$id', 'Air'));
      }
      await library.addToHistory(_song('x', 'Rex'));
      final provider = make();
      await provider.ensureLoaded(library);
      expect(asked.first, 'Air playlist');
      expect(asked[1], 'Rex playlist');
    });

    test(
      'the row is reused for a while and made again after the time',
      () async {
        await taste(['Pop & Hits']);
        final provider = make();
        await provider.ensureLoaded(library);
        final first = asked.length;

        now = now.add(const Duration(hours: 1));
        await provider.ensureLoaded(library);
        expect(asked.length, first, reason: 'still fresh, no new requests');

        now = now.add(CommunityPlaylistRules.cacheTtl);
        await provider.ensureLoaded(library);
        expect(asked.length, greaterThan(first));
      },
    );

    test('a changed taste searches again at once', () async {
      await taste(['Pop & Hits']);
      final provider = make();
      await provider.ensureLoaded(library);
      final first = asked.length;

      await library.toggleFollow(
        const FollowedArtist(browseId: 'UC1', name: 'Rex'),
      );
      await provider.ensureLoaded(library);
      expect(asked.length, greaterThan(first));
      expect(provider.picks.any((h) => h.playlistId == 'r1'), isTrue);
    });

    test('refresh searches again even when fresh', () async {
      await taste(['Pop & Hits']);
      final provider = make();
      await provider.ensureLoaded(library);
      final first = asked.length;
      await provider.refresh(library);
      expect(asked.length, greaterThan(first));
    });

    test('one search that fails does not hide the others', () async {
      await taste(['Pop & Hits', 'Jazz & Soul']);
      answers['Jazz & Soul playlist'] = Exception('no');
      final provider = make();
      await provider.ensureLoaded(library);
      expect(provider.picks.map((h) => h.playlistId), ['p1', 'p2']);
    });

    test('when every search fails the last row stays', () async {
      await taste(['Pop & Hits']);
      final provider = make();
      await provider.ensureLoaded(library);
      expect(provider.picks, isNotEmpty);

      answers['Pop & Hits playlist'] = Exception('offline');
      await provider.refresh(library);
      expect(provider.picks.map((h) => h.playlistId), ['p1', 'p2']);
    });

    test('a new run starts from the row saved on the phone', () async {
      await taste(['Pop & Hits']);
      await make().ensureLoaded(library);
      final first = asked.length;

      final later = make();
      await later.ensureLoaded(library);
      expect(asked.length, first, reason: 'the saved row is fresh and fits');
      expect(later.picks.map((h) => h.playlistId), ['p1', 'p2']);
    });

    test('a saved row for another taste is not used as the answer', () async {
      await taste(['Pop & Hits']);
      await make().ensureLoaded(library);
      final first = asked.length;

      await taste(['Jazz & Soul']);
      final later = make();
      await later.ensureLoaded(library);
      expect(asked.length, greaterThan(first));
      expect(later.picks.map((h) => h.playlistId), ['j1']);
    });

    test('nothing happens while the library is still loading', () async {
      await taste(['Pop & Hits']);
      final loading = LibraryProvider();
      addTearDown(loading.dispose);
      expect(loading.isLoading, isTrue);
      final provider = make();
      await provider.ensureLoaded(loading);
      expect(asked, isEmpty);
      expect(provider.settled, isFalse);
    });
  });

  group('the section', () {
    late LibraryProvider library;
    late CommunityPlaylistsProvider provider;
    late PlayerProvider player;
    var gate = Completer<void>();
    var wait = false;

    setUp(() async {
      SharedPreferences.setMockInitialValues({'kuro_smart_radio': false});
      StorageService().resetForTesting();
      wait = false;
      gate = Completer<void>();
      await StorageService().saveOnboardingProfile(
        const OnboardingProfile(genres: ['Pop & Hits']),
      );
      library = LibraryProvider();
      player = PlayerProvider();
      addTearDown(player.dispose);
      await pumpEventQueue(times: 40);
      provider = CommunityPlaylistsProvider(
        search: (query) async {
          if (wait) await gate.future;
          // No pictures: a test cannot fetch them.
          return const SearchResults(
            playlists: [
              PlaylistHit(
                playlistId: 'p1',
                title: 'Late night drive',
                owner: 'Ann',
                detail: '40 songs',
              ),
              PlaylistHit(
                playlistId: 'p2',
                title: 'Gym hits',
                owner: 'Someone',
                detail: '40 songs',
              ),
            ],
          );
        },
      );
      addTearDown(() {
        library.dispose();
        provider.dispose();
      });
    });

    Future<void> pump(WidgetTester tester, {bool light = false}) async {
      // Pictures go through the cache manager, which asks for a folder.
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
            const MethodChannel('plugins.flutter.io/path_provider'),
            (call) async => Directory.systemTemp.path,
          );
      addTearDown(
        () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(
              const MethodChannel('plugins.flutter.io/path_provider'),
              null,
            ),
      );
      tester.view.physicalSize = const Size(1080, 2000);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<LibraryProvider>.value(value: library),
            ChangeNotifierProvider<PlayerProvider>.value(value: player),
            ChangeNotifierProvider<CommunityPlaylistsProvider>.value(
              value: provider,
            ),
          ],
          child: MaterialApp(
            theme: light ? AppTheme.lightTheme : AppTheme.darkTheme,
            home: const Scaffold(
              body: SingleChildScrollView(child: CommunityPlaylistsSection()),
            ),
          ),
        ),
      );
      await tester.pump();
    }

    for (final light in [false, true]) {
      testWidgets(
        '${light ? 'Linen' : 'Midnight'}: shows the playlists with who made them',
        (tester) async {
          await pump(tester, light: light);
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 200)),
          );
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 300));

          expect(find.text('Community playlists'), findsOneWidget);
          expect(find.text('Late night drive'), findsOneWidget);
          expect(find.text('Ann · 40 songs'), findsOneWidget);
          expect(find.text('Gym hits'), findsOneWidget);
          expect(find.byType(CarouselSkeleton), findsNothing);
          expect(tester.takeException(), isNull);
        },
      );
    }

    testWidgets('shows placeholders while the first row is fetched', (
      tester,
    ) async {
      wait = true;
      await pump(tester);
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 100)),
      );
      await tester.pump();
      expect(find.byType(CarouselSkeleton), findsOneWidget);
      expect(find.text('Community playlists'), findsNothing);

      gate.complete();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 100)),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byType(CarouselSkeleton), findsNothing);
      expect(find.text('Community playlists'), findsOneWidget);
    });

    testWidgets('shows nothing when there is no taste to search from', (
      tester,
    ) async {
      await StorageService().saveOnboardingProfile(OnboardingProfile.empty);
      await pump(tester);
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 200)),
      );
      await tester.pump();
      expect(find.text('Community playlists'), findsNothing);
      expect(find.byType(CarouselSkeleton), findsNothing);
    });

    testWidgets('a tap opens the playlist page', (tester) async {
      await pump(tester);
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 200)),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      await tester.tap(find.text('Late night drive'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(find.byType(RemotePlaylistScreen), findsOneWidget);
      final screen = tester.widget<RemotePlaylistScreen>(
        find.byType(RemotePlaylistScreen),
      );
      expect(screen.playlistId, 'p1');
      expect(screen.title, 'Late night drive');
      expect(screen.owner, 'Ann');
    });
  });
}
