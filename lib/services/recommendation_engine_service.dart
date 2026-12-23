import 'made_for_you_planner.dart';
import 'dart:math';
import '../models/song_model.dart';
import '../models/playlist_model.dart';
import '../models/track_info.dart';
import 'music_service.dart';
import 'storage_service.dart';
import 'debug_log_service.dart';
import 'yt_music_next_client.dart';

class RecommendationEngineService {
  static final RecommendationEngineService _instance = RecommendationEngineService._internal();
  factory RecommendationEngineService() => _instance;
  RecommendationEngineService._internal();

  final MusicService _musicService = MusicService();
  final StorageService _storageService = StorageService();
  final Random _random = Random();

  // Tunable recommendation weights (can be exposed to settings later)
  int favoriteWeight = 50;
  int recentPenalty = -20; // penalize recently played tracks to avoid repetition
  int downloadedBonus = 10; // prefer locally cached content for low-latency
  int newReleaseBonus = 6; // favor freshly added tracks
  int artistAffinityBonus = 12; // boost tracks from artists the user likes

  /// Curated fallback playlists with aesthetic vibes
  static final List<PlaylistModel> curatedPlaylists = [
    PlaylistModel(
      id: 'pl_curated_opm_indie',
      title: 'OPM Indie',
      description: 'Maki, Cup of Joe, Dionela & acoustic vibes',
      thumbnailUrl: 'https://images.unsplash.com/photo-1511671782779-c97d3d27a1d4?w=500',
      songs: [
        SongModel(
          id: 'L215z9C4Zd8',
          title: 'Dilaw',
          artist: 'Maki',
          thumbnailUrl: 'https://i.ytimg.com/vi/L215z9C4Zd8/hqdefault.jpg',
          duration: const Duration(minutes: 3, seconds: 12),
        ),
        SongModel(
          id: 'aJakSXHZROo',
          title: 'Tingin (ft. Janine Teñoso)',
          artist: 'Cup of Joe',
          thumbnailUrl: 'https://i.ytimg.com/vi/aJakSXHZROo/hqdefault.jpg',
          duration: const Duration(minutes: 4, seconds: 6),
        ),
        SongModel(
          id: 'N6kO_x0mQoA',
          title: 'Palagi',
          artist: 'TJ Monterde',
          thumbnailUrl: 'https://i.ytimg.com/vi/N6kO_x0mQoA/hqdefault.jpg',
          duration: const Duration(minutes: 3, seconds: 48),
        ),
        SongModel(
          id: 'x3bF_9w9F1U',
          title: 'Pagsamo',
          artist: 'Arthur Nery',
          thumbnailUrl: 'https://i.ytimg.com/vi/x3bF_9w9F1U/hqdefault.jpg',
          duration: const Duration(minutes: 4, seconds: 58),
        ),
      ],
    ),
    PlaylistModel(
      id: 'pl_curated_rnb',
      title: 'Pinoy R&B',
      description: 'Hev Abi, Dionela & late night chill grooves',
      thumbnailUrl: 'https://images.unsplash.com/photo-1518709268805-4e9042af9f23?w=500',
      songs: [
        SongModel(
          id: 'vPAmIya47dQ',
          title: 'Babaero',
          artist: 'Hev Abi',
          thumbnailUrl: 'https://i.ytimg.com/vi/vPAmIya47dQ/hqdefault.jpg',
          duration: const Duration(minutes: 3, seconds: 35),
        ),
        SongModel(
          id: 'Au6NULHAPXU',
          title: 'sining (ft. Jay R)',
          artist: 'Dionela, Jay R',
          thumbnailUrl: 'https://i.ytimg.com/vi/Au6NULHAPXU/hqdefault.jpg',
          duration: const Duration(minutes: 3, seconds: 50),
        ),
        SongModel(
          id: 'Msk2Qz8fOaM',
          title: 'B.A.D.',
          artist: 'Denise Julia',
          thumbnailUrl: 'https://i.ytimg.com/vi/Msk2Qz8fOaM/hqdefault.jpg',
          duration: const Duration(minutes: 2, seconds: 52),
        ),
      ],
    ),
    PlaylistModel(
      id: 'pl_curated_bed_indie',
      title: 'Bedroom Lo-Fi',
      description: 'wave to earth, keshi, d4vd & midnight rain',
      thumbnailUrl: 'https://images.unsplash.com/photo-1508700115892-45ecd05ae2ad?w=500',
      songs: [
        SongModel(
          id: 'CnVVjLOGVoY',
          title: 'seasons',
          artist: 'wave to earth',
          thumbnailUrl: 'https://i.ytimg.com/vi/CnVVjLOGVoY/hqdefault.jpg',
          duration: const Duration(minutes: 3, seconds: 40),
        ),
        SongModel(
          id: 'ssIiBm0ORuI',
          title: 'LIMBO',
          artist: 'keshi',
          thumbnailUrl: 'https://i.ytimg.com/vi/ssIiBm0ORuI/hqdefault.jpg',
          duration: const Duration(minutes: 3, seconds: 32),
        ),
        SongModel(
          id: 'mNkX_Qo9jG0',
          title: 'Romantic Homicide',
          artist: 'd4vd',
          thumbnailUrl: 'https://i.ytimg.com/vi/mNkX_Qo9jG0/hqdefault.jpg',
          duration: const Duration(minutes: 2, seconds: 12),
        ),
      ],
    ),
    PlaylistModel(
      id: 'pl_curated_asian_wave',
      title: 'Asian Wave',
      description: 'BINI, NewJeans & imase viral aesthetics',
      thumbnailUrl: 'https://images.unsplash.com/photo-1445985543469-25f05b4c731b?w=500',
      songs: [
        SongModel(
          id: 'uIt9-k3Fc5M',
          title: 'Pantropiko',
          artist: 'BINI',
          thumbnailUrl: 'https://i.ytimg.com/vi/uIt9-k3Fc5M/hqdefault.jpg',
          duration: const Duration(minutes: 3, seconds: 44),
        ),
        SongModel(
          id: '5emU4TSPxc8',
          title: 'Ditto',
          artist: 'NewJeans',
          thumbnailUrl: 'https://i.ytimg.com/vi/5emU4TSPxc8/hqdefault.jpg',
          duration: const Duration(minutes: 3, seconds: 6),
        ),
        SongModel(
          id: 'kegoLDp1d8c',
          title: 'NIGHT DANCER',
          artist: 'imase',
          thumbnailUrl: 'https://i.ytimg.com/vi/kegoLDp1d8c/hqdefault.jpg',
          duration: const Duration(minutes: 3, seconds: 30),
        ),
      ],
    ),
  ];

