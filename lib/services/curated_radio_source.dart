import 'dart:math';

import '../models/radio_page.dart';
import '../models/song_model.dart';
import 'curation_policy.dart';
import 'debug_log_service.dart';
import 'merged_radio_source.dart';
import 'radio_curator.dart';
import 'radio_queue_source.dart';
import 'radio_score_weights.dart';
import 'radio_scorer.dart';
import 'similar_artists_radio_source.dart';
import 'storage_service.dart';
import 'taste_profile.dart';

/// Wraps a radio source with [RadioCurator], so only official, music-only,
/// non-repeating songs come out, and pages keep being pulled (loosening the
/// rules one step at a time if needed) until the policy's target is reached.
class CuratedRadioSource implements RadioQueueSource, TargetedRadioSource {
  CuratedRadioSource({
    required RadioQueueSource inner,
    required Future<CurationPolicy> Function() policy,
    Future<TasteProfile> Function()? taste,
    RadioScoreWeights weights = const RadioScoreWeights(),
    Random? random,
  })  : _inner = inner,
        _loadPolicy = policy,
        _loadTaste = taste,
        _weights = weights,
        _random = random;

  /// The app's source: song radio plus similar artists, curated by the saved
  /// settings.
  factory CuratedRadioSource.standard() => CuratedRadioSource(
        inner: MergedRadioSource(
          primary: ChainedRadioSource.standard(),
          secondary: SimilarArtistsRadioSource(),
        ),
        policy: () async {
          final storage = StorageService();
          final blocklist = await storage.loadBlocklist();
          return CurationPolicy(
            targetSize: await storage.getRadioTargetSize(),
            officialOnly: await storage.getRadioOfficialOnly(),
            blockedSongIds: blocklist.songIds,
            blockedArtistKeys: blocklist.artistKeys,
          );
        },
        taste: () async {
          final storage = StorageService();
          return TasteProfile.fromLibrary(
            favorites: await storage.loadFavorites(),
            history: await storage.loadHistory(),
            skips: (await storage.loadSkipMemory()).activeCounts(DateTime.now()),
          );
        },
      );

  /// Inner pulls per [nextPage] call, so one call cannot loop for long.
  static const _maxPullsPerCall = 4;

  final RadioQueueSource _inner;
  final Future<CurationPolicy> Function() _loadPolicy;
  final Future<TasteProfile> Function()? _loadTaste;
  final RadioScoreWeights _weights;
  final Random? _random;

  CurationPolicy _policy = const CurationPolicy();
  RadioCurator? _curator;
  RadioScorer _scorer = RadioScorer();

  @override
  int get targetSize => _policy.targetSize;

  @override
  bool get hasNext => _inner.hasNext || (_curator?.canRelax ?? false);

  @override
  Future<RadioPage> initial(SongModel seed) async {
    try {
      _policy = await _loadPolicy();
    } catch (_) {
      _policy = const CurationPolicy();
    }
    var taste = TasteProfile.empty;
    try {
      taste = await _loadTaste?.call() ?? TasteProfile.empty;
    } catch (_) {
      // Ranking works without taste; it just has less to go on.
    }
    // What was played a moment ago is not handed straight back.
    _policy = _policy.copyWith(avoidIds: {..._policy.avoidIds, ...taste.avoidIds});
    final curator = _curator = RadioCurator(policy: _policy, seed: seed);
    _scorer = RadioScorer(weights: _weights, taste: taste, random: _random);

    final page = await _inner.initial(seed);
    final songs = <CuratedSong>[...curator.accept(_scorer.rank(page))];

    // A first page can be all rejects; keep going until something qualifies.
    for (var pulls = 0; songs.isEmpty && hasNext && pulls < _maxPullsPerCall; pulls++) {
      songs.addAll(await _pull(curator));
    }
    _log(curator);
    return _toPage(songs);
  }

  @override
  Future<RadioPage> nextPage() async {
    final curator = _curator;
    if (curator == null) return const RadioPage(songs: []);

    final songs = <CuratedSong>[];
    for (var pulls = 0; pulls < _maxPullsPerCall && hasNext; pulls++) {
      songs.addAll(await _pull(curator));
      // Stop once something was found and the target is met; keep going while
      // the queue is still short.
      if (songs.isNotEmpty && curator.accepted + 1 >= _policy.targetSize) break;
    }
    _log(curator);
    return _toPage(songs);
  }

  /// One more page from the inner source, or one step down the ladder when the
  /// inner source has nothing left.
  Future<List<CuratedSong>> _pull(RadioCurator curator) async {
    if (_inner.hasNext) return curator.accept(_scorer.rank(await _inner.nextPage()));
    if (curator.canRelax) return curator.relax();
    return const [];
  }

  RadioPage _toPage(List<CuratedSong> songs) => RadioPage(
        songs: [for (final c in songs) c.song],
        info: {
          for (final c in songs)
            if (c.info != null) c.song.id: c.info!,
        },
      );

  void _log(RadioCurator curator) => DebugLogService().network('RadioCurator', curator.summary());
}
