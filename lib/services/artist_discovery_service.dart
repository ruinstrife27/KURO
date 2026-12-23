import '../models/artist_hit.dart';
import '../models/artist_profile.dart';
import '../models/artist_suggestion.dart';
import '../models/blocked_content.dart';
import '../models/followed_artist.dart';
import '../models/song_model.dart';
import 'artist_key.dart';
import 'artist_pick_service.dart';
import 'artist_recommend_weights.dart';
import 'artist_recommender.dart';
import 'debug_log_service.dart';
import 'music_service.dart';
import 'priority_artists.dart';
import 'storage_service.dart';
import 'taste_profile.dart';
import 'yt_music_next_client.dart';

/// Finds "Artists you might like": looks up the listener's top artists, asks
/// the service who is similar to each, and ranks the answers.
///
/// The answer is saved for [cacheTtl] and reused while the listener's top
/// artists stay the same, so opening the app costs no requests most of the time.
class ArtistDiscoveryService {
  ArtistDiscoveryService({
    YtMusicNextClient? client,
    StorageService? storage,
    this.weights = const ArtistRecommendWeights(),
    DateTime Function()? clock,
    Future<List<SongModel>> Function(String query)? search,
    Future<List<ArtistHit>> Function(String query)? artistSearch,
    this.priority = PriorityArtists.all,
  })  : _client = client ?? YtMusicNextClient.shared,
        _storage = storage ?? StorageService(),
        _clock = clock ?? DateTime.now,
        _search = search ?? ((query) => MusicService().searchSongs(query)),
        _artistSearch = artistSearch ?? ((query) => (client ?? YtMusicNextClient.shared).searchArtists(query));

  static const cacheTtl = Duration(hours: 2);

  /// Suggestions whose own similar artists [expand] reads.
  static const expandSeeds = 8;

  /// The weight given to a suggestion when it stands in for a seed in
  /// [expand]: less than a real seed, which is an artist the listener plays.
  static const relatedWeight = 0.5;

  /// Most artists [expand] adds from similar artists.
  static const maxRelated = 30;

  /// Genres [expand] searches, and the artists it takes from each.
  static const maxGenres = 3;
  static const perGenre = 6;

  /// How long the built cards for priority artists are reused.
  static const priorityTtl = Duration(days: 7);

  /// The artists led with while the listener is new (none turns this off).
  final List<PriorityArtist> priority;
  final Future<List<SongModel>> Function(String query) _search;
  final Future<List<ArtistHit>> Function(String query) _artistSearch;

  final YtMusicNextClient _client;
  final StorageService _storage;
  final ArtistRecommendWeights weights;
  final DateTime Function() _clock;

  /// The seeds the listener's library gives, without the skip history. Cheap
  /// and synchronous; used to notice that the taste has changed.
  static String tasteSignature({
    required Iterable<SongModel> favorites,
    required Iterable<SongModel> history,
    Iterable<FollowedArtist> followed = const [],
    int rotation = 0,
    BlocklistSnapshot? blocklist,
  }) {
    final taste = _taste(favorites, history, followed, const {});
    return ArtistRecommender.signature(
      ArtistRecommender.pickSeeds(
        favorites: favorites,
        history: history,
        taste: taste,
        followed: followed,
        rotation: rotation,
        blocklist: blocklist,
      ),
    );
  }

  /// A number that changes once a day, so the seeds that rotate do.
  int get _rotation => _clock().difference(DateTime(2026)).inDays;

  /// [tasteSignature] plus how much of the priority boost is left, so the list is
  /// made again when the boost has faded a step.
  String signatureFor({
    required Iterable<SongModel> favorites,
    required Iterable<SongModel> history,
    Iterable<FollowedArtist> followed = const [],
    BlocklistSnapshot? blocklist,
  }) {
    final base = tasteSignature(
      favorites: favorites,
      history: history,
      followed: followed,
      rotation: _rotation,
      blocklist: blocklist,
    );
    return priority.isEmpty ? base : '$base#p${PriorityArtists.bucket(history.length + favorites.length)}';
  }

  static TasteProfile _taste(
    Iterable<SongModel> favorites,
    Iterable<SongModel> history,
    Iterable<FollowedArtist> followed,
    Map<String, int> skips,
  ) =>
      TasteProfile.fromLibrary(
        favorites: favorites,
        history: history,
        skips: skips,
        followedKeys: [for (final a in followed) primaryArtistKey(a.name)],
      );

