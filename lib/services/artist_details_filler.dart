import '../models/artist_hit.dart';
import '../models/artist_profile.dart';
import '../models/followed_artist.dart';
import 'artist_key.dart';
import 'artist_pick_service.dart';
import 'debug_log_service.dart';
import 'yt_music_next_client.dart';

/// Finds the portrait and the audience of artists the listener already follows
/// (or plays most), for those saved without them: artists picked in the
/// introduction are saved by name and id only.
///
/// Never throws: an artist who cannot be read gets [ArtistCardDetails.none].
class ArtistDetailsFiller {
  ArtistDetailsFiller({
    Future<ArtistProfile> Function(String browseId)? profile,
    Future<List<ArtistHit>> Function(String query)? search,
  }) : _profile =
           profile ?? ((id) => YtMusicNextClient.shared.artistProfile(id)),
       _search =
           search ?? ((query) => YtMusicNextClient.shared.searchArtists(query));

  final Future<ArtistProfile> Function(String browseId) _profile;
  final Future<List<ArtistHit>> Function(String query) _search;

  static const timeout = Duration(seconds: 8);

  /// Answers by artist key, so one name is looked up once while it works.
  final Map<String, ArtistCardDetails> _byName = {};

  /// From the artist's own page; if that cannot be read, by searching the name.
  Future<ArtistCardDetails> forFollowed(FollowedArtist artist) async {
    final details = await byBrowseId(artist.browseId, nameHint: artist.name);
    if (!details.isEmpty) return details;
    return byName(artist.name);
  }

  /// Reads portrait and audience for [browseId] using [_profile]. Never throws.
  Future<ArtistCardDetails> byBrowseId(
    String browseId, {
    int portraitSize = 400,
    String? nameHint,
  }) async {
    if (browseId.isEmpty) return ArtistCardDetails.none;
    try {
      final page = await _profile(browseId).timeout(timeout);
      return ArtistCardDetails(
        photoUrl: page.portraitUrl(portraitSize),
        audience: ArtistPickService.audienceLabel(page.monthlyAudience),
      );
    } catch (e) {
      DebugLogService().network(
        'ArtistDetails',
        'Page of "${nameHint ?? browseId}" unreadable (${e.runtimeType})',
      );
      return ArtistCardDetails.none;
    }
  }

  static String _normalizedToken(String raw) {
    return raw
        .toLowerCase()
        .replaceAll(RegExp(r'\s*-\s*topic$'), '')
        .replaceAll(RegExp(r'\s*(official|vevo|music)$'), '')
        .replaceAll(RegExp(r'[^\p{L}\p{N}\s]+', unicode: true), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }

  /// By searching for the name: exact [primaryArtistKey] match first, then
  /// normalized suffix/punctuation fallback (e.g. "- Topic" or "Official").
  Future<ArtistCardDetails> byName(String name) async {
    final key = primaryArtistKey(name);
    if (key.isEmpty) return ArtistCardDetails.none;
    final known = _byName[key];
    if (known != null) return known;
    try {
      final hits = await _search(name).timeout(timeout);
      for (final hit in hits) {
        if (hit.browseId.isEmpty || primaryArtistKey(hit.name) != key) continue;
        final details = ArtistCardDetails(
          photoUrl: hit.photoUrl,
          audience: ArtistPickService.audienceLabel(hit.audience),
        );
        if (!details.isEmpty) _byName[key] = details;
        return details;
      }
      final cleanTarget = _normalizedToken(name);
      if (cleanTarget.isNotEmpty) {
        for (final hit in hits) {
          if (hit.browseId.isEmpty) continue;
          final cleanHit = _normalizedToken(hit.name);
          final closeMatch = cleanHit == cleanTarget ||
              (cleanTarget.length >= 4 &&
                  (cleanHit.startsWith('$cleanTarget ') ||
                      cleanTarget.startsWith('$cleanHit ')));
          if (!closeMatch) continue;
          final details = ArtistCardDetails(
            photoUrl: hit.photoUrl,
            audience: ArtistPickService.audienceLabel(hit.audience),
          );
          if (!details.isEmpty) {
            _byName[key] = details;
            return details;
          }
        }
      }
      return ArtistCardDetails.none;
    } catch (e) {
      DebugLogService().network(
        'ArtistDetails',
        'No search answer for "$name" (${e.runtimeType})',
      );
      return ArtistCardDetails.none;
    }
  }
}
