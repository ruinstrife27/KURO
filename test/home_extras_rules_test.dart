import 'package:flutter_test/flutter_test.dart';
import 'package:kuro_music/models/song_model.dart';
import 'package:kuro_music/services/artist_key.dart';
import 'package:kuro_music/services/home_extras_rules.dart';

SongModel _song(String id, String artist) =>
    SongModel(id: id, title: 'Song $id', artist: artist, thumbnailUrl: 'https://img/$id', duration: const Duration(minutes: 3));

void main() {
  group('mixes', () {
    test('none without listening history', () {
      expect(HomeExtrasRules.mixes(favorites: [], history: []), isEmpty);
    });

    test('one per top artist, strongest first, at most three', () {
      var counter = 0;
      final history = [
        for (final artist in ['Rex', 'Rex', 'Rex', 'Air', 'Air', 'Bo', 'Bo', 'Cy', 'Cy']) _song('s${counter++}', artist),
      ];
      final mixes = HomeExtrasRules.mixes(favorites: [], history: history);
      expect(mixes, hasLength(HomeExtrasRules.mixLimit));
      expect(mixes.first.artistName, 'Rex');
      expect(mixes.first.title, 'Rex Mix');
    });

    test('starts from a song by that artist', () {
      final history = [_song('a1', 'Rex'), _song('a2', 'Rex'), _song('b1', 'Air')];
      final mixes = HomeExtrasRules.mixes(favorites: [], history: history);
      final rex = mixes.firstWhere((m) => m.artistName == 'Rex');
      expect(rex.seed.artist, 'Rex');
      expect(rex.seed.id, 'a1', reason: 'the most recent play');
    });

    test('an artist skipped too often gets no mix', () {
      final history = [_song('a1', 'Rex'), _song('a2', 'Rex'), _song('b1', 'Air'), _song('b2', 'Air')];
      final mixes = HomeExtrasRules.mixes(favorites: [], history: history, skips: {primaryArtistKey('Rex'): 3});
      expect(mixes.map((m) => m.artistName), ['Air']);
    });

    test('a few skips do not remove a mix', () {
      final history = [_song('a1', 'Rex'), _song('a2', 'Rex')];
      final mixes = HomeExtrasRules.mixes(favorites: [], history: history, skips: {primaryArtistKey('Rex'): 1});
      expect(mixes.map((m) => m.artistName), ['Rex']);
    });

    test('a liked song counts too', () {
      final mixes = HomeExtrasRules.mixes(favorites: [_song('f1', 'Rex'), _song('f2', 'Rex')], history: []);
      expect(mixes.single.artistName, 'Rex');
    });
  });

  test('songCount reads naturally', () {
    expect(HomeExtrasRules.songCount(1), '1 song');
    expect(HomeExtrasRules.songCount(0), '0 songs');
    expect(HomeExtrasRules.songCount(12), '12 songs');
  });
}
