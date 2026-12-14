import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:kuro_music/models/radio_page.dart';
import 'package:kuro_music/models/song_model.dart';
import 'package:kuro_music/models/track_info.dart';
import 'package:kuro_music/services/mood_track_service.dart';

SongModel _song(String id, {String artist = 'Artist', int seconds = 180}) => SongModel(
      id: id,
      title: 'Song $id',
      artist: artist,
      thumbnailUrl: 'https://img/$id',
      duration: Duration(seconds: seconds),
    );

List<String> _ids(List<SongModel> songs) => songs.map((s) => s.id).toList();

void main() {
  group('blend', () {
    test('alternates radio and search, radio first', () {
      final out = MoodTrackService.blend(
        searched: [_song('s1', artist: 'A'), _song('s2', artist: 'B')],
        radio: [_song('r1', artist: 'C'), _song('r2', artist: 'D')],
      );
      expect(_ids(out), ['r1', 's1', 'r2', 's2']);
    });

    test('keeps going when one side is longer', () {
      final out = MoodTrackService.blend(
        searched: [_song('s1', artist: 'A')],
        radio: [_song('r1', artist: 'B'), _song('r2', artist: 'C'), _song('r3', artist: 'D')],
      );
      expect(_ids(out), ['r1', 's1', 'r2', 'r3']);
    });

    test('drops repeats, the seed, songs without a length and empty ids', () {
      final out = MoodTrackService.blend(
        searched: [_song('x', artist: 'A'), _song('seed', artist: 'B'), _song('zero', artist: 'C', seconds: 0), _song('', artist: 'D')],
        radio: [_song('x', artist: 'A'), _song('y', artist: 'E')],
        seed: _song('seed'),
      );
      expect(_ids(out), ['x', 'y']);
    });

    test('allows only a few songs by one artist', () {
      final out = MoodTrackService.blend(
        searched: [for (var i = 0; i < 6; i++) _song('s$i', artist: 'Same, Guest')],
        radio: const [],
      );
      expect(out, hasLength(MoodTrackService.perArtist));
    });

    test('respects the limit', () {
      final out = MoodTrackService.blend(
        searched: [for (var i = 0; i < 10; i++) _song('s$i', artist: 'A$i')],
        radio: const [],
        limit: 4,
      );
      expect(out, hasLength(4));
    });
  });

  group('tracksFor', () {
    test('mixes the search with a radio from the seed', () async {
      String? radioFor;
      final service = MoodTrackService(
        search: (q) async => [_song('s1', artist: 'A')],
        radio: (id) async {
          radioFor = id;
          return RadioPage(songs: [_song('r1', artist: 'B')]);
        },
      );
      final out = await service.tracksFor(query: 'q', seed: _song('seed'));
      expect(radioFor, 'seed');
      expect(_ids(out), ['r1', 's1']);
    });

    test('a tile without a seed only searches', () async {
      var radioCalls = 0;
      final service = MoodTrackService(
        search: (q) async => [_song('s1')],
        radio: (id) async {
          radioCalls++;
          return const RadioPage(songs: []);
        },
      );
      final out = await service.tracksFor(query: 'q');
      expect(_ids(out), ['s1']);
      expect(radioCalls, 0);
    });

    test('an empty query is not searched', () async {
      var searches = 0;
      final service = MoodTrackService(
        search: (q) async {
          searches++;
          return [_song('s1')];
        },
        radio: (id) async => RadioPage(songs: [_song('r1')]),
      );
      final out = await service.tracksFor(query: ' ', seed: _song('seed'));
      expect(searches, 0);
      expect(_ids(out), ['r1']);
    });

    test('radio podcasts and uploads are left out', () async {
      final service = MoodTrackService(
        search: (q) async => const [],
        radio: (id) async => RadioPage(
          songs: [_song('ok', artist: 'A'), _song('pod', artist: 'B'), _song('up', artist: 'C')],
          info: const {
            'pod': TrackInfo(kind: TrackKind.podcast),
            'up': TrackInfo(kind: TrackKind.userUpload),
          },
        ),
      );
      final out = await service.tracksFor(query: '', seed: _song('seed'));
      expect(_ids(out), ['ok']);
    });

    test('one source failing leaves the other', () async {
      final service = MoodTrackService(
        search: (q) async => throw StateError('offline'),
        radio: (id) async => RadioPage(songs: [_song('r1')]),
      );
      expect(_ids(await service.tracksFor(query: 'q', seed: _song('seed'))), ['r1']);
    });

    test('both failing gives an empty list', () async {
      final service = MoodTrackService(
        search: (q) async => throw StateError('offline'),
        radio: (id) async => throw StateError('offline'),
      );
      expect(await service.tracksFor(query: 'q', seed: _song('seed')), isEmpty);
    });

    test('a source that never answers is given up on', () async {
      final never = Completer<List<SongModel>>();
      final service = MoodTrackService(
        search: (q) => never.future,
        radio: (id) async => RadioPage(songs: [_song('r1')]),
      );
      // Real time: shortest way to cover the timeout without fake_async.
      final out = await service
          .tracksFor(query: 'q', seed: _song('seed'))
          .timeout(MoodTrackService.timeout + const Duration(seconds: 3));
      expect(_ids(out), ['r1']);
    }, timeout: const Timeout(Duration(seconds: 20)));
  });
}
