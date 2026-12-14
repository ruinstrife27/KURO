// "Your favorite artists" on Home: who counts as a favourite (plays, liked songs
// and following), the longer memory of the listening stats behind it, and the
// row itself.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kuro_music/models/artist_hit.dart';
import 'package:kuro_music/models/followed_artist.dart';
import 'package:kuro_music/models/listening_stats.dart';
import 'package:kuro_music/models/song_model.dart';
import 'package:kuro_music/providers/library_provider.dart';
import 'package:kuro_music/services/artist_details_filler.dart';
import 'package:kuro_music/services/favorite_artists_rules.dart';
import 'package:kuro_music/services/storage_service.dart';
import 'package:kuro_music/ui/home/favorite_artists_section.dart';
import 'package:kuro_music/ui/widgets/artist_avatar.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

SongModel _song(String id, String artist) => SongModel(
  id: id,
  title: 'Song $id',
  artist: artist,
  thumbnailUrl: '',
  duration: const Duration(minutes: 3),
);

ArtistTime _time(String name, int plays, {int seconds = 0}) =>
    ArtistTime(name: name, seconds: seconds, plays: plays);

List<String> _names(List<FavoriteArtist> artists) =>
    artists.map((a) => a.name).toList();

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('ListeningStats.topArtists', () {
    test('counts every day kept, not just the week', () {
      final stats = ListeningStats();
      final now = DateTime(2026, 11, 10);
      for (var i = 0; i < 3; i++) {
        stats.recordPlay('Old Love', now.subtract(const Duration(days: 40)));
      }
      stats.recordPlay('Recent', now);
      final top = stats.topArtists();
      expect(top.map((a) => a.name), ['Old Love', 'Recent']);
      expect(top.first.plays, 3);
      expect(stats.week(now).topArtists.map((a) => a.name), ['Recent']);
    });

    test(
      'most played first, ties to the one listened to longer, then by name',
      () {
        final stats = ListeningStats();
        final now = DateTime(2026, 11, 10);
        for (final name in ['Bee', 'Ant', 'Cat']) {
          stats.recordPlay(name, now);
          stats.recordPlay(name, now);
        }
        stats.recordListened(const Duration(minutes: 5), now, artist: 'Cat');
        stats.recordPlay('Top', now);
        stats.recordPlay('Top', now);
        stats.recordPlay('Top', now);
        expect(stats.topArtists().map((a) => a.name), [
          'Top',
          'Cat',
          'Ant',
          'Bee',
        ]);
      },
    );

    test('stops at the limit, and is empty with no listening', () {
      expect(ListeningStats().topArtists(), isEmpty);
      final stats = ListeningStats();
      final now = DateTime(2026, 11, 10);
      for (var i = 0; i < 6; i++) {
        stats.recordPlay('Artist $i', now);
      }
      expect(stats.topArtists(limit: 4), hasLength(4));
    });
  });

  group('FavoriteArtistsRules.pick', () {
    test('ranks by plays, liked songs and following together', () {
      final picked = FavoriteArtistsRules.pick(
        listened: [_time('Played', 9), _time('Liked', 2), _time('Followed', 0)],
        favorites: [_song('f1', 'Liked'), _song('f2', 'Liked')],
        followed: const [FollowedArtist(browseId: 'UC_F', name: 'Followed')],
      );
      // Played 9, Liked 2 + 2*2 = 6, Followed 4.
      expect(_names(picked), ['Played', 'Liked', 'Followed']);
      expect(picked.map((a) => a.score), [9, 6, 4]);
    });

    test(
      'an artist played once is not a favourite, and few favourites hide the row',
      () {
        expect(
          FavoriteArtistsRules.pick(
            listened: [_time('A', 5), _time('B', 4), _time('Once', 1)],
          ),
          isEmpty,
          reason: 'only two qualify, a row of two is not shown',
        );
        final three = FavoriteArtistsRules.pick(
          listened: [
            _time('A', 5),
            _time('B', 4),
            _time('C', 3),
            _time('Once', 1),
          ],
        );
        expect(_names(three), ['A', 'B', 'C']);
      },
    );

    test(
      'the recent history stands in for young stats, and is not added on top',
      () {
        final history = [
          for (var i = 0; i < 4; i++) _song('a$i', 'Alpha'),
          for (var i = 0; i < 3; i++) _song('b$i', 'Beta'),
          for (var i = 0; i < 3; i++) _song('c$i', 'Gamma'),
        ];
        final picked = FavoriteArtistsRules.pick(
          listened: [_time('Alpha', 6)],
          history: history,
        );
        expect(_names(picked), ['Alpha', 'Beta', 'Gamma']);
        expect(
          picked.first.plays,
          6,
          reason: 'the larger of the two, not 6 + 4',
        );
      },
    );

    test('a followed artist brings their page id and portrait', () {
      final picked = FavoriteArtistsRules.pick(
        listened: [_time('Rex', 5), _time('B', 5), _time('C', 5)],
        followed: const [
          FollowedArtist(
            browseId: 'UC_REX',
            name: 'Rex',
            imageUrl: 'https://img/rex',
          ),
        ],
      );
      final rex = picked.firstWhere((a) => a.key == 'rex');
      expect(rex.browseId, 'UC_REX');
      expect(rex.imageUrl, 'https://img/rex');
      expect(rex.followed, isTrue);
      expect(
        picked.where((a) => a.key != 'rex').every((a) => !a.followed),
        isTrue,
      );
    });

    test(
      'keeps a song of theirs to find the page by, from history or likes',
      () {
        final picked = FavoriteArtistsRules.pick(
          listened: [_time('A', 5), _time('B', 5), _time('C', 5)],
          history: [_song('h1', 'A')],
          favorites: [_song('f1', 'B'), _song('f2', 'A')],
        );
        expect(picked.firstWhere((a) => a.key == 'a').songId, 'h1');
        expect(picked.firstWhere((a) => a.key == 'b').songId, 'f1');
        expect(picked.firstWhere((a) => a.key == 'c').songId, isEmpty);
      },
    );

    test('equal scores are put in name order, and the row has a limit', () {
      final listened = [
        for (var i = 0; i < 20; i++)
          _time('Artist ${i.toString().padLeft(2, '0')}', 5),
      ];
      final picked = FavoriteArtistsRules.pick(listened: listened.reversed);
      expect(picked, hasLength(FavoriteArtistsRules.limit));
      expect(picked.first.name, 'Artist 00');
      expect(picked[1].name, 'Artist 01');
      expect(
        FavoriteArtistsRules.pick(listened: listened, max: 4),
        hasLength(4),
      );
    });

    test(
      'names are matched by their first credited artist, and blanks are ignored',
      () {
        final picked = FavoriteArtistsRules.pick(
          listened: [_time('Duo One', 3), _time('', 50), _time('  ', 50)],
          history: [
            _song('x', 'Duo One, Duo Two'),
            _song('y', 'Other'),
            _song('z', 'Third'),
          ],
          favorites: [_song('f', 'Other'), _song('g', 'Third')],
        );
        expect(_names(picked), containsAll(['Duo One', 'Other', 'Third']));
        expect(picked.where((a) => a.key.trim().isEmpty), isEmpty);
      },
    );
  });

  group('the row on Home', () {
    late LibraryProvider library;

    setUp(() {
      SharedPreferences.setMockInitialValues({});
      StorageService().resetForTesting();
      library = LibraryProvider();
      addTearDown(library.dispose);
    });

    Future<void> play(String artist, int times) async {
      for (var i = 0; i < times; i++) {
        await library.addToHistory(_song('$artist$i', artist));
      }
    }

    Future<void> pump(
      WidgetTester tester, {
      ArtistDetailsFiller? filler,
      Future<List<ArtistHit>> Function(String)? search,
    }) async {
      await tester.pumpWidget(
        ChangeNotifierProvider<LibraryProvider>.value(
          value: library,
          child: MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(
                child: FavoriteArtistsSection(
                  filler:
                      filler ??
                      ArtistDetailsFiller(
                        profile: (_) => throw StateError('no'),
                        search: (_) async => const [],
                      ),
                  search: search ?? (_) async => const [],
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
    }

    testWidgets('shows nothing until there are a few favourites', (
      tester,
    ) async {
      await tester.runAsync(() async {
        await play('Rex', 5);
        await play('Mira', 4);
      });
      await pump(tester);
      expect(find.text('Your favorite artists'), findsNothing);
    });

    testWidgets('shows the favourites strongest first with their plays', (
      tester,
    ) async {
      await tester.runAsync(() async {
        await play('Rex', 6);
        await play('Mira', 4);
        await play('Air', 3);
        await play('Passerby', 1);
      });
      await pump(tester);

      expect(find.text('Your favorite artists'), findsOneWidget);
      expect(find.text('Rex'), findsOneWidget);
      expect(find.text('6 plays'), findsOneWidget);
      expect(find.text('Passerby'), findsNothing);
      final rex = tester.getTopLeft(find.text('Rex')).dx;
      final mira = tester.getTopLeft(find.text('Mira')).dx;
      final air = tester.getTopLeft(find.text('Air')).dx;
      expect(rex, lessThan(mira));
      expect(mira, lessThan(air));
    });

    testWidgets('a portrait is looked up for an artist who is not followed', (
      tester,
    ) async {
      await tester.runAsync(() async {
        await play('Rex', 6);
        await play('Mira', 4);
        await play('Air', 3);
      });
      final asked = <String>[];
      final filler = ArtistDetailsFiller(
        profile: (_) => throw StateError('no'),
        search: (query) async {
          asked.add(query);
          return [
            ArtistHit(
              browseId: 'UC_$query',
              name: query,
              photoUrl: 'https://img/$query',
            ),
          ];
        },
      );
      await pump(tester, filler: filler);
      await tester.pump();
      await tester.pump();

      expect(asked.toSet(), {'Rex', 'Mira', 'Air'});
      final avatars = tester.widgetList<ArtistAvatar>(
        find.byType(ArtistAvatar),
      );
      expect(avatars.map((a) => a.imageUrl), contains('https://img/Rex'));
    });

    testWidgets(
      'the same artists are not looked up again when the library changes',
      (tester) async {
        await tester.runAsync(() async {
          await play('Rex', 6);
          await play('Mira', 4);
          await play('Air', 3);
        });
        var lookups = 0;
        final filler = ArtistDetailsFiller(
          profile: (_) => throw StateError('no'),
          search: (query) async {
            lookups++;
            return const [];
          },
        );
        await pump(tester, filler: filler);
        await tester.pump();
        final first = lookups;
        expect(first, 3);

        await tester.runAsync(() => play('Rex', 1));
        await tester.pump();
        await tester.pump();
        expect(lookups, first);
      },
    );

    testWidgets(
      'an artist with no page to open says so instead of opening nothing',
      (tester) async {
        // Known only from the long-term counts: no song and no page id.
        await tester.runAsync(() async {
          await play('Rex', 6);
          await play('Mira', 4);
          await play('Air', 3);
          // Push the three songs out of the recent history of 50.
          for (var i = 0; i < 55; i++) {
            await library.addToHistory(_song('filler$i', 'Filler $i'));
          }
        });
        await pump(tester);
        await tester.pump();
        expect(find.text('Rex'), findsOneWidget);

        await tester.tap(find.text('Rex'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
        expect(find.text('Could not open Rex'), findsOneWidget);
        await tester.pump(const Duration(seconds: 5));
      },
    );
  });
}
