// Parser tests for the YouTube Music "next" response. Fixtures in
// test/fixtures were trimmed from responses captured with our own requests.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kuro_music/models/track_info.dart';
import 'package:kuro_music/services/yt_music_next_parser.dart';

Map<String, dynamic> _fixture(String name) =>
    jsonDecode(File('test/fixtures/$name').readAsStringSync()) as Map<String, dynamic>;

/// A first-page response holding exactly the given panel contents.
Map<String, dynamic> _firstPage(List<Map<String, dynamic>> contents, {Object? continuations}) => {
      'contents': {
        'singleColumnMusicWatchNextResultsRenderer': {
          'tabbedRenderer': {
            'watchNextTabbedResultsRenderer': {
              'tabs': [
                {
                  'tabRenderer': {
                    'content': {
                      'musicQueueRenderer': {
                        'content': {
                          'playlistPanelRenderer': {
                            'contents': contents,
                            'continuations': ?continuations,
                          },
                        },
                      },
                    },
                  },
                },
              ],
            },
          },
        },
      },
    };

Map<String, dynamic> _item({
  Object? videoId = 'abc123',
  Object? title = 'A Title',
  Object? length = '3:21',
  List<Map<String, dynamic>>? byline,
}) =>
    {
      'playlistPanelVideoRenderer': {
        'videoId': ?videoId,
        if (title != null)
          'title': {
            'runs': [
              {'text': title},
            ],
          },
        if (length != null)
          'lengthText': {
            'runs': [
              {'text': length},
            ],
          },
        'longBylineText': {
          'runs': byline ??
              [
                {'text': 'Some Artist'},
                {'text': ' • '},
                {'text': '1M views'},
              ],
        },
      },
    };

/// A panel item with an explicit song type and first-artist page type.
Map<String, dynamic> _typed({
  String id = 'abc123',
  String? type,
  String? pageType,
  String? browseId = 'UCartist',
  bool linkedArtist = true,
}) =>
    {
      'playlistPanelVideoRenderer': {
        'videoId': id,
        'title': {
          'runs': [
            {'text': 'A Title'},
          ],
        },
        'lengthText': {
          'runs': [
            {'text': '3:21'},
          ],
        },
        if (type != null)
          'navigationEndpoint': {
            'watchEndpoint': {
              'videoId': id,
              'watchEndpointMusicSupportedConfigs': {
                'watchEndpointMusicConfig': {'musicVideoType': type},
              },
            },
          },
        'longBylineText': {
          'runs': [
            {
              'text': 'Some Artist',
              if (linkedArtist)
                'navigationEndpoint': {
                  'browseEndpoint': {
                    'browseId': ?browseId,
                    'browseEndpointContextSupportedConfigs': {
                      'browseEndpointContextMusicConfig': {'pageType': ?pageType},
                    },
                  },
                },
            },
            {'text': ' • '},
            {'text': '1M views'},
          ],
        },
      },
    };

