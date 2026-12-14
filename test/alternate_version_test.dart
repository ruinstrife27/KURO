// Finding another upload of a song that YouTube will not stream (for example an
// age-restricted audio entry whose video is open to everyone).
import 'package:flutter_test/flutter_test.dart';
import 'package:kuro_music/models/song_model.dart';
import 'package:kuro_music/services/alternate_version.dart';
import 'package:kuro_music/services/music_service.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:kuro_music/services/storage_service.dart';
import 'package:youtube_explode_dart/youtube_explode_dart.dart'
    show VideoUnplayableException;

SongModel song(
  String id,
  String title,
  String artist, {
  int seconds = 180,
}) => SongModel(
  id: id,
  title: title,
  artist: artist,
  thumbnailUrl: '',
  duration: Duration(seconds: seconds),
);

void main() {
  final original = song('orig', 'Night Podium', 'Aki & Lon');

  group('AlternateVersion.isSameRecording', () {
    test('accepts the official video of the same song', () {
      expect(
        AlternateVersion.isSameRecording(
          original,
          song('v', 'Aki & Lon - Night Podium (Official Visualizer)', 'Aki'),
        ),
        isTrue,
      );
    });

    test('accepts a topic upload with the same title', () {
      expect(
        AlternateVersion.isSameRecording(
          original,
          song('t', 'Night Podium', 'Lon - Topic', seconds: 181),
        ),
        isTrue,
      );
    });

    test('is not the same video', () {
      expect(
        AlternateVersion.isSameRecording(
          original,
          song('orig', 'Night Podium', 'Aki & Lon'),
        ),
        isFalse,
      );
    });

    test('rejects a slowed, live or remixed version of a plain original', () {
      for (final title in [
        'Night Podium (Slowed)',
        'Night Podium - live at the hall',
        'Night Podium remix',
        'Night Podium (sped up)',
      ]) {
        expect(
          AlternateVersion.isSameRecording(original, song('x', title, 'Aki')),
          isFalse,
          reason: title,
        );
      }
    });

    test('keeps a slowed original slowed', () {
      final slowed = song('s', 'Night Podium (Slowed)', 'Aki & Lon');
      expect(
        AlternateVersion.isSameRecording(
          slowed,
          song('s2', 'Night Podium - Slowed + Reverb', 'Aki'),
        ),
        isFalse, // reverb is a variant the original does not name
      );
      expect(
        AlternateVersion.isSameRecording(
          slowed,
          song('s3', 'Aki - Night Podium (slowed)', 'Aki'),
        ),
        isTrue,
      );
    });

    test('rejects another song by the same artist', () {
      expect(
        AlternateVersion.isSameRecording(
          original,
          song('o', 'Morning Podium', 'Aki & Lon'),
        ),
        isFalse,
      );
    });

    test('rejects the same title by someone else', () {
      expect(
        AlternateVersion.isSameRecording(
          original,
          song('c', 'Night Podium', 'Somebody Else'),
        ),
        isFalse,
      );
    });

    test('rejects a very different length', () {
      expect(
        AlternateVersion.isSameRecording(
          original,
          song('l', 'Night Podium', 'Aki', seconds: 240),
        ),
        isFalse,
      );
    });
  });

  group('AlternateVersion.rank', () {
    test('puts official uploads first and leaves skipped ids out', () {
      final ranked = AlternateVersion.rank(original, [
        song('plain', 'Night Podium', 'Aki'),
        song('vis', 'Night Podium (Official Visualizer)', 'Aki'),
        song('bad', 'Night Podium (Official Video)', 'Aki'),
        song('other', 'Different Tune', 'Aki'),
      ], skip: {'bad'});
      expect([for (final s in ranked) s.id], ['vis', 'plain']);
    });

    test('lists a video once', () {
      final ranked = AlternateVersion.rank(original, [
        song('a', 'Night Podium', 'Aki'),
        song('a', 'Night Podium', 'Aki'),
      ]);
      expect(ranked, hasLength(1));
    });
  });

  group('AlternateFinder', () {
    test('returns the first upload that can be played', () async {
      final asked = <String>[];
      final finder = AlternateFinder(
        search: (q) async => [
          song('locked', 'Night Podium (Official Visualizer)', 'Aki'),
          song('open', 'Night Podium (Official Audio)', 'Aki'),
        ],
        resolve: (id) async {
          asked.add(id);
          return id == 'open' ? ['https://stream/open'] : <String>[];
        },
      );
      final found = await finder.find(original);
      expect(found?.song.id, 'open');
      expect(found?.urls, ['https://stream/open']);
      expect(asked, containsAll(['locked', 'open']));
    });

    test('gives up after a few tries', () async {
      var asked = 0;
      final finder = AlternateFinder(
        search: (q) async => [
          for (var i = 0; i < 8; i++)
            song('c$i', 'Night Podium (Audio $i)', 'Aki'),
        ],
        resolve: (id) async {
          asked++;
          return <String>[];
        },
      );
      expect(await finder.find(original), isNull);
      expect(asked, AlternateFinder.maxTries);
    });

    test('survives a search that fails', () async {
      final finder = AlternateFinder(
        search: (q) async => throw Exception('offline'),
        resolve: (id) async => ['x'],
      );
      expect(await finder.find(original), isNull);
    });
  });

  group('MusicService with an age-restricted song', () {
    late MusicService service;

    setUp(() {
      SharedPreferences.setMockInitialValues({});
      StorageService().resetForTesting();
      service = MusicService.testable();
    });

    VideoUnplayableException ageCheck() => VideoUnplayableException(
      "Video 'orig' is unplayable.\nReason: Sign in to confirm your age",
    );

    test('plays the other upload and remembers why', () async {
      service.directResolveForTesting = (id) async {
        if (id == 'orig') throw ageCheck();
        return ['https://stream/$id'];
      };
      service.alternateSearchForTesting = (q) async => [
        song('vis', 'Aki & Lon - Night Podium (Official Visualizer)', 'Aki'),
      ];

      final urls = await service.resolveAudioStreamCandidates(
        'orig',
        title: original.title,
        artist: original.artist,
        duration: original.duration,
      );

      expect(urls, ['https://stream/vis']);
      expect(service.alternateOf('orig')?.id, 'vis');
      expect(service.failureFor('orig')?.kind, StreamFailureKind.ageRestricted);
    });

    test('says so when there is no other upload, without slow retries', () async {
      var direct = 0;
      service.directResolveForTesting = (id) async {
        direct++;
        throw ageCheck();
      };
      service.alternateSearchForTesting = (q) async => [];

      final urls = await service.resolveAudioStreamCandidates(
        'orig',
        title: original.title,
        artist: original.artist,
        duration: original.duration,
      );

      expect(urls, isEmpty);
      expect(service.alternateOf('orig'), isNull);
      expect(service.failureFor('orig')?.kind, StreamFailureKind.ageRestricted);
      expect(direct, 1);
    });

    test('a removed video is told apart from an age check', () {
      expect(
        StreamFailure.fromMessage('Reason: Video unavailable').kind,
        StreamFailureKind.unavailable,
      );
      expect(
        StreamFailure.fromMessage('Reason: This video may be inappropriate for some users.').kind,
        StreamFailureKind.ageRestricted,
      );
      expect(
        StreamFailure.fromMessage('Reason: Sign in to confirm your age').kind,
        StreamFailureKind.ageRestricted,
      );
    });
  });
}
