import 'dart:async';

import '../models/artist_hit.dart';
import '../models/artist_profile.dart';
import '../models/song_model.dart';
import 'artist_key.dart';
import 'debug_log_service.dart';
import 'genre_catalog.dart';
import 'music_service.dart';
import 'priority_artists.dart';
import 'yt_music_next_client.dart';

/// An artist offered in the introduction: a name, and one of their songs, which
/// is how the artist's page is found later.
class ArtistChoice {
  const ArtistChoice({
    required this.name,
    required this.sampleSongId,
    this.browseId,
    this.photoUrl,
    this.audience,
    this.seeded = false,
  });

  /// A choice taken straight from an artist search: it already carries the
  /// artist's page id, portrait and audience.
  factory ArtistChoice.fromHit(ArtistHit hit) => ArtistChoice(
        name: hit.name,
        sampleSongId: '',
        browseId: hit.browseId,
        photoUrl: hit.photoUrl,
        audience: ArtistPickService.audienceLabel(hit.audience),
      );

  final String name;
  final String sampleSongId;

  /// The artist's page id, when already known.
  final String? browseId;
  final String? photoUrl;
  final String? audience;

  /// One of the artists the app ships with, whose page id came with it rather
  /// than from a search; it may have gone stale, so it is checked when used.
  final bool seeded;

  String get key => primaryArtistKey(name);
}

/// What an artist's row shows beside their name: a portrait and how many
/// people listen. Either may be missing; the row still works without them.
class ArtistCardDetails {
  const ArtistCardDetails({this.photoUrl, this.audience});

  static const none = ArtistCardDetails();

  /// A square portrait.
  final String? photoUrl;

  /// "68.1M monthly listeners".
  final String? audience;

  bool get isEmpty => (photoUrl == null || photoUrl!.isEmpty) && (audience == null || audience!.isEmpty);
}

/// Runs at most [limit] jobs at once; the rest wait their turn in order.
class _Gate {
  _Gate(this.limit);

  final int limit;
  int _running = 0;
  final _waiting = <Completer<void>>[];

  Future<T> run<T>(Future<T> Function() job) async {
    if (_running >= limit) {
      final turn = Completer<void>();
      _waiting.add(turn);
      await turn.future;
    } else {
      _running++;
    }
    try {
      return await job();
    } finally {
      if (_waiting.isNotEmpty) {
        _waiting.removeAt(0).complete();
      } else {
        _running--;
      }
    }
  }
}

/// Finds artists for the introduction by searching songs and grouping them by
/// who made them, since the search returns songs, not artists. Choosing one
/// then needs the artist's page id, which comes from the service on request.
class ArtistPickService {
  ArtistPickService({
    Future<List<SongModel>> Function(String query)? search,
    Future<String?> Function(String videoId)? artistId,
    Future<ArtistProfile> Function(String browseId)? profile,
    Future<List<ArtistHit>> Function(String query)? artistSearch,
    this.priorityArtists = PriorityArtists.all,
  })  : _search = search ?? ((query) => MusicService().searchSongs(query)),
        _artistSearch = artistSearch ?? ((query) => YtMusicNextClient.shared.searchArtists(query)),
        _artistId = artistId ?? ((id) => YtMusicNextClient.shared.seedArtistId(id)),
        _profile = profile ?? ((id) => YtMusicNextClient.shared.artistProfile(id));

  final Future<List<SongModel>> Function(String query) _search;
  final Future<String?> Function(String videoId) _artistId;
  final Future<ArtistProfile> Function(String browseId) _profile;
  final Future<List<ArtistHit>> Function(String query) _artistSearch;

  /// The artists offered first (none turns that off).
  final List<PriorityArtist> priorityArtists;

  /// Searches run for the priority artists, a few at a time.
  final _searchGate = _Gate(4);

  /// Artist-page ids found so far, by artist key, so following an artist later
  /// does not look them up again.
  final Map<String, String> _ids = {};

  /// Row details by artist key; one request per artist however often asked.
  final Map<String, Future<ArtistCardDetails>> _details = {};

  /// A few at a time, so a screenful of rows does not flood the service.
  final _gate = _Gate(3);

  static const timeout = Duration(seconds: 8);

  /// Artists matching what was typed: those whose name contains it come first.
  Future<List<ArtistChoice>> search(String query, {int limit = 12}) async {
    final text = query.trim();
    if (text.isEmpty) return const [];
    final songs = await _guarded(() => _search(text));
    return choicesFrom(songs, prefer: text, limit: limit);
  }

