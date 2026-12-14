// Home's "Trending Now" row now has a real source (live searches, merged), and
// the other song rows can be asked for more songs for their "See all" pages.
// Nothing is fetched: the searches and radios are replaced.

import 'package:flutter_test/flutter_test.dart';
import 'package:kuro_music/models/play_counts.dart';
import 'package:kuro_music/models/song_model.dart';
import 'package:kuro_music/services/made_for_you_planner.dart';
import 'package:kuro_music/services/music_service.dart';
import 'package:kuro_music/services/recommendation_engine_service.dart';
import 'package:kuro_music/services/storage_service.dart';
import 'package:kuro_music/services/trending_songs.dart';
import 'package:shared_preferences/shared_preferences.dart';

SongModel _song(String id, String artist, {int seconds = 200}) => SongModel(
  id: id,
  title: 'Song $id',
  artist: artist,
  thumbnailUrl: '',
  duration: Duration(seconds: seconds),
);

List<String> _ids(Iterable<SongModel> songs) => [for (final s in songs) s.id];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('TrendingSongs.merge', () {
    test('weaves the searches together, one song from each in turn', () {
      final merged = TrendingSongs.merge([
        [_song('a1', 'A'), _song('a2', 'B')],
        [_song('b1', 'C'), _song('b2', 'D')],
      ]);
      expect(_ids(merged), ['a1', 'b1', 'a2', 'b2']);
    });

    test('drops repeats, blanks and videos that are too short or too long', () {
      final merged = TrendingSongs.merge([
        [
          _song('x', 'A'),
          _song('', 'B'),
          _song('short', 'C', seconds: 20),
          _song('hour', 'D', seconds: 3600),
        ],
        [_song('x', 'A'), _song('y', 'E')],
      ]);
      expect(_ids(merged), ['x', 'y']);
    });

    test('keeps a few songs by one artist and stops at the limit', () {
      final one = [for (var i = 0; i < 8; i++) _song('s$i', 'Same')];
      expect(
        TrendingSongs.merge([one]),
        hasLength(TrendingSongs.perArtist),
        reason: 'one name cannot fill the row',
      );
      final many = [for (var i = 0; i < 30; i++) _song('m$i', 'Artist $i')];
      expect(TrendingSongs.merge([many], limit: 7), hasLength(7));
      expect(TrendingSongs.merge([many]), hasLength(TrendingSongs.homeLimit));
    });

    test('no searches give no row', () {
      expect(TrendingSongs.merge(const []), isEmpty);
      expect(TrendingSongs.merge([<SongModel>[], <SongModel>[]]), isEmpty);
    });
  });

  group('MusicService.getTrendingTracks', () {
    test('asks every trending search and merges the answers', () async {
      final asked = <String>[];
      final songs = await MusicService.testable().getTrendingTracks(
        search: (query) async {
          asked.add(query);
          final n = asked.length;
          return [for (var i = 0; i < 6; i++) _song('q$n-$i', 'Artist $n$i')];
        },
      );
      expect(asked, TrendingSongs.queries);
      expect(songs, hasLength(TrendingSongs.homeLimit));
      expect(_ids(songs).take(3), [
        'q1-0',
        'q2-0',
        'q3-0',
      ], reason: 'one from each search in turn');
    });

    test('a search that fails is skipped, the others still count', () async {
      final songs = await MusicService.testable().getTrendingTracks(
        search: (query) async {
          if (query == TrendingSongs.queries.first) {
            throw StateError('offline');
          }
          return [_song('ok-$query', 'Someone $query')];
        },
      );
      expect(songs, hasLength(TrendingSongs.queries.length - 1));
    });

    test('when every search fails the row is empty, not made up', () async {
      final songs = await MusicService.testable().getTrendingTracks(
        search: (query) async => throw StateError('offline'),
      );
      expect(songs, isEmpty);
    });

    test('a longer page can be asked for', () async {
      final songs = await MusicService.testable().getTrendingTracks(
        limit: TrendingSongs.pageLimit,
        search: (query) async => [
          for (var i = 0; i < 20; i++) _song('$query-$i', '$query $i'),
        ],
      );
      expect(songs.length, greaterThan(TrendingSongs.homeLimit));
      expect(songs.length, lessThanOrEqualTo(TrendingSongs.pageLimit));
    });
  });

  group('the other rows can be longer for their pages', () {
    late RecommendationEngineService engine;
    late List<String> searches;

    setUp(() {
      SharedPreferences.setMockInitialValues({});
      StorageService().resetForTesting();
      engine = RecommendationEngineService();
      searches = [];
      engine.searchOverride = (query) async {
        searches.add(query);
        final n = searches.length;
        return [for (var i = 0; i < 30; i++) _song('n$n-$i', 'New $n $i')];
      };
      addTearDown(() {
        engine.searchOverride = null;
        engine.radioSongsOverride = null;
      });
    });

    test('fresh finds: the Home row is 8 from one search', () async {
      final songs = await engine.getNewReleases();
      expect(songs, hasLength(8));
      expect(searches, hasLength(1));
    });

    test('fresh finds: a page asks a second search and fills up', () async {
      final songs = await engine.getNewReleases(limit: 40);
      expect(searches, hasLength(2));
      expect(songs, hasLength(40));
      expect(_ids(songs).toSet(), hasLength(40), reason: 'no repeats');
    });

    test('fresh finds: a search that fails gives an empty row', () async {
      engine.searchOverride = (query) async => throw StateError('offline');
      expect(await engine.getNewReleases(), isEmpty);
      expect(await engine.getNewReleases(limit: 40), isEmpty);
    });

    test(
      'made for you: a page starts from more songs and gives more',
      () async {
        final storage = StorageService();
        final history = [
          for (var i = 0; i < 12; i++) _song('h$i', 'Artist $i'),
        ];
        await storage.saveHistory(history);
        final counts = PlayCounts();
        for (final s in history) {
          counts.record(s);
        }
        await storage.savePlayCounts(counts);
        final radios = <String>[];
        engine.radioSongsOverride = (id) async {
          radios.add(id);
          return [
            for (var i = 0; i < 12; i++) _song('$id-r$i', 'Radio $id $i'),
          ];
        };

        final home = await engine.getQuickPicks();
        expect(radios, hasLength(MadeForYouPlanner.seedCount));
        expect(home.length, lessThanOrEqualTo(MadeForYouPlanner.limit));

        radios.clear();
        final page = await engine.getQuickPicks(limit: 40);
        expect(radios.length, greaterThan(MadeForYouPlanner.seedCount));
        expect(page.length, greaterThan(MadeForYouPlanner.limit));
        expect(page.length, lessThanOrEqualTo(40));
      },
    );
  });
}
