// Curation rules: what a radio queue may contain. Pure logic, no network.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kuro_music/models/radio_page.dart';
import 'package:kuro_music/models/song_model.dart';
import 'package:kuro_music/models/track_info.dart';
import 'package:kuro_music/services/curation_policy.dart';
import 'package:kuro_music/services/radio_curator.dart';
import 'package:kuro_music/services/yt_music_next_parser.dart';

SongModel _song(
  String id, {
  String? title,
  String artist = 'Some Artist',
  Duration duration = const Duration(minutes: 3),
}) =>
    SongModel(
      id: id,
      title: title ?? 'Song $id',
      artist: artist,
      thumbnailUrl: '',
      duration: duration,
    );

const _official = TrackInfo(kind: TrackKind.officialAudio, artistOfficial: true, artistId: 'UC1');

RadioPage _page(List<SongModel> songs, {TrackInfo? info = _official, Map<String, TrackInfo>? infos}) => RadioPage(
      songs: songs,
      info: infos ?? {if (info != null) for (final s in songs) s.id: info},
    );

List<String> _ids(List<CuratedSong> songs) => songs.map((c) => c.song.id).toList();

RadioCurator _curator({CurationPolicy policy = const CurationPolicy(), SongModel? seed}) =>
    RadioCurator(policy: policy, seed: seed ?? _song('seed', artist: 'Seed Artist'));

