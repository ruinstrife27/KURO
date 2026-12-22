import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:kuro_music/models/song_model.dart';
import 'package:kuro_music/providers/library_provider.dart';
import 'package:kuro_music/providers/player_provider.dart';
import 'package:kuro_music/services/music_link.dart';
import 'package:kuro_music/services/spotify_playlist_fetcher.dart';
import 'package:kuro_music/services/spotify_track_matcher.dart';
import 'package:kuro_music/services/storage_service.dart';
import 'package:kuro_music/ui/links/open_music_link.dart';
import 'package:kuro_music/ui/links/spotify_import_sheet.dart';
import 'package:kuro_music/ui/screens/artist_screen.dart' show debugTintLoader;
import 'package:kuro_music/ui/screens/library_screen.dart';
import 'package:kuro_music/ui/screens/playlist_detail_screen.dart';
import 'package:kuro_music/ui/screens/search_screen.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _playlistId = '37i9dQZF1DXcBWIGoYBM5M';

String _sampleEmbedHtml() {
  final payload = {
    'props': {
      'pageProps': {
        'state': {
          'data': {
            'entity': {
              'type': 'playlist',
              'name': 'Roadtrip Mix',
              'subtitle': 'Alex',
              'trackList': [
                {
                  'uri': 'spotify:track:tr1',
                  'title': 'Midnight City',
                  'subtitle': 'M83',
                  'duration': 243000,
                  'entityType': 'track',
                },
                {
                  'uri': 'spotify:track:tr2',
                  'title': 'Unmatched B-Side',
                  'subtitle': 'Mystery Band',
                  'duration': 190000,
                  'entityType': 'track',
                },
              ],
            },
          },
        },
      },
    },
  };
  return '<html><body><script id="__NEXT_DATA__" type="application/json">'
      '${jsonEncode(payload)}</script></body></html>';
}

