import 'package:flutter/material.dart';

import '../models/followed_artist.dart';
import '../models/personal_mood.dart';
import '../models/song_model.dart';
import 'artist_key.dart';
import 'artist_recommender.dart';
import 'genre_catalog.dart';
import 'mood_catalog.dart';
import 'taste_profile.dart';

/// Decides which Moods & Moments tiles a listener sees, in which order, and
/// what each one is built from. Pure: no network, no storage, no clock (the
/// caller passes the time).
///
/// Tiles come from, in order: the time of day, the listener's top artists,
/// their favourites on repeat, the genres and moods they picked, then the rest
/// of the shared catalog. A new listener gets the time of day, their picks and
/// the catalog; listening only adds tiles and reorders.
///
/// Songs carry no genre, so genre tiles come from what the listener picked,
/// not from inference over their plays.
class MoodEngine {
  const MoodEngine._();

  /// Tiles on Home.
  static const homeLimit = 6;

  /// Most tiles built around artists.
  static const maxArtistTiles = 2;

  /// Songs on a replay tile.
  static const replaySongs = 30;

  /// Favourites needed before a replay tile is offered; with fewer, recent plays
  /// stand in once there are [minReplayHistory] of them.
  static const minReplayFavorites = 3;
  static const minReplayHistory = 6;

  /// Covers on a tile.
  static const maxCovers = 4;

  /// One time-of-day tile: from [fromHour] until the next entry starts.
  static const _dayParts = <({int fromHour, String title, String subtitle, String catalogTitle})>[
    (fromHour: 0, title: 'After Dark', subtitle: 'For the small hours', catalogTitle: 'Late Night Drive'),
    (fromHour: 5, title: 'Slow Morning', subtitle: 'An easy start', catalogTitle: 'Chill & Relax'),
    (fromHour: 11, title: 'Midday Focus', subtitle: 'Head down, headphones on', catalogTitle: 'Focus Mode'),
    (fromHour: 17, title: 'Golden Hour', subtitle: 'The day winding down', catalogTitle: 'Indie Discovery'),
    (fromHour: 21, title: 'After Dark', subtitle: 'For the small hours', catalogTitle: 'Late Night Drive'),
  ];

  /// The tiles, [limit] at most.
  ///
  /// [picks] is what the listener chose in onboarding: genre names from
  /// [GenreCatalog] and mood titles from [MoodCatalog], in the order picked.
  /// [skips] are active skip counts by artist key. [savedCovers] are images
  /// remembered per tile id from when a tile was last opened.
  static List<PersonalMood> build({
    required List<SongModel> favorites,
    required List<SongModel> history,
    required DateTime now,
    List<FollowedArtist> followed = const [],
    Map<String, int> skips = const {},
    List<String> picks = const [],
    Map<String, List<String>> savedCovers = const {},
    int limit = homeLimit,
  }) {
    final songs = [...history, ...favorites];
    final tiles = <PersonalMood>[];
    final seen = <String>{};
    final usedCatalog = <String>{};

    void add(PersonalMood? tile) {
      if (tile == null || !seen.add(tile.id)) return;
      tiles.add(tile);
    }

    // 1. The time of day.
    final part = _dayPart(now.hour);
    usedCatalog.add(part.catalogTitle);
    add(_catalogTile(
      MoodCatalog.byTitle(part.catalogTitle),
      id: 'time:${part.title}',
      kind: MoodKind.timeOfDay,
      title: part.title,
      subtitle: part.subtitle,
      tag: 'RIGHT NOW',
      covers: savedCovers['time:${part.title}'],
    ));

    // 2. The listener's artists.
    final taste = TasteProfile.fromLibrary(
      favorites: favorites,
      history: history,
      skips: skips,
      followedKeys: [for (final f in followed) primaryArtistKey(f.name)],
    );
    final seeds = ArtistRecommender.pickSeeds(
      favorites: favorites,
      history: history,
      taste: taste,
      followed: followed,
    );
    for (final seed in seeds.take(maxArtistTiles)) {
      add(_artistTile(seed, songs, savedCovers));
    }

    // 3. Their favourites, back again.
    add(_replayTile(favorites, history));

    // 4. What they picked.
    for (final pick in picks) {
      final genre = GenreCatalog.byName(pick);
      if (genre != null) {
        add(PersonalMood(
          id: 'genre:${genre.name}',
          kind: MoodKind.genre,
          title: genre.name,
          subtitle: genre.blurb,
          tag: 'YOUR PICK',
          query: genre.query,
          color: genre.color,
          covers: _usable(savedCovers['genre:${genre.name}']),
        ));
        continue;
      }
      final mood = _catalogByTitle(pick);
      if (mood != null && usedCatalog.add(pick)) {
        add(_catalogTile(
          mood,
          id: 'catalog:$pick',
          kind: MoodKind.catalog,
          title: pick,
          subtitle: _genres(mood),
          tag: 'YOUR PICK',
          covers: savedCovers['catalog:$pick'],
        ));
      }
    }

    // 5. The rest of the catalog, the calmer first at night and morning.
    final calmNow = now.hour >= 21 || now.hour < 11;
    final rest = [
      for (final mood in MoodCatalog.items)
        if (!usedCatalog.contains(mood['title'])) mood,
    ]..sort((a, b) => _fit(a, calmNow).compareTo(_fit(b, calmNow)));
    for (final mood in rest) {
      final title = mood['title'] as String;
      add(_catalogTile(
        mood,
        id: 'catalog:$title',
        kind: MoodKind.catalog,
        title: title,
        subtitle: _genres(mood),
        tag: 'EXPLORE',
        covers: savedCovers['catalog:$title'],
      ));
    }

    return tiles.take(limit).toList();
  }

