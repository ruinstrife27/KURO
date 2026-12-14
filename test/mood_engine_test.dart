import 'package:flutter_test/flutter_test.dart';
import 'package:kuro_music/models/followed_artist.dart';
import 'package:kuro_music/models/personal_mood.dart';
import 'package:kuro_music/models/song_model.dart';
import 'package:kuro_music/services/artist_key.dart';
import 'package:kuro_music/services/genre_catalog.dart';
import 'package:kuro_music/services/mood_catalog.dart';
import 'package:kuro_music/services/mood_engine.dart';

SongModel _song(String id, String artist, {String? art}) => SongModel(
      id: id,
      title: 'Song $id',
      artist: artist,
      thumbnailUrl: art ?? 'https://img/$id',
      duration: const Duration(minutes: 3),
    );

List<PersonalMood> _build({
  List<SongModel> favorites = const [],
  List<SongModel> history = const [],
  int hour = 14,
  List<FollowedArtist> followed = const [],
  Map<String, int> skips = const {},
  List<String> picks = const [],
  Map<String, List<String>> savedCovers = const {},
  int limit = MoodEngine.homeLimit,
}) =>
    MoodEngine.build(
      favorites: favorites,
      history: history,
      now: DateTime(2026, 6, 15, hour),
      followed: followed,
      skips: skips,
      picks: picks,
      savedCovers: savedCovers,
      limit: limit,
    );

List<String> _titles(List<PersonalMood> m) => m.map((t) => t.title).toList();