void main() {
  group('types', () {
    test('keeps official audio and official video, drops podcasts and user uploads', () {
      final curator = _curator();
      final page = _page([_song('a'), _song('b', artist: 'B'), _song('c', artist: 'C'), _song('d', artist: 'D')], infos: {
        'a': _official,
        'b': const TrackInfo(kind: TrackKind.officialVideo, artistOfficial: true),
        'c': const TrackInfo(kind: TrackKind.podcast, artistOfficial: true),
        'd': const TrackInfo(kind: TrackKind.userUpload, artistOfficial: true),
      });

      expect(_ids(curator.accept(page)), ['a', 'b']);
      expect(curator.dropped[DropReason.podcast], 1);
      expect(curator.dropped[DropReason.notAllowedType], 1);
    });

    test('a user channel is dropped even when the song type looks official', () {
      final curator = _curator();
      final page = _page([_song('a')], info: const TrackInfo(kind: TrackKind.officialAudio, artistOfficial: false));

      expect(curator.accept(page), isEmpty);
      expect(curator.dropped[DropReason.notOfficialArtist], 1);
    });

    test('songs with no label at all pass the type checks', () {
      final curator = _curator();
      expect(_ids(curator.accept(_page([_song('a')], info: null))), ['a']);
    });

    test('the real mixed page keeps the two official songs and drops the cover upload', () {
      final json = jsonDecode(File('test/fixtures/yt_next_mixed.json').readAsStringSync()) as Map<String, dynamic>;
      final panel = YtMusicNextParser.parse(json);
      final curator = _curator();

      final kept = curator.accept(RadioPage(songs: panel.songs, info: panel.info));

      expect(_ids(kept), ['MMvlxSupSVE', 'uo33QyBaZ4w']);
    });
  });

  group('length', () {
    test('drops songs under a minute and over ten minutes', () {
      final curator = _curator();
      final page = _page([
        _song('short', duration: const Duration(seconds: 59)),
        _song('long', artist: 'L', duration: const Duration(minutes: 10, seconds: 1)),
        _song('ok', artist: 'O', duration: const Duration(minutes: 10)),
        _song('edge', artist: 'E', duration: const Duration(seconds: 60)),
      ]);

      expect(_ids(curator.accept(page)), ['ok', 'edge']);
    });

    test('ignores length when the source did not report one', () {
      final curator = _curator();
      final page = _page(
        [_song('a', duration: Duration.zero)],
        info: const TrackInfo(kind: TrackKind.officialAudio, artistOfficial: true, durationKnown: false),
      );
      expect(_ids(curator.accept(page)), ['a']);
    });
  });

  group('repeats', () {
    test('drops the seed, repeated ids and re-uploads of the same song', () {
      final curator = _curator(seed: _song('seed', title: 'Happiness', artist: 'Rex'));
      final page = _page([
        _song('seed', title: 'Happiness', artist: 'Rex'),
        _song('x', title: 'Happiness (Remastered)', artist: 'Rex'),
        _song('a', title: 'Best Friend', artist: 'Rex'),
        _song('a', title: 'Best Friend', artist: 'Rex'),
        _song('b', title: 'Best Friend - Single Version', artist: 'Rex'),
        _song('c', title: 'Best Friend (feat. Someone)', artist: 'Rex'),
      ]);

      expect(_ids(curator.accept(page)), ['a']);
    });

    test('the same title by different artists is two songs', () {
      final curator = _curator();
      final page = _page([_song('a', title: 'Home', artist: 'One'), _song('b', title: 'Home', artist: 'Two')]);
      expect(_ids(curator.accept(page)), ['a', 'b']);
    });

    test('a duet credited in a different order is the same song', () {
      final curator = _curator();
      final page = _page([
        _song('a', title: 'Islands in the Stream', artist: 'Kenny Rogers, Dolly Parton'),
        _song('b', title: 'Islands in the Stream', artist: 'Dolly Parton, Kenny Rogers'),
        _song('c', title: 'Islands in the Stream', artist: 'Dolly Parton & Kenny Rogers'),
      ]);
      expect(_ids(curator.accept(page)), ['a']);
    });

    test('a guest named only in the title still makes it the same song', () {
      final curator = _curator();
      final page = _page([
        _song('a', title: 'If I Ever Fall in Love Again (Duet with Anne Murray) (feat. Anne Murray)', artist: 'Kenny Rogers'),
        _song('b', title: 'If I Ever Fall In Love Again (feat. Kenny Rogers)', artist: 'Anne Murray'),
      ]);
      expect(_ids(curator.accept(page)), ['a']);
    });

    test('words like "with" in a plain title are not read as a guest', () {
      final curator = _curator();
      final page = _page([
        _song('a', title: 'Stay With Me', artist: 'One'),
        _song('b', title: 'Stay With Me', artist: 'Two'),
      ]);
      expect(_ids(curator.accept(page)), ['a', 'b']);
    });

    test('the same title by a different artist who shares no credit stays', () {
      final curator = _curator();
      final page = _page([
        _song('a', title: 'Home', artist: 'One, Two'),
        _song('b', title: 'Home', artist: 'Three, Four'),
      ]);
      expect(_ids(curator.accept(page)), ['a', 'b']);
    });

    test('never repeats across pages', () {
      final curator = _curator();
      curator.accept(_page([_song('a', artist: 'A')]));
      expect(curator.accept(_page([_song('a', artist: 'A'), _song('b', artist: 'B')])).map((c) => c.song.id), ['b']);
    });

    test('titles in other scripts are told apart', () {
      final curator = _curator();
      final page = _page([_song('a', title: '사랑', artist: 'A'), _song('b', title: '이별', artist: 'A2')]);
      expect(_ids(curator.accept(page)), ['a', 'b']);
    });
  });

  group('recently played', () {
    test('songs the listener just played are left out', () {
      final curator = _curator(policy: const CurationPolicy(avoidIds: {'a'}));
      final page = _page([_song('a', artist: 'A'), _song('b', artist: 'B')]);

      expect(_ids(curator.accept(page)), ['b']);
      expect(curator.dropped[DropReason.recentlyPlayed], 1);
    });

    test('they stay out when the rules are loosened', () {
      final curator = _curator(policy: const CurationPolicy(avoidIds: {'a'}));
      curator.accept(_page([_song('a', artist: 'A')], info: const TrackInfo(kind: TrackKind.officialSource, artistOfficial: true)));

      expect(_ids(curator.relax()), isEmpty);
    });
  });

  group('alternate versions', () {
    test('drops sped up, slowed, reverb and nightcore versions anywhere in the title', () {
      final titles = ['Song (Sped Up)', 'Song slowed + reverb', 'Song - Nightcore', 'Song 8D Audio', 'Song bass boosted'];
      for (final title in titles) {
        final curator = _curator();
        expect(curator.accept(_page([_song('a', title: title)])), isEmpty, reason: title);
      }
    });

    test('drops live and cover versions only when marked as such', () {
      expect(_curator().accept(_page([_song('a', title: 'Song (Live at Wembley)')])), isEmpty);
      expect(_curator().accept(_page([_song('a', title: 'Song - Live')])), isEmpty);
      expect(_curator().accept(_page([_song('a', title: 'Song [Cover]')])), isEmpty);
      // A title that simply contains the word stays.
      expect(_ids(_curator().accept(_page([_song('a', title: 'Live Forever')]))), ['a']);
      expect(_ids(_curator().accept(_page([_song('a', title: 'Cover Me Up')]))), ['a']);
    });

    test('a version the seed itself is does not count against the queue', () {
      final curator = _curator(seed: _song('seed', title: 'Song (Sped Up)', artist: 'S'));
      final page = _page([
        _song('a', title: 'Other (Sped Up)', artist: 'A'),
        _song('b', title: 'Third (Slowed)', artist: 'B'),
      ]);
      expect(_ids(curator.accept(page)), ['a']);
    });

    test('can be switched off in the policy', () {
      final curator = _curator(policy: const CurationPolicy(dropAlternateVersions: false));
      expect(_ids(curator.accept(_page([_song('a', title: 'Song (Sped Up)')]))), ['a']);
    });
  });

  group('artist caps', () {
    test('allows three per artist and two beyond the seed from the seed artist', () {
      final curator = _curator();
      final page = _page([
        for (var i = 0; i < 5; i++) _song('o$i', artist: 'Other'),
        for (var i = 0; i < 5; i++) _song('s$i', artist: 'Seed Artist'),
      ]);

      final kept = _ids(curator.accept(page));

      expect(kept.where((id) => id.startsWith('o')), hasLength(3));
      expect(kept.where((id) => id.startsWith('s')), hasLength(2));
    });

    test('counts only the first credited artist', () {
      final curator = _curator(policy: const CurationPolicy(maxPerArtist: 1));
      final page = _page([
        _song('a', title: 'One', artist: 'Lead, Guest'),
        _song('b', title: 'Two', artist: 'Lead'),
        _song('c', title: 'Three', artist: 'Guest, Lead'),
      ]);
      expect(_ids(curator.accept(page)), ['a', 'c']);
    });
  });

  group('relaxing', () {
    test('official-source music joins at the second step, not the first', () {
      final curator = _curator();
      final source = _page([_song('a')], info: const TrackInfo(kind: TrackKind.officialSource, artistOfficial: true));

      expect(curator.accept(source), isEmpty);
      expect(curator.canRelax, isTrue);
      expect(_ids(curator.relax()), ['a']);
      expect(curator.level, CurationLevel.standard);
    });

    test('with official-only on, user uploads never come in', () {
      final curator = _curator();
      curator.accept(_page([_song('a')], info: const TrackInfo(kind: TrackKind.userUpload, artistOfficial: true)));

      final kept = <String>[];
      while (curator.canRelax) {
        kept.addAll(_ids(curator.relax()));
      }

      expect(kept, isEmpty);
    });

    test('with official-only off, an upload with an artist page comes in at the lenient step', () {
      final curator = _curator(policy: const CurationPolicy(officialOnly: false));
      curator.accept(_page([
        _song('a'),
        _song('b', artist: 'B'),
      ], infos: {
        'a': const TrackInfo(kind: TrackKind.userUpload, artistOfficial: true),
        'b': const TrackInfo(kind: TrackKind.userUpload, artistOfficial: false),
      }));

      final kept = <String>[];
      while (curator.canRelax) {
        kept.addAll(_ids(curator.relax()));
      }

      expect(kept, ['a'], reason: 'a user channel stays out at every step');
    });

    test('capped songs come back at the last step', () {
      final curator = _curator(policy: const CurationPolicy(maxPerArtist: 1));
      final first = curator.accept(_page([for (var i = 0; i < 4; i++) _song('s$i', artist: 'Same')]));
      expect(first, hasLength(1));

      final back = <String>[];
      while (curator.canRelax) {
        back.addAll(_ids(curator.relax()));
      }

      expect(back, hasLength(2), reason: 'cap rises by two at the final step');
    });

    test('a deferred song is not accepted twice if it shows up again', () {
      final curator = _curator();
      final officialSource = _page([_song('a')], info: const TrackInfo(kind: TrackKind.officialSource, artistOfficial: true));
      curator.accept(officialSource);
      curator.accept(officialSource);
      expect(_ids(curator.relax()), ['a']);
      expect(curator.dropped[DropReason.repeat], 1);
    });

    test('nothing to relax when nothing was deferred', () {
      final curator = _curator();
      curator.accept(_page([_song('a')]));
      expect(curator.canRelax, isFalse);
      expect(curator.relax(), isEmpty);
    });
  });

  test('podcasts are never admitted, at any step', () {
    final curator = _curator(policy: const CurationPolicy(officialOnly: false));
    curator.accept(_page([_song('a')], info: const TrackInfo(kind: TrackKind.podcast, artistOfficial: true)));
    expect(curator.canRelax, isFalse);
    expect(curator.accepted, 0);
  });

  test('summary lists counts only', () {
    final curator = _curator();
    curator.accept(_page([_song('a'), _song('a')]));
    expect(curator.summary(), 'kept 1 at strict, dropped repeat=1');
  });
}