  /// Finds the radio of a song: similar songs, the seed first. Tests replace
  /// this so nothing is fetched.
  Future<List<SongModel>> Function(String songId)? radioSongsOverride;

  /// Searches for songs. Tests replace this so nothing is fetched.
  Future<List<SongModel>> Function(String query)? searchOverride;

  Future<List<SongModel>> _radioSongs(String songId) async {
    try {
      final override = radioSongsOverride;
      if (override != null) return await override(songId).timeout(const Duration(seconds: 8));
      final page = await YtMusicNextClient.shared.radio(songId).timeout(const Duration(seconds: 8));
      return [
        for (final song in page.songs)
          if (page.infoFor(song.id)?.kind != TrackKind.podcast && page.infoFor(song.id)?.kind != TrackKind.userUpload)
            song,
      ];
    } catch (_) {
      return const [];
    }
  }

  /// Songs like [songId], from its radio (the seed first). Empty when the
  /// service cannot be reached.
  Future<List<SongModel>> radioFor(String songId) => _radioSongs(songId);

  Future<List<SongModel>> _search(String query) async {
    try {
      final search = searchOverride ?? _musicService.searchSongs;
      return await search(query).timeout(const Duration(seconds: 8));
    } catch (_) {
      return const [];
    }
  }

  /// The "Made for You" row. It is made fresh from what the listener plays: a
  /// few songs they play (picked by weight, differently each time) each give
  /// their radio, and the radios are woven together without what was just
  /// heard or is already liked. Nothing is built in: a listener with no plays
  /// and no introduction picks gets an empty row, which Home leaves out.
  ///
  /// [limit] is how many songs to give: 10 for the Home row, more for its page
  /// (which also starts from more songs and allows a few more by one artist).
  Future<List<SongModel>> getQuickPicks({int limit = MadeForYouPlanner.limit}) async {
    final wide = limit > MadeForYouPlanner.limit;
    final history = await _storageService.loadHistory();
    final favorites = await _storageService.loadFavorites();
    final profile = await _storageService.loadOnboardingProfile();
    final counts = await _storageService.loadPlayCounts();
    final blocklist = await _storageService.loadBlocklist();

    final seeds = MadeForYouPlanner.pickSeeds(
      history: history,
      favorites: favorites,
      mostPlayed: counts.top(10),
      playCount: counts.countOf,
      random: _random,
      count: wide ? MadeForYouPlanner.seedCount * 2 : MadeForYouPlanner.seedCount,
      blocklist: blocklist,
    );
    final exclude = {
      for (final seed in seeds) seed.id,
      for (final song in history.take(MadeForYouPlanner.justHeard)) song.id,
      for (final song in favorites) song.id,
      ...blocklist.songIds,
    };

    var picks = const <SongModel>[];
    if (seeds.isNotEmpty) {
      final radios = await Future.wait(seeds.map((seed) => _radioSongs(seed.id)));
      picks = MadeForYouPlanner.compose(
        sources: radios,
        exclude: exclude,
        isUsable: _isUsable,
        max: limit,
        perArtist: wide ? MadeForYouPlanner.perArtistCap + 1 : MadeForYouPlanner.perArtistCap,
        blocklist: blocklist,
      );
    }

    if (picks.length < (limit < MadeForYouPlanner.enough ? limit : MadeForYouPlanner.enough)) {
      final queries = MadeForYouPlanner.fallbackQueries(seeds: seeds, profile: profile);
      if (queries.isNotEmpty) {
        final found = await Future.wait(queries.map(_search));
        picks = MadeForYouPlanner.compose(
          sources: [picks, ...found],
          exclude: exclude,
          isUsable: _isUsable,
          max: limit,
          blocklist: blocklist,
        );
      }
    }
    DebugLogService().network(
      'MadeForYou',
      '${picks.length} picks from ${seeds.length} starting songs',
    );
    return picks;
  }

