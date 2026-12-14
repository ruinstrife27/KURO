import '../models/radio_page.dart';
import '../models/song_model.dart';
import '../models/track_info.dart';
import 'debug_log_service.dart';
import 'music_service.dart';
import 'yt_music_next_client.dart';

/// A stream of "songs like this one" that can be asked for more. One instance
/// serves one radio session and remembers where it left off.
abstract class RadioQueueSource {
  /// The first batch for [seed].
  Future<RadioPage> initial(SongModel seed);

  /// Whether [nextPage] can return more.
  bool get hasNext;

  /// The batch after the previous one. Empty when there is no more.
  Future<RadioPage> nextPage();
}

/// Implemented by sources that know how long a queue they are aiming for, so
/// the player keeps fetching until it is reached.
abstract interface class TargetedRadioSource {
  /// Queue length to aim for, seed included.
  int get targetSize;
}

/// Radio from YouTube Music, with paging.
class YtMusicRadioSource implements RadioQueueSource {
  YtMusicRadioSource({YtMusicNextClient? client}) : _client = client ?? YtMusicNextClient.shared;

  final YtMusicNextClient _client;
  String? _continuation;

  @override
  bool get hasNext => _continuation != null;

  @override
  Future<RadioPage> initial(SongModel seed) async {
    final page = await _client.radio(seed.id);
    _continuation = page.continuation;
    return page;
  }

  @override
  Future<RadioPage> nextPage() async {
    final token = _continuation;
    if (token == null) return const RadioPage(songs: []);
    final page = await _client.continuation(token);
    _continuation = page.continuation;
    return page;
  }
}

/// A single list of similar songs with no paging. Used when YouTube Music
/// cannot be reached.
class SimilarSongsRadioSource implements RadioQueueSource {
  SimilarSongsRadioSource({Future<List<SongModel>> Function(SongModel seed)? loader})
      : _loader = loader ?? _defaultLoader;

  final Future<List<SongModel>> Function(SongModel seed) _loader;

  static Future<List<SongModel>> _defaultLoader(SongModel seed) async {
    final similar = await MusicService().fetchSimilarSongs(seed.id);
    return [for (final item in similar) item.song];
  }

  @override
  bool get hasNext => false;

  @override
  Future<RadioPage> initial(SongModel seed) async => RadioPage(songs: await _loader(seed));

  @override
  Future<RadioPage> nextPage() async => const RadioPage(songs: []);
}

/// Tries each source in order and sticks with the first one that produces
/// songs. Output never repeats a song, never contains the seed, and skips
/// entries that cannot be played.
///
/// A Render-backend tier can be added to the list once that service exposes a
/// radio route.
class ChainedRadioSource implements RadioQueueSource {
  ChainedRadioSource(this._sources);

  /// YouTube Music first, then the `youtube_explode` based list.
  factory ChainedRadioSource.standard() =>
      ChainedRadioSource([YtMusicRadioSource(), SimilarSongsRadioSource()]);

  /// Pages that can be dropped as all-repeats before giving up on a call.
  static const _maxEmptyPages = 3;

  final List<RadioQueueSource> _sources;
  final Set<String> _seen = {};
  RadioQueueSource? _active;

  @override
  bool get hasNext => _active?.hasNext ?? false;

  @override
  Future<RadioPage> initial(SongModel seed) async {
    _seen
      ..clear()
      ..add(seed.id);
    _active = null;

    for (final source in _sources) {
      try {
        final page = await source.initial(seed);
        final songs = _fresh(page.songs);
        if (songs.isEmpty) {
          DebugLogService().network('RadioQueue', '${source.runtimeType} returned nothing new');
          continue;
        }
        _active = source;
        return RadioPage(songs: songs, continuation: page.continuation, info: _infoFor(songs, page));
      } catch (e) {
        // Only the type is logged: messages from lower layers may be long.
        DebugLogService().network('RadioQueue', '${source.runtimeType} failed (${e.runtimeType})');
      }
    }
    return const RadioPage(songs: []);
  }

  @override
  Future<RadioPage> nextPage() async {
    final source = _active;
    if (source == null) return const RadioPage(songs: []);

    for (var i = 0; i < _maxEmptyPages && source.hasNext; i++) {
      final page = await source.nextPage();
      final songs = _fresh(page.songs);
      if (songs.isNotEmpty) {
        return RadioPage(songs: songs, continuation: page.continuation, info: _infoFor(songs, page));
      }
    }
    return const RadioPage(songs: []);
  }

  /// The facts for the songs that were kept.
  static Map<String, TrackInfo> _infoFor(List<SongModel> songs, RadioPage page) => {
        for (final song in songs)
          if (page.info[song.id] != null) song.id: page.info[song.id]!,
      };

  List<SongModel> _fresh(Iterable<SongModel> songs) => [
        for (final song in songs)
          if (song.id.isNotEmpty && song.duration > Duration.zero && _seen.add(song.id)) song,
      ];
}
