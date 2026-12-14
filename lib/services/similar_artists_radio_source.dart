import '../models/radio_page.dart';
import '../models/song_model.dart';
import '../models/track_info.dart';
import 'debug_log_service.dart';
import 'radio_queue_source.dart';
import 'yt_music_browse_parser.dart';
import 'yt_music_next_client.dart';

/// Songs from the artists YouTube Music lists as "Fans might also like" on the
/// seed artist's page: a few top songs from each. This is the same
/// "people who play this also play that" signal as the song radio, taken at
/// artist level, so it adds artists the radio ranks low or misses.
///
/// Pages hold [artistsPerPage] artists, interleaved song by song so no single
/// artist leads. Top songs carry no length; see [TrackInfo.durationKnown].
class SimilarArtistsRadioSource implements RadioQueueSource {
  SimilarArtistsRadioSource({YtMusicNextClient? client, this.artistsPerPage = 3})
      : _client = client ?? YtMusicNextClient.shared;

  final YtMusicNextClient _client;
  final int artistsPerPage;

  List<SimilarArtist> _artists = const [];
  int _cursor = 0;

  @override
  bool get hasNext => _cursor < _artists.length;

  @override
  Future<RadioPage> initial(SongModel seed) async {
    _artists = const [];
    _cursor = 0;

    final artistId = await _client.seedArtistId(seed.id);
    if (artistId == null) return const RadioPage(songs: []);

    final page = await _client.artist(artistId);
    // The seed's own artist is never listed as similar to themselves.
    _artists = [
      for (final a in page.similarArtists)
        if (a.browseId != artistId) a,
    ];
    return nextPage();
  }

  @override
  Future<RadioPage> nextPage() async {
    if (!hasNext) return const RadioPage(songs: []);

    final batch = _artists.skip(_cursor).take(artistsPerPage).toList();
    _cursor += batch.length;

    final pages = await Future.wait(batch.map(_topSongs));
    return _interleave(pages);
  }

  Future<ArtistPage> _topSongs(SimilarArtist artist) async {
    try {
      return await _client.artist(artist.browseId);
    } catch (e) {
      DebugLogService().network('SimilarArtists', 'Artist page failed (${e.runtimeType})');
      return const ArtistPage();
    }
  }

  /// First song of every artist, then every second song, and so on.
  static RadioPage _interleave(List<ArtistPage> pages) {
    final songs = <SongModel>[];
    final info = <String, TrackInfo>{};
    final seen = <String>{};
    final longest = pages.fold<int>(0, (m, p) => p.topSongs.length > m ? p.topSongs.length : m);

    for (var i = 0; i < longest; i++) {
      for (final page in pages) {
        if (i >= page.topSongs.length) continue;
        final song = page.topSongs[i];
        if (!seen.add(song.id)) continue;
        songs.add(song);
        final details = page.info[song.id];
        if (details != null) info[song.id] = details;
      }
    }
    return RadioPage(songs: songs, info: info);
  }
}