void main() {
  group('a new listener', () {
    test('gets the time of day first, then the catalog, with nothing about listening', () {
      final tiles = _build(limit: 20);
      expect(tiles.first.kind, MoodKind.timeOfDay);
      expect(tiles.where((t) => t.kind == MoodKind.artist || t.kind == MoodKind.replay), isEmpty);
      expect(tiles.length, MoodCatalog.items.length, reason: 'the time tile stands in for one catalog mood');
    });

    test('never shows the same tile twice', () {
      final tiles = _build(limit: 20, picks: ['Focus Mode', 'Pinoy R&B', 'Focus Mode']);
      expect(tiles.map((t) => t.id).toSet().length, tiles.length);
    });
  });

  group('time of day', () {
    test('changes with the hour', () {
      String at(int hour) => _build(hour: hour).first.title;
      expect(at(3), 'After Dark');
      expect(at(5), 'Slow Morning');
      expect(at(10), 'Slow Morning');
      expect(at(11), 'Midday Focus');
      expect(at(16), 'Midday Focus');
      expect(at(17), 'Golden Hour');
      expect(at(20), 'Golden Hour');
      expect(at(21), 'After Dark');
      expect(at(23), 'After Dark');
    });

    test('uses the catalog mood behind it, once', () {
      final tiles = _build(hour: 23, limit: 20);
      expect(tiles.first.query, MoodCatalog.byTitle('Late Night Drive')['query']);
      expect(_titles(tiles), isNot(contains('Late Night Drive')), reason: 'already shown as After Dark');
    });

    test('calm moods come first at night and in the morning, lively ones by day', () {
      final night = _build(hour: 23, limit: 20).skip(1).first;
      expect(MoodCatalog.byTitle(night.title)['energy'], 'low');
      final day = _build(hour: 14, limit: 20).skip(1).first;
      expect(MoodCatalog.byTitle(day.title)['energy'], isNot('low'));
    });
  });

  group('artists', () {
    final history = [
      _song('r1', 'Rex Orange County', art: 'https://img/rex1'),
      _song('r2', 'Rex Orange County', art: 'https://img/rex2'),
      _song('a1', 'Air', art: 'https://img/air1'),
      _song('a2', 'Air', art: 'https://img/air2'),
      _song('b1', 'Bo', art: 'https://img/bo1'),
      _song('b2', 'Bo', art: 'https://img/bo2'),
    ];

    test('the listener\'s top artists get a tile each, at most two', () {
      final tiles = _build(history: history);
      final artistTiles = tiles.where((t) => t.kind == MoodKind.artist).toList();
      expect(artistTiles, hasLength(MoodEngine.maxArtistTiles));
      expect(artistTiles.first.title, "Rex Orange County's Orbit");
      expect(artistTiles.first.tag, 'YOUR ARTIST');
    });

    test('an artist tile searches for similar artists, starts a radio from their song, and shows their art', () {
      final tile = _build(history: history).firstWhere((t) => t.kind == MoodKind.artist);
      expect(tile.query, 'Rex Orange County similar artists songs');
      expect(tile.seed?.artist, 'Rex Orange County');
      expect(tile.covers, ['https://img/rex1', 'https://img/rex2']);
    });

    test('an artist skipped too often gets no tile', () {
      final tiles = _build(history: history, skips: {primaryArtistKey('Rex Orange County'): 3});
      expect(_titles(tiles), isNot(contains("Rex Orange County's Orbit")));
      expect(_titles(tiles), contains("Air's Orbit"));
    });

    test('a followed artist gets a tile even with no plays', () {
      final tiles = _build(followed: const [FollowedArtist(browseId: 'UC1', name: 'Dionela')]);
      final tile = tiles.firstWhere((t) => t.kind == MoodKind.artist);
      expect(tile.title, "Dionela's Orbit");
      expect(tile.seed, isNull);
      expect(tile.covers, isEmpty);
    });

    test('the colour is steady for the same artist and differs between artists', () {
      final a = _build(history: history).firstWhere((t) => t.kind == MoodKind.artist);
      final b = _build(history: history).firstWhere((t) => t.kind == MoodKind.artist);
      expect(a.color, b.color);
      expect(MoodEngine.colorFor('rex'), isNot(MoodEngine.colorFor('air')));
    });
  });

  group('replay', () {
    test('favourites become an On Repeat tile playing exactly them', () {
      final favorites = [for (var i = 0; i < 4; i++) _song('f$i', 'Artist $i')];
      final tile = _build(favorites: favorites).firstWhere((t) => t.kind == MoodKind.replay);
      expect(tile.title, 'On Repeat');
      expect(tile.songs.map((s) => s.id), ['f0', 'f1', 'f2', 'f3']);
      expect(tile.covers, hasLength(4));
    });

    test('too few favourites and too little history: no tile', () {
      expect(_build(favorites: [_song('f0', 'A'), _song('f1', 'A')]).where((t) => t.kind == MoodKind.replay), isEmpty);
    });

    test('plenty of history without favourites gives Back Again', () {
      final history = [for (var i = 0; i < 7; i++) _song('h$i', 'Artist $i')];
      final tile = _build(history: history).firstWhere((t) => t.kind == MoodKind.replay);
      expect(tile.title, 'Back Again');
      expect(tile.songs, hasLength(7));
    });

    test('a long list is cut and has no repeats', () {
      final favorites = [for (var i = 0; i < 50; i++) _song('f${i % 40}', 'A$i')];
      final tile = _build(favorites: favorites).firstWhere((t) => t.kind == MoodKind.replay);
      expect(tile.songs.length, MoodEngine.replaySongs);
      expect(tile.songs.map((s) => s.id).toSet().length, tile.songs.length);
    });
  });

  group('picks', () {
    test('a picked genre becomes a tile with its own search', () {
      final tiles = _build(picks: ['Pinoy R&B']);
      final tile = tiles.firstWhere((t) => t.kind == MoodKind.genre);
      expect(tile.title, 'Pinoy R&B');
      expect(tile.tag, 'YOUR PICK');
      expect(tile.query, GenreCatalog.byName('Pinoy R&B')!.query);
    });

    test('picked genres and moods come before the rest of the catalog', () {
      final tiles = _build(picks: ['OPM Classics', 'Workout Energy'], hour: 14, limit: 20);
      final order = _titles(tiles);
      expect(order.indexOf('OPM Classics'), lessThan(order.indexOf('Chill & Relax')));
      expect(order.indexOf('Workout Energy'), lessThan(order.indexOf('Indie Discovery')));
    });

    test('a picked catalog mood is labelled as a pick, not as something to explore', () {
      final tiles = _build(picks: ['Workout Energy'], limit: 20);
      expect(tiles.firstWhere((t) => t.title == 'Workout Energy').tag, 'YOUR PICK');
      expect(tiles.firstWhere((t) => t.kind == MoodKind.catalog && t.tag == 'EXPLORE').title, isNot('Workout Energy'));
    });

    test('names it does not know are ignored', () {
      final tiles = _build(picks: ['Not A Genre', 'Chill & Relax']);
      expect(_titles(tiles), isNot(contains('Not A Genre')));
    });

    test('a pick that is also the time-of-day mood is not shown twice', () {
      final tiles = _build(picks: ['Late Night Drive'], hour: 23, limit: 20);
      expect(tiles.where((t) => t.query == MoodCatalog.byTitle('Late Night Drive')['query']), hasLength(1));
    });
  });

  group('covers', () {
    test('saved covers fill a tile that has none of its own', () {
      final tiles = _build(
        picks: ['Pinoy R&B'],
        savedCovers: {
          'genre:Pinoy R&B': ['https://img/x', '', 'https://img/y'],
        },
      );
      expect(tiles.firstWhere((t) => t.kind == MoodKind.genre).covers, ['https://img/x', 'https://img/y']);
    });

    test('never more than four', () {
      final tiles = _build(
        picks: ['Pinoy R&B'],
        savedCovers: {
          'genre:Pinoy R&B': [for (var i = 0; i < 9; i++) 'https://img/$i'],
        },
      );
      expect(tiles.firstWhere((t) => t.kind == MoodKind.genre).covers, hasLength(MoodEngine.maxCovers));
    });
  });

  test('the limit is respected', () {
    expect(_build(limit: 3), hasLength(3));
    expect(_build(limit: 0), isEmpty);
  });

  test('listening adds tiles in front of the catalog without removing the time tile', () {
    final history = [for (var i = 0; i < 8; i++) _song('h$i', 'Artist ${i % 2}')];
    final tiles = _build(history: history);
    expect(tiles.first.kind, MoodKind.timeOfDay);
    expect(tiles.map((t) => t.kind), containsAll([MoodKind.artist, MoodKind.replay]));
    expect(tiles.indexWhere((t) => t.kind == MoodKind.catalog), greaterThan(tiles.lastIndexWhere((t) => t.kind == MoodKind.artist)));
  });
}
