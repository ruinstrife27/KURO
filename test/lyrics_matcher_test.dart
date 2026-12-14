// Which listing of the lyrics source is the song that plays. The fixtures are
// real LRCLIB search responses (lyrics cut to a few lines): the same song is
// listed many times, by different uploaders, each with its own length.

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kuro_music/models/lyrics_result.dart';
import 'package:kuro_music/services/lyrics_matcher.dart';

List<LrcCandidate> _fixture(String name) => [
      for (final item in jsonDecode(File('test/fixtures/$name').readAsStringSync()) as List)
        LrcCandidate.fromJson(item as Map<String, dynamic>),
    ];

LrcCandidate _listing(int id, String title, String artist, int seconds, {bool synced = true, bool instrumental = false}) =>
    LrcCandidate(
      id: id,
      trackName: title,
      artistName: artist,
      duration: Duration(seconds: seconds),
      hasSynced: synced,
      hasPlain: true,
      instrumental: instrumental,
      syncedLyrics: synced ? '[00:01.00] line' : null,
      plainLyrics: 'line',
    );

List<ScoredCandidate> _accepted(List<ScoredCandidate> ranked) => [for (final s in ranked) if (s.accepted) s];

void main() {
  final pagsamo = _fixture('lrclib_pagsamo.json');
  final beautiful = _fixture('lrclib_beautiful_things.json');

  group('normalize', () {
    test('drops notes in brackets, featured artists and "official video" words', () {
      expect(LyricsMatcher.normalize('Beautiful Things (Official Music Video)'), 'beautiful things');
      expect(LyricsMatcher.normalize('Song [Lyrics] ft. Someone'), 'song');
      expect(LyricsMatcher.normalize('Benson Boone - Beautiful Things (Official Lyric Video)'), 'benson boone beautiful things');
    });

    test('keeps letters of any script and digits, and drops punctuation', () {
      expect(LyricsMatcher.normalize('Ben&Ben'), 'ben ben');
      expect(LyricsMatcher.normalize('バンド – 夜に駆ける'), 'バンド 夜に駆ける');
      expect(LyricsMatcher.normalize('Song 2'), 'song 2');
    });

    test('channelArtist drops Topic, VEVO and Official', () {
      expect(LyricsMatcher.channelArtist('Arthur Nery - Topic'), 'Arthur Nery');
      expect(LyricsMatcher.channelArtist('BINIVEVO'), 'BINI');
      expect(LyricsMatcher.channelArtist('Joji Official'), 'Joji');
    });
  });

  group('terms', () {
    test('"Artist - Title" is read both ways, with the usual one searched first', () {
      final t = LyricsMatcher.terms(const SongQuery(title: 'Benson Boone - Beautiful Things (Official Video)', artist: '7clouds Rock'));
      expect(t.pairs.first, (title: 'Beautiful Things', artist: 'Benson Boone'));
      expect(t.pairs[1], (title: 'Benson Boone', artist: 'Beautiful Things'));
      expect(t.titles, containsAll(['beautiful things', 'benson boone']));
      expect(t.artists, containsAll(['benson boone', '7clouds rock']));
    });

    test('a title with no separator is searched under the channel, and on its own', () {
      final t = LyricsMatcher.terms(const SongQuery(title: 'Pagsamo (Lyrics)', artist: 'Some Channel'));
      expect(t.pairs, [(title: 'Pagsamo', artist: 'Some Channel'), (title: 'Pagsamo', artist: '')]);
    });

    test('a hyphen inside a word does not split the title', () {
      final t = LyricsMatcher.terms(const SongQuery(title: 'Hip-Hop Anthem', artist: 'Someone'));
      expect(t.pairs.first.title, 'Hip-Hop Anthem');
    });
  });

  group('the same song, many listings', () {
    test('an official upload picks the listing of the same length', () {
      final ranked = LyricsMatcher.rank(
        const SongQuery(title: 'Beautiful Things', artist: 'Benson Boone', duration: Duration(seconds: 193)),
        beautiful,
      );
      final best = _accepted(ranked).first;
      expect(best.candidate.duration, const Duration(seconds: 193));
      expect(best.lengthGap, Duration.zero);
      expect(best.candidate.artistName, 'Benson Boone');
    });

    test('an upload by another channel finds the artist in the title', () {
      final ranked = LyricsMatcher.rank(
        const SongQuery(
          title: 'Benson Boone - Beautiful Things (Official Lyric Video)',
          artist: '7clouds Rock',
          duration: Duration(seconds: 193),
        ),
        beautiful,
      );
      final best = _accepted(ranked).first.candidate;
      expect(best.artistName, 'Benson Boone');
      expect(best.duration, const Duration(seconds: 193));
    });

    test('the length of the playing song picks among listings of one song', () {
      Duration? best(int seconds) => _accepted(LyricsMatcher.rank(
            SongQuery(title: 'Pagsamo', artist: 'Arthur Nery', duration: Duration(seconds: seconds)),
            pagsamo,
          )).first.candidate.duration;
      expect(best(302), const Duration(seconds: 302));
      expect(best(354), const Duration(seconds: 354));
      expect(best(277), const Duration(seconds: 277));
      expect(best(297), const Duration(seconds: 297));
    });

    test('a listing of another length is still offered, after the better ones', () {
      final ranked = LyricsMatcher.rank(
        const SongQuery(title: 'Pagsamo', artist: 'Arthur Nery', duration: Duration(seconds: 302)),
        pagsamo,
      );
      final gaps = [for (final s in _accepted(ranked)) s.lengthGap!];
      expect(gaps.first, Duration.zero);
      expect(gaps.last, greaterThan(gaps.first));
      expect(gaps.every((g) => g <= LyricsMatcher.maxLengthGap), isTrue);
    });

    test('a listing far from the length is not taken as the song', () {
      final ranked = LyricsMatcher.rank(
        const SongQuery(title: 'Pagsamo', artist: 'Arthur Nery', duration: Duration(seconds: 120)),
        pagsamo,
      );
      expect(_accepted(ranked), isEmpty);
      expect(ranked, isNotEmpty, reason: 'still offered to choose from');
    });

    test('a different song by the same artist is not taken', () {
      final ranked = LyricsMatcher.rank(
        const SongQuery(title: 'Pagsamo', artist: 'Arthur Nery', duration: Duration(seconds: 246)),
        pagsamo,
      );
      expect(_accepted(ranked).any((s) => s.candidate.trackName == 'Higa'), isFalse);
    });

    test('an unknown length still finds the song by title and artist', () {
      final ranked = LyricsMatcher.rank(const SongQuery(title: 'Pagsamo', artist: 'Arthur Nery'), pagsamo);
      expect(_accepted(ranked), isNotEmpty);
      expect(_accepted(ranked).every((s) => s.candidate.trackName.toLowerCase().contains('pagsamo')), isTrue);
    });

    test('"Title - Artist" order is understood', () {
      final ranked = LyricsMatcher.rank(
        const SongQuery(title: 'Pagsamo - Arthur Nery', artist: 'Random Uploads', duration: Duration(seconds: 302)),
        pagsamo,
      );
      expect(_accepted(ranked).first.candidate.duration, const Duration(seconds: 302));
    });
  });

  group('a channel that is not the artist, and a title that does not say who', () {
    test('is taken when the title and length are exact and the listings agree on one artist', () {
      final ranked = LyricsMatcher.rank(
        const SongQuery(title: 'Pagsamo (Lyrics)', artist: 'Lyrics Hub', duration: Duration(seconds: 302)),
        pagsamo,
      );
      final accepted = _accepted(ranked);
      expect(accepted, isNotEmpty);
      expect(accepted.first.candidate.artistName, 'Arthur Nery');
      expect(accepted.first.candidate.duration, const Duration(seconds: 302));
    });

    test('is not taken when different artists have a song of that title and length', () {
      final ranked = LyricsMatcher.rank(
        const SongQuery(title: 'Home', artist: 'Lyrics Hub', duration: Duration(seconds: 200)),
        [_listing(1, 'Home', 'Artist One', 200), _listing(2, 'Home', 'Artist Two', 201)],
      );
      expect(_accepted(ranked), isEmpty);
      expect(ranked, hasLength(2), reason: 'both offered to choose from');
    });

    test('is not taken when the length is unknown, since nothing then rules a version in', () {
      final ranked = LyricsMatcher.rank(
        const SongQuery(title: 'Pagsamo', artist: 'Lyrics Hub'),
        pagsamo,
      );
      expect(_accepted(ranked), isEmpty);
    });
  });

  group('what is left out', () {
    test('listings with no lyrics, instrumentals and repeats', () {
      final ranked = LyricsMatcher.rank(
        const SongQuery(title: 'Song', artist: 'Artist', duration: Duration(seconds: 200)),
        [
          _listing(1, 'Song', 'Artist', 200),
          _listing(1, 'Song', 'Artist', 200),
          _listing(2, 'Song', 'Artist', 200, instrumental: true),
          const LrcCandidate(id: 3, trackName: 'Song', artistName: 'Artist', duration: Duration(seconds: 200)),
        ],
      );
      expect(ranked.map((s) => s.candidate.id), [1]);
    });

    test('a title that merely contains a short word is not a match', () {
      final ranked = LyricsMatcher.rank(
        const SongQuery(title: 'Home', artist: 'Artist', duration: Duration(seconds: 200)),
        [_listing(1, 'Welcome Home To Everyone Here', 'Artist', 200)],
      );
      expect(_accepted(ranked), isEmpty);
    });
  });

  group('ranking', () {
    test('timing synced listings first among equals, and the nearest length first', () {
      final ranked = LyricsMatcher.rank(
        const SongQuery(title: 'Song', artist: 'Artist', duration: Duration(seconds: 200)),
        [
          _listing(1, 'Song', 'Artist', 203),
          _listing(2, 'Song', 'Artist', 200, synced: false),
          _listing(3, 'Song', 'Artist', 200),
        ],
      );
      expect(ranked.map((s) => s.candidate.id), [3, 2, 1]);
    });
  });
}
