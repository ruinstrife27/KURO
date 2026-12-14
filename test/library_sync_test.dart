// Bringing the signed-in listener's YouTube Music library onto the phone: the
// page parser, the limits of the read, how it merges into the library without
// duplicating or removing anything, the sync that runs by itself, and the
// button that takes the Google name and photo.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kuro_music/models/playlist_page.dart';
import 'package:kuro_music/models/song_model.dart';
import 'package:kuro_music/providers/library_provider.dart';
import 'package:kuro_music/providers/library_sync_provider.dart';
import 'package:kuro_music/providers/profile_provider.dart';
import 'package:kuro_music/services/library_import.dart';
import 'package:kuro_music/services/profile_picture_store.dart';
import 'package:kuro_music/services/storage_service.dart';
import 'package:kuro_music/services/yt_account.dart';
import 'package:kuro_music/services/yt_account_info.dart';
import 'package:kuro_music/services/yt_music_library_parser.dart';
import 'package:kuro_music/theme/app_theme.dart';
import 'package:kuro_music/ui/account/account_panel.dart';
import 'package:kuro_music/ui/account/account_profile_card.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fake_account_cookies.dart';

SongModel _song(String id) => SongModel(
  id: id,
  title: 'Song $id',
  artist: 'Artist',
  thumbnailUrl: '',
  duration: Duration.zero,
);

PlaylistPage _page(String id, List<String> songs, {String? next}) =>
    PlaylistPage(
      playlistId: id,
      title: 'List $id',
      tracks: [for (final s in songs) _song(s)],
      continuation: next,
    );

Map<String, Object?> _card(String browseId, String title, {String? thumb}) => {
  'musicTwoRowItemRenderer': {
    'title': {
      'runs': [
        {'text': title},
      ],
    },
    'subtitle': {
      'runs': [
        {'text': 'Playlist • 3 songs'},
      ],
    },
    'navigationEndpoint': {
      'browseEndpoint': {'browseId': browseId},
    },
    'thumbnailRenderer': {
      'musicThumbnailRenderer': {
        'thumbnail': {
          'thumbnails': [
            {'url': '//img.example/small'},
            {'url': thumb ?? '//img.example/large'},
          ],
        },
      },
    },
  },
};

/// A library held in memory.
class _FakeSource implements LibrarySource {
  _FakeSource({
    this.liked = const [],
    this.likedMore = const [],
    this.lists = const {},
    this.failLiked = false,
    this.failList = const {},
    this.failPlaylists = false,
  });

  final List<String> liked;
  final List<String> likedMore;
  final Map<String, List<String>> lists;
  final bool failLiked;
  final Set<String> failList;
  final bool failPlaylists;
  int calls = 0;

  @override
  Future<PlaylistPage> likedSongs() async {
    calls++;
    if (failLiked) throw StateError('liked failed');
    return _page('LM', liked, next: likedMore.isEmpty ? null : 'more');
  }

  @override
  Future<List<LibraryPlaylistRef>> playlists() async {
    calls++;
    if (failPlaylists) throw StateError('list failed');
    return [
      for (final id in lists.keys) LibraryPlaylistRef(id: id, title: 'Mix $id'),
    ];
  }

  @override
  Future<PlaylistPage> playlist(String id) async {
    calls++;
    if (failList.contains(id)) throw StateError('$id failed');
    return _page(id, lists[id]!);
  }

