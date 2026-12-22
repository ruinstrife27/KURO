import 'package:flutter_test/flutter_test.dart';
import 'package:kuro_music/models/song_model.dart';
import 'package:kuro_music/models/spotify_playlist_data.dart';
import 'package:kuro_music/services/spotify_track_matcher.dart';

SongModel _song({
  required String id,
  required String title,
  required String artist,
  required int seconds,
  String album = 'Single',
}) => SongModel(
  id: id,
  title: title,
  artist: artist,
  album: album,
  thumbnailUrl: 'https://i.ytimg.com/vi/$id/hqdefault.jpg',
  duration: Duration(seconds: seconds),
);

void main() {
  group('SpotifyTrackMatcher.queriesFor', () {
    test('strips soundtrack packaging and remaster tags while keeping take markers', () {
      const soundtrack = SpotifyTrackEntry(
        title: 'Paniyon Sa (From "Satyamev Jayate")',
        artist: 'Atif Aslam, Tulsi Kumar',
      );
      expect(
        SpotifyTrackMatcher.queriesFor(soundtrack),
        ['Paniyon Sa Atif Aslam', 'Paniyon Sa'],
      );

      const remastered = SpotifyTrackEntry(
        title: 'Bohemian Rhapsody - Remastered 2011',
        artist: 'Queen',
      );
      expect(
        SpotifyTrackMatcher.queriesFor(remastered).first,
        'Bohemian Rhapsody Queen',
      );

      const acoustic = SpotifyTrackEntry(
        title: 'Creep - Acoustic',
        artist: 'Radiohead',
      );
      expect(
        SpotifyTrackMatcher.queriesFor(acoustic).first.toLowerCase(),
        'creep acoustic radiohead',
      );
    });
  });

  group('SpotifyTrackMatcher.pickBest', () {
    test('vetoes live, remix, and slowed variants when target is studio original', () {
      const target = SpotifyTrackEntry(
        title: 'Cruel Summer',
        artist: 'Taylor Swift',
        duration: Duration(seconds: 178),
      );

      final candidates = [
        _song(
          id: 'live1111111',
          title: 'Cruel Summer (Live from The Eras Tour)',
          artist: 'Taylor Swift',
          seconds: 180,
        ),
        _song(
          id: 'slow2222222',
          title: 'Cruel Summer (Slowed + Reverb)',
          artist: 'Taylor Swift',
          seconds: 179,
        ),
        _song(
          id: 'orig3333333',
          title: 'Cruel Summer (Official Audio)',
          artist: 'Taylor Swift - Topic',
          seconds: 178,
        ),
      ];

      final picked = SpotifyTrackMatcher.pickBest(target, candidates);
      expect(picked?.id, 'orig3333333');
    });

    test('requires take marker when target asks for Acoustic or Remix', () {
      const target = SpotifyTrackEntry(
        title: 'Everlong (Acoustic Version)',
        artist: 'Foo Fighters',
        duration: Duration(seconds: 250),
      );

      final onlyStudio = [
        _song(
          id: 'stud1111111',
          title: 'Everlong',
          artist: 'Foo Fighters',
          seconds: 250,
        ),
      ];
      expect(SpotifyTrackMatcher.pickBest(target, onlyStudio), isNull);

      final withAcoustic = [
        ...onlyStudio,
        _song(
          id: 'acou2222222',
          title: 'Everlong (Acoustic)',
          artist: 'Foo Fighters',
          seconds: 250,
        ),
      ];
      expect(SpotifyTrackMatcher.pickBest(target, withAcoustic)?.id, 'acou2222222');
    });

    test('uses duration to reject 1-hour loops and handles diacritics/contractions', () {
      const target = SpotifyTrackEntry(
        title: 'Don’t Start Now',
        artist: 'Dua Lipa',
        duration: Duration(seconds: 183),
      );

      final candidates = [
        _song(
          id: 'loop1111111',
          title: 'Dont Start Now',
          artist: 'Dua Lipa',
          seconds: 3600,
        ),
        _song(
          id: 'real2222222',
          title: 'Dont Start Now',
          artist: 'Dua Lipa',
          seconds: 183,
        ),
      ];
      expect(SpotifyTrackMatcher.pickBest(target, candidates)?.id, 'real2222222');

      const accented = SpotifyTrackEntry(
        title: 'Déjà Vu',
        artist: 'Beyoncé, Jay-Z',
        duration: Duration(seconds: 240),
      );
      final plainCandidates = [
        _song(
          id: 'beyo1111111',
          title: 'Deja Vu',
          artist: 'Beyonce',
          seconds: 240,
        ),
      ];
      expect(SpotifyTrackMatcher.pickBest(accented, plainCandidates)?.id, 'beyo1111111');
    });

    test('returns null rather than picking an unrelated song when nothing matches', () {
      const obscure = SpotifyTrackEntry(
        title: 'Nonexistent Garage Demo 1998',
        artist: 'Unknown Local Band',
        duration: Duration(seconds: 212),
      );
      final unrelated = [
        _song(
          id: 'pop01111111',
          title: 'Blinding Lights',
          artist: 'The Weeknd',
          seconds: 200,
        ),
      ];
      expect(SpotifyTrackMatcher.pickBest(obscure, unrelated), isNull);
    });
  });

  group('SpotifyTrackMatcher.matchTracks', () {
    test('preserves playlist order across concurrent searches and reports unmatched', () async {
      final tracks = [
        const SpotifyTrackEntry(
          title: 'First Song',
          artist: 'Alpha',
          duration: Duration(seconds: 200),
        ),
        const SpotifyTrackEntry(
          title: 'Missing Song',
          artist: 'Nowhere',
          duration: Duration(seconds: 190),
        ),
        const SpotifyTrackEntry(
          title: 'Third Song',
          artist: 'Gamma',
          duration: Duration(seconds: 210),
        ),
      ];

      final matcher = SpotifyTrackMatcher(
        concurrency: 3,
        searchSongs: (query) async {
          if (query.startsWith('First Song')) {
            await Future<void>.delayed(const Duration(milliseconds: 30));
            return [
              _song(
                id: 'vid_first_1',
                title: 'First Song',
                artist: 'Alpha',
                seconds: 200,
              ),
            ];
          }
          if (query.startsWith('Third Song')) {
            return [
              _song(
                id: 'vid_third_3',
                title: 'Third Song',
                artist: 'Gamma',
                seconds: 210,
              ),
            ];
          }
          return const [];
        },
      );

      final updates = <SpotifyMatchProgress>[];
      final result = await matcher.matchTracks(
        tracks,
        onProgress: updates.add,
      );

      expect(result.cancelled, isFalse);
      expect(result.songs.map((s) => s.id).toList(), ['vid_first_1', 'vid_third_3']);
      expect(result.unmatched.map((t) => t.title).toList(), ['Missing Song']);
      expect(updates.last.processed, 3);
      expect(updates.last.matched, 2);
    });
  });
}
