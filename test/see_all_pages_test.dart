// The "See all" pages opened from Home sections: the shared frame, the song
// pages (Made for You, Trending, Fresh Finds, account shelves), the grids
// (playlists, mixes, community) and the artist and mood pages.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kuro_music/models/artist_hit.dart';
import 'package:kuro_music/models/onboarding_profile.dart';
import 'package:kuro_music/models/playlist_model.dart';
import 'package:kuro_music/models/search_results.dart';
import 'package:kuro_music/models/song_model.dart';
import 'package:kuro_music/providers/community_playlists_provider.dart';
import 'package:kuro_music/providers/connectivity_provider.dart';
import 'package:kuro_music/providers/library_provider.dart';
import 'package:kuro_music/providers/player_provider.dart';
import 'package:kuro_music/services/artist_details_filler.dart';
import 'package:kuro_music/services/community_playlists.dart';
import 'package:kuro_music/services/genre_catalog.dart';
import 'package:kuro_music/services/storage_service.dart';
import 'package:kuro_music/ui/artist/follow_artist_chip.dart';
import 'package:kuro_music/ui/home/community_playlists_section.dart';
import 'package:kuro_music/ui/home/favorite_artists_section.dart';
import 'package:kuro_music/ui/home/offline_sections.dart';
import 'package:kuro_music/ui/home/see_all/community_playlists_screen.dart';
import 'package:kuro_music/ui/home/see_all/favorite_artists_screen.dart';
import 'package:kuro_music/ui/home/see_all/mixes_screen.dart';
import 'package:kuro_music/ui/home/see_all/moods_screen.dart';
import 'package:kuro_music/ui/home/see_all/playlists_screen.dart';
import 'package:kuro_music/ui/home/see_all/see_all_scaffold.dart';
import 'package:kuro_music/ui/home/see_all/song_feed_screen.dart';
import 'package:kuro_music/ui/home/your_mixes_section.dart';
import 'package:kuro_music/ui/widgets/song_tile.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

SongModel _song(String id, [String artist = 'Artist']) => SongModel(
  id: id,
  title: 'Song $id',
  artist: artist,
  thumbnailUrl: '',
  duration: const Duration(minutes: 3),
);

