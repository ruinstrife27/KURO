import 'dart:async';

import '../models/radio_page.dart';
import '../models/song_model.dart';
import '../models/track_info.dart';
import 'debug_log_service.dart';
import 'music_service.dart';
import 'yt_music_next_client.dart';

/// Finds the songs behind a Moods & Moments tile: a search for the mood, mixed
/// with a radio from one of the listener's songs when the tile has one.
class MoodTrackService {
  MoodTrackService({
    Future<List<SongModel>> Function(String query)? search,
    Future<RadioPage> Function(String videoId)? radio,
  })  : _search = search ?? ((query) => MusicService().searchSongs(query)),
        _radio = radio ?? ((id) => YtMusicNextClient.shared.radio(id));

  final Future<List<SongModel>> Function(String query) _search;
  final Future<RadioPage> Function(String videoId) _radio;

  /// Longest to wait for either source.
  static const timeout = Duration(seconds: 8);

  /// Most songs by one artist in a mood.
  static const perArtist = 3;

  /// Songs for [query], plus a radio from [seed] when given. Either source
  /// failing leaves the other; both failing gives an empty list.
  Future<List<SongModel>> tracksFor({required String query, SongModel? seed, int limit = 24}) async {
    final results = await Future.wait([
      query.trim().isEmpty ? Future.value(const <SongModel>[]) : _guarded(() => _search(query)),
      seed == null ? Future.value(const <SongModel>[]) : _guarded(() => _radioSongs(seed.id)),
    ]);
    return blend(searched: results[0], radio: results[1], seed: seed, limit: limit);
  }

  Future<List<SongModel>> _radioSongs(String videoId) async {
    final page = await _radio(videoId);
    return [
      for (final song in page.songs)
        if (page.info[song.id]?.kind != TrackKind.podcast && page.info[song.id]?.kind != TrackKind.userUpload) song,
    ];
  }

  Future<List<SongModel>> _guarded(Future<List<SongModel>> Function() fetch) async {
    try {
      return await fetch().timeout(timeout);
    } catch (e) {
      DebugLogService().network('MoodTracks', 'A source failed (${e.runtimeType})');
      return const [];
    }
  }

  /// Alternates [radio] and [searched] songs (radio first, since it follows the
  /// listener's own song), without repeats, without [seed] itself, with songs
  /// that have a length, and with at most [perArtist] songs by one artist.
  static List<SongModel> blend({
    required List<SongModel> searched,
    required List<SongModel> radio,
    SongModel? seed,
    int limit = 24,
  }) {
    final seen = <String>{if (seed != null) seed.id};
    final perArtistCount = <String, int>{};
    final out = <SongModel>[];

    void take(SongModel song) {
      if (out.length >= limit || song.id.isEmpty || song.duration.inSeconds <= 0) return;
      if (seen.contains(song.id)) return;
      final artist = song.artist.split(',').first.trim().toLowerCase();
      if ((perArtistCount[artist] ?? 0) >= perArtist) return;
      seen.add(song.id);
      perArtistCount[artist] = (perArtistCount[artist] ?? 0) + 1;
      out.add(song);
    }

    final length = radio.length > searched.length ? radio.length : searched.length;
    for (var i = 0; i < length; i++) {
      if (i < radio.length) take(radio[i]);
      if (i < searched.length) take(searched[i]);
    }
    return out;
  }
}
