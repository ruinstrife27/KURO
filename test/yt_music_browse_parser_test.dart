// Artist-page parsing. The fixture was trimmed from a response captured with
// our own request.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kuro_music/models/track_info.dart';
import 'package:kuro_music/services/yt_music_browse_parser.dart';

Map<String, dynamic> _fixture() =>
    jsonDecode(File('test/fixtures/yt_browse_artist.json').readAsStringSync())
        as Map<String, dynamic>;

Map<String, dynamic> _page(List<Map<String, dynamic>> shelves) => {
  'contents': {
    'singleColumnBrowseResultsRenderer': {
      'tabs': [
        {
          'tabRenderer': {
            'content': {
              'sectionListRenderer': {'contents': shelves},
            },
          },
        },
      ],
    },
  },
};

Map<String, dynamic> _songItem({
  Object? videoId = 'abc123',
  Object? title = 'A Title',
  List<Map<String, dynamic>>? artistRuns,
  String? type = 'MUSIC_VIDEO_TYPE_ATV',
}) => {
  'musicResponsiveListItemRenderer': {
    'flexColumns': [
      {
        'musicResponsiveListItemFlexColumnRenderer': {
          'text': {
            'runs': [
              {
                'text': title,
                'navigationEndpoint': {
                  'watchEndpoint': {
                    'videoId': ?videoId,
                    'watchEndpointMusicSupportedConfigs': {
                      'watchEndpointMusicConfig': {'musicVideoType': ?type},
                    },
                  },
                },
              },
            ],
          },
        },
      },
      {
        'musicResponsiveListItemFlexColumnRenderer': {
          'text': {
            'runs':
                artistRuns ??
                [
                  {
                    'text': 'An Artist',
                    'navigationEndpoint': {
                      'browseEndpoint': {
                        'browseId': 'UCartist',
                        'browseEndpointContextSupportedConfigs': {
                          'browseEndpointContextMusicConfig': {
                            'pageType': 'MUSIC_PAGE_TYPE_ARTIST',
                          },
                        },
                      },
                    },
                  },
                ],
          },
        },
      },
    ],
  },
};

Map<String, dynamic> _songShelf(List<Map<String, dynamic>> items) => {
  'musicShelfRenderer': {'contents': items},
};