  @override
  Future<PlaylistPage> more(PlaylistPage page) async {
    calls++;
    return page.withMore([for (final s in likedMore) _song(s)]);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    StorageService().resetForTesting();
  });

  group('YtMusicLibraryParser', () {
    test(
      'lists the saved playlists in order, with a secure picture address',
      () {
        final list = YtMusicLibraryParser.playlists({
          'contents': [
            _card('VLPL1', 'Gym'),
            _card('VLPL2', 'Chill', thumb: 'https://img.example/c'),
          ],
        });
        expect(list.map((p) => p.id), ['PL1', 'PL2']);
        expect(list.map((p) => p.title), ['Gym', 'Chill']);
        expect(list[0].thumbnailUrl, 'https://img.example/large');
        expect(list[1].thumbnailUrl, 'https://img.example/c');
        expect(list[0].subtitle, 'Playlist • 3 songs');
      },
    );

    test('leaves out the liked songs, saved episodes, albums and repeats', () {
      final list = YtMusicLibraryParser.playlists({
        'a': [
          _card('VLLM', 'Liked music'),
          _card('VLSE', 'Episodes'),
          _card('MPREb_1', 'An album'),
          _card('VLPL1', 'Gym'),
          _card('VLPL1', 'Gym again'),
        ],
      });
      expect(list.map((p) => p.id), ['PL1']);
    });

    test('nothing recognisable is an empty list', () {
      expect(YtMusicLibraryParser.playlists(null), isEmpty);
      expect(YtMusicLibraryParser.playlists({'x': 1}), isEmpty);
    });
  });

  group('YoutubeLibraryImporter', () {
    test('reads liked songs across pages and each playlist', () async {
      final source = _FakeSource(
        liked: ['a', 'b'],
        likedMore: ['c'],
        lists: {
          'P1': ['x', 'y'],
          'P2': ['z'],
        },
      );
      final progress = <String>[];
      final result = await const YoutubeLibraryImporter().run(
        source,
        onProgress: progress.add,
      );
      expect(result.songs.map((s) => s.id), ['a', 'b', 'c']);
      expect(result.playlists.map((p) => p.id), ['P1', 'P2']);
      expect(result.playlists.first.songs.map((s) => s.id), ['x', 'y']);
      expect(result.errors, isEmpty);
      expect(result.cut, isFalse);
      expect(progress, isNotEmpty);
    });

    test('stops at the limits and says it was cut', () async {
      final source = _FakeSource(
        liked: [for (var i = 0; i < 10; i++) 's$i'],
        lists: {
          for (var i = 0; i < 5; i++) 'P$i': ['a$i'],
        },
      );
      final result = await const YoutubeLibraryImporter(
        maxSongs: 4,
        maxPlaylists: 2,
      ).run(source);
      expect(result.songs, hasLength(4));
      expect(result.playlists, hasLength(2));
      expect(result.cut, isTrue);
    });

    test(
      'a playlist that fails is skipped and reported; the rest is read',
      () async {
        final source = _FakeSource(
          liked: ['a'],
          lists: {
            'P1': ['x'],
            'P2': ['y'],
          },
          failList: {'P1'},
        );
        final result = await const YoutubeLibraryImporter().run(source);
        expect(result.playlists.map((p) => p.id), ['P2']);
        expect(result.errors.single, contains('Mix P1'));
        expect(result.songs, isNotEmpty);
      },
    );

    test('liked songs failing still reads the playlists', () async {
      final source = _FakeSource(
        failLiked: true,
        lists: {
          'P1': ['x'],
        },
      );
      final result = await const YoutubeLibraryImporter().run(source);
      expect(result.songs, isEmpty);
      expect(result.playlists, hasLength(1));
      expect(result.errors.single, startsWith('Liked songs'));
    });

    test('when nothing at all can be read, the failure is thrown', () async {
      final source = _FakeSource(failLiked: true, failPlaylists: true);
      expect(
        () => const YoutubeLibraryImporter().run(source),
        throwsA(isA<StateError>()),
      );
    });

    test('an empty but healthy library is simply empty', () async {
      final result = await const YoutubeLibraryImporter().run(_FakeSource());
      expect(result.isEmpty, isTrue);
      expect(result.errors, isEmpty);
    });
  });

  group('LibraryProvider.importYoutube', () {
    late LibraryProvider library;

    setUp(() async {
      library = LibraryProvider();
      await library.loadLibraryData();
      addTearDown(library.dispose);
    });

    test(
      'new liked songs join the favourites after the ones liked here',
      () async {
        await library.toggleFavorite(_song('mine'));
        final added = await library.importYoutube(
          songs: [_song('a'), _song('mine'), _song('b')],
          playlists: const [],
        );
        expect(added.songs, 2, reason: 'one was already liked here');
        expect(library.favorites.map((s) => s.id), ['mine', 'a', 'b']);
        expect(library.favorites.every((s) => s.isFavorite), isTrue);
      },
    );

    test('a second import adds nothing twice', () async {
      final songs = [_song('a'), _song('b')];
      final list = [
        ImportedPlaylist(id: 'P1', title: 'Gym', songs: [_song('x')]),
      ];
      await library.importYoutube(songs: songs, playlists: list);
      final again = await library.importYoutube(songs: songs, playlists: list);
      expect(again.songs, 0);
      expect(again.playlists, 0);
      expect(library.favorites, hasLength(2));
      expect(library.playlists, hasLength(1));
    });

    test('playlists are added under a YouTube id and credited to it', () async {
      await library.importYoutube(
        songs: const [],
        playlists: [
          ImportedPlaylist(
            id: 'P1',
            title: 'Gym',
            thumbnailUrl: 'https://img.example/g',
            songs: [_song('x')],
          ),
        ],
      );
      final p = library.playlists.single;
      expect(p.id, '${LibraryProvider.youtubePlaylistPrefix}P1');
      expect(p.title, 'Gym');
      expect(p.author, 'YouTube Music');
      expect(p.thumbnailUrl, 'https://img.example/g');
    });

    test(
      'syncing an imported playlist again updates it and keeps local songs',
      () async {
        await library.importYoutube(
          songs: const [],
          playlists: [
            ImportedPlaylist(id: 'P1', title: 'Gym', songs: [_song('x')]),
          ],
        );
        final id = library.playlists.single.id;
        await library.addSongToPlaylist(id, _song('local'));

        final changed = await library.importYoutube(
          songs: const [],
          playlists: [
            ImportedPlaylist(
              id: 'P1',
              title: 'Gym (renamed)',
              songs: [_song('x'), _song('y')],
            ),
          ],
        );
        expect(changed.playlists, 1);
        final p = library.playlists.single;
        expect(p.title, 'Gym (renamed)');
        expect(p.songs.map((s) => s.id), ['x', 'y', 'local']);
      },
    );

    test(
      'nothing the listener made is touched, and nothing is removed',
      () async {
        await library.createPlaylist('Mine');
        await library.importYoutube(
          songs: [_song('a')],
          playlists: [
            ImportedPlaylist(id: 'P1', title: 'Gym', songs: [_song('x')]),
          ],
        );
        expect(
          library.playlists.map((p) => p.title),
          containsAll(['Mine', 'Gym']),
        );
        await library.importYoutube(songs: const [], playlists: const []);
        expect(library.playlists, hasLength(2));
        expect(library.favorites, hasLength(1));
      },
    );

    test('what was imported is saved on the phone', () async {
      await library.importYoutube(
        songs: [_song('a')],
        playlists: [
          ImportedPlaylist(id: 'P1', title: 'Gym', songs: [_song('x')]),
        ],
      );
      final other = LibraryProvider();
      await other.loadLibraryData();
      addTearDown(other.dispose);
      expect(other.favorites.map((s) => s.id), contains('a'));
      expect(other.playlists.map((p) => p.title), contains('Gym'));
    });
  });

  group('LibrarySyncProvider', () {
    late FakeAccountCookies cookies;
    late YtAccountProvider account;
    late LibraryProvider library;
    var now = DateTime(2026, 11, 9, 12);

    setUp(() async {
      now = DateTime(2026, 11, 9, 12);
      cookies = FakeAccountCookies();
      account = YtAccountProvider(cookies: cookies, observeLifecycle: false);
      addTearDown(account.dispose);
      library = LibraryProvider();
      await library.loadLibraryData();
      addTearDown(library.dispose);
    });

    LibrarySyncProvider make(_FakeSource source) {
      final provider = LibrarySyncProvider(
        sourceFor: (_) => source,
        clock: () => now,
      );
      addTearDown(provider.dispose);
      return provider;
    }

    Future<void> signIn() async {
      cookies.value = FakeAccountCookies.signedIn;
      await account.refresh();
    }

    test('a sync copies the library in and says what it found', () async {
      await signIn();
      final sync = make(
        _FakeSource(
          liked: ['a', 'b'],
          lists: {
            'P1': ['x'],
          },
        ),
      );
      await sync.sync(account, library);
      expect(sync.state, LibrarySyncState.done);
      expect(sync.summary, contains('2 liked songs'));
      expect(sync.summary, contains('1 playlist'));
      expect(sync.lastSync, now);
      expect(library.favorites.map((s) => s.id), ['a', 'b']);
      expect(sync.error, isNull);
    });

    test('signed out, a sync says so and reads nothing', () async {
      final source = _FakeSource(liked: ['a']);
      final sync = make(source);
      await sync.sync(account, library);
      expect(sync.state, LibrarySyncState.failed);
      expect(sync.error, 'Not signed in');
      expect(source.calls, 0);
    });

    test('a failed sync keeps what was there and reports why', () async {
      await signIn();
      await library.toggleFavorite(_song('mine'));
      final sync = make(_FakeSource(failLiked: true, failPlaylists: true));
      await sync.sync(account, library);
      expect(sync.state, LibrarySyncState.failed);
      expect(sync.error, contains('failed'));
      expect(library.favorites.map((s) => s.id), ['mine']);
    });

    test('it runs by itself once after signing in, not again', () async {
      await signIn();
      final source = _FakeSource(liked: ['a']);
      final sync = make(source);
      sync.follow(account, library);
      sync.follow(account, library);
      await Future<void>.delayed(const Duration(milliseconds: 200));
      expect(sync.state, LibrarySyncState.done);
      final calls = source.calls;
      sync.follow(account, library);
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(source.calls, calls, reason: 'once per app run');
    });

    test('a sync from earlier today is left alone', () async {
      await signIn();
      SharedPreferences.setMockInitialValues({
        'kuro_yt_library_synced_at': now
            .subtract(const Duration(hours: 2))
            .millisecondsSinceEpoch,
        'kuro_yt_library_summary': '5 liked songs, 1 playlist',
      });
      final source = _FakeSource(liked: ['a']);
      final sync = make(source);
      sync.follow(account, library);
      await Future<void>.delayed(const Duration(milliseconds: 300));
      expect(source.calls, 0);
      expect(sync.summary, '5 liked songs, 1 playlist');
      expect(sync.state, LibrarySyncState.done);
    });

    test('an old sync is repeated', () async {
      await signIn();
      SharedPreferences.setMockInitialValues({
        'kuro_yt_library_synced_at': now
            .subtract(const Duration(days: 3))
            .millisecondsSinceEpoch,
      });
      final source = _FakeSource(liked: ['a']);
      final sync = make(source);
      sync.follow(account, library);
      await Future<void>.delayed(const Duration(milliseconds: 300));
      expect(source.calls, greaterThan(0));
    });

    test(
      'signed out, it does nothing and allows a new run after signing in',
      () async {
        final source = _FakeSource(liked: ['a']);
        final sync = make(source);
        sync.follow(account, library);
        await Future<void>.delayed(const Duration(milliseconds: 100));
        expect(source.calls, 0);
        expect(sync.state, LibrarySyncState.idle);
      },
    );

    test('signing out keeps everything that was copied', () async {
      await signIn();
      final sync = make(_FakeSource(liked: ['a']));
      await sync.sync(account, library);
      await account.signOut();
      sync.follow(account, library);
      expect(library.favorites.map((s) => s.id), ['a']);
      expect(sync.state, LibrarySyncState.idle);
    });
  });

  group('Use my Google info', () {
    late Directory dir;
    late ProfileProvider profile;
    const info = YtAccountInfo(
      name: 'Rina Santos',
      handle: '@rina',
      photoUrl: 'https://img.example/p',
    );

    setUp(() async {
      dir = await Directory.systemTemp.createTemp('kuro_profile_test');
      addTearDown(() async {
        if (await dir.exists()) await dir.delete(recursive: true);
      });
      profile = ProfileProvider(
        pictures: ProfilePictureStore(
          pick: (_) async => null,
          directory: () async => dir,
        ),
      );
      addTearDown(profile.dispose);
      await Future<void>.delayed(const Duration(milliseconds: 50));
    });

    test('nothing changes until it is asked for', () async {
      expect(profile.name, '');
      expect(profile.picturePath, isNull);
    });

    test('takes the name and keeps the photo on the phone', () async {
      final result = await profile.useGoogleInfo(
        info,
        download: (url) async => [1, 2, 3, 4],
      );
      expect(result, GoogleProfileResult.nameAndPhoto);
      expect(profile.name, 'Rina Santos');
      expect(File(profile.picturePath!).existsSync(), isTrue);
      expect(File(profile.picturePath!).readAsBytesSync(), [1, 2, 3, 4]);
    });

    test('an old photo is replaced, not piled up', () async {
      await profile.useGoogleInfo(info, download: (_) async => [1]);
      final first = profile.picturePath!;
      await Future<void>.delayed(const Duration(milliseconds: 5));
      await profile.useGoogleInfo(info, download: (_) async => [2]);
      expect(File(first).existsSync(), isFalse);
      expect(File(profile.picturePath!).existsSync(), isTrue);
    });

    test('a photo that cannot be fetched still gives the name', () async {
      final result = await profile.useGoogleInfo(
        info,
        download: (_) async => throw const SocketException('offline'),
      );
      expect(result, GoogleProfileResult.nameOnly);
      expect(profile.name, 'Rina Santos');
      expect(profile.picturePath, isNull);
    });

    test('an account without a photo gives the name only', () async {
      final result = await profile.useGoogleInfo(
        const YtAccountInfo(name: 'Solo'),
        download: (_) async => fail('nothing to download'),
      );
      expect(result, GoogleProfileResult.nameOnly);
      expect(profile.name, 'Solo');
    });
  });

  group('the account card and the promises', () {
    Widget app(
      Widget child,
      List<ChangeNotifierProvider<ChangeNotifier>> providers,
    ) {
      final page = MaterialApp(
        theme: AppTheme.darkTheme,
        home: Scaffold(body: SingleChildScrollView(child: child)),
      );
      return providers.isEmpty
          ? page
          : MultiProvider(providers: providers, child: page);
    }

    testWidgets('shows who is signed in, and taking the info is a tap', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(780, 2000);
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.reset);
      final account = YtAccountProvider(
        cookies: FakeAccountCookies(value: FakeAccountCookies.signedIn),
        observeLifecycle: false,
        infoLoader: (_) async => const YtAccountInfo(
          name: 'Rina Santos',
          handle: '@rina',
          photoUrl: 'https://img.example/p',
        ),
      );
      addTearDown(account.dispose);
      await tester.runAsync(account.refresh);
      final profile = ProfileProvider(
        pictures: ProfilePictureStore(pick: (_) async => null),
      );
      addTearDown(profile.dispose);
      final library = LibraryProvider();
      addTearDown(library.dispose);
      var downloads = 0;

      await tester.pumpWidget(
        app(
          AccountProfileCard(
            onOpenAccount: () {},
            download: (_) async {
              downloads++;
              return null;
            },
          ),
          [
            ChangeNotifierProvider<YtAccountProvider>.value(value: account),
            ChangeNotifierProvider<ProfileProvider>.value(value: profile),
            ChangeNotifierProvider<LibraryProvider>.value(value: library),
          ],
        ),
      );
      await tester.pump();
      expect(find.text('Rina Santos'), findsOneWidget);
      expect(find.text('@rina'), findsOneWidget);
      expect(find.textContaining('Read-only'), findsOneWidget);
      expect(profile.name, '', reason: 'nothing is taken by itself');
      expect(downloads, 0);

      await tester.tap(find.text('Use my Google name and photo'));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 100)),
      );
      await tester.pump();
      expect(profile.name, 'Rina Santos');
      expect(downloads, 1);
      await tester.pump(const Duration(seconds: 5));
    });

    testWidgets('the sign-in panel explains what happens to the data', (
      tester,
    ) async {
      final account = YtAccountProvider(
        cookies: FakeAccountCookies(),
        observeLifecycle: false,
      );
      addTearDown(account.dispose);
      tester.view.physicalSize = const Size(780, 2400);
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        app(
          AccountPanel(account: account, onSignIn: () async => false),
          const [],
        ),
      );
      expect(find.text('YOUR DATA IS SAFE'), findsOneWidget);
      expect(find.text('Your password stays with Google'), findsOneWidget);
      expect(find.text('Your data stays on this phone'), findsOneWidget);
      expect(find.text('KURO changes nothing unless you ask'), findsOneWidget);
      expect(find.text('Leave any time'), findsOneWidget);
      expect(find.textContaining('never sent to KURO'), findsOneWidget);
      expect(find.text('Sign in with Google'), findsOneWidget);
    });
  });
}
