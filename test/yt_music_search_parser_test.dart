// Search responses, parsed. The fixtures are real YouTube Music search
// responses (tracking data removed): an unfiltered search, one filtered by each
// kind of result, and the suggestions for a few typed letters.

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kuro_music/models/artist_hit.dart';
import 'package:kuro_music/models/search_results.dart';
import 'package:kuro_music/services/yt_music_search_parser.dart';

Map<String, dynamic> _fixture(String name) =>
    jsonDecode(File('test/fixtures/$name.json').readAsStringSync()) as Map<String, dynamic>;

void main() {
  group('filtered by songs', () {
    final r = YtMusicSearchParser.parse(_fixture('yt_search_songs'));

    test('lists songs with their artist, album and length', () {
      expect(r.songs, hasLength(20));
      final first = r.songs.first;
      expect(first.id, 'iXy0hfEpwFU');
      expect(first.title, 'TAKE ALL THE LOVE');
      expect(first.artist, 'Arthur Nery');
      expect(first.album, 'TAKE ALL THE LOVE');
      expect(first.duration, const Duration(minutes: 3, seconds: 27));
      expect(first.thumbnailUrl, startsWith('https://'));
    });

    test('keeps a song of two artists under both names', () {
      expect(r.songs.any((s) => s.artist.contains('&') && s.artist.contains('Arthur Nery')), isTrue);
    });

    test('has only songs, each with an id and a length', () {
      expect(r.videos, isEmpty);
      expect(r.artists, isEmpty);
      expect(r.songs.every((s) => s.id.isNotEmpty && s.duration > Duration.zero), isTrue);
      expect(r.songs.map((s) => s.id).toSet(), hasLength(r.songs.length), reason: 'no repeats');
    });
  });

  group('filtered by videos', () {
    final r = YtMusicSearchParser.parse(_fixture('yt_search_videos'));

    test('lists videos, whose line holds views and length rather than an album', () {
      expect(r.videos, hasLength(20));
      expect(r.songs, isEmpty);
      final first = r.videos.first;
      expect(first.id, 'BzI0g6V1dY4');
      expect(first.title, 'Paalam Lang Ang Palagi');
      expect(first.artist, 'Arthur Nery');
      expect(first.duration, const Duration(minutes: 4, seconds: 40));
      expect(first.album, isEmpty);
    });
  });

  group('filtered by albums', () {
    final r = YtMusicSearchParser.parse(_fixture('yt_search_albums'));

    test('lists albums, singles and EPs with artist and year', () {
      expect(r.albums, hasLength(17));
      final first = r.albums.first;
      expect(first.browseId, startsWith('MPRE'));
      expect(first.title, 'TAKE ALL THE LOVE');
      expect(first.kind, 'Single');
      expect(first.artist, 'Arthur Nery');
      expect(first.year, 2021);
      expect(first.subtitle, 'Single · Arthur Nery · 2021');
      expect({for (final a in r.albums) a.kind}, containsAll(['Single', 'EP', 'Album']));
    });

    test('keeps every artist of a release with several', () {
      expect(r.albums.any((a) => a.artist.contains(',') || a.artist.contains('&')), isTrue);
    });
  });

  group('filtered by playlists', () {
    final r = YtMusicSearchParser.parse(_fixture('yt_search_playlists'));

    test('finds the playlists named like what was typed', () {
      expect(r.playlists, hasLength(20));
      final names = r.playlists.map((p) => p.title.toLowerCase());
      expect(names.where((n) => n.contains('outsider house 2026')).length, greaterThanOrEqualTo(3));
    });

    test('gives each its id, owner and views', () {
      final first = r.playlists.first;
      expect(first.browseId, startsWith('VL'));
      expect(first.playlistId, first.browseId.substring(2));
      expect(first.owner, 'Best playlists by Jim Music For You');
      expect(first.detail, '411K views');
      expect(first.subtitle, 'Best playlists by Jim Music For You · 411K views');
      expect(first.thumbnailUrl, startsWith('https://'));
    });
  });

  group('unfiltered, for an artist', () {
    final r = YtMusicSearchParser.parse(_fixture('yt_search_all_artist'));

    test('the top result is the artist, with photo and audience', () {
      final top = r.top as ArtistHit;
      expect(top.name, 'Arthur Nery');
      expect(top.browseId, 'UCnV3y1lEw750nsOcXhh4nlw');
      expect(top.audience, '7.77M monthly audience');
      expect(top.photoUrl, startsWith('https://'));
    });

    test('songs listed under the artist\'s card get that artist and are kept apart', () {
      expect(r.topSongs, hasLength(3));
      expect(r.topSongs.every((s) => s.artist == 'Arthur Nery'), isTrue);
      expect(r.topSongs.first.title, 'TAKE ALL THE LOVE');
      expect(r.songs.any((s) => r.topSongs.any((t) => t.id == s.id)), isFalse, reason: 'not listed twice');
    });

    test('sorts the mixed list into songs, videos, artists, albums and playlists', () {
      expect(r.songs, isNotEmpty);
      expect(r.videos, isNotEmpty);
      expect(r.artists, isNotEmpty);
      expect(r.albums, isNotEmpty);
      expect(r.playlists, isNotEmpty);
    });

    test('leaves out podcasts, episodes and channel profiles', () {
      expect(r.artists.every((a) => a.browseId.startsWith('UC')), isTrue);
      final all = [...r.songs, ...r.videos, ...r.topSongs];
      expect(all.every((s) => s.id.length == 11), isTrue, reason: 'real video ids only');
    });
  });

  group('unfiltered, for a playlist', () {
    final r = YtMusicSearchParser.parse(_fixture('yt_search_all_playlist'));

    test('the top result is the playlist', () {
      final top = r.top as PlaylistHit;
      expect(top.title.toLowerCase(), contains('outsider house 2026'));
      expect(top.browseId, startsWith('VL'));
      expect(top.owner, 'Best playlists by Jim Music For You');
    });

    test('playlists in the mixed list have their owner and views', () {
      expect(r.playlists, isNotEmpty);
      final withViews = r.playlists.where((p) => p.detail.isNotEmpty);
      expect(withViews, isNotEmpty);
      expect(r.playlists.every((p) => p.owner.isNotEmpty), isTrue);
    });

    test('albums in the mixed list carry their kind and year', () {
      final album = r.albums.firstWhere((a) => a.title.contains('Lofi House 2026'));
      expect(album.kind, 'Album');
      expect(album.year, 2026);
    });
  });

  group('suggestions', () {
    test('lists the suggested searches in order, as text', () {
      final list = YtMusicSearchParser.parseSuggestions(_fixture('yt_search_suggestions'));
      expect(list, isNotEmpty);
      expect(list.first.toLowerCase(), startsWith('arthur'));
      expect(list.toSet(), hasLength(list.length));
      expect(list.every((s) => s.trim() == s && s.isNotEmpty), isTrue);
    });
  });

  group('odd input', () {
    test('an empty or unknown response gives no results and no error', () {
      expect(YtMusicSearchParser.parse(const {}).isEmpty, isTrue);
      expect(YtMusicSearchParser.parse({'contents': 'x'}).isEmpty, isTrue);
      expect(YtMusicSearchParser.parseSuggestions(const {}), isEmpty);
    });

    test('a row with no title, or that points nowhere playable, is skipped', () {
      Map<String, dynamic> row({String title = 'X', Map<String, dynamic>? extra}) => {
            'musicResponsiveListItemRenderer': {
              'flexColumns': [
                {
                  'musicResponsiveListItemFlexColumnRenderer': {
                    'text': {
                      'runs': [if (title.isNotEmpty) {'text': title}],
                    },
                  },
                },
              ],
              ...?extra,
            },
          };
      final r = YtMusicSearchParser.parse({
        'a': [
          row(title: ''),
          row(),
          row(extra: {'playlistItemData': {'videoId': 'abcdefghijk'}}),
        ],
      });
      expect(r.songs, hasLength(1));
      expect(r.songs.single.artist, 'Unknown artist');
    });
  });
}