  bool _isUsable(SongModel song) =>
      song.id.trim().isNotEmpty && song.title.trim().isNotEmpty && song.duration.inSeconds > 0;

  int _recommendationScore(SongModel song, Set<String> recentIds) {
    var score = 0;

    // 1. Favorites
    if (song.isFavorite) {
      score += favoriteWeight;
    }

    // 2. Recently played penalty to avoid immediate repeats
    if (recentIds.contains(song.id)) {
      score += recentPenalty;
    }

    // 3. Downloaded tracks are preferred for instant playback
    if (song.isDownloaded) {
      score += downloadedBonus;
    }

    // 4. Newer additions get a small boost
    try {
      final added = song.dateAdded;
      if (added != null) {
        final age = DateTime.now().difference(added).inDays;
        if (age <= 7) {
          score += newReleaseBonus; // within a week
        } else if (age <= 30) {
          score += (newReleaseBonus ~/ 2);
        }
      }
    } catch (_) {}

    // 5. Shorter tracks sometimes boost discovery velocity (small heuristic)
    final durSec = song.duration.inSeconds;
    if (durSec > 0 && durSec <= 180) {
      score += 2;
    }

    // 6. Artist affinity: if user favorites/history contain same artist, boost
    // This is an optimistic check — load in-memory favorites is cheap when cached.
    // To avoid blocking, rely on _storageService cached prefs in common callers.
    try {
      // If user has favorited the track, give small artist affinity boost
      if (song.isFavorite) {
        score += (artistAffinityBonus ~/ 2);
      }
    } catch (_) {}

    return score;
  }

  /// Get anchor artist name for "Similar To" section
  Future<String> getAnchorArtist() async {
    final history = await _storageService.loadHistory();
    final favorites = await _storageService.loadFavorites();

    final artistCounts = <String, int>{};
    for (final s in favorites) {
      artistCounts[s.artist] = (artistCounts[s.artist] ?? 0) + 3;
    }
    for (final s in history) {
      artistCounts[s.artist] = (artistCounts[s.artist] ?? 0) + 1;
    }

    if (artistCounts.isNotEmpty) {
      final sorted = artistCounts.entries.toList()
        ..sort((a, b) => b.value.compareTo(a.value));
      return sorted.first.key;
    }

    return 'Maki';
  }

  /// Get tracks for "Similar To [Artist]" section
  Future<List<SongModel>> getSimilarToArtist(String artistName) async {
    try {
      final searchResults = await _musicService.searchSongs('$artistName popular hits');
      if (searchResults.isNotEmpty) {
        return searchResults.take(6).toList();
      }
    } catch (_) {}

    return MusicService().curatedTracks.take(6).toList();
  }

