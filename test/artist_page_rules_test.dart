import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:kuro_music/models/artist_profile.dart';
import 'package:kuro_music/models/followed_artist.dart';
import 'package:kuro_music/models/song_model.dart';
import 'package:kuro_music/providers/library_provider.dart';
import 'package:kuro_music/services/artist_page_rules.dart';
import 'package:kuro_music/services/storage_service.dart';

SongModel _song(String id, int seconds) => SongModel(
      id: id,
      title: id,
      artist: 'A',
      thumbnailUrl: '',
      duration: Duration(seconds: seconds),
    );

AlbumPage _album({String type = 'Album', int? year = 2026, String? count = '12 songs', String? time = '39 minutes', List<SongModel> tracks = const []}) =>
    AlbumPage(
      browseId: 'MPRE',
      title: 'T',
      thumbnailUrl: '',
      typeLabel: type,
      year: year,
      trackCountText: count,
      durationText: time,
      tracks: tracks,
    );

void main() {
  group('header collapse', () {
    test('runs from 0 (open) to 1 (collapsed) over the scrollable range', () {
      expect(ArtistPageRules.collapse(0, 400, 100), 0);
      expect(ArtistPageRules.collapse(150, 400, 100), 0.5);
      expect(ArtistPageRules.collapse(300, 400, 100), 1);
    });

    test('is clamped, and safe when there is no range', () {
      expect(ArtistPageRules.collapse(-50, 400, 100), 0, reason: 'overscroll');
      expect(ArtistPageRules.collapse(900, 400, 100), 1);
      expect(ArtistPageRules.collapse(10, 100, 100), 1);
      expect(ArtistPageRules.collapse(10, 80, 100), 1);
    });

    test('the big name fades out before the bar title fades in', () {
      expect(ArtistPageRules.nameOpacity(0), 1);
      expect(ArtistPageRules.nameOpacity(0.55), 0);
      expect(ArtistPageRules.nameOpacity(1), 0);
      expect(ArtistPageRules.barOpacity(0.7), 0);
      expect(ArtistPageRules.barOpacity(1), 1);
      expect(ArtistPageRules.barOpacity(0.85), closeTo(0.5, 1e-9));
      for (var t = 0.0; t <= 1.0; t += 0.05) {
        expect(ArtistPageRules.nameOpacity(t) * ArtistPageRules.barOpacity(t), 0, reason: 'never both visible at t=$t');
      }
    });
  });

  group('stat', () {
    test('splits the number from its label', () {
      final a = ArtistPageRules.stat('59.3M monthly audience');
      expect(a.value, '59.3M');
      expect(a.label, 'monthly audience');
      final b = ArtistPageRules.stat('940,340,779 views');
      expect(b.value, '940,340,779');
      expect(b.label, 'views');
    });

    test('keeps odd input whole', () {
      expect(ArtistPageRules.stat('1M').value, '1M');
      expect(ArtistPageRules.stat('1M').label, '');
      expect(ArtistPageRules.stat('  ').value, '');
    });
  });

  test('needsMore only for long descriptions', () {
    expect(ArtistPageRules.needsMore('short'), isFalse);
    expect(ArtistPageRules.needsMore('x' * 181), isTrue);
    expect(ArtistPageRules.needsMore('  ${'x' * 100}  '), isFalse, reason: 'padding does not count');
  });

  group('albumMeta', () {
    test('joins what the page gave, shortening the length', () {
      expect(ArtistPageRules.albumMeta(_album()), 'Album · 2026 · 12 songs · 39 min');
      expect(ArtistPageRules.albumMeta(_album(type: 'EP', time: '1 hour, 2 minutes')), 'EP · 2026 · 12 songs · 1 hr, 2 min');
    });

    test('leaves out missing parts', () {
      expect(ArtistPageRules.albumMeta(_album(year: null, count: null, time: null)), 'Album');
    });

    test('works the length out from the tracks when the page gave none', () {
      final tracks = [_song('a', 125), _song('b', 125)];
      expect(ArtistPageRules.albumMeta(_album(time: null, tracks: tracks)), 'Album · 2026 · 12 songs · 4 min');
    });
  });

  group('following artists', () {
    setUp(() {
      SharedPreferences.setMockInitialValues({});
      StorageService().resetForTesting();
    });

    test('FollowedArtist survives a round trip and rejects junk', () {
      const artist = FollowedArtist(browseId: 'UC1', name: 'Rex', imageUrl: 'https://img');
      final back = FollowedArtist.fromMap(artist.toMap())!;
      expect((back.browseId, back.name, back.imageUrl), ('UC1', 'Rex', 'https://img'));
      expect(FollowedArtist.fromMap(null), isNull);
      expect(FollowedArtist.fromMap({'browseId': '', 'name': 'x'}), isNull);
      expect(FollowedArtist.fromMap({'browseId': 'UC', 'name': 5}), isNull);
    });

    test('follow, unfollow, and the choice is remembered', () async {
      final library = LibraryProvider();
      addTearDown(library.dispose);
      await library.loadLibraryData();
      const rex = FollowedArtist(browseId: 'UC1', name: 'Rex');
      const air = FollowedArtist(browseId: 'UC2', name: 'Air');

      expect(library.isFollowing('UC1'), isFalse);
      await library.toggleFollow(rex);
      await library.toggleFollow(air);
      expect(library.isFollowing('UC1'), isTrue);
      expect(library.followedArtists.map((a) => a.name), ['Air', 'Rex'], reason: 'newest first');

      final restarted = LibraryProvider();
      addTearDown(restarted.dispose);
      await restarted.loadLibraryData();
      expect(restarted.followedArtists.map((a) => a.browseId), ['UC2', 'UC1']);

      await restarted.toggleFollow(rex);
      expect(restarted.isFollowing('UC1'), isFalse);
      expect(restarted.followedArtists.map((a) => a.browseId), ['UC2']);
    });
  });
}