void main() {
  group('seed page', () {
    final panel = YtMusicNextParser.parse(_fixture('yt_next_seed.json'));

    test('reads the seed song', () {
      expect(panel.songs, hasLength(1));
      final song = panel.songs.single;
      expect(song.id, 'L215z9C4Zd8');
      expect(song.title, 'Dilaw');
      expect(song.artist, 'Maki');
      expect(song.duration, const Duration(minutes: 4, seconds: 34));
      expect(song.thumbnailUrl, startsWith('https://'));
    });

    test('exposes the radio link that follows the seed', () {
      final endpoint = panel.radioEndpoint;
      expect(endpoint, isNotNull);
      expect(endpoint!['playlistId'], isA<String>());
      expect(endpoint['playlistId'], isNotEmpty);
      expect(endpoint['params'], isA<String>());
    });

    test('has no continuation yet', () {
      expect(panel.continuation, isNull);
    });
  });

  group('radio page', () {
    final panel = YtMusicNextParser.parse(_fixture('yt_next_radio.json'));

    test('lists the seed first, then similar songs', () {
      expect(panel.songs, hasLength(6));
      expect(panel.songs.first.id, 'L215z9C4Zd8');
      expect(panel.songs.map((s) => s.id).toSet(), hasLength(6));
    });

    test('joins several artists with commas and drops view counts', () {
      final multi = panel.songs.firstWhere((s) => s.id == '9tLglpFAyIg');
      expect(multi.artist, 'Janine Berdin, Adie');
      for (final song in panel.songs) {
        expect(song.artist, isNot(contains('views')));
        expect(song.artist, isNot(contains('•')));
      }
    });

    test('keeps the token for the next page and has no further radio link', () {
      expect(panel.continuation, isNotNull);
      expect(panel.continuation, isNotEmpty);
      expect(panel.radioEndpoint, isNull);
    });
  });

  group('continuation page', () {
    test('is read from continuationContents', () {
      final panel = YtMusicNextParser.parse(_fixture('yt_next_continuation.json'));
      expect(panel.songs, hasLength(4));
      expect(panel.continuation, isNotNull);
    });
  });

  group('track info', () {
    test('real mixed page: official audio, official video and a user upload', () {
      final panel = YtMusicNextParser.parse(_fixture('yt_next_mixed.json'));
      expect(panel.songs, hasLength(3));

      final audio = panel.info['MMvlxSupSVE']!;
      expect(audio.kind, TrackKind.officialAudio);
      expect(audio.artistOfficial, isTrue);
      expect(audio.artistId, startsWith('UC'));

      final video = panel.info['uo33QyBaZ4w']!;
      expect(video.kind, TrackKind.officialVideo);
      expect(video.artistOfficial, isTrue);

      final upload = panel.info['fHCraDGaotM']!;
      expect(upload.kind, TrackKind.userUpload);
      expect(upload.artistOfficial, isFalse, reason: 'a user channel is not an artist page');
      expect(upload.artistId, isNotNull);
    });

    test('every song of a real radio page has info and an artist id', () {
      final panel = YtMusicNextParser.parse(_fixture('yt_next_radio.json'));
      expect(panel.info.keys.toSet(), panel.songs.map((s) => s.id).toSet());
      for (final info in panel.info.values) {
        expect(info.kind, isNot(TrackKind.unknown));
        expect(info.artistId, isNotNull);
      }
    });

    test('maps each known type', () {
      const expected = {
        'MUSIC_VIDEO_TYPE_ATV': TrackKind.officialAudio,
        'MUSIC_VIDEO_TYPE_OMV': TrackKind.officialVideo,
        'MUSIC_VIDEO_TYPE_OFFICIAL_SOURCE_MUSIC': TrackKind.officialSource,
        'MUSIC_VIDEO_TYPE_UGC': TrackKind.userUpload,
        'MUSIC_VIDEO_TYPE_PODCAST_EPISODE': TrackKind.podcast,
        'MUSIC_VIDEO_TYPE_SOMETHING_NEW': TrackKind.other,
      };
      expected.forEach((type, kind) {
        final panel = YtMusicNextParser.parse(_firstPage([_typed(type: type, pageType: 'MUSIC_PAGE_TYPE_ARTIST')]));
        expect(panel.info['abc123']!.kind, kind, reason: type);
      });
    });

    test('a missing type is unknown, not an error', () {
      final panel = YtMusicNextParser.parse(_firstPage([_typed(pageType: 'MUSIC_PAGE_TYPE_ARTIST')]));
      expect(panel.info['abc123']!.kind, TrackKind.unknown);
    });

    test('only an artist page counts as an official artist', () {
      bool official(String? pageType, {bool linked = true}) {
        final panel = YtMusicNextParser.parse(_firstPage([
          _typed(type: 'MUSIC_VIDEO_TYPE_ATV', pageType: pageType, linkedArtist: linked),
        ]));
        return panel.info['abc123']!.artistOfficial;
      }

      expect(official('MUSIC_PAGE_TYPE_ARTIST'), isTrue);
      expect(official('MUSIC_PAGE_TYPE_USER_CHANNEL'), isFalse);
      expect(official(null), isFalse);
      expect(official(null, linked: false), isFalse, reason: 'plain text, no link');
    });

    test('an artist without a link has no artist id', () {
      final panel = YtMusicNextParser.parse(_firstPage([_typed(linkedArtist: false)]));
      expect(panel.info['abc123']!.artistId, isNull);
    });
  });

  group('lenient parsing', () {
    test('an empty or unknown response gives no songs', () {
      expect(YtMusicNextParser.parse({}).songs, isEmpty);
      expect(YtMusicNextParser.parse({'contents': 'nope'}).songs, isEmpty);
      expect(YtMusicNextParser.parse(_firstPage([])).songs, isEmpty);
    });

    test('skips items missing an id, title, duration or artist and keeps the rest', () {
      final panel = YtMusicNextParser.parse(_firstPage([
        _item(videoId: null),
        _item(title: null),
        _item(length: null),
        _item(length: 'LIVE'),
        _item(length: '0:00'),
        _item(byline: [
          {'text': ' • '},
          {'text': '1M views'},
        ]),
        _item(videoId: 'good'),
      ]));
      expect(panel.songs.map((s) => s.id), ['good']);
    });

    test('ignores entries that are not songs', () {
      final panel = YtMusicNextParser.parse(_firstPage([
        {'somethingElse': <String, dynamic>{}},
        _item(videoId: 'good'),
      ]));
      expect(panel.songs.map((s) => s.id), ['good']);
    });

    test('falls back to a standard thumbnail when none is given', () {
      final panel = YtMusicNextParser.parse(_firstPage([_item(videoId: 'xyz')]));
      expect(panel.songs.single.thumbnailUrl, 'https://i.ytimg.com/vi/xyz/hqdefault.jpg');
    });

    test('reads the older continuation token shape too', () {
      final panel = YtMusicNextParser.parse(_firstPage(
        [_item()],
        continuations: [
          {
            'nextContinuationData': {'continuation': 'tok-1'},
          },
        ],
      ));
      expect(panel.continuation, 'tok-1');
    });
  });

  group('parseDuration', () {
    test('handles minutes and hours', () {
      expect(YtMusicNextParser.parseDuration('4:34'), const Duration(minutes: 4, seconds: 34));
      expect(YtMusicNextParser.parseDuration('1:02:03'), const Duration(hours: 1, minutes: 2, seconds: 3));
    });

    test('rejects anything else', () {
      for (final bad in <Object?>[null, '', 'abc', '12', '1:2:3:4', '1:x', '-1:30', 42]) {
        expect(YtMusicNextParser.parseDuration(bad), isNull, reason: '$bad');
      }
    });
  });
}