  /// A colour for a tile with none of its own, steady for the same [key].
  static Color colorFor(String key) {
    var hash = 0;
    for (final unit in key.codeUnits) {
      hash = (hash * 31 + unit) & 0x7fffffff;
    }
    return HSLColor.fromAHSL(1, (hash % 360).toDouble(), 0.52, 0.40).toColor();
  }

  static ({int fromHour, String title, String subtitle, String catalogTitle}) _dayPart(int hour) {
    var chosen = _dayParts.first;
    for (final part in _dayParts) {
      if (hour >= part.fromHour) chosen = part;
    }
    return chosen;
  }

  /// 0 for a mood that fits the moment, 1 for one that does not.
  static int _fit(Map<String, dynamic> mood, bool calmNow) {
    final calm = mood['energy'] == 'low';
    return calm == calmNow ? 0 : 1;
  }

  static Map<String, dynamic>? _catalogByTitle(String title) {
    for (final mood in MoodCatalog.items) {
      if (mood['title'] == title) return mood;
    }
    return null;
  }

  static String _genres(Map<String, dynamic> mood) => (mood['genres'] as List).take(3).join(' · ');

  static List<String> _usable(List<String>? covers) =>
      [for (final c in covers ?? const <String>[]) if (c.isNotEmpty) c].take(maxCovers).toList();

  static PersonalMood _catalogTile(
    Map<String, dynamic> mood, {
    required String id,
    required MoodKind kind,
    required String title,
    required String subtitle,
    required String tag,
    List<String>? covers,
  }) =>
      PersonalMood(
        id: id,
        kind: kind,
        title: title,
        subtitle: subtitle,
        tag: tag,
        query: mood['query'] as String,
        color: mood['color'] as Color,
        covers: _usable(covers),
      );

  static PersonalMood _artistTile(ListenedArtist seed, List<SongModel> songs, Map<String, List<String>> saved) {
    final byArtist = [for (final s in songs) if (primaryArtistKey(s.artist) == seed.key) s];
    final covers = _distinctCovers(byArtist);
    final song = byArtist.where((s) => s.id == seed.songId).firstOrNull ?? byArtist.firstOrNull;
    final id = 'artist:${seed.key}';
    return PersonalMood(
      id: id,
      kind: MoodKind.artist,
      title: "${seed.name}'s Orbit",
      subtitle: 'Artists around ${seed.name}',
      tag: 'YOUR ARTIST',
      query: '${seed.name} similar artists songs',
      color: colorFor(seed.key),
      covers: covers.isNotEmpty ? covers : _usable(saved[id]),
      seed: song,
    );
  }

  static PersonalMood? _replayTile(List<SongModel> favorites, List<SongModel> history) {
    final fromFavorites = favorites.length >= minReplayFavorites;
    final fromHistory = !fromFavorites && history.length >= minReplayHistory;
    if (!fromFavorites && !fromHistory) return null;

    final source = fromFavorites ? favorites : history;
    final seen = <String>{};
    final songs = [
      for (final s in source)
        if (s.id.isNotEmpty && seen.add(s.id)) s,
    ].take(replaySongs).toList();
    return PersonalMood(
      id: 'replay',
      kind: MoodKind.replay,
      title: fromFavorites ? 'On Repeat' : 'Back Again',
      subtitle: fromFavorites ? 'Your likes, all in a row' : 'What you played lately',
      tag: 'YOURS',
      query: '',
      color: colorFor('replay'),
      covers: _distinctCovers(songs),
      songs: songs,
    );
  }

  /// Up to [maxCovers] different images, in order.
  static List<String> _distinctCovers(List<SongModel> songs) {
    final seen = <String>{};
    final covers = <String>[];
    for (final song in songs) {
      final url = song.thumbnailUrl;
      if (url.isNotEmpty && seen.add(url)) covers.add(url);
      if (covers.length == maxCovers) break;
    }
    return covers;
  }
}
