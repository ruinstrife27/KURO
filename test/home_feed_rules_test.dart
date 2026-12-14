import 'package:flutter_test/flutter_test.dart';
import 'package:kuro_music/models/song_model.dart';
import 'package:kuro_music/services/home_feed_rules.dart';

SongModel _song(String id) => SongModel(
      id: id,
      title: 'Song $id',
      artist: 'Artist',
      thumbnailUrl: '',
      duration: const Duration(minutes: 3),
    );

void main() {
  group('heroSong', () {
    test('is null on a fresh install: no current, last played or history', () {
      expect(HomeFeedRules.heroSong(), isNull);
    });

    test('prefers the loaded song, then the last played, then history', () {
      final a = _song('a'), b = _song('b'), c = _song('c');
      expect(HomeFeedRules.heroSong(current: a, lastPlayed: b, mostRecentHistory: c), a);
      expect(HomeFeedRules.heroSong(lastPlayed: b, mostRecentHistory: c), b);
      expect(HomeFeedRules.heroSong(mostRecentHistory: c), c);
    });
  });

  group('heroWanted', () {
    test('needs a song and silence', () {
      expect(HomeFeedRules.heroWanted(song: _song('a'), isActive: false), isTrue);
      expect(HomeFeedRules.heroWanted(song: _song('a'), isActive: true), isFalse);
      expect(HomeFeedRules.heroWanted(song: null, isActive: false), isFalse);
      expect(
        HomeFeedRules.heroWanted(song: _song('a'), isActive: false, offered: false),
        isFalse,
        reason: 'the offer was spent',
      );
    });

    test('a long time away offers it again, a short trip does not', () {
      expect(HomeFeedRules.heroOfferedAgain(const Duration(minutes: 29)), isFalse);
      expect(HomeFeedRules.heroOfferedAgain(const Duration(minutes: 30)), isTrue);
      expect(HomeFeedRules.heroOfferedAgain(const Duration(hours: 5)), isTrue);
    });
  });

  group('keepListening', () {
    test('keeps history order and leaves out the anchor song', () {
      final history = [_song('a'), _song('b'), _song('c')];
      final ids = HomeFeedRules.keepListening(history, anchorId: 'a').map((s) => s.id);
      expect(ids, ['b', 'c']);
    });

    test('is empty when the only song is the anchor', () {
      expect(HomeFeedRules.keepListening([_song('a')], anchorId: 'a'), isEmpty);
    });

    test('is empty for no history', () {
      expect(HomeFeedRules.keepListening(const []), isEmpty);
    });

    test('drops repeats and respects the limit', () {
      final history = [for (var i = 0; i < 30; i++) _song('s$i'), _song('s0')];
      final out = HomeFeedRules.keepListening(history, limit: 5);
      expect(out.map((s) => s.id), ['s0', 's1', 's2', 's3', 's4']);
      final all = HomeFeedRules.keepListening(history, limit: 100);
      expect(all.length, 30);
    });
  });
}