  /// Suggestions for the listener: artists close to the ones they play, with the
  /// priority artists (see [PriorityArtists]) boosted in the ranking and filling
  /// the row between them while the listener's history is small. Empty when
  /// there is neither history nor a priority artist to offer. [force] skips the
  /// saved list. When nothing can be fetched (offline), the saved list is
  /// returned, however old.
  Future<List<ArtistSuggestion>> load({
    required Iterable<SongModel> favorites,
    required Iterable<SongModel> history,
    Iterable<FollowedArtist> followed = const [],
    bool force = false,
  }) async {
    final plays = history.length + favorites.length;
    final boosts = priority.isEmpty ? const <String, double>{} : PriorityArtists.boostsByKey(plays, list: priority);
    final skips = (await _storage.loadSkipMemory()).activeCounts(_clock());
    final blocklist = await _storage.loadBlocklist();
    final taste = _taste(favorites, history, followed, skips);

    final similar = withoutKnown(
      await _similarArtists(
        favorites: favorites,
        history: history,
        followed: followed,
        taste: taste,
        boosts: boosts,
        plays: plays,
        force: force,
        blocklist: blocklist,
      ),
      favorites: favorites,
      history: history,
      followed: followed,
      blocklist: blocklist,
    );
    return _withFill(similar, boosts, plays, taste, followed, blocklist);
  }

  /// More artists than [load] gave, for "Find more artists": the artists
  /// similar to the first [expandSeeds] of [current] (a second step outward from
  /// what the listener plays), then a few artists from each genre the listener
  /// picked in the introduction. Artists already in [current], followed, or
  /// known to the listener are left out. Nothing is saved; a failed lookup just
  /// adds nothing.
  Future<List<ArtistSuggestion>> expand({
    required List<ArtistSuggestion> current,
    required Iterable<SongModel> favorites,
    required Iterable<SongModel> history,
    Iterable<FollowedArtist> followed = const [],
  }) async {
    final taste = _taste(favorites, history, followed, const {});
    final blocklist = await _storage.loadBlocklist();
    final haveIds = {for (final s in current) s.browseId};
    final haveKeys = {for (final s in current) primaryArtistKey(s.name)};
    final followedKeys = {for (final a in followed) primaryArtistKey(a.name)};
    bool isNew(String browseId, String name) {
      final key = primaryArtistKey(name);
      return browseId.isNotEmpty &&
          key.isNotEmpty &&
          !haveIds.contains(browseId) &&
          !haveKeys.contains(key) &&
          !followedKeys.contains(key) &&
          !blocklist.isArtistBlocked(name: name, browseId: browseId) &&
          (taste.artistAffinity[key] ?? 0) < weights.knownCutoff;
    }

    // 1. Who is similar to the suggestions themselves.
    final seeds = [
      for (final s in current.where((s) => s.topic == null).take(expandSeeds))
        if (!blocklist.isArtistBlocked(name: s.name, browseId: s.browseId))
          ListenedArtist(
            key: primaryArtistKey(s.name),
            name: s.name,
            songId: '',
            weight: relatedWeight,
            browseId: s.browseId,
          ),
    ];
    final similarBySeed = <String, List<SimilarArtist>>{};
    await Future.wait([for (final seed in seeds) _similarOfSuggestion(seed, similarBySeed)]);
    final related = [
      for (final s in ArtistRecommender.rank(
        seeds: seeds,
        similarBySeed: similarBySeed,
        taste: taste,
        weights: weights,
        blocklist: blocklist,
      ))
        if (isNew(s.browseId, s.name)) s.asRelated(),
    ].take(maxRelated).toList();

    // 2. A few artists from each genre the listener picked.
    final profile = await _storage.loadOnboardingProfile();
    final genres = profile.genres.take(maxGenres).toList();
    final found = await Future.wait([for (final genre in genres) _genreArtists(genre)]);
    final seen = {for (final s in related) s.browseId};
    final fromGenres = <ArtistSuggestion>[];
    for (var i = 0; i < genres.length; i++) {
      var taken = 0;
      for (final hit in found[i]) {
        if (taken >= perGenre) break;
        if (!isNew(hit.browseId, hit.name) || !seen.add(hit.browseId)) continue;
        taken++;
        fromGenres.add(ArtistSuggestion(
          name: hit.name,
          browseId: hit.browseId,
          becauseOf: '',
          thumbnailUrl: hit.photoUrl,
          audience: hit.audience,
          topic: genres[i],
        ));
      }
    }
    DebugLogService().network(
      'ArtistDiscovery',
      'Find more: ${related.length} similar, ${fromGenres.length} from ${genres.length} genres',
    );
    return [...related, ...fromGenres];
  }