  /// Artists to start from for the picked [genreNames], taking turns between
  /// genres so each is represented.
  Future<List<ArtistChoice>> suggest(List<String> genreNames, {int limit = 15}) async {
    final queries = [
      for (final name in genreNames.take(4))
        if (GenreCatalog.byName(name) != null) GenreCatalog.byName(name)!.query,
    ];
    if (queries.isEmpty) queries.add('popular music artists 2026');
    final lists = await Future.wait([for (final q in queries) _guarded(() => _search(q))]);

    // One song from each list in turn, so the first genre does not crowd out the rest.
    final mixed = <SongModel>[];
    final longest = lists.fold<int>(0, (a, l) => l.length > a ? l.length : a);
    for (var i = 0; i < longest; i++) {
      for (final list in lists) {
        if (i < list.length) mixed.add(list[i]);
      }
    }
    return choicesFrom(mixed, limit: limit);
  }

  /// Every priority artist as a choice, named ones first, at once: names and
  /// page ids ship with the app, so nothing is fetched. An artist with no
  /// shipped id is still offered and found by name when needed.
  List<ArtistChoice> seeded({int? limit}) {
    final picks = PriorityArtists.forOnboarding(limit: limit ?? priorityArtists.length, list: priorityArtists);
    return [
      for (final p in picks) ArtistChoice(name: p.name, sampleSongId: '', browseId: p.browseId, seeded: true),
    ];
  }

  /// Starts loading the portraits of [choices] in the background (a few at a
  /// time, each once), and calls [onPortrait] with each address as it arrives.
  Future<void> prefetch(Iterable<ArtistChoice> choices, {void Function(String url)? onPortrait}) {
    return Future.wait([
      for (final c in choices)
        details(c).then((d) {
          final url = d.photoUrl;
          if (url != null && url.isNotEmpty) onPortrait?.call(url);
        }),
    ]);
  }

  /// The priority artists as choices, named ones first. Each is found with the
  /// artist search, keeping the result whose name really is theirs; when that
  /// search finds nobody, a song search is tried and a song really by them
  /// leads to the artist. One that is not found is left out; the rest keep
  /// their order.
  Future<List<ArtistChoice>> priority({int limit = 12}) async {
    final picks = PriorityArtists.forOnboarding(limit: limit, list: priorityArtists);
    final found = await Future.wait([for (final p in picks) _searchGate.run(() => _findPriority(p))]);
    return [for (final c in found) ?c];
  }

  Future<ArtistChoice?> _findPriority(PriorityArtist artist) async {
    try {
      final hits = await _artistSearch(artist.name).timeout(timeout);
      final hit = PriorityArtists.pickHit(artist, hits);
      if (hit != null) {
        _ids[primaryArtistKey(hit.name)] = hit.browseId;
        return ArtistChoice.fromHit(hit);
      }
    } catch (e) {
      DebugLogService().network('ArtistPick', 'Artist search failed (${e.runtimeType})');
    }
    final songs = await _guarded(() => _search(artist.name));
    for (final song in songs) {
      if (song.id.isEmpty || !PriorityArtists.matches(artist, song.artist)) continue;
      return ArtistChoice(name: artist.name, sampleSongId: song.id);
    }
    return null;
  }

  /// [priority] artists first, then [others] not already among them.
  static List<ArtistChoice> withPriorityFirst(List<ArtistChoice> priority, List<ArtistChoice> others) {
    final seen = {for (final c in priority) c.key};
    return [
      ...priority,
      for (final c in others)
        if (seen.add(c.key)) c,
    ];
  }

  /// The artist-page id for [choice], or null when the service gives none in time.
  Future<String?> resolveId(ArtistChoice choice) async {
    final known = _ids[choice.key];
    if (known != null) return known;
    final given = choice.browseId;
    if (given != null && given.isNotEmpty) return given;
    if (choice.seeded && choice.sampleSongId.isEmpty) {
      try {
        await _detailsByName(choice);
      } catch (_) {
        // Not found in time: left unfollowed rather than blocking the rest.
      }
      return _ids[choice.key];
    }
    if (choice.sampleSongId.isEmpty) return null;
    try {
      final id = await _artistId(choice.sampleSongId).timeout(timeout);
      if (id == null || id.isEmpty) return null;
      return _ids[choice.key] = id;
    } catch (e) {
      DebugLogService().network('ArtistPick', 'No artist id for "${choice.name}" (${e.runtimeType})');
      return null;
    }
  }