void main() {
  group('real artist page', () {
    final page = YtMusicBrowseParser.parseArtist(_fixture());

    test('reads the five top songs in order', () {
      expect(page.topSongs, hasLength(5));
      expect(page.topSongs.first.id, 'FMs5j-EWd58');
      expect(page.topSongs.first.title, 'Hannah Montana');
      expect(page.topSongs.first.artist, 'Rex Orange County');
      expect(page.topSongs.map((s) => s.id).toSet(), hasLength(5));
    });

    test('top songs have no length and say so', () {
      for (final song in page.topSongs) {
        expect(song.duration, Duration.zero);
        expect(page.info[song.id]!.durationKnown, isFalse);
      }
    });

    test('top songs are labelled as official audio by an official artist', () {
      for (final song in page.topSongs) {
        final info = page.info[song.id]!;
        expect(info.kind, TrackKind.officialAudio);
        expect(info.artistOfficial, isTrue);
        expect(info.artistId, 'UCRI-Ds5eY70A4oeHggAFBbg');
      }
    });

    test('asks for a larger cover than the list thumbnail', () {
      expect(page.topSongs.first.thumbnailUrl, contains('=w226-h226'));
      expect(page.topSongs.first.thumbnailUrl, startsWith('https://'));
    });

    test('reads the ten similar artists with their ids', () {
      expect(page.similarArtists, hasLength(10));
      expect(page.similarArtists.first.name, 'PUBLIC');
      expect(page.similarArtists.first.browseId, 'UCLfioty2y1VetcE5pDSHcAQ');
      for (final artist in page.similarArtists) {
        expect(artist.browseId, startsWith('UC'));
      }
    });
  });

  group('lenient parsing', () {
    test('an empty or unknown response gives nothing', () {
      for (final json in <Map<String, dynamic>>[
        {},
        {'contents': 'nope'},
        _page([]),
      ]) {
        final page = YtMusicBrowseParser.parseArtist(json);
        expect(page.topSongs, isEmpty);
        expect(page.similarArtists, isEmpty);
      }
    });

    test('skips songs missing an id, title or artist and keeps the rest', () {
      final page = YtMusicBrowseParser.parseArtist(
        _page([
          _songShelf([
            _songItem(videoId: null),
            _songItem(title: ''),
            _songItem(
              artistRuns: [
                {'text': ' • '},
              ],
            ),
            _songItem(videoId: 'good'),
          ]),
        ]),
      );
      expect(page.topSongs.map((s) => s.id), ['good']);
    });

    test('lists a song once even if the page repeats it', () {
      final page = YtMusicBrowseParser.parseArtist(
        _page([
          _songShelf([_songItem(videoId: 'a'), _songItem(videoId: 'a')]),
        ]),
      );
      expect(page.topSongs, hasLength(1));
    });

    test('an unlabelled song is unknown, not an error', () {
      final page = YtMusicBrowseParser.parseArtist(
        _page([
          _songShelf([_songItem(videoId: 'a', type: null)]),
        ]),
      );
      expect(page.info['a']!.kind, TrackKind.unknown);
    });

    test('ignores carousels that are not the similar-artists shelf', () {
      final json = _fixture();
      final shelves =
          (json['contents']
                  as Map)['singleColumnBrowseResultsRenderer']['tabs'][0]['tabRenderer']['content']['sectionListRenderer']['contents']
              as List;
      final carousel =
          (shelves.last as Map)['musicCarouselShelfRenderer'] as Map;
      carousel['header'] = {
        'musicCarouselShelfBasicHeaderRenderer': {
          'title': {
            'runs': [
              {'text': 'Albums'},
            ],
          },
        },
      };

      expect(YtMusicBrowseParser.parseArtist(json).similarArtists, isEmpty);
    });

    test('skips similar artists without a channel id', () {
      final json = _fixture();
      final shelves =
          (json['contents']
                  as Map)['singleColumnBrowseResultsRenderer']['tabs'][0]['tabRenderer']['content']['sectionListRenderer']['contents']
              as List;
      final items =
          ((shelves.last as Map)['musicCarouselShelfRenderer']
                  as Map)['contents']
              as List;
      ((items.first as Map)['musicTwoRowItemRenderer']
          as Map)['navigationEndpoint'] = {
        'browseEndpoint': {'browseId': 'MPREb_notAnArtist'},
      };

      expect(
        YtMusicBrowseParser.parseArtist(json).similarArtists,
        hasLength(9),
      );
    });
  });

  group('parseArtistSearch', () {
    final search =
        jsonDecode(
              File('test/fixtures/yt_search_artists.json').readAsStringSync(),
            )
            as Map<String, dynamic>;

    test(
      'lists the artists of a real search in order, with page id, portrait and audience',
      () {
        final hits = YtMusicBrowseParser.parseArtistSearch(search);
        expect(hits, hasLength(18));
        expect(hits.first.name, 'Janine Berdin');
        expect(hits.first.browseId, startsWith('UC'));
        expect(hits.first.audience, '5.28M monthly audience');
        expect(hits.first.photoUrl, startsWith('https://'));
        expect(hits.first.photoUrl, contains('=w240-h240'));
        expect(
          hits.every((h) => h.name.isNotEmpty && h.browseId.startsWith('UC')),
          isTrue,
        );
      },
    );

    test('a channel that counts subscribers keeps that wording', () {
      final hits = YtMusicBrowseParser.parseArtistSearch(search);
      expect(
        hits.any(
          (h) => h.audience != null && h.audience!.contains('subscribers'),
        ),
        isTrue,
      );
    });

    test('something that is not a search response gives nothing', () {
      expect(YtMusicBrowseParser.parseArtistSearch(const {}), isEmpty);
      expect(YtMusicBrowseParser.parseArtistSearch({'contents': 'x'}), isEmpty);
    });

    test('a result that is not an artist page is skipped', () {
      Map<String, dynamic> item(String type) => {
        'musicResponsiveListItemRenderer': {
          'navigationEndpoint': {
            'browseEndpoint': {
              'browseId': 'UCx',
              'browseEndpointContextSupportedConfigs': {
                'browseEndpointContextMusicConfig': {'pageType': type},
              },
            },
          },
          'flexColumns': [
            {
              'musicResponsiveListItemFlexColumnRenderer': {
                'text': {
                  'runs': [
                    {'text': 'Name'},
                  ],
                },
              },
            },
          ],
        },
      };
      expect(
        YtMusicBrowseParser.parseArtistSearch({
          'a': [item('MUSIC_PAGE_TYPE_ALBUM')],
        }),
        isEmpty,
      );
      final ok = YtMusicBrowseParser.parseArtistSearch({
        'a': [item('MUSIC_PAGE_TYPE_ARTIST')],
      });
      expect(ok.single.name, 'Name');
      expect(ok.single.audience, isNull);
      expect(ok.single.photoUrl, isNull);
    });
  });
}
