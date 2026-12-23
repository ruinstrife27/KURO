import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:kuro_music/models/artist_profile.dart';
import 'package:kuro_music/models/blocked_content.dart';
import 'package:kuro_music/models/followed_artist.dart';
import 'package:kuro_music/models/listening_stats.dart';
import 'package:kuro_music/models/radio_page.dart';
import 'package:kuro_music/models/song_model.dart';
import 'package:kuro_music/models/track_info.dart';
import 'package:kuro_music/providers/library_provider.dart';
import 'package:kuro_music/providers/player_provider.dart';
import 'package:kuro_music/services/artist_recommender.dart';
import 'package:kuro_music/services/curation_policy.dart';
import 'package:kuro_music/services/favorite_artists_rules.dart';
import 'package:kuro_music/services/home_extras_rules.dart';
import 'package:kuro_music/services/library_backup.dart';
import 'package:kuro_music/services/made_for_you_planner.dart';
import 'package:kuro_music/services/radio_curator.dart';
import 'package:kuro_music/services/storage_service.dart';
import 'package:kuro_music/services/taste_profile.dart';
import 'package:shared_preferences/shared_preferences.dart';

SongModel _song(
  String id, {
  String title = 'Song',
  String artist = 'Artist',
  Duration duration = const Duration(minutes: 3),
}) => SongModel(
  id: id,
  title: title,
  artist: artist,
  thumbnailUrl: 'https://img.example/$id.jpg',
  duration: duration,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    StorageService().resetForTesting();
  });

  group('BlocklistSnapshot & artist credit matching', () {
    test('matches direct song id, solo artist, co-credits and features', () {
      final snapshot = BlocklistSnapshot.fromItems(
        songs: [BlockedSong(id: 'blocked_1', title: 'Bad', artist: 'Someone')],
        artists: [
          BlockedArtist(name: 'Drake', browseId: 'UC_drake'),
          BlockedArtist(name: 'H.E.R.'),
          BlockedArtist(name: 'Jay-Z'),
          BlockedArtist(name: 'Tyler, The Creator'),
        ],
      );

      // Direct song ID
      final directReason = snapshot.reasonForSong(
        _song('blocked_1', title: 'Bad', artist: 'Clean Artist'),
      );
      expect(directReason?.isSong, isTrue);

      // Solo, comma co-credit, ampersand co-credit, and featured title
      expect(
        snapshot.isSongBlocked(_song('s1', artist: 'drake')),
        isTrue,
      );
      expect(
        snapshot.isSongBlocked(_song('s2', artist: 'Future, Drake')),
        isTrue,
      );
      expect(
        snapshot.isSongBlocked(_song('s3', artist: 'Travis Scott & Drake')),
        isTrue,
      );
      expect(
        snapshot.isSongBlocked(
          _song('s4', title: 'Sicko Mode (feat. Drake)', artist: 'Travis Scott'),
        ),
        isTrue,
      );
      expect(
        snapshot.isSongBlocked(
          _song('s5', title: 'Work ft. Drake', artist: 'Rihanna'),
        ),
        isTrue,
      );

      // Does not false-positive on artists sharing a prefix word
      expect(
        snapshot.isSongBlocked(_song('s6', artist: 'Drake Bell')),
        isFalse,
      );

      // Short dotted names like "H.E.R." match credits without matching "(with her)"
      expect(
        snapshot.isSongBlocked(_song('s7', artist: 'Daniel Caesar, H.E.R.')),
        isTrue,
      );
      expect(
        snapshot.isSongBlocked(
          _song('s8', title: 'Dancing (with her)', artist: 'Indie Band'),
        ),
        isFalse,
      );

      // Punctuation variants >= 4 letters ("Jay-Z" vs "JAY Z")
      expect(
        snapshot.isSongBlocked(
          _song('s9', title: 'Umbrella (feat. JAY Z)', artist: 'Rihanna'),
        ),
        isTrue,
      );

      // Compound artist names containing commas ("Tyler, The Creator")
      expect(
        snapshot.isSongBlocked(_song('s10', artist: 'Tyler, The Creator')),
        isTrue,
      );
      expect(
        snapshot.isSongBlocked(
          _song('s11', artist: 'Tyler, The Creator, Kali Uchis'),
        ),
        isTrue,
      );
      expect(
        snapshot.isSongBlocked(_song('s12', artist: 'Tyler Childers')),
        isFalse,
      );

      // BrowseId matching
      expect(
        snapshot.isArtistBlocked(name: 'Different Name', browseId: 'UC_drake'),
        isTrue,
      );
    });
  });

  group('StorageService, LibraryBackup & LibraryProvider Undo', () {
    test('persists blocklist and round-trips through LibraryBackup', () async {
      final library = LibraryProvider(clock: () => DateTime(2026, 12, 22));
      await library.loadLibraryData();

      await library.blockSong(_song('s_1', title: 'Track 1', artist: 'Band A'));
      await library.blockArtist(
        name: 'Blocked Band',
        browseId: 'UC_bb',
        imageUrl: 'https://img.example/bb.jpg',
      );

      final exported = await LibraryBackup.export(appVersion: '1.1.2');

      SharedPreferences.setMockInitialValues({});
      StorageService().resetForTesting();
      await LibraryBackup.restore(exported);

      final restored = LibraryProvider();
      await restored.loadLibraryData();

      expect(restored.blockedSongs.map((s) => s.id), ['s_1']);
      expect(restored.blockedArtists.map((a) => a.name), ['Blocked Band']);
      expect(restored.blockedArtists.single.browseId, 'UC_bb');
      expect(
        restored.isArtistBlocked(name: 'blocked band', browseId: 'UC_bb'),
        isTrue,
      );

      library.dispose();
      restored.dispose();
    });

    test('blocking auto-unlikes song & auto-unfollows artist, Undo restores both', () async {
      final library = LibraryProvider();
      await library.loadLibraryData();

      final favChanges = <(String, bool)>[];
      library.onFavoriteChanged = (s, liked) => favChanges.add((s.id, liked));

      final likedSong = _song('fav_1', title: 'Loved', artist: 'Singer X');
      await library.toggleFavorite(likedSong);
      expect(library.isFavorite('fav_1'), isTrue);

      final songUndo = await library.blockSong(likedSong);
      expect(library.isSongIdBlocked('fav_1'), isTrue);
      expect(library.isFavorite('fav_1'), isFalse);
      expect(favChanges.last, ('fav_1', false));

      await library.undoSongBlock(songUndo);
      expect(library.isSongIdBlocked('fav_1'), isFalse);
      expect(library.isFavorite('fav_1'), isTrue);
      expect(favChanges.last, ('fav_1', true));

      const artist = FollowedArtist(
        browseId: 'UC_singer_x',
        name: 'Singer X',
        imageUrl: 'https://img.example/x.jpg',
      );
      await library.toggleFollow(artist);
      expect(library.isFollowing('UC_singer_x'), isTrue);

      final artistUndo = await library.blockArtist(
        name: 'Singer X',
        browseId: 'UC_singer_x',
      );
      expect(
        library.isArtistBlocked(name: 'Singer X', browseId: 'UC_singer_x'),
        isTrue,
      );
      expect(library.isFollowing('UC_singer_x'), isFalse);

      await library.undoArtistBlock(artistUndo);
      expect(
        library.isArtistBlocked(name: 'Singer X', browseId: 'UC_singer_x'),
        isFalse,
      );
      expect(library.isFollowing('UC_singer_x'), isTrue);

      library.dispose();
    });
  });

  group('RadioCurator & Discovery filtering', () {
    test('RadioCurator drops blocked songs and featured artists even after relax()', () {
      final seed = _song('seed', title: 'Seed', artist: 'Clean Seed');
      final curator = RadioCurator(
        seed: seed,
        policy: const CurationPolicy(
          officialOnly: false,
          blockedSongIds: {'bad_song'},
          blockedArtistKeys: {'blocked guest'},
        ),
      );

      final page = RadioPage(
        songs: [
          _song('bad_song', title: 'No Thanks', artist: 'Good Artist'),
          _song(
            'collab_1',
            title: 'Collab (feat. Blocked Guest)',
            artist: 'Good Artist',
          ),
          _song('good_1', title: 'Keep Me', artist: 'Good Artist'),
        ],
        info: const {
          'bad_song': TrackInfo(
            kind: TrackKind.officialAudio,
            artistOfficial: true,
            durationKnown: true,
          ),
          'collab_1': TrackInfo(
            kind: TrackKind.officialAudio,
            artistOfficial: true,
            durationKnown: true,
          ),
          'good_1': TrackInfo(
            kind: TrackKind.officialAudio,
            artistOfficial: true,
            durationKnown: true,
          ),
        },
      );

      final accepted = curator.accept(page);
      expect(accepted.map((c) => c.song.id), ['good_1']);
      expect(curator.dropped[DropReason.blockedSong], 1);
      expect(curator.dropped[DropReason.blockedArtist], 1);

      while (curator.canRelax) {
        expect(curator.relax(), isEmpty);
      }
    });

    test('MadeForYouPlanner, ArtistRecommender, mixes and favorite artists exclude blocklist', () {
      final blocklist = BlocklistSnapshot.fromItems(
        songs: [BlockedSong(id: 'bad_id', title: 'Bad', artist: 'Clean')],
        artists: [BlockedArtist(name: 'Muted Artist', browseId: 'UC_muted')],
      );

      final history = [
        _song('m1', artist: 'Muted Artist'),
        _song('m2', artist: 'Muted Artist'),
        _song('bad_id', artist: 'Clean'),
        _song('c1', artist: 'Clean'),
        _song('c2', artist: 'Clean'),
        _song('c3', artist: 'Other Clean'),
        _song('c4', artist: 'Other Clean'),
        _song('c5', artist: 'Third Clean'),
        _song('c6', artist: 'Third Clean'),
      ];

      final mfySeeds = MadeForYouPlanner.pickSeeds(
        history: history,
        favorites: const [],
        random: Random(1),
        blocklist: blocklist,
      );
      expect(
        mfySeeds.any(
          (s) => s.id == 'bad_id' || s.artist == 'Muted Artist',
        ),
        isFalse,
      );

      final composed = MadeForYouPlanner.compose(
        sources: [history],
        blocklist: blocklist,
      );
      expect(
        composed.any(
          (s) => s.id == 'bad_id' || s.artist == 'Muted Artist',
        ),
        isFalse,
      );

      final taste = TasteProfile.fromLibrary(history: history);
      final artistSeeds = ArtistRecommender.pickSeeds(
        favorites: const [],
        history: history,
        taste: taste,
        blocklist: blocklist,
      );
      expect(artistSeeds.map((s) => s.key), isNot(contains('muted artist')));

      final ranked = ArtistRecommender.rank(
        seeds: artistSeeds,
        similarBySeed: {
          for (final s in artistSeeds)
            s.key: const [
              SimilarArtist(name: 'Muted Artist', browseId: 'UC_muted'),
              SimilarArtist(name: 'Fresh Artist', browseId: 'UC_fresh'),
            ],
        },
        taste: taste,
        blocklist: blocklist,
      );
      expect(ranked.map((r) => r.browseId), ['UC_fresh']);

      final mixes = HomeExtrasRules.mixes(
        favorites: const [],
        history: history,
        blocklist: blocklist,
      );
      expect(mixes.map((m) => m.artistName), isNot(contains('Muted Artist')));

      final favArtists = FavoriteArtistsRules.pick(
        listened: const [
          ArtistTime(name: 'Muted Artist', seconds: 1000, plays: 10),
          ArtistTime(name: 'Clean', seconds: 900, plays: 8),
          ArtistTime(name: 'Other Clean', seconds: 800, plays: 7),
          ArtistTime(name: 'Third Clean', seconds: 700, plays: 6),
        ],
        history: history,
        blocklist: blocklist,
      );
      expect(favArtists.map((a) => a.name), isNot(contains('Muted Artist')));
      expect(favArtists.length, 3);
    });
  });

  group('PlayerProvider live queue enforcement', () {
    test('purges blocked upcoming tracks and auto-skips when current track is blocked', () async {
      final library = LibraryProvider();
      await library.loadLibraryData();

      final loaded = <String>[];
      final player = PlayerProvider(
        hooks: PlayerTestHooks(
          loadAudio: (song, isStale, progress) async {
            loaded.add(song.id);
            return true;
          },
          loadStallTimeout: const Duration(hours: 1),
        ),
      )..isSongBlocked = library.isSongBlocked;

      addTearDown(() {
        player.dispose();
        library.dispose();
      });

      final queue = [
        _song('t1', title: 'One', artist: 'Alpha'),
        _song('t2', title: 'Two', artist: 'Beta'),
        _song('t3', title: 'Three', artist: 'Alpha'),
        _song('t4', title: 'Four', artist: 'Gamma'),
      ];

      await player.playSong(queue.first, newQueue: queue, label: 'Mix');
      expect(player.currentSong?.id, 't1');
      expect(player.queue.map((s) => s.id), ['t1', 't2', 't3', 't4']);

      // Blocking an upcoming artist ('Beta') purges t2 without interrupting t1.
      await library.blockArtist(name: 'Beta');
      await player.purgeBlockedFromQueue();
      expect(player.currentSong?.id, 't1');
      expect(player.queue.map((s) => s.id), ['t1', 't3', 't4']);

      // Blocking the currently playing artist ('Alpha') purges t1 & t3 and skips to t4.
      await library.blockArtist(name: 'Alpha');
      await player.purgeBlockedFromQueue();
      expect(player.currentSong?.id, 't4');
      expect(player.queue.map((s) => s.id), ['t4']);
      expect(loaded.last, 't4');
    });

    test('starting a queue whose first track is blocked skips straight to first unblocked track', () async {
      final library = LibraryProvider();
      await library.loadLibraryData();
      await library.blockSong(_song('t1', artist: 'Alpha'));

      final player = PlayerProvider(
        hooks: PlayerTestHooks(
          loadAudio: (song, isStale, progress) async => true,
          loadStallTimeout: const Duration(hours: 1),
        ),
      )..isSongBlocked = library.isSongBlocked;

      addTearDown(() {
        player.dispose();
        library.dispose();
      });

      final list = [
        _song('t1', artist: 'Alpha'),
        _song('t2', artist: 'Beta'),
      ];
      await player.playSong(list.first, newQueue: list, label: 'Album');
      expect(player.currentSong?.id, 't2');
      expect(player.queue.map((s) => s.id), ['t2']);
    });
  });
}
