// Artist-profile and album parsing. The fixtures were trimmed from responses
// captured with our own requests (see test/fixtures).
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kuro_music/models/artist_profile.dart';
import 'package:kuro_music/models/track_info.dart';
import 'package:kuro_music/services/yt_image.dart';
import 'package:kuro_music/services/yt_music_browse_parser.dart';

Map<String, dynamic> _fixture(String name) =>
    jsonDecode(File('test/fixtures/$name').readAsStringSync()) as Map<String, dynamic>;

ArtistProfile _artist(String name, String id) =>
    YtMusicBrowseParser.parseArtistProfile(_fixture(name), browseId: id)!;

void main() {
  group('parseArtistProfile (full page)', () {
    final profile = _artist('yt_browse_artist_full.json', 'UCRI-Ds5eY70A4oeHggAFBbg');

    test('reads the header', () {
      expect(profile.name, 'Rex Orange County');
      expect(profile.browseId, 'UCRI-Ds5eY70A4oeHggAFBbg');
      expect(profile.monthlyAudience, '59.3M monthly audience');
      expect(profile.description, startsWith("Alexander James O'Connor"));
      expect(profile.totalViews, '940,340,779 views');
      expect(profile.bannerUrl, contains('googleusercontent.com'));
      expect(profile.bannerUrl, contains('=w2880-h1200'), reason: 'the widest banner is chosen');
    });

    test('reads the shuffle and radio seeds from the header buttons', () {
      expect(profile.shuffle?.videoId, '7-j67kB_MzM');
      expect(profile.shuffle?.playlistId, startsWith('RDAO'));
      expect(profile.radio?.videoId, 'r9oaudbo8A0');
      expect(profile.radio?.playlistId, startsWith('RDEM'));
    });

    test('reads the popular songs with play counts and albums', () {
      expect(profile.topSongs, isNotEmpty);
      final first = profile.topSongs.first;
      expect(first.id, 'FMs5j-EWd58');
      expect(first.title, 'Hannah Montana');
      expect(first.artist, 'Rex Orange County');
      expect(first.album, 'Hannah Montana');
      expect(profile.plays[first.id], '4.6M plays');
      expect(profile.topSongInfo[first.id]?.artistId, 'UCRI-Ds5eY70A4oeHggAFBbg');
      expect(profile.topSongInfo[first.id]?.durationKnown, isFalse);
      expect(profile.allSongsBrowseId, startsWith('VL'));
    });

    test('reads albums, singles and EPs as separate lists', () {
      expect(profile.albums, isNotEmpty);
      final album = profile.albums.first;
      expect(album.title, 'Dream Fatigue');
      expect(album.browseId, 'MPREb_2cAbYSqcD5J');
      expect(album.kind, ReleaseKind.album);
      expect(album.year, 2026);
      expect(album.label, 'Album · 2026');
      expect(album.thumbnailUrl, startsWith('https://'));

      expect(profile.singles, isNotEmpty);
      expect(profile.singles.first.kind, ReleaseKind.single);
      expect(profile.singles.first.label, 'Single · 2026');
      expect(profile.albums.any((a) => a.kind != ReleaseKind.album), isFalse);
    });

    test('reads similar artists with portrait and audience', () {
      expect(profile.similar.map((a) => a.name), contains('The Walters'));
      final walters = profile.similar.firstWhere((a) => a.name == 'The Walters');
      expect(walters.browseId, 'UCWXnGZRSAZJQ7JV7id5fufg');
      expect(walters.audience, '68.1M monthly audience');
      expect(walters.thumbnailUrl, startsWith('https://'));
    });

    test('offers a square portrait cropped from the banner', () {
      expect(profile.portraitUrl(300), contains('=w300-h300'));
    });
  });

  group('parseArtistProfile (other pages)', () {
    test('a smaller artist parses the same way with its own data', () {
      final small = _artist('yt_browse_artist_small.json', 'UC3CyxyxdZLGrcpHUuaZolVw');
      expect(small.name, 'grentperez');
      expect(small.albums.first.title, 'Backflips in a Restaurant');
      expect(small.singles.any((s) => s.kind == ReleaseKind.ep), isTrue);
      expect(small.similar.map((a) => a.name), contains('Matthew Ifield'));
    });

    test('returns null when the response has no artist header', () {
      expect(YtMusicBrowseParser.parseArtistProfile({'contents': {}}, browseId: 'UCx'), isNull);
      expect(YtMusicBrowseParser.parseArtistProfile(const {}, browseId: 'UCx'), isNull);
    });

    test('missing shelves give empty lists, not errors', () {
      final json = {
        'header': {
          'musicImmersiveHeaderRenderer': {
            'title': {
              'runs': [
                {'text': 'Lonely Artist'},
              ],
            },
          },
        },
      };
      final profile = YtMusicBrowseParser.parseArtistProfile(json, browseId: 'UC1')!;
      expect(profile.name, 'Lonely Artist');
      expect(profile.topSongs, isEmpty);
      expect(profile.albums, isEmpty);
      expect(profile.singles, isEmpty);
      expect(profile.similar, isEmpty);
      expect(profile.shuffle, isNull);
      expect(profile.bannerUrl, isNull);
      expect(profile.portraitUrl(), isNull);
      expect(profile.hasReleases, isFalse);
    });

    test('the older artist parser still gives the same songs', () {
      final json = _fixture('yt_browse_artist_full.json');
      final old = YtMusicBrowseParser.parseArtist(json);
      final profile = YtMusicBrowseParser.parseArtistProfile(json, browseId: 'UC')!;
      expect(profile.topSongs.map((s) => s.id), old.topSongs.map((s) => s.id));
      expect(profile.similar.map((a) => a.browseId), old.similarArtists.map((a) => a.browseId));
    });
  });

  group('parseAlbum', () {
    final album = YtMusicBrowseParser.parseAlbum(_fixture('yt_browse_album.json'), browseId: 'MPREb_2cAbYSqcD5J')!;

    test('reads the header', () {
      expect(album.title, 'Dream Fatigue');
      expect(album.typeLabel, 'Album');
      expect(album.year, 2026);
      expect(album.artistName, 'Rex Orange County');
      expect(album.artistId, 'UCRI-Ds5eY70A4oeHggAFBbg');
      expect(album.trackCountText, '12 songs');
      expect(album.durationText, '39 minutes');
      expect(album.thumbnailUrl, startsWith('https://'));
    });

    test('reads tracks with durations, album name and the album artist', () {
      expect(album.tracks, isNotEmpty);
      final first = album.tracks.first;
      expect(first.id, 'vus06JlXZY4');
      expect(first.title, 'Penelope');
      expect(first.duration, const Duration(minutes: 2, seconds: 54));
      expect(first.album, 'Dream Fatigue');
      expect(first.artist, 'Rex Orange County', reason: 'the empty artist column means the album artist');
      expect(first.thumbnailUrl, contains('=w544-h544'));
      expect(album.plays[first.id], '14K plays');
      expect(album.totalDuration, greaterThan(Duration.zero));
    });

    test('track facts are known and carry the album artist', () {
      final info = album.trackInfo[album.tracks.first.id]!;
      expect(info.durationKnown, isTrue);
      expect(info.artistId, 'UCRI-Ds5eY70A4oeHggAFBbg');
      expect(info.artistOfficial, isTrue);
      expect(info.kind, TrackKind.officialVideo);
    });

    test('returns null without a header', () {
      expect(YtMusicBrowseParser.parseAlbum(const {}, browseId: 'MPREx'), isNull);
    });

    test('skips tracks that have no video id', () {
      final json = _fixture('yt_browse_album.json');
      final rows = (json['contents']['twoColumnBrowseResultsRenderer']['secondaryContents']['sectionListRenderer']
          ['contents'][0]['musicShelfRenderer']['contents'] as List);
      final row = rows.first['musicResponsiveListItemRenderer'] as Map;
      row.remove('playlistItemData');
      // The title link carries the id too; an unavailable track has neither.
      final titleRun = row['flexColumns'][0]['musicResponsiveListItemFlexColumnRenderer']['text']['runs'][0] as Map;
      titleRun.remove('navigationEndpoint');
      final page = YtMusicBrowseParser.parseAlbum(json, browseId: 'MPRE')!;
      expect(page.tracks.length, rows.length - 1);
    });
  });

  group('durations', () {
    Duration parse(String text) {
      final json = _fixture('yt_browse_album.json');
      final row = json['contents']['twoColumnBrowseResultsRenderer']['secondaryContents']['sectionListRenderer']
          ['contents'][0]['musicShelfRenderer']['contents'][0]['musicResponsiveListItemRenderer'] as Map;
      row['fixedColumns'] = [
        {
          'musicResponsiveListItemFixedColumnRenderer': {
            'text': {
              'runs': [
                {'text': text},
              ],
            },
          },
        },
      ];
      return YtMusicBrowseParser.parseAlbum(json, browseId: 'MPRE')!.tracks.first.duration;
    }

    test('minutes and seconds, hours, and garbage', () {
      expect(parse('3:05'), const Duration(minutes: 3, seconds: 5));
      expect(parse('1:02:03'), const Duration(hours: 1, minutes: 2, seconds: 3));
      expect(parse('soon'), Duration.zero);
      expect(parse(''), Duration.zero);
    });
  });

  group('YtImage', () {
    test('square() rewrites the size marker and leaves other URLs alone', () {
      expect(YtImage.square('https://x/abc=w540-h225-p-l90-rj', 400), 'https://x/abc=w400-h400-p-l90-rj');
      expect(YtImage.square('https://i.ytimg.com/vi/x/hqdefault.jpg', 400), 'https://i.ytimg.com/vi/x/hqdefault.jpg');
    });

    test('widest() picks by width and tolerates junk', () {
      expect(
        YtImage.widest([
          {'url': 'a', 'width': 100},
          {'url': 'b', 'width': 900},
          {'url': 'c', 'width': 300},
        ]),
        'b',
      );
      expect(YtImage.widest(const []), isNull);
      expect(YtImage.widest(null), isNull);
      expect(YtImage.widest([{'url': ''}, 5]), isNull);
    });
  });
}
