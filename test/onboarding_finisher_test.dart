// What "Building your home" does: follows the picked artists, then loads the
// first feed from the saved picks.

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:kuro_music/models/followed_artist.dart';
import 'package:kuro_music/models/onboarding_profile.dart';
import 'package:kuro_music/models/song_model.dart';
import 'package:kuro_music/providers/app_bootstrap.dart';
import 'package:kuro_music/providers/artists_for_you_provider.dart';
import 'package:kuro_music/providers/connectivity_provider.dart';
import 'package:kuro_music/providers/home_feed_provider.dart';
import 'package:kuro_music/providers/library_provider.dart';
import 'package:kuro_music/services/artist_pick_service.dart';
import 'package:kuro_music/services/storage_service.dart';
import 'package:kuro_music/ui/onboarding/onboarding_finisher.dart';

SongModel _song() => SongModel(id: 'q', title: 'Q', artist: 'A', thumbnailUrl: '', duration: const Duration(minutes: 3));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late LibraryProvider library;
  late ConnectivityProvider connectivity;
  late ArtistsForYouProvider artists;
  late HomeFeedProvider feed;
  late int feedLoads;

  void make({bool online = true}) {
    SharedPreferences.setMockInitialValues({});
    StorageService().resetForTesting();
    library = LibraryProvider();
    connectivity = ConnectivityProvider(probe: () async => online);
    artists = ArtistsForYouProvider();
    feedLoads = 0;
    feed = HomeFeedProvider(loader: () async {
      feedLoads++;
      return (quickPicks: [_song()], trending: <SongModel>[], fresh: <SongModel>[]);
    });
    addTearDown(() {
      library.dispose();
      connectivity.dispose();
      artists.dispose();
      feed.dispose();
    });
  }

  OnboardingFinish finisher(ArtistPickService picker) =>
      OnboardingFinisher.live(library: library, connectivity: connectivity, feed: feed, artists: artists, service: picker);

  const air = ArtistChoice(name: 'Air', sampleSongId: 'v1');
  const bo = ArtistChoice(name: 'Bo', sampleSongId: 'v2');
  const nobody = ArtistChoice(name: 'Nobody', sampleSongId: 'v3');

  test('follows the artists the service knows and skips the ones it does not', () async {
    make();
    final picker = ArtistPickService(artistId: (id) async => id == 'v3' ? null : 'UC_$id');
    final phases = <String>[];

    await finisher(picker)(const OnboardingProfile(artists: ['Air', 'Bo', 'Nobody']), [air, bo, nobody], phases.add);

    expect(library.followedArtists.map((a) => a.name), unorderedEquals(['Air', 'Bo']));
    expect(library.isFollowing('UC_v1'), isTrue);
    expect(library.isFollowing('UC_v3'), isFalse);
  });

  test('does not follow anyone twice', () async {
    make();
    final picker = ArtistPickService(artistId: (id) async => 'UC_same');
    await AppBootstrap.libraryReady(library);
    await library.toggleFollow(const FollowedArtist(browseId: 'UC_same', name: 'Air'));

    await finisher(picker)(OnboardingProfile.empty, [air], (_) {});

    expect(library.followedArtists, hasLength(1));
    expect(library.isFollowing('UC_same'), isTrue);
  });

  test('loads the first feed, and says what it is doing in order', () async {
    make();
    final phases = <String>[];
    await finisher(ArtistPickService(artistId: (id) async => 'UC_$id'))(
      const OnboardingProfile(artists: ['Air']),
      [air],
      phases.add,
    );

    expect(phases, ['Following Air', 'Finding music for you']);
    expect(feedLoads, 1);
    expect(feed.quickPicks, isNotEmpty);
    expect(feed.settled, isTrue);
  });

  test('names how many more are followed when there are several', () async {
    make();
    final phases = <String>[];
    await finisher(ArtistPickService(artistId: (id) async => 'UC_$id'))(OnboardingProfile.empty, [air, bo, nobody], phases.add);
    expect(phases.first, 'Following Air and 2 more');
  });

  test('with no artists there is nothing to follow, only the feed to load', () async {
    make();
    final phases = <String>[];
    await finisher(ArtistPickService(artistId: (id) async => 'x'))(OnboardingProfile.empty, const [], phases.add);
    expect(phases, ['Finding music for you']);
    expect(library.followedArtists, isEmpty);
    expect(feedLoads, 1);
  });

  test('offline it still finishes, without loading the feed', () async {
    make(online: false);
    final phases = <String>[];
    await finisher(ArtistPickService(artistId: (id) async => 'UC_$id'))(OnboardingProfile.empty, [air], phases.add);
    expect(feedLoads, 0);
    expect(library.isFollowing('UC_v1'), isTrue, reason: 'follows are saved on the device whatever the connection');
  });

  test('following right away is not wiped by the library reading its saved list', () async {
    make();
    // Followed straight away, while the library may still be reading its saved list.
    await finisher(ArtistPickService(artistId: (id) async => 'UC_$id'))(OnboardingProfile.empty, [air, bo], (_) {});
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(library.followedArtists, hasLength(2), reason: 'the load of the saved list did not wipe them');
  });
}

