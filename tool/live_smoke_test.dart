// On-demand check against the real YouTube Music service. NOT part of the
// normal test run (it lives outside test/ and needs a network):
//
//   flutter test tool/live_smoke_test.dart
//
// It fails with a readable message when the response fields the radio relies
// on have changed, and checks that real searches give a clean queue of 40+.
// This is a test that lives outside test/, so it may use the test-only helpers.
// ignore_for_file: invalid_use_of_visible_for_testing_member
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:kuro_music/models/search_results.dart';
import 'package:kuro_music/models/track_info.dart';
import 'package:kuro_music/services/artist_discovery_service.dart';
import 'package:kuro_music/services/curated_radio_source.dart';
import 'package:kuro_music/services/lyrics_service.dart';
import 'package:kuro_music/services/music_service.dart';
import 'package:kuro_music/services/network_probe.dart';
import 'package:kuro_music/services/artist_pick_service.dart';
import 'package:kuro_music/services/priority_artists.dart';
import 'package:kuro_music/services/storage_service.dart';
import 'package:kuro_music/services/yt_music_next_client.dart';

String _artistKey(String artist) => artist.split(',').first.trim().toLowerCase();

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    StorageService().resetForTesting();
  });

  const queries = [
    'Happiness Rex Orange County',
    'All Out of Love Air Supply',
    'Bohemian Rhapsody Queen',
  ];

  group('response fields the radio relies on', () {
    test('the song radio labels its items', () async {
      final seed = (await MusicService().searchSongs(queries.first)).first;
      final page = await YtMusicNextClient.shared.radio(seed.id);

      expect(page.songs.length, greaterThan(10), reason: 'radio returned almost nothing');
      final labelled = page.songs.where((s) => page.infoFor(s.id)?.kind != TrackKind.unknown).length;
      expect(labelled / page.songs.length, greaterThan(0.8),
          reason: 'musicVideoType labels are missing: the official-only filter would have nothing to go on');
      final official = page.songs.where((s) => page.infoFor(s.id)?.artistOfficial ?? false).length;
      expect(official, greaterThan(0), reason: 'no byline artist carries an artist page type any more');
      expect(page.continuation, isNotNull, reason: 'no continuation token: paging is broken');
    });

    test('an artist page lists top songs and similar artists', () async {
      final seed = (await MusicService().searchSongs(queries.first)).first;
      final artistId = await YtMusicNextClient.shared.seedArtistId(seed.id);
      expect(artistId, isNotNull, reason: 'the seed song no longer exposes its artist id');

      final artist = await YtMusicNextClient.shared.artist(artistId!);
      expect(artist.topSongs, isNotEmpty, reason: '"Top songs" shelf not found on the artist page');
      expect(artist.similarArtists, isNotEmpty, reason: '"Fans might also like" not found on the artist page');
    });
  });

  group('connection check', () {
    test('the music service host is reachable', () async {
      expect(await NetworkProbe.canReachMusicService(), isTrue);
    });
  });

  group('artist and album pages', () {
    test('an artist profile has the sections the artist page shows', () async {
      final seed = (await MusicService().searchSongs(queries.first)).first;
      final artistId = await YtMusicNextClient.shared.seedArtistId(seed.id);
      expect(artistId, isNotNull);

      final profile = await YtMusicNextClient.shared.artistProfile(artistId!);
      expect(profile.name, isNotEmpty, reason: 'artist header title not found');
      expect(profile.bannerUrl, isNotNull, reason: 'artist header image not found');
      expect(profile.topSongs, isNotEmpty, reason: '"Top songs" shelf not found');
      expect(profile.albums, isNotEmpty, reason: '"Albums" carousel not found');
      expect(profile.similar, isNotEmpty, reason: '"Fans might also like" not found');
      expect(profile.shuffle, isNotNull, reason: 'header Shuffle button endpoint not found');
      expect(profile.radio, isNotNull, reason: 'header Mix button endpoint not found');
      expect(profile.monthlyAudience, isNotNull, reason: 'monthly audience text not found');

      final mix = await YtMusicNextClient.shared.mix(profile.radio!);
      expect(mix.songs.length, greaterThanOrEqualTo(10), reason: 'the Mix button list came back short');

      final album = await YtMusicNextClient.shared.album(profile.albums.first.browseId);
      expect(album.tracks, isNotEmpty, reason: 'album track rows not found');
      expect(album.tracks.every((t) => t.duration > Duration.zero), isTrue,
          reason: 'album track durations not read');
      expect(album.artistName, isNotEmpty, reason: 'album artist not found');
    });
  });

  group('artist suggestions', () {
    test('listening to two artists gives suggestions for neither of them', () async {
      final rex = (await MusicService().searchSongs(queries[0])).first;
      final air = (await MusicService().searchSongs(queries[1])).first;
      final history = [rex, air, rex, air];

      final out = await ArtistDiscoveryService().load(favorites: const [], history: history, force: true);
      expect(out.length, greaterThan(5), reason: 'few or no similar artists came back');
      expect(out.every((s) => s.browseId.startsWith('UC')), isTrue);
      expect(out.every((s) => s.becauseOf.isNotEmpty), isTrue);
      final names = out.map((s) => s.name.toLowerCase()).toSet();
      expect(names.contains('rex orange county'), isFalse);
      expect(names.contains('air supply'), isFalse);
      // ignore: avoid_print
      print('suggested: ${out.take(8).map((s) => "${s.name} (via ${s.becauseOf})").join(", ")}');
    });
  });

  group('curated queue for a real search', () {
    for (final query in queries) {
      test(query, () async {
        final seed = (await MusicService().searchSongs(query)).first;
        final source = CuratedRadioSource.standard();

        final page = await source.initial(seed);
        final songs = [...page.songs];
        final info = {...page.info};
        var guard = 0;
        while (songs.length + 1 < source.targetSize && source.hasNext && guard++ < 8) {
          final more = await source.nextPage();
          songs.addAll(more.songs);
          info.addAll(more.info);
        }
        // ignore: avoid_print
        print('$query: ${songs.length} songs');

        expect(songs.length + 1, greaterThanOrEqualTo(40), reason: 'fewer than 40 songs in the queue');

        final ids = songs.map((s) => s.id).toList();
        expect(ids.toSet().length, ids.length, reason: 'a song id appears twice');
        expect(ids, isNot(contains(seed.id)), reason: 'the searched song was queued again');

        final perArtist = <String, int>{};
        for (final song in songs) {
          perArtist[_artistKey(song.artist)] = (perArtist[_artistKey(song.artist)] ?? 0) + 1;
        }
        final worst = perArtist.entries.reduce((a, b) => a.value >= b.value ? a : b);
        expect(worst.value, lessThanOrEqualTo(5), reason: '${worst.key} has ${worst.value} songs');

        for (final song in songs) {
          final details = info[song.id];
          expect(details?.kind, isNot(TrackKind.podcast), reason: '${song.title} is a podcast');
          expect(details?.kind, isNot(TrackKind.userUpload), reason: '${song.title} is a user upload');
          if (details?.durationKnown ?? false) {
            expect(song.duration, greaterThanOrEqualTo(const Duration(seconds: 60)), reason: '${song.title} is too short');
            expect(song.duration, lessThanOrEqualTo(const Duration(minutes: 10)), reason: '${song.title} is too long');
          }
        }
      }, timeout: const Timeout(Duration(seconds: 90)));
    }
  });

  group('priority artists', () {
    test('the artist search finds every one of them', () async {
      final found = await ArtistPickService().priority(limit: PriorityArtists.all.length);
      final names = found.map((c) => c.key).toSet();
      final missing = [for (final a in PriorityArtists.all) if (!names.contains(a.key)) a.name];
      // ignore: avoid_print
      print('${found.length}/${PriorityArtists.all.length} found; missing: $missing');
      // One or two small channels may not come back on a given day; a wholesale
      // miss means search or the names changed.
      expect(missing.length, lessThanOrEqualTo(4), reason: 'priority artists not found by search: $missing');
    }, timeout: const Timeout(Duration(minutes: 3)));

    test('cards build from real pages, with a portrait and an audience', () async {
      final service = ArtistDiscoveryService(
        priority: const [
          PriorityArtist('Joji', PriorityTier.named),
          PriorityArtist('Cup of Joe', PriorityTier.trending),
          PriorityArtist('Janine Berdin', PriorityTier.trending),
        ],
      );
      final cards = await service.load(favorites: const [], history: const []);
      // ignore: avoid_print
      print([for (final c in cards) '${c.name} (${c.audience})']);
      expect(cards.map((c) => c.name), containsAll(['Joji', 'Cup of Joe', 'Janine Berdin']));
      expect(cards.every((c) => c.becauseOf.isEmpty && (c.thumbnailUrl ?? '').startsWith('https://')), isTrue);
    }, timeout: const Timeout(Duration(minutes: 2)));
  });

  group('lyrics', () {
    // (uploaded title, channel, length in seconds, artist the lyrics must be by).
    // The third has no artist anywhere, so it is found through an artist the
    // listener knows.
    const cases = [
      ('Pagsamo', 'Arthur Nery', 297, 'Arthur Nery'),
      ('Arthur Nery - Pagsamo (Official Lyric Video)', 'Some Lyrics Channel', 302, 'Arthur Nery'),
      ('Pagsamo (Lyrics)', 'Lyrics Hub', 297, 'Arthur Nery'),
      ('Benson Boone - Beautiful Things (Official Music Video)', '7clouds Rock', 193, 'Benson Boone'),
      ('Beautiful Things', 'Benson Boone', 192, 'Benson Boone'),
    ];

    test('the right artist and a length close to the playing song, whoever uploaded it', () async {
      final service = LyricsService();
      for (final (title, channel, seconds, artist) in cases) {
        final result = await service.fetch(
          trackName: title,
          artistName: channel,
          duration: Duration(seconds: seconds),
          hintArtists: const ['Arthur Nery', 'Benson Boone'],
        );
        final gap = ((result.source?.duration?.inSeconds ?? 9999) - seconds).abs();
        // ignore: avoid_print
        print('$title / $channel ($seconds s) -> ${result.source?.label} ${result.source?.duration?.inSeconds} s, synced=${result.synced}, ${result.lines.length} lines');
        expect(result.source?.artistName, artist, reason: '$title by $channel');
        expect(gap, lessThanOrEqualTo(15), reason: '$title by $channel');
      }
    }, timeout: const Timeout(Duration(minutes: 2)));
  });

  group('search', () {
    test('a playlist search finds playlists, and one opens with tracks', () async {
      final client = YtMusicNextClient();
      final found = await client.search('outsider house 2026 playlist', filter: SearchFilter.playlists);
      // ignore: avoid_print
      print('playlists: ${found.playlists.length}, first: ${found.playlists.firstOrNull?.title}');
      expect(found.playlists, isNotEmpty);

      final page = await client.playlist(found.playlists.first.playlistId);
      // ignore: avoid_print
      print('${page.title}: ${page.tracks.length} tracks, more=${page.hasMore}');
      expect(page.tracks, isNotEmpty);
      if (page.hasMore) {
        final more = await client.playlistMore(page);
        expect(more.tracks.length, greaterThan(page.tracks.length));
      }
    }, timeout: const Timeout(Duration(minutes: 2)));

    test('an artist search lists songs, artists, albums and playlists, and suggestions come as typed', () async {
      final client = YtMusicNextClient();
      final all = await client.search('arthur nery');
      expect(all.top, isNotNull);
      expect(all.songs, isNotEmpty);
      expect(all.artists, isNotEmpty);
      expect(await client.searchSuggestions('arthur'), isNotEmpty);
    }, timeout: const Timeout(Duration(minutes: 2)));
  });
}