  /// Adds [extras] (what [expand] found) to the saved list of suggestions, so
  /// they are still there after the app restarts or the list is read again.
  /// The list keeps its signature and its age. Does nothing when no list is
  /// saved or every one is already in it.
  Future<void> saveExtras(List<ArtistSuggestion> extras) async {
    if (extras.isEmpty) return;
    final saved = await _storage.loadArtistSuggestions();
    if (saved == null) return;
    final have = {for (final s in saved.items) s.browseId};
    final merged = [
      ...saved.items,
      for (final s in extras)
        if (have.add(s.browseId)) s,
    ];
    if (merged.length == saved.items.length) return;
    await _storage.saveArtistSuggestions(
      ArtistSuggestionCache(signature: saved.signature, savedAt: saved.savedAt, items: merged),
    );
  }

  Future<void> _similarOfSuggestion(ListenedArtist seed, Map<String, List<SimilarArtist>> out) async {
    try {
      final profile = await _client.artistProfile(seed.browseId!);
      out[seed.key] = profile.similar;
    } on Exception catch (e) {
      DebugLogService().network('ArtistDiscovery', 'Similar lookup failed (${e.runtimeType})');
    }
  }

  Future<List<ArtistHit>> _genreArtists(String genre) async {
    try {
      return await _artistSearch('$genre artists').timeout(const Duration(seconds: 8));
    } catch (e) {
      DebugLogService().network('ArtistDiscovery', 'Genre search failed (${e.runtimeType})');
      return const [];
    }
  }

  /// [suggestions] without the artists the listener has since come to know:
  /// played or favourited enough to count as known (see
  /// [ArtistRecommendWeights.knownCutoff]) or followed. The saved list is made
  /// for the taste at the time, so a suggestion played three times since would
  /// otherwise stay in the row. Cheap and synchronous.
  List<ArtistSuggestion> withoutKnown(
    List<ArtistSuggestion> suggestions, {
    required Iterable<SongModel> favorites,
    required Iterable<SongModel> history,
    Iterable<FollowedArtist> followed = const [],
    BlocklistSnapshot? blocklist,
  }) {
    if (suggestions.isEmpty) return suggestions;
    final taste = _taste(favorites, history, followed, const {});
    final kept = [
      for (final s in suggestions)
        if ((taste.artistAffinity[primaryArtistKey(s.name)] ?? 0) <
                weights.knownCutoff &&
            !(blocklist?.isArtistBlocked(name: s.name, browseId: s.browseId) ??
                false))
          s,
    ];
    return kept.length == suggestions.length ? suggestions : kept;
  }

  Future<List<ArtistSuggestion>> _withFill(
    List<ArtistSuggestion> similar,
    Map<String, double> boosts,
    int plays,
    TasteProfile taste,
    Iterable<FollowedArtist> followed,
    BlocklistSnapshot blocklist,
  ) async {
    if (boosts.isEmpty) return similar;
    final left = {
      for (final s in similar) primaryArtistKey(s.name),
      for (final a in followed) primaryArtistKey(a.name),
      for (final e in taste.artistAffinity.entries)
        if (e.value >= weights.knownCutoff) e.key,
      ...blocklist.artistKeys,
    };
    final fill = [
      for (final c in await _priorityCards(plays: plays, exclude: left))
        if (!blocklist.isArtistBlocked(name: c.name, browseId: c.browseId)) c,
    ];
    return PriorityArtists.blend(similar, fill, limit: weights.limit);
  }

  /// The artists similar to the listener's own, ranked.
  Future<List<ArtistSuggestion>> _similarArtists({
    required Iterable<SongModel> favorites,
    required Iterable<SongModel> history,
    required Iterable<FollowedArtist> followed,
    required TasteProfile taste,
    required Map<String, double> boosts,
    required int plays,
    required bool force,
    required BlocklistSnapshot blocklist,
  }) async {
    final seeds = ArtistRecommender.pickSeeds(
      favorites: favorites,
      history: history,
      taste: taste,
      followed: followed,
      weights: weights,
      rotation: _rotation,
      blocklist: blocklist,
    );
    if (seeds.isEmpty) return const [];

    final signature = priority.isEmpty
        ? ArtistRecommender.signature(seeds)
        : '${ArtistRecommender.signature(seeds)}#p${PriorityArtists.bucket(plays)}';
    final saved = await _storage.loadArtistSuggestions();
    final fresh = saved != null && saved.signature == signature && _clock().difference(saved.savedAt) < cacheTtl;
    if (!force && fresh) {
      return [
        for (final s in saved.items)
          if (!blocklist.isArtistBlocked(name: s.name, browseId: s.browseId)) s,
      ];
    }

    final ids = await _storage.loadArtistIds();
    final similarBySeed = <String, List<SimilarArtist>>{};
    await Future.wait([
      for (final seed in seeds) _similarTo(seed, ids, similarBySeed),
    ]);

    if (similarBySeed.isEmpty) {
      DebugLogService().network('ArtistDiscovery', 'No similar-artist lists could be fetched');
      return [
        for (final s in (saved?.items ?? const <ArtistSuggestion>[]))
          if (!blocklist.isArtistBlocked(name: s.name, browseId: s.browseId)) s,
      ];
    }

    await _storage.saveArtistIds(ids);
    final items = ArtistRecommender.rank(
      seeds: seeds,
      similarBySeed: similarBySeed,
      taste: taste,
      weights: weights,
      boosts: boosts,
      blocklist: blocklist,
    );
    await _storage.saveArtistSuggestions(
      ArtistSuggestionCache(signature: signature, savedAt: _clock(), items: items),
    );
    DebugLogService().network(
      'ArtistDiscovery',
      '${items.length} suggestions from ${similarBySeed.length}/${seeds.length} seed artists',
    );
    return items;
  }

