import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:kuro_music/models/artist_suggestion.dart';
import 'package:kuro_music/models/followed_artist.dart';
import 'package:kuro_music/models/song_model.dart';
import 'package:kuro_music/providers/artists_for_you_provider.dart';
import 'package:kuro_music/providers/library_provider.dart';
import 'package:kuro_music/services/artist_discovery_service.dart';
import 'package:kuro_music/services/storage_service.dart';

SongModel _song(String id, String artist) =>
    SongModel(id: id, title: 'Song $id', artist: artist, thumbnailUrl: '', duration: const Duration(minutes: 3));

ArtistSuggestion _s(String name) => ArtistSuggestion(name: name, browseId: 'UC_$name', becauseOf: 'X');

/// Answers from a script instead of the network.
class _ScriptedService extends ArtistDiscoveryService {
  _ScriptedService();

  final List<bool> forces = [];
  final List<List<FollowedArtist>> followedSeen = [];
  final List<List<SongModel>> historySeen = [];
  Future<List<ArtistSuggestion>> Function(int call) answer = (_) async => [_s('One')];

  @override
  Future<List<ArtistSuggestion>> load({
    required Iterable<SongModel> favorites,
    required Iterable<SongModel> history,
    Iterable<FollowedArtist> followed = const [],
    bool force = false,
  }) {
    forces.add(force);
    followedSeen.add(followed.toList());
    historySeen.add(history.toList());
    return answer(forces.length);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late LibraryProvider library;
  late _ScriptedService service;
  late ArtistsForYouProvider provider;
  var now = DateTime(2026, 11, 10, 9);

  /// Moves the clock past the pause between fetches made for a change of taste.
  void later() => now = now.add(ArtistsForYouProvider.refetchGap);

  setUp(() async {
    now = DateTime(2026, 11, 10, 9);
    SharedPreferences.setMockInitialValues({});
    StorageService().resetForTesting();
    library = LibraryProvider();
    await pumpEventQueue();
    service = _ScriptedService();
    provider = ArtistsForYouProvider(service: service, clock: () => now);
    addTearDown(() {
      provider.dispose();
      library.dispose();
    });
  });

  Future<void> listen(String artist, {int plays = 2}) async {
    for (var i = 0; i < plays; i++) {
      await library.addToHistory(_song('$artist$i', artist));
    }
  }

  test('loads once when there is something to base it on, then holds the answer', () async {
    await listen('Rex');
    provider.onLibraryChanged(library);
    expect(provider.isLoading, isFalse, reason: 'starts after the current frame, never during build');
    await pumpEventQueue();

    expect(service.forces, [false]);
    expect(provider.suggestions.map((s) => s.name), ['One']);
    expect(provider.isLoading, isFalse);
  });

  test('does not load again while the top artists stay the same', () async {
    await listen('Rex');
    provider.onLibraryChanged(library);
    await pumpEventQueue();

    await library.addToHistory(_song('again', 'Rex'));
    provider.onLibraryChanged(library);
    provider.onLibraryChanged(library);
    await pumpEventQueue();
    expect(service.forces.length, 1);
  });

  test('loads again when the top artists change', () async {
    await listen('Rex');
    provider.onLibraryChanged(library);
    await pumpEventQueue();

    later();
    await listen('Newcomer');
    provider.onLibraryChanged(library);
    await pumpEventQueue();
    expect(service.forces.length, 2);
  });

  test('a change of taste soon after a fetch waits, and is picked up at the next change', () async {
    await listen('Rex');
    provider.onLibraryChanged(library);
    await pumpEventQueue();
    expect(service.forces.length, 1);

    await listen('Newcomer');
    provider.onLibraryChanged(library);
    await pumpEventQueue();
    expect(service.forces.length, 1, reason: 'too soon after the last fetch');
    expect(provider.suggestions.map((s) => s.name), ['One'], reason: 'what was shown stays');

    later();
    provider.onLibraryChanged(library);
    await pumpEventQueue();
    expect(service.forces.length, 2, reason: 'the change was not forgotten');
  });

  test('a first list is never held back by the pause', () async {
    service.answer = (_) async => const [];
    await listen('Rex');
    provider.onLibraryChanged(library);
    await pumpEventQueue();
    await listen('Newcomer');
    provider.onLibraryChanged(library);
    await pumpEventQueue();
    expect(service.forces.length, 2, reason: 'nothing is shown yet, so there is nothing to protect');
  });

  test('pull to refresh ignores the pause', () async {
    await listen('Rex');
    provider.onLibraryChanged(library);
    await pumpEventQueue();
    await provider.refresh(library);
    expect(service.forces, [false, true]);
  });

  test('loads again when an artist is followed, and passes the followed artists on', () async {
    await listen('Rex');
    provider.onLibraryChanged(library);
    await pumpEventQueue();

    later();
    await library.toggleFollow(const FollowedArtist(browseId: 'UC_AIR', name: 'Air'));
    provider.onLibraryChanged(library);
    await pumpEventQueue();
    expect(service.forces.length, 2);
    expect(service.followedSeen.last.map((a) => a.name), ['Air']);
  });

  test('waits for the library to finish loading', () async {
    final loading = LibraryProvider(); // still reading storage
    addTearDown(loading.dispose);
    expect(loading.isLoading, isTrue);

    provider.onLibraryChanged(loading);
    await pumpEventQueue();
    expect(service.forces, isEmpty);
  });

  test('refresh asks for a fresh list', () async {
    await listen('Rex');
    provider.onLibraryChanged(library);
    await pumpEventQueue();

    await provider.refresh(library);
    expect(service.forces, [false, true]);
  });

  test('notifies when loading starts and when it ends', () async {
    await listen('Rex');
    final states = <bool>[];
    provider.addListener(() => states.add(provider.isLoading));
    provider.onLibraryChanged(library);
    await pumpEventQueue();
    expect(states, [true, false]);
  });

  test('a failure keeps what was shown and stops loading', () async {
    await listen('Rex');
    provider.onLibraryChanged(library);
    await pumpEventQueue();

    service.answer = (_) async => throw Exception('boom');
    await provider.refresh(library);
    expect(provider.suggestions.map((s) => s.name), ['One']);
    expect(provider.isLoading, isFalse);
  });

  test('a slow older answer never replaces a newer one', () async {
    await listen('Rex');
    final slow = Completer<List<ArtistSuggestion>>();
    service.answer = (call) => call == 1 ? slow.future : Future.value([_s('Newer')]);

    provider.onLibraryChanged(library);
    await pumpEventQueue();
    await provider.refresh(library);
    expect(provider.suggestions.map((s) => s.name), ['Newer']);

    slow.complete([_s('Older')]);
    await pumpEventQueue();
    expect(provider.suggestions.map((s) => s.name), ['Newer']);
  });

  group('keeping up with what is played', () {
    /// Six artists played often enough to fill every seed slot, so a seventh
    /// being played does not change which artists the list is made from.
    Future<void> fillSeeds() async {
      for (var a = 0; a < 6; a++) {
        await listen('Seed$a', plays: 6);
      }
    }

    test('an artist played enough to be known leaves the row at once, without a new fetch', () async {
      await fillSeeds();
      service.answer = (_) async => [_s('One'), _s('Two'), _s('Three')];
      provider.onLibraryChanged(library);
      await pumpEventQueue();
      expect(provider.suggestions.map((s) => s.name), ['One', 'Two', 'Three']);

      await listen('Two', plays: 3);
      provider.onLibraryChanged(library);
      expect(provider.suggestions.map((s) => s.name), ['One', 'Three']);
      await pumpEventQueue();
      expect(service.forces.length, 1, reason: 'the seeds did not change, so nothing was fetched');
    });

    test('a few plays are not enough to remove an artist', () async {
      await fillSeeds();
      service.answer = (_) async => [_s('One'), _s('Two')];
      provider.onLibraryChanged(library);
      await pumpEventQueue();

      await listen('Two', plays: 2);
      provider.onLibraryChanged(library);
      expect(provider.suggestions.map((s) => s.name), ['One', 'Two']);
    });

    test('an artist who is followed leaves the row at once', () async {
      await fillSeeds();
      service.answer = (_) async => [_s('One'), _s('Two')];
      provider.onLibraryChanged(library);
      await pumpEventQueue();

      await library.toggleFollow(const FollowedArtist(browseId: 'UC_One', name: 'One'));
      provider.onLibraryChanged(library);
      expect(provider.suggestions.map((s) => s.name), isNot(contains('One')));
    });

    test('notifies when artists are dropped, and not when nothing changes', () async {
      await fillSeeds();
      service.answer = (_) async => [_s('One'), _s('Two')];
      provider.onLibraryChanged(library);
      await pumpEventQueue();

      var told = 0;
      provider.addListener(() => told++);
      provider.onLibraryChanged(library);
      expect(told, 0);
      await listen('One', plays: 3);
      provider.onLibraryChanged(library);
      expect(told, 1);
    });

    test('a new day asks again, since the built-in artists rotate daily', () async {
      var now = DateTime(2026, 11, 7, 23, 50);
      final daily = ArtistsForYouProvider(service: service, clock: () => now);
      addTearDown(daily.dispose);
      await listen('Rex');

      daily.onLibraryChanged(library);
      await pumpEventQueue();
      daily.onLibraryChanged(library);
      await pumpEventQueue();
      expect(service.forces.length, 1, reason: 'same day, same taste');

      now = DateTime(2026, 11, 8, 0, 5);
      daily.onLibraryChanged(library);
      await pumpEventQueue();
      expect(service.forces, [false, false]);
    });
  });

  test('disposing while a load is running is harmless', () async {
    await listen('Rex');
    final gate = Completer<List<ArtistSuggestion>>();
    service.answer = (_) => gate.future;
    final local = ArtistsForYouProvider(service: service);

    local.onLibraryChanged(library);
    await pumpEventQueue();
    local.dispose();
    gate.complete([_s('Late')]);
    await pumpEventQueue();
  });

  test('what was played on YouTube counts towards the taste, and a change asks again', () async {
    await listen('Rex');
    provider.onLibraryChanged(library);
    await pumpEventQueue();
    expect(service.historySeen.single.every((s) => s.artist == 'Rex'), isTrue);

    later();
    provider.setYoutubeHistory([_song('y1', 'Mira'), _song('y2', 'Mira')]);
    provider.onLibraryChanged(library);
    await pumpEventQueue();

    expect(service.forces, hasLength(2), reason: 'new taste, new list');
    expect(service.historySeen.last.map((s) => s.artist), containsAll(['Rex', 'Mira']));
    expect(library.history.every((s) => s.artist == 'Rex'), isTrue, reason: 'the library itself is untouched');
  });
}
