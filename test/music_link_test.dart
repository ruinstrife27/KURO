import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kuro_music/services/incoming_links.dart';
import 'package:kuro_music/services/music_link.dart';
import 'package:kuro_music/services/yt_music_next_client.dart';

void main() {
  group('MusicLink.find', () {
    test('reads a YouTube Music playlist link', () {
      expect(
        MusicLink.find(
          'https://music.youtube.com/playlist?list=PLabcdefghij123',
        ),
        const PlaylistLink('PLabcdefghij123'),
      );
    });

    test('reads a song from watch links on every YouTube host', () {
      const want = SongLink('dQw4w9WgXcQ');
      for (final url in [
        'https://music.youtube.com/watch?v=dQw4w9WgXcQ',
        'https://www.youtube.com/watch?v=dQw4w9WgXcQ&t=42',
        'https://m.youtube.com/watch?v=dQw4w9WgXcQ',
        'https://youtube.com/watch?v=dQw4w9WgXcQ&list=RDdQw4w9WgXcQ',
        'https://youtu.be/dQw4w9WgXcQ?si=abc',
        'https://www.youtube.com/shorts/dQw4w9WgXcQ',
        'http://music.youtube.com/watch?v=dQw4w9WgXcQ',
      ]) {
        expect(MusicLink.find(url), want, reason: url);
      }
    });

    test('finds the link inside a whole shared message', () {
      expect(
        MusicLink.find(
          'listen to this!! music.youtube.com/playlist?list=PLabcdefghij123.',
        ),
        const PlaylistLink('PLabcdefghij123'),
      );
      expect(
        MusicLink.find('(https://youtu.be/dQw4w9WgXcQ)'),
        const SongLink('dQw4w9WgXcQ'),
      );
    });

    test('reads albums, artists and browsed playlists', () {
      expect(
        MusicLink.find('https://music.youtube.com/browse/MPREb_2cAbYSqcD5J'),
        const AlbumLink('MPREb_2cAbYSqcD5J'),
      );
      expect(
        MusicLink.find(
          'https://music.youtube.com/channel/UCRI-Ds5eY70A4oeHggAFBbg',
        ),
        const ArtistLink('UCRI-Ds5eY70A4oeHggAFBbg'),
      );
      expect(
        MusicLink.find(
          'https://music.youtube.com/browse/UCRI-Ds5eY70A4oeHggAFBbg',
        ),
        const ArtistLink('UCRI-Ds5eY70A4oeHggAFBbg'),
      );
      expect(
        MusicLink.find('https://music.youtube.com/browse/VLPLabcdefghij123'),
        const PlaylistLink('PLabcdefghij123'),
      );
    });

    test('an album track list is a playlist that opens as an album', () {
      final link = MusicLink.find(
        'https://music.youtube.com/playlist?list=OLAK5uy_mQMhzopCMj3I7LyJCy97kDZAX5r4RxPoc',
      );
      expect(link, isA<PlaylistLink>());
      expect((link! as PlaylistLink).isAlbum, isTrue);
      expect(link.kind, 'Album');
    });

    test("the service's own lists open, its radios do not", () {
      expect(
        MusicLink.find(
          'https://music.youtube.com/playlist?list=RDCLAK5uy_ns8ghALwo2t9QqB7VBq_8FT6ktbL1XGIk',
        ),
        const PlaylistLink('RDCLAK5uy_ns8ghALwo2t9QqB7VBq_8FT6ktbL1XGIk'),
      );
      expect(
        MusicLink.find(
          'https://music.youtube.com/playlist?list=RDEMabcdefghijkl',
        ),
        isNull,
      );
    });

    test('a watch link without a song opens its playlist', () {
      expect(
        MusicLink.find('https://music.youtube.com/watch?list=PLabcdefghij123'),
        const PlaylistLink('PLabcdefghij123'),
      );
    });

    test('ignores what KURO cannot open', () {
      for (final text in [
        null,
        '',
        'just some words',
        'https://example.com/watch?v=dQw4w9WgXcQ',
        'https://notyoutube.com/watch?v=dQw4w9WgXcQ',
        'https://music.youtube.com/',
        'https://music.youtube.com/watch?v=short',
        'https://music.youtube.com/playlist?list=LM',
        'https://music.youtube.com/playlist?list=RDAMVMdQw4w9WgXcQ',
        'https://music.youtube.com/browse/FEmusic_home',
        'https://music.youtube.com/channel/notachannel',
        'ftp://music.youtube.com/watch?v=dQw4w9WgXcQ',
        'https://open.spotify.com/track/3zOYmiNOuyDL0ClxJcEJ0T',
        'https://open.spotify.com/playlist/tooShort',
        'https://notspotify.com/playlist/37i9dQZF1DXcBWIGoYBM5M',
        'spotify:playlist:37i9dQZF1DXcBWIGoYBM5MEXTRA',
        'https://spotify.link/',
      ]) {
        expect(MusicLink.find(text), isNull, reason: '$text');
      }
    });

    test('reads Spotify playlist URLs, URIs, and short share links', () {
      const want = SpotifyPlaylistLink('37i9dQZF1DXcBWIGoYBM5M');
      for (final text in [
        'https://open.spotify.com/playlist/37i9dQZF1DXcBWIGoYBM5M?si=1234abcd',
        'https://open.spotify.com/intl-en/playlist/37i9dQZF1DXcBWIGoYBM5M',
        'https://open.spotify.com/embed/playlist/37i9dQZF1DXcBWIGoYBM5M',
        'check out open.spotify.com/playlist/37i9dQZF1DXcBWIGoYBM5M!',
        'spotify:playlist:37i9dQZF1DXcBWIGoYBM5M',
        '(spotify:playlist:37i9dQZF1DXcBWIGoYBM5M)',
      ]) {
        final parsed = MusicLink.find(text);
        expect(parsed, want, reason: text);
        expect(parsed?.isSpotify, isTrue);
      }

      final short = MusicLink.find('Here: https://spotify.link/AbCdEf12345.');
      expect(
        short,
        SpotifyShortLink(Uri.parse('https://spotify.link/AbCdEf12345')),
      );
      expect(short?.isSpotify, isTrue);

      final spotiFi = MusicLink.find('http://spoti.fi/3xYzAbC');
      expect(
        spotiFi,
        SpotifyShortLink(Uri.parse('https://spoti.fi/3xYzAbC')),
      );
    });

    test(
      'each link gives back a YouTube Music address that reads the same',
      () {
        const links = <MusicLink>[
          SongLink('dQw4w9WgXcQ'),
          PlaylistLink('PLabcdefghij123'),
          AlbumLink('MPREb_2cAbYSqcD5J'),
          ArtistLink('UCRI-Ds5eY70A4oeHggAFBbg'),
        ];
        for (final link in links) {
          expect(link.url, startsWith('https://music.youtube.com/'));
          expect(MusicLink.find(link.url), link);
        }
      },
    );
  });

  group('IncomingLinks', () {
    late DateTime now;
    late IncomingLinks links;

    setUp(() {
      now = DateTime(2026, 11, 15, 12);
      links = IncomingLinks(clock: () => now);
    });

    test('keeps a link until a screen attaches, then hands it over', () async {
      final got = <MusicLink?>[];
      links.receive('https://youtu.be/dQw4w9WgXcQ');
      expect(got, isEmpty);
      await links.attach(got.add);
      expect(got, [const SongLink('dQw4w9WgXcQ')]);
    });

    test('opens links at once while a screen is attached', () async {
      final got = <MusicLink?>[];
      await links.attach(got.add);
      links.receive('see music.youtube.com/playlist?list=PLabcdefghij123');
      expect(got, [const PlaylistLink('PLabcdefghij123')]);
    });

    test('shared text without a link is passed on as null', () async {
      final got = <MusicLink?>[];
      await links.attach(got.add);
      links.receive('hello there');
      expect(got, [null]);
    });

    test('the same text twice within a moment opens once', () async {
      final got = <MusicLink?>[];
      await links.attach(got.add);
      links.receive('https://youtu.be/dQw4w9WgXcQ');
      links.receive('https://youtu.be/dQw4w9WgXcQ');
      expect(got, hasLength(1));
      now = now.add(const Duration(seconds: 3));
      links.receive('https://youtu.be/dQw4w9WgXcQ');
      expect(got, hasLength(2));
    });

    test('after detach, links wait for the next screen', () async {
      final first = <MusicLink?>[];
      final second = <MusicLink?>[];
      await links.attach(first.add);
      links.detach(first.add);
      links.receive('https://youtu.be/dQw4w9WgXcQ');
      expect(first, isEmpty);
      await links.attach(second.add);
      expect(second, [const SongLink('dQw4w9WgXcQ')]);
    });
  });

  test('the album behind an album track list is read from its tracks', () {
    final raw = jsonDecode(
      File('test/fixtures/yt_browse_album_playlist.json').readAsStringSync(),
    );
    expect(YtMusicNextClient.albumIdIn(raw), 'MPREb_2cAbYSqcD5J');
    expect(YtMusicNextClient.albumIdIn(const {'a': []}), isNull);
  });
}