  /// The portrait and audience for [choice]'s row. Never throws: an artist whose
  /// page cannot be read gets [ArtistCardDetails.none], and is not retried.
  Future<ArtistCardDetails> details(ArtistChoice choice) => _details.putIfAbsent(choice.key, () => _loadDetails(choice));

  Future<ArtistCardDetails> _loadDetails(ArtistChoice choice) {
    // Taken from an artist search: the row already has all it needs.
    if (choice.photoUrl != null && choice.photoUrl!.isNotEmpty) {
      return Future.value(ArtistCardDetails(photoUrl: choice.photoUrl, audience: choice.audience));
    }
    return _gate.run(() async {
      try {
        final id = await resolveId(choice);
        if (id != null) {
          try {
            final page = await _profile(id).timeout(timeout);
            return ArtistCardDetails(photoUrl: page.portraitUrl(240), audience: audienceLabel(page.monthlyAudience));
          } catch (e) {
            DebugLogService().network('ArtistPick', 'Page of "${choice.name}" unreadable (${e.runtimeType})');
            if (!choice.seeded) return ArtistCardDetails.none;
          }
        }
        // A shipped id that no longer works: find the artist by name instead.
        return choice.seeded ? await _detailsByName(choice) : ArtistCardDetails.none;
      } catch (e) {
        DebugLogService().network('ArtistPick', 'No details for "${choice.name}" (${e.runtimeType})');
        return ArtistCardDetails.none;
      }
    });
  }

  Future<ArtistCardDetails> _detailsByName(ArtistChoice choice) async {
    final hits = await _artistSearch(choice.name).timeout(timeout);
    for (final hit in hits) {
      if (hit.browseId.isNotEmpty && primaryArtistKey(hit.name) == choice.key) {
        _ids[choice.key] = hit.browseId;
        return ArtistCardDetails(photoUrl: hit.photoUrl, audience: audienceLabel(hit.audience));
      }
    }
    return ArtistCardDetails.none;
  }

  /// "68.1M monthly audience" as "68.1M monthly listeners"; anything else as it came,
  /// and nothing for an empty answer.
  static String? audienceLabel(String? raw) {
    final text = raw?.trim();
    if (text == null || text.isEmpty) return null;
    final match = RegExp(r'^([\d.,]+\s?[KMB]?)\s+monthly\s+audience$', caseSensitive: false).firstMatch(text);
    return match == null ? text : '${match.group(1)} monthly listeners';
  }

  Future<List<SongModel>> _guarded(Future<List<SongModel>> Function() fetch) async {
    try {
      return await fetch().timeout(timeout);
    } catch (e) {
      DebugLogService().network('ArtistPick', 'Search failed (${e.runtimeType})');
      return const [];
    }
  }

  /// One choice per artist, in order of first appearance, from [songs]. Names
  /// are tidied (a trailing "- Topic" or "VEVO" is dropped). With [prefer], artists
  /// whose name contains it come first, the rest after in their order. Artists
  /// whose key is in [exclude] are left out.
  static List<ArtistChoice> choicesFrom(
    List<SongModel> songs, {
    String? prefer,
    Set<String> exclude = const {},
    int limit = 12,
  }) {
    final seen = <String>{...exclude};
    final choices = <ArtistChoice>[];
    for (final song in songs) {
      if (song.id.isEmpty) continue;
      final name = tidyName(song.artist.split(',').first);
      if (name.isEmpty) continue;
      final key = primaryArtistKey(name);
      if (!seen.add(key)) continue;
      choices.add(ArtistChoice(name: name, sampleSongId: song.id));
    }

    final wanted = prefer?.trim().toLowerCase();
    if (wanted != null && wanted.isNotEmpty) {
      final matching = [for (final c in choices) if (c.key.contains(wanted)) c];
      final rest = [for (final c in choices) if (!c.key.contains(wanted)) c];
      return [...matching, ...rest].take(limit).toList();
    }
    return choices.take(limit).toList();
  }

  /// [raw] without the suffixes video channels add to an artist's name.
  static String tidyName(String raw) {
    var name = raw.trim();
    name = name.replaceAll(RegExp(r'\s*-\s*Topic$', caseSensitive: false), '');
    name = name.replaceAll(RegExp(r'\s*VEVO$', caseSensitive: false), '');
    name = name.replaceAll(RegExp(r'\s*\(Official\)$', caseSensitive: false), '');
    return name.trim();
  }
}