  /// Get current fresh finds from live search. The fallback is intentionally
  /// generic because static IDs must not be presented as new releases.
  ///
  /// [limit] is 8 for the Home row. A longer page also asks a second search so
  /// there is enough to fill it, and takes a few songs at most from one artist.
  Future<List<SongModel>> getNewReleases({int limit = 8}) async {
    final blocklist = await _storageService.loadBlocklist();
    if (limit <= 8) {
      try {
        final releases = await _search('new music releases 2026');
        return releases
            .where((s) => _isUsable(s) && !blocklist.isSongBlocked(s))
            .take(limit)
            .toList();
      } catch (_) {
        return [];
      }
    }
    final found = await Future.wait([
      _search('new music releases 2026'),
      _search('new songs this week'),
    ]);
    return MadeForYouPlanner.compose(
      sources: found,
      isUsable: _isUsable,
      max: limit,
      perArtist: 3,
      blocklist: blocklist,
    );
  }

  /// Dynamic Smart Radio Next Track Selector:
  /// Generates the next song based on artist affinity, related queries, and randomized taste bias.
  Future<SongModel?> getNextRecommendedTrack({
    required SongModel currentSong,
    required List<SongModel> currentQueue,
  }) async {
    DebugLogService().player(
      'RecommendationEngine',
      'Calculating Smart Radio next track for "${currentSong.title}" (${currentSong.artist})',
    );

    final queueIds = currentQueue.map((s) => s.id).toSet();
    final blocklist = await _storageService.loadBlocklist();
    final candidatePool = <SongModel>[];

    // 1. Try querying similar tracks from current artist
    try {
      final similarTracks = await _musicService.searchSongs('${currentSong.artist} similar music');
      for (final t in similarTracks) {
        if (!queueIds.contains(t.id) &&
            t.id != currentSong.id &&
            !blocklist.isSongBlocked(t)) {
          candidatePool.add(t);
        }
      }
    } catch (e) {
      DebugLogService().player('RecommendationEngine', 'Similar track search failed: $e');
    }

    // 2. If pool is sparse, pick from user favorites or history with same artist/vibe
    if (candidatePool.isEmpty) {
      final favorites = await _storageService.loadFavorites();
      final history = await _storageService.loadHistory();
      final combined = [...favorites, ...history];

      for (final s in combined) {
        if (!queueIds.contains(s.id) &&
            s.id != currentSong.id &&
            !blocklist.isSongBlocked(s)) {
          candidatePool.add(s);
        }
      }
    }

    // 3. Fallback to curated tracks not currently in queue
    if (candidatePool.isEmpty) {
      for (final s in MusicService().curatedTracks) {
        if (!queueIds.contains(s.id) &&
            s.id != currentSong.id &&
            !blocklist.isSongBlocked(s)) {
          candidatePool.add(s);
        }
      }
    }

    // 4. If all curated tracks are in queue, pick any curated track other than currentSong
    if (candidatePool.isEmpty) {
      for (final s in MusicService().curatedTracks) {
        if (s.id != currentSong.id && !blocklist.isSongBlocked(s)) {
          candidatePool.add(s);
        }
      }
    }

    // 5. Ultimate fallback: if only 1 unblocked song exists, return it
    if (candidatePool.isEmpty && MusicService().curatedTracks.isNotEmpty) {
      final fallback = MusicService()
          .curatedTracks
          .where((s) => !blocklist.isSongBlocked(s))
          .firstOrNull;
      if (fallback != null) candidatePool.add(fallback);
    }

    if (candidatePool.isNotEmpty) {
      // Compute recent IDs to penalize repeats
      final history = await _storageService.loadHistory();
      final recentIds = history.take(12).map((s) => s.id).toSet();

      // Rank candidates by score
      candidatePool.sort((a, b) => _recommendationScore(b, recentIds).compareTo(_recommendationScore(a, recentIds)));

      // Weighted pick among top candidates to keep freshness with some randomness
      final top = candidatePool.take(12).toList();
      final weights = top.map((s) => (_recommendationScore(s, recentIds) + 100).clamp(1, 1000)).toList();
      final totalWeight = weights.fold<int>(0, (p, e) => p + e);
      var r = _random.nextInt(totalWeight);
      for (var i = 0; i < top.length; i++) {
        r -= weights[i];
        if (r < 0) {
          final picked = top[i];
          DebugLogService().player(
            'RecommendationEngine',
            'Smart Radio picked: "${picked.title}" by ${picked.artist}',
          );
          return picked;
        }
      }

      // Fallback deterministic choice
      final picked = top.first;
      DebugLogService().player(
        'RecommendationEngine',
        'Smart Radio picked (fallback): "${picked.title}" by ${picked.artist}',
      );
      return picked;
    }

    return null;
  }
}
