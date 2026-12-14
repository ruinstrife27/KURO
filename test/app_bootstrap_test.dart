// AppBootstrap: what the start-up load waits for, and when it gives up.
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:kuro_music/models/artist_suggestion.dart';
import 'package:kuro_music/models/followed_artist.dart';
import 'package:kuro_music/models/song_model.dart';
import 'package:kuro_music/providers/app_bootstrap.dart';
import 'package:kuro_music/providers/artists_for_you_provider.dart';
import 'package:kuro_music/providers/connectivity_provider.dart';
import 'package:kuro_music/providers/home_feed_provider.dart';
import 'package:kuro_music/providers/library_provider.dart';
import 'package:kuro_music/services/artist_discovery_service.dart';
import 'package:kuro_music/services/storage_service.dart';

SongModel _song(String id, [String artist = 'Rex']) =>
    SongModel(id: id, title: 'Song $id', artist: artist, thumbnailUrl: '', duration: const Duration(minutes: 3));

class _Artists extends ArtistDiscoveryService {
  _Artists(this.gate);

  final Completer<List<ArtistSuggestion>> gate;
  int calls = 0;

  @override
  Future<List<ArtistSuggestion>> load({
    required Iterable<SongModel> favorites,
    required Iterable<SongModel> history,
    Iterable<FollowedArtist> followed = const [],
    bool force = false,
  }) {
    // Like the real service: nothing to base suggestions on, nothing to fetch.
    if (history.isEmpty && favorites.isEmpty && followed.isEmpty) return Future.value(const []);
    calls++;
    return gate.future;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late LibraryProvider library;
  late ConnectivityProvider connectivity;
  late HomeFeedProvider feed;
  late ArtistsForYouProvider artists;
  late Completer<HomeFeed> feedGate;
  late Completer<List<ArtistSuggestion>> artistGate;
  late _Artists artistService;
  var online = true;
  var feedCalls = 0;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    StorageService().resetForTesting();
    online = true;
    feedCalls = 0;
    library = LibraryProvider();
    await pumpEventQueue();
    connectivity = ConnectivityProvider(probe: () async => online);
    feedGate = Completer<HomeFeed>();
    feed = HomeFeedProvider(loader: () {
      feedCalls++;
      return feedGate.future;
    });
    artistGate = Completer<List<ArtistSuggestion>>();
    artistService = _Artists(artistGate);
    artists = ArtistsForYouProvider(service: artistService);
    addTearDown(() {
      library.dispose();
      connectivity.dispose();
      feed.dispose();
      artists.dispose();
    });
  });

  Future<BootResult> run({Duration limit = const Duration(seconds: 8)}) => AppBootstrap.run(
        library: library,
        connectivity: connectivity,
        feed: feed,
        artists: artists,
        limit: limit,
      );

  HomeFeed filled() => (quickPicks: [_song('q')], trending: [_song('t')], fresh: [_song('f')]);

  test('waits for the live feed and the artist row, then reports fresh', () async {
    await library.addToHistory(_song('a'));
    await library.addToHistory(_song('b'));
    var done = false;
    final result = run().then((r) {
      done = true;
      return r;
    });

    await pumpEventQueue();
    expect(done, isFalse, reason: 'nothing has loaded yet');
    expect(feedCalls, 1);
    expect(artistService.calls, 1);

    feedGate.complete(filled());
    await pumpEventQueue();
    expect(done, isFalse, reason: 'the artist row is still loading');

    artistGate.complete([const ArtistSuggestion(name: 'X', browseId: 'UC', becauseOf: 'Rex')]);
    expect(await result, BootResult.fresh);
    expect(feed.settled, isTrue);
    expect(feed.quickPicks, hasLength(1));
    expect(artists.suggestions.single.name, 'X');
  });

  test('a listener with no history does not wait for artists', () async {
    final result = run();
    await pumpEventQueue();
    feedGate.complete(filled());
    expect(await result, BootResult.fresh);
    expect(artistService.calls, 0);
  });

  test('offline: opens at once from what is saved, without trying the network feed', () async {
    online = false;
    await StorageService().saveHomeCache({
      'quickPicks': [_song('cached').toMap()],
      'trending': <Object>[],
      'newReleases': <Object>[],
      'cachedAt': DateTime.now().millisecondsSinceEpoch,
    });

    expect(await run(), BootResult.offline);
    expect(feedCalls, 0);
    expect(feed.quickPicks.single.id, 'cached');
  });

  test('a failing feed does not hold the start-up', () async {
    feed.dispose();
    feed = HomeFeedProvider(loader: () async => throw StateError('boom'));
    expect(await run(), BootResult.fresh);
    expect(feed.settled, isTrue);
  });

  test('waits for the library to finish loading first', () async {
    final slow = LibraryProvider();
    addTearDown(slow.dispose);
    expect(slow.isLoading, isTrue);

    feedGate.complete(filled());
    final result = await AppBootstrap.run(library: slow, connectivity: connectivity, feed: feed, artists: artists);
    expect(slow.isLoading, isFalse);
    expect(result, BootResult.fresh);
  });

  testWidgets('gives up at the time limit and lets the load carry on', (tester) async {
    // Made here so it lives in the test's fake-time zone.
    feedGate = Completer<HomeFeed>();
    BootResult? result;
    unawaited(run(limit: const Duration(seconds: 8)).then((r) => result = r));

    await tester.pump(const Duration(seconds: 7));
    expect(result, isNull);
    await tester.pump(const Duration(seconds: 2));
    expect(result, BootResult.timedOut);
    expect(feedCalls, 1, reason: 'the feed request was made before giving up');

    // The load was not cancelled: it still lands when the service answers.
    feedGate.complete(filled());
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(feed.quickPicks, hasLength(1));
  });
}