  /// Cards for today's priority artists, from what was built before where
  /// possible. An artist whose page cannot be found or has no songs is left out.
  Future<List<ArtistSuggestion>> _priorityCards({required int plays, required Set<String> exclude}) async {
    final day = _clock().difference(DateTime(2026)).inDays;
    final picks = PriorityArtists.rowPicks(plays: plays, day: day, exclude: exclude, list: priority);
    if (picks.isEmpty) return const [];

    final saved = await _storage.loadPriorityCards();
    final fresh = saved != null && _clock().difference(saved.savedAt) < priorityTtl;
    final cards = <String, ArtistSuggestion>{
      if (fresh) for (final c in saved.items) primaryArtistKey(c.name): c,
    };
    final missing = [for (final p in picks) if (!cards.containsKey(p.key)) p];
    if (missing.isNotEmpty) {
      final ids = await _storage.loadArtistIds();
      await Future.wait([
        for (final p in missing)
          _buildCard(p, ids).then((card) {
            if (card != null) cards[p.key] = card;
          }),
      ]);
      await _storage.saveArtistIds(ids);
      await _storage.savePriorityCards(
        ArtistSuggestionCache(
          signature: 'priority',
          savedAt: fresh ? saved.savedAt : _clock(),
          items: cards.values.toList(),
        ),
      );
    }
    return [
      for (final p in picks)
        if (cards[p.key] != null) cards[p.key]!,
    ];
  }

  /// The artist-page id for [artist]: from the artist search where a result is
  /// really them, else through a song of theirs found by a song search.
  Future<String?> _findPageId(PriorityArtist artist) async {
    const limit = Duration(seconds: 8);
    try {
      final hit = PriorityArtists.pickHit(artist, await _artistSearch(artist.name).timeout(limit));
      if (hit != null) return hit.browseId;
    } catch (e) {
      DebugLogService().network('ArtistDiscovery', 'Artist search failed (${e.runtimeType})');
    }
    final songs = await _search(artist.name).timeout(limit);
    final match = songs.where((s) => s.id.isNotEmpty && PriorityArtists.matches(artist, s.artist)).firstOrNull;
    return match == null ? null : _client.seedArtistId(match.id);
  }

  Future<ArtistSuggestion?> _buildCard(PriorityArtist artist, Map<String, String> ids) async {
    try {
      var id = ids[artist.key];
      if (id == null) {
        id = await _findPageId(artist);
        if (id == null) return null;
      }
      final page = await _client.artistProfile(id);
      if (!ArtistRecommender.samePerson(artist.key, page.name) || page.topSongs.isEmpty) {
        ids.remove(artist.key);
        return null;
      }
      ids[artist.key] = id;
      return ArtistSuggestion(
        name: page.name,
        browseId: id,
        becauseOf: '',
        thumbnailUrl: page.portraitUrl(400),
        audience: ArtistPickService.audienceLabel(page.monthlyAudience),
      );
    } on Exception catch (e) {
      DebugLogService().network('ArtistDiscovery', 'No card for a priority artist (${e.runtimeType})');
      return null;
    }
  }

  /// Fills [out] for [seed] with its similar artists. A seed whose page cannot
  /// be found or fetched, or whose page turns out to be someone else's (a song
  /// uploaded by a fan channel), contributes nothing and its saved id is dropped.
  Future<void> _similarTo(ListenedArtist seed, Map<String, String> ids, Map<String, List<SimilarArtist>> out) async {
    try {
      var id = seed.browseId ?? ids[seed.key];
      if (id == null) {
        id = await _client.seedArtistId(seed.songId);
        if (id == null) return;
      }
      final profile = await _client.artistProfile(id);
      if (!ArtistRecommender.samePerson(seed.key, profile.name)) {
        ids.remove(seed.key);
        DebugLogService().network('ArtistDiscovery', 'Seed page belongs to a different artist; skipped');
        return;
      }
      ids[seed.key] = id;
      out[seed.key] = profile.similar;
    } on Exception catch (e) {
      DebugLogService().network('ArtistDiscovery', 'Lookup failed (${e.runtimeType})');
    }
  }
}