SongModel _testSong(String id, String title, String artist, int sec) =>
    SongModel(
      id: id,
      title: title,
      artist: artist,
      thumbnailUrl: '',
      duration: Duration(seconds: sec),
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late LibraryProvider library;
  late PlayerProvider player;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    StorageService().resetForTesting();
    debugTintLoader = (_, _) async => Colors.green;
    library = LibraryProvider();
    player = PlayerProvider(
      hooks: PlayerTestHooks(
        loadAudio: (song, isStale, progress) async => true,
        loadStallTimeout: const Duration(hours: 1),
      ),
    );
  });

  tearDown(() {
    debugTintLoader = null;
    debugSpotifyPlaylistFetcher = null;
    debugSpotifyTrackMatcher = null;
    player.dispose();
    library.dispose();
  });

  group('LibraryProvider.importSpotifyPlaylist', () {
    test('creates sp_<id> playlist and updates idempotently while keeping local additions', () async {
      final s1 = _testSong('yt_00000001', 'Song One', 'Artist A', 200);
      final s2 = _testSong('yt_00000002', 'Song Two', 'Artist B', 210);
      final localExtra = _testSong('yt_local_99', 'Local Bonus', 'Artist C', 180);
      final s3 = _testSong('yt_00000003', 'Song Three', 'Artist D', 195);

      final first = await library.importSpotifyPlaylist(
        spotifyId: _playlistId,
        title: 'Chill Vibes',
        owner: 'Alex',
        songs: [s1, s2],
      );

      expect(first.created, isTrue);
      expect(first.addedSongs, 2);
      expect(first.playlist.id, 'sp_$_playlistId');
      expect(first.playlist.author, 'Alex');
      expect(library.playlists.length, 1);

      // Simulate listener adding a custom track in KURO and enabling keepOffline.
      await library.addSongToPlaylist(first.playlist.id, localExtra);
      var offlineRequested = 0;
      library.onOfflineWanted = () => offlineRequested++;
      await library.setKeepOffline(first.playlist.id, true);

      // Re-importing the same Spotify playlist with a new song merges without duplicating.
      final second = await library.importSpotifyPlaylist(
        spotifyId: _playlistId,
        title: 'Chill Vibes Updated',
        owner: 'Alex',
        songs: [s1, s2, s3],
      );

      expect(second.created, isFalse);
      expect(second.addedSongs, 1);
      expect(library.playlists.length, 1);
      expect(second.playlist.title, 'Chill Vibes Updated');
      expect(
        second.playlist.songs.map((s) => s.id).toList(),
        ['yt_00000001', 'yt_00000002', 'yt_00000003', 'yt_local_99'],
      );
      expect(offlineRequested, 1);
    });
  });

  group('SpotifyImportSheet & link UI', () {
    Future<void> pumpApp(WidgetTester tester, Widget home) async {
      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<LibraryProvider>.value(value: library),
            ChangeNotifierProvider<PlayerProvider>.value(value: player),
          ],
          child: MaterialApp(home: home),
        ),
      );
      await tester.pump();
    }

    testWidgets('previews Spotify playlist, imports matched tracks, lists unmatched, and opens playlist', (
      tester,
    ) async {
      debugSpotifyPlaylistFetcher = SpotifyPlaylistFetcher(
        httpClient: MockClient((_) async => http.Response(_sampleEmbedHtml(), 200)),
      );
      debugSpotifyTrackMatcher = SpotifyTrackMatcher(
        searchSongs: (query) async {
          if (query.contains('Midnight City')) {
            return [_testSong('yt_m83_city', 'Midnight City', 'M83', 243)];
          }
          return const [];
        },
      );

      await pumpApp(
        tester,
        Scaffold(
          body: Builder(
            builder: (context) => Center(
              child: TextButton(
                onPressed: () => openMusicLink(
                  context,
                  const SpotifyPlaylistLink(_playlistId),
                ),
                child: const Text('trigger_import'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('trigger_import'));
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }

      // Preview card appears with title, creator, and song count.
      expect(find.text('Import from Spotify'), findsOneWidget);
      expect(find.text('Roadtrip Mix'), findsOneWidget);
      expect(find.text('Alex · 2 songs'), findsOneWidget);
      expect(find.text('Import to Library'), findsOneWidget);

      // Start matching.
      await tester.tap(find.byKey(const ValueKey('spotify_start_import')));
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }

      // Done state shows 1 matched, 1 unmatched expandable, and saved playlist in LibraryProvider.
      expect(find.text('Imported 1 of 2 songs.'), findsOneWidget);
      expect(find.text('1 unmatched track'), findsOneWidget);
      expect(library.playlists.any((p) => p.id == 'sp_$_playlistId'), isTrue);

      await tester.tap(find.byKey(const ValueKey('spotify_toggle_unmatched')));
      await tester.pump();
      expect(find.text('Unmatched B-Side — Mystery Band'), findsOneWidget);

      // Tapping Open Playlist dismisses the sheet and navigates to PlaylistDetailScreen.
      await tester.tap(find.byKey(const ValueKey('spotify_open_playlist')));
      for (var i = 0; i < 8; i++) {
        await tester.pump(const Duration(milliseconds: 60));
      }
      expect(find.byType(PlaylistDetailScreen), findsOneWidget);
    });

    testWidgets('spotifyOnly dialog rejects YouTube links and SearchScreen recognizes Spotify links', (
      tester,
    ) async {
      await pumpApp(
        tester,
        Scaffold(
          body: Builder(
            builder: (context) => Center(
              child: TextButton(
                onPressed: () => showImportSpotifyDialog(context),
                child: const Text('open_spotify_dialog'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('open_spotify_dialog'));
      await tester.pumpAndSettle();

      final field = find.byKey(const ValueKey('add_from_link_field'));
      await tester.enterText(
        field,
        'https://music.youtube.com/playlist?list=PLabcdefghij123',
      );
      await tester.pump();
      expect(find.text('Not a Spotify playlist link'), findsOneWidget);

      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();

      // Now verify SearchScreen displays the Spotify import row for pasted Spotify URLs.
      await pumpApp(
        tester,
        const SearchScreen(suggestDelay: Duration(milliseconds: 10)),
      );
      await tester.enterText(
        find.byType(TextField),
        'https://open.spotify.com/playlist/$_playlistId',
      );
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.text('Import Spotify playlist'), findsOneWidget);
      expect(find.text('From a Spotify link'), findsOneWidget);
    });

    testWidgets('LibraryScreen shows Import Spotify Playlist row and clear user instructions', (
      tester,
    ) async {
      await pumpApp(tester, const LibraryScreen());
      await tester.pump();

      expect(find.text('Import Spotify Playlist'), findsOneWidget);
      expect(find.text('Also supports YouTube Music links'), findsOneWidget);

      await tester.tap(find.text('Import Spotify Playlist'));
      await tester.pumpAndSettle();

      expect(find.text('How to import from Spotify:'), findsOneWidget);
      expect(
        find.textContaining('make sure the playlist is set to Public'),
        findsOneWidget,
      );
      expect(
        find.textContaining('You can also import from YouTube Music'),
        findsOneWidget,
      );
    });
  });
}
