import '../models/artist_profile.dart';
import '../models/followed_artist.dart';
import '../models/listening_stats.dart';
import '../models/year_wrapped.dart';
import 'artist_details_filler.dart';
import 'artist_key.dart';
import 'artist_pick_service.dart';
import 'storage_service.dart';

/// Resolves and caches artist portraits for Year Wrapped, Profile, and Recap
/// screens. Checks followed artists and disk caches first, then falls back to
/// cached artist browse IDs or artist search. Never throws.
class WrappedArtistResolver {
  WrappedArtistResolver({
    ArtistDetailsFiller? filler,
    StorageService? storage,
    Future<ArtistProfile> Function(String browseId)? profileLoader,
    DateTime Function()? clock,
  }) : _filler = filler ?? ArtistDetailsFiller(),
       _storage = storage ?? StorageService(),
       _profileLoader = profileLoader,
       _clock = clock ?? DateTime.now;

  final ArtistDetailsFiller _filler;
  final StorageService _storage;
  final Future<ArtistProfile> Function(String browseId)? _profileLoader;
  final DateTime Function() _clock;

  /// Resolves portraits for [artistNames] (matching by [primaryArtistKey]).
  /// Returns a map keyed by [primaryArtistKey] -> [CachedArtistPortrait].
  Future<Map<String, CachedArtistPortrait>> resolveForNames(
    Iterable<String> artistNames, {
    Iterable<FollowedArtist> followed = const [],
    Map<String, String> knownBrowseIds = const {},
  }) async {
    final now = _clock();
    final followedByKey = <String, FollowedArtist>{
      for (final f in followed)
        if (primaryArtistKey(f.name).isNotEmpty) primaryArtistKey(f.name): f,
    };

    final diskCache = await _storage.loadArtistPortraits();
    final artistIds = await _storage.loadArtistIds();
    var cacheChanged = false;
    var idsChanged = false;

    final result = <String, CachedArtistPortrait>{};
    final pending = <({String key, String name, String? browseId})>[];
    final seenKeys = <String>{};

    for (final rawName in artistNames) {
      final key = primaryArtistKey(rawName);
      if (key.isEmpty || !seenKeys.add(key)) continue;

      final follow = followedByKey[key];
      if (follow != null && follow.hasImage) {
        result[key] = CachedArtistPortrait(
          browseId: follow.browseId,
          photoUrl: follow.imageUrl,
          audience: follow.audience,
          cachedAtMs: now.millisecondsSinceEpoch,
        );
        continue;
      }

      final cached = diskCache[key];
      if (cached != null && cached.hasPhoto && cached.isFresh(now)) {
        result[key] = cached;
        continue;
      }

      final browseId =
          follow?.browseId ??
          knownBrowseIds[key] ??
          cached?.browseId ??
          artistIds[key];
      pending.add((key: key, name: follow?.name ?? rawName, browseId: browseId));
    }

    Future<void> resolveOne(
      ({String key, String name, String? browseId}) item,
    ) async {
      ArtistCardDetails details = ArtistCardDetails.none;
      String? resolvedBrowseId = item.browseId;

      if (resolvedBrowseId != null && resolvedBrowseId.isNotEmpty) {
        if (_profileLoader != null) {
          try {
            final page = await _profileLoader(
              resolvedBrowseId,
            ).timeout(ArtistDetailsFiller.timeout);
            final photo = page.portraitUrl(600);
            if (photo != null && photo.isNotEmpty) {
              details = ArtistCardDetails(
                photoUrl: photo,
                audience: ArtistPickService.audienceLabel(page.monthlyAudience),
              );
            }
          } catch (_) {
            // Fall through to name lookup below.
          }
        } else {
          details = await _filler.byBrowseId(
            resolvedBrowseId,
            portraitSize: 600,
            nameHint: item.name,
          );
        }
      }

      if (details.photoUrl == null || details.photoUrl!.isEmpty) {
        details = await _filler.byName(item.name);
      }

      final photo = details.photoUrl;
      if (photo == null || photo.isEmpty) {
        // Keep stale cached photo if offline/failed rather than showing nothing.
        final stale = diskCache[item.key];
        if (stale != null && stale.hasPhoto) result[item.key] = stale;
        return;
      }

      final portrait = CachedArtistPortrait(
        browseId: resolvedBrowseId,
        photoUrl: photo,
        audience: details.audience,
        cachedAtMs: now.millisecondsSinceEpoch,
      );
      result[item.key] = portrait;
      diskCache[item.key] = portrait;
      cacheChanged = true;
      if (resolvedBrowseId != null &&
          resolvedBrowseId.isNotEmpty &&
          artistIds[item.key] != resolvedBrowseId) {
        artistIds[item.key] = resolvedBrowseId;
        idsChanged = true;
      }
    }

    for (var i = 0; i < pending.length; i += 3) {
      await Future.wait([
        for (final item in pending.skip(i).take(3)) resolveOne(item),
      ]);
    }

    if (cacheChanged) await _storage.saveArtistPortraits(diskCache);
    if (idsChanged) await _storage.saveArtistIds(artistIds);
    return result;
  }

  /// Resolves portraits for a [YearWrappedSummary] and returns an updated copy.
  Future<YearWrappedSummary> hydrateWrapped(
    YearWrappedSummary summary, {
    Iterable<FollowedArtist> followed = const [],
  }) async {
    if (summary.topArtists.isEmpty) return summary;
    final resolved = await resolveForNames(
      [for (final a in summary.topArtists) a.name],
      followed: followed,
      knownBrowseIds: {
        for (final a in summary.topArtists)
          if (a.browseId != null && a.browseId!.isNotEmpty) a.key: a.browseId!,
      },
    );
    return summary.withArtistPortraits(resolved);
  }

  /// Convenience helper for [ArtistTime] lists (e.g. Profile & Recap).
  Future<Map<String, String>> resolveUrlsForArtists(
    Iterable<ArtistTime> artists, {
    Iterable<FollowedArtist> followed = const [],
  }) async {
    final map = await resolveForNames(
      [for (final a in artists) a.name],
      followed: followed,
    );
    return {
      for (final e in map.entries)
        if (e.value.hasPhoto) e.key: e.value.photoUrl!,
    };
  }
}