PlaylistModel _playlist(String id, String title, {DateTime? at}) =>
    PlaylistModel(id: id, title: title, createdAt: at, songs: [_song('s$id')]);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('mergeSongs', () {
    test('keeps the first list in order and adds only what is new', () {
      final merged = mergeSongs(
        [_song('a'), _song('b')],
        [_song('b'), _song('c'), _song('a')],
      );
      expect(merged.map((s) => s.id), ['a', 'b', 'c']);
    });

    test('leaves out songs with no id and repeats inside one list', () {
      final merged = mergeSongs([_song('a'), _song('a'), _song('')], const []);
      expect(merged.map((s) => s.id), ['a']);
    });
  });

  group('sortedPlaylists', () {
    final old = _playlist('1', 'banana', at: DateTime(2026, 1, 1));
    final mid = _playlist('2', 'Apple', at: DateTime(2026, 6, 1));
    final newest = _playlist('3', 'cherry', at: DateTime(2026, 11, 1));

    test('recent puts the newest first', () {
      expect(
        sortedPlaylists([
          old,
          newest,
          mid,
        ], PlaylistSort.recent).map((p) => p.id),
        ['3', '2', '1'],
      );
    });

    test('by name ignores case', () {
      expect(
        sortedPlaylists([
          newest,
          old,
          mid,
        ], PlaylistSort.name).map((p) => p.title),
        ['Apple', 'banana', 'cherry'],
      );
    });

    test('does not change the list it was given', () {
      final input = [old, newest, mid];
      sortedPlaylists(input, PlaylistSort.name);
      expect(input.map((p) => p.id), ['1', '3', '2']);
    });
  });

  group('the pages', () {
    late LibraryProvider library;
    late PlayerProvider player;
    late ConnectivityProvider connectivity;

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      StorageService().resetForTesting();
      library = LibraryProvider();
      await pumpEventQueue();
      player = PlayerProvider();
      connectivity = ConnectivityProvider(probe: () async => true);
      addTearDown(() {
        player.dispose();
        library.dispose();
        connectivity.dispose();
      });
    });

    Future<void> pump(
      WidgetTester tester,
      Widget child, {
      CommunityPlaylistsProvider? community,
    }) async {
      // A tall phone, so a grid's second row is built too.
      tester.view.physicalSize = const Size(420, 1800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<LibraryProvider>.value(value: library),
            ChangeNotifierProvider<PlayerProvider>.value(value: player),
            ChangeNotifierProvider<ConnectivityProvider>.value(
              value: connectivity,
            ),
            if (community != null)
              ChangeNotifierProvider<CommunityPlaylistsProvider>.value(
                value: community,
              ),
          ],
          child: MaterialApp(home: child),
        ),
      );
      await tester.pump();
    }

    group('the frame', () {
      testWidgets('shows the title, the line under it and the actions', (
        tester,
      ) async {
        await pump(
          tester,
          SeeAllScaffold(
            title: 'My page',
            subtitle: '3 songs',
            onPlay: () {},
            onShuffle: () {},
            slivers: const [SeeAllEmpty(message: 'Nothing')],
          ),
        );
        expect(find.text('My page'), findsOneWidget);
        expect(find.text('3 songs'), findsOneWidget);
        expect(find.text('Play'), findsOneWidget);
        expect(find.byTooltip('Shuffle'), findsOneWidget);
        expect(find.text('Nothing'), findsOneWidget);
      });

      testWidgets('has no Play row unless it is given the actions', (
        tester,
      ) async {
        await pump(
          tester,
          const SeeAllScaffold(
            title: 'Plain',
            slivers: [SeeAllEmpty(message: 'Nothing')],
          ),
        );
        expect(find.text('Play'), findsNothing);
        expect(find.byKey(const ValueKey('see_all_subtitle')), findsNothing);
      });

      testWidgets('the error state offers Try again', (tester) async {
        var tries = 0;
        await pump(
          tester,
          SeeAllScaffold(
            title: 'Broken',
            slivers: [SeeAllError(onRetry: () => tries++)],
          ),
        );
        await tester.tap(find.text('Try again'));
        expect(tries, 1);
      });
    });

    group('SongFeedScreen', () {
      testWidgets('opens at once with the row from Home', (tester) async {
        await pump(
          tester,
          SongFeedScreen(
            title: 'Made for You',
            queueLabel: 'Made for you',
            initial: [_song('a'), _song('b')],
          ),
        );
        expect(find.text('Made for You'), findsOneWidget);
        expect(find.text('2 songs'), findsOneWidget);
        expect(find.byType(SongTile), findsNWidgets(2));
        expect(find.text('Play'), findsOneWidget);
      });

      testWidgets('adds what the loader finds after the Home row', (
        tester,
      ) async {
        await pump(
          tester,
          SongFeedScreen(
            title: 'Trending Now',
            queueLabel: 'Trending now',
            initial: [_song('a')],
            loader: () async => [_song('a'), _song('b'), _song('c')],
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('3 songs'), findsOneWidget);
        expect(find.text('Song a'), findsOneWidget);
        expect(find.text('Song c'), findsOneWidget);
      });

      testWidgets('keeps the Home row if the loader fails', (tester) async {
        await pump(
          tester,
          SongFeedScreen(
            title: 'Fresh Finds',
            queueLabel: 'Fresh finds',
            initial: [_song('a')],
            loader: () async => throw StateError('offline'),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Song a'), findsOneWidget);
        expect(find.text('Try again'), findsNothing);
      });

      testWidgets('with nothing at all it offers Try again, and it works', (
        tester,
      ) async {
        var calls = 0;
        await pump(
          tester,
          SongFeedScreen(
            title: 'Trending Now',
            queueLabel: 'Trending now',
            loader: () async {
              calls++;
              if (calls == 1) throw StateError('offline');
              return [_song('x')];
            },
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Try again'), findsOneWidget);

        await tester.tap(find.text('Try again'));
        await tester.pumpAndSettle();
        expect(find.text('Song x'), findsOneWidget);
        expect(find.text('Try again'), findsNothing);
      });

      testWidgets('says so when there is nothing to show', (tester) async {
        await pump(
          tester,
          SongFeedScreen(
            title: 'Trending Now',
            queueLabel: 'Trending now',
            loader: () async => const [],
            emptyMessage: 'Nothing is trending right now.',
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Nothing is trending right now.'), findsOneWidget);
        expect(find.text('Play'), findsNothing);
      });

      testWidgets('a page with no loader is just the row', (tester) async {
        await pump(
          tester,
          SongFeedScreen(
            title: 'Shelf',
            queueLabel: 'Shelf',
            initial: [for (var i = 0; i < 5; i++) _song('s$i')],
          ),
        );
        expect(find.text('5 songs'), findsOneWidget);
      });
    });

    group('PlaylistsScreen', () {
      Future<void> make(WidgetTester tester, List<String> titles) =>
          tester.runAsync(() async {
            for (final title in titles) {
              final id = await library.createPlaylist(title);
              await library.addSongToPlaylist(id, _song('s$title'));
            }
          });

      testWidgets('lists every playlist with the counts under the title', (
        tester,
      ) async {
        await make(tester, ['One', 'Two', 'Three', 'Four', 'Five', 'Six']);
        await pump(tester, const PlaylistsScreen());
        expect(find.text('Your playlists'), findsOneWidget);
        expect(find.text('6 playlists · 6 songs'), findsOneWidget);
        expect(find.byType(PlaylistTile), findsWidgets);
      });

      testWidgets('A to Z puts the names in order', (tester) async {
        await make(tester, ['Banana', 'Apple', 'Cherry']);
        await pump(tester, const PlaylistsScreen());
        await tester.tap(find.text('A to Z'));
        await tester.pump();
        final apple = tester.getTopLeft(find.text('Apple'));
        final banana = tester.getTopLeft(find.text('Banana'));
        final cherry = tester.getTopLeft(find.text('Cherry'));
        // Two across: Apple, Banana on the first row, Cherry below.
        expect(apple.dx, lessThan(banana.dx));
        expect(cherry.dy, greaterThan(apple.dy));
      });

      testWidgets('New makes a playlist that shows on the page', (
        tester,
      ) async {
        await make(tester, ['Old']);
        await pump(tester, const PlaylistsScreen());
        await tester.tap(find.text('New'));
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(TextField), 'Road trip');
        await tester.tap(find.text('Create'));
        await tester.pumpAndSettle();
        expect(library.playlists.map((p) => p.title), contains('Road trip'));
        expect(find.text('Road trip'), findsOneWidget);
      });

      testWidgets('offline it lists only playlists fully on the phone', (
        tester,
      ) async {
        final a = _song('a'), b = _song('b');
        await tester.runAsync(() async {
          final full = await library.createPlaylist('On phone');
          await library.addSongToPlaylist(full, a);
          final part = await library.createPlaylist('Not here');
          await library.addSongToPlaylist(part, b);
          await library.markDownloaded(a);
        });
        await pump(tester, const PlaylistsScreen(playableOnly: true));
        expect(find.text('On phone'), findsOneWidget);
        expect(find.text('Not here'), findsNothing);
        expect(find.text('New'), findsNothing);
      });

      testWidgets('with none it says so', (tester) async {
        await pump(tester, const PlaylistsScreen());
        expect(
          find.text('No playlists yet. Make one and fill it with songs.'),
          findsOneWidget,
        );
      });

      testWidgets('See all on the Home card opens it', (tester) async {
        await make(tester, ['One', 'Two']);
        await pump(
          tester,
          const Scaffold(
            body: SingleChildScrollView(child: HomePlaylistsSection()),
          ),
        );
        await tester.tap(find.text('See all'));
        await tester.pumpAndSettle();
        expect(find.byType(PlaylistsScreen), findsOneWidget);
      });
    });

    group('MixesScreen', () {
      testWidgets('says what it needs when there is no taste yet', (
        tester,
      ) async {
        await pump(tester, const MixesScreen());
        expect(
          find.text(
            'Play a few songs and the mixes made from them show up here.',
          ),
          findsOneWidget,
        );
      });

      testWidgets('shows a mix for each top artist, and opens from Home', (
        tester,
      ) async {
        for (final entry in [
          ['r1', 'Rex'],
          ['r2', 'Rex'],
          ['a1', 'Air'],
          ['a2', 'Air'],
          ['m1', 'Mira'],
          ['m2', 'Mira'],
        ]) {
          await library.addToHistory(_song(entry[0], entry[1]));
        }
        await pump(tester, const MixesScreen());
        expect(find.text('Your mixes'), findsOneWidget);
        expect(find.text('Rex Mix'), findsOneWidget);
        expect(find.text('Air Mix'), findsOneWidget);
        expect(find.text('Mira Mix'), findsOneWidget);

        await pump(
          tester,
          const Scaffold(
            body: SingleChildScrollView(child: YourMixesSection()),
          ),
        );
        await tester.tap(find.text('See all'));
        await tester.pumpAndSettle();
        expect(find.byType(MixesScreen), findsOneWidget);
      });
    });

    group('CommunityPlaylistsScreen', () {
      PlaylistHit hit(int i) => PlaylistHit(
        playlistId: 'PL$i',
        title: 'Playlist $i',
        owner: 'Owner $i',
        thumbnailUrl: 'https://img/$i',
      );

      testWidgets('lists more than the Home row holds', (tester) async {
        await StorageService().saveOnboardingProfile(
          const OnboardingProfile(genres: ['Pop & Hits', 'Jazz & Soul']),
        );
        var asked = 0;
        final community = CommunityPlaylistsProvider(
          search: (query) async {
            final base = ++asked * 100;
            return SearchResults(
              playlists: [for (var i = 0; i < 8; i++) hit(base + i)],
            );
          },
        );
        addTearDown(community.dispose);
        await tester.runAsync(() => community.ensureLoaded(library));
        expect(
          community.allPicks.length,
          greaterThan(CommunityPlaylistRules.homeLimit),
        );
        expect(community.picks, hasLength(CommunityPlaylistRules.homeLimit));
        expect(
          community.allPicks.take(CommunityPlaylistRules.homeLimit).toList(),
          community.picks,
        );

        await pump(
          tester,
          const CommunityPlaylistsScreen(),
          community: community,
        );
        expect(find.text('Community playlists'), findsOneWidget);
        expect(
          find.text('${community.allPicks.length} playlists'),
          findsOneWidget,
        );
      });

      testWidgets('says so when nothing was found', (tester) async {
        final community = CommunityPlaylistsProvider(
          search: (query) async => const SearchResults(),
        );
        addTearDown(community.dispose);
        await tester.runAsync(() => community.ensureLoaded(library));
        await pump(
          tester,
          const CommunityPlaylistsScreen(),
          community: community,
        );
        expect(
          find.text('Nothing found yet. Play a few songs and pull down.'),
          findsOneWidget,
        );
      });

      testWidgets('See all on the Home row opens it', (tester) async {
        await StorageService().saveOnboardingProfile(
          const OnboardingProfile(genres: ['Pop & Hits']),
        );
        final community = CommunityPlaylistsProvider(
          search: (query) async =>
              SearchResults(playlists: [for (var i = 0; i < 3; i++) hit(i)]),
        );
        addTearDown(community.dispose);
        await tester.runAsync(() => community.ensureLoaded(library));
        await pump(
          tester,
          const Scaffold(
            body: SingleChildScrollView(child: CommunityPlaylistsSection()),
          ),
          community: community,
        );
        await tester.tap(find.text('See all'));
        await tester.pumpAndSettle();
        expect(find.byType(CommunityPlaylistsScreen), findsOneWidget);
      });
    });

    group('FavoriteArtistsScreen', () {
      Future<void> play(WidgetTester tester, String artist, int times) =>
          tester.runAsync(() async {
            for (var i = 0; i < times; i++) {
              await library.addToHistory(_song('$artist$i', artist));
            }
          });

      testWidgets('every row has a Follow button that follows by name', (
        tester,
      ) async {
        await play(tester, 'Rex', 6);
        await play(tester, 'Mira', 4);
        await play(tester, 'Air', 3);
        await pump(
          tester,
          FavoriteArtistsScreen(
            filler: ArtistDetailsFiller(
              profile: (_) => throw StateError('no'),
              search: (_) async => const [],
            ),
            search: (query) async => [
              ArtistHit(name: query, browseId: 'UC_$query'),
            ],
          ),
        );
        expect(find.byType(FollowArtistChip), findsNWidgets(3));
        expect(find.text('Follow'), findsNWidgets(3));

        await tester.runAsync(() async {
          await tester.tap(find.text('Follow').first);
          await Future<void>.delayed(const Duration(milliseconds: 100));
        });
        await tester.pump();
        await tester.pump();
        expect(library.isFollowing('UC_Rex'), isTrue);
        expect(find.text('Following'), findsOneWidget);
        expect(find.text('Follow'), findsNWidgets(2));
      });

      testWidgets(
        'an artist who cannot be found says so, and is not followed',
        (tester) async {
          await play(tester, 'Rex', 6);
          await play(tester, 'Mira', 4);
          await play(tester, 'Air', 3);
          // Push their songs out of the recent history, so there is no song to
          // find the page by either.
          await tester.runAsync(() async {
            for (var i = 0; i < 55; i++) {
              await library.addToHistory(_song('filler$i', 'Filler $i'));
            }
          });
          await pump(
            tester,
            FavoriteArtistsScreen(
              filler: ArtistDetailsFiller(
                profile: (_) => throw StateError('no'),
                search: (_) async => const [],
              ),
              search: (_) async => const [],
            ),
          );
          await tester.runAsync(() async {
            await tester.tap(find.text('Follow').first);
            await Future<void>.delayed(const Duration(milliseconds: 100));
          });
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 400));
          expect(find.textContaining('Could not follow'), findsOneWidget);
          expect(library.followedArtists, isEmpty);
          await tester.pump(const Duration(seconds: 5));
        },
      );

      testWidgets('ranks the artists with their plays', (tester) async {
        await play(tester, 'Rex', 6);
        await play(tester, 'Mira', 4);
        await play(tester, 'Air', 3);
        await pump(
          tester,
          FavoriteArtistsScreen(
            filler: ArtistDetailsFiller(
              profile: (_) => throw StateError('no'),
              search: (_) async => const [],
            ),
            search: (_) async => const [],
          ),
        );
        expect(find.text('Your favorite artists'), findsOneWidget);
        expect(find.text('3 artists'), findsOneWidget);
        expect(find.text('6 plays'), findsOneWidget);
        final rex = tester.getTopLeft(find.text('Rex')).dy;
        final mira = tester.getTopLeft(find.text('Mira')).dy;
        final air = tester.getTopLeft(find.text('Air')).dy;
        expect(rex, lessThan(mira));
        expect(mira, lessThan(air));
        expect(find.text('1'), findsOneWidget);
        expect(find.text('3'), findsOneWidget);
      });

      testWidgets('See all on the Home row opens it', (tester) async {
        await play(tester, 'Rex', 6);
        await play(tester, 'Mira', 4);
        await play(tester, 'Air', 3);
        await pump(
          tester,
          Scaffold(
            body: SingleChildScrollView(
              child: FavoriteArtistsSection(
                filler: ArtistDetailsFiller(
                  profile: (_) => throw StateError('no'),
                  search: (_) async => const [],
                ),
                search: (_) async => const [],
              ),
            ),
          ),
        );
        await tester.tap(find.text('See all'));
        await tester.pumpAndSettle();
        expect(find.byType(FavoriteArtistsScreen), findsOneWidget);
      });
    });

    group('MoodsScreen', () {
      testWidgets('shows more moods than Home does, then every genre', (
        tester,
      ) async {
        await pump(tester, const MoodsScreen());
        await tester.pump();
        expect(find.text('Moods & Moments'), findsOneWidget);
        expect(
          find.byKey(const ValueKey('moods_genres_title')),
          findsOneWidget,
        );
        for (final genre in GenreCatalog.items) {
          expect(find.byKey(ValueKey('genre_${genre.name}')), findsOneWidget);
        }
      });
    });
  });
}
