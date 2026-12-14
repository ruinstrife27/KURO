import 'package:flutter/material.dart';

import '../models/onboarding_profile.dart';
import 'genre_catalog.dart';
import 'mood_catalog.dart';

/// The steps of the introduction, in order.
enum OnboardingStep {
  welcome,
  profile,
  genres,
  artists,
  moments,
  permissions,
  building,
}

/// A moment of the day the listener plays music in, tied to the mood that
/// serves it.
class ListeningMoment {
  const ListeningMoment({required this.id, required this.label, required this.blurb, required this.icon, required this.moodTitle});

  final String id;
  final String label;
  final String blurb;
  final IconData icon;

  /// The [MoodCatalog] mood that fits this moment.
  final String moodTitle;
}

/// What each step needs before it can continue, which moments exist, and which
/// searches the first home screen is built from. Pure: no storage, no network.
class OnboardingRules {
  const OnboardingRules._();

  static const minGenres = 3;

  /// How many artists the introduction hopes for. Picking them is optional: the
  /// step can be passed with fewer, or none.
  static const minArtists = 3;

  /// Most searches the first feed runs.
  static const maxFeedQueries = 6;

  static const moments = <ListeningMoment>[
    ListeningMoment(
      id: 'commute',
      label: 'On the move',
      blurb: 'Buses, trains, the long way home',
      icon: Icons.directions_transit_rounded,
      moodTitle: 'Indie Discovery',
    ),
    ListeningMoment(
      id: 'focus',
      label: 'Head down',
      blurb: 'Studying, working, getting it done',
      icon: Icons.center_focus_strong_rounded,
      moodTitle: 'Focus Mode',
    ),
    ListeningMoment(
      id: 'workout',
      label: 'Moving hard',
      blurb: 'Gym, runs, anything with a pulse',
      icon: Icons.bolt_rounded,
      moodTitle: 'Workout Energy',
    ),
    ListeningMoment(
      id: 'night',
      label: 'After midnight',
      blurb: 'Night drives and quiet rooms',
      icon: Icons.nightlight_round,
      moodTitle: 'Late Night Drive',
    ),
    ListeningMoment(
      id: 'unwind',
      label: 'Winding down',
      blurb: 'Soft songs for slowing everything',
      icon: Icons.spa_rounded,
      moodTitle: 'Chill & Relax',
    ),
  ];

  static ListeningMoment? momentById(String id) {
    for (final moment in moments) {
      if (moment.id == id) return moment;
    }
    return null;
  }

  /// The mood titles for the moments chosen by id, in the order of [moments].
  static List<String> moodsFor(Iterable<String> momentIds) => [
        for (final moment in moments)
          if (momentIds.contains(moment.id)) moment.moodTitle,
      ];

  /// How many more picks [step] wants before Continue is offered. Only genres
  /// are required; artists are asked for (see [artistsShort]) but never block.
  static int missing(OnboardingStep step, {required int genres, required int artists}) {
    switch (step) {
      case OnboardingStep.genres:
        return (minGenres - genres).clamp(0, minGenres);
      case OnboardingStep.artists:
      case OnboardingStep.welcome:
      case OnboardingStep.profile:
      case OnboardingStep.moments:
      case OnboardingStep.permissions:
      case OnboardingStep.building:
        return 0;
    }
  }

  static bool canContinue(OnboardingStep step, {required int genres, required int artists}) =>
      missing(step, genres: genres, artists: artists) == 0;

  /// How many artists short of the hoped-for [minArtists] the listener is.
  static int artistsShort(int artists) => (minArtists - artists).clamp(0, minArtists);

  /// The searches that fill the first home screen.
  ///
  /// Artists the listener has already played come first (they are real signals),
  /// then the picks from the introduction, artists and genres taking turns so
  /// every genre and artist is heard from rather than only the first. Moods
  /// fill what is left. Never more than [maxFeedQueries], none repeated.
  /// [priorityArtists] (a few, while the listener is new) come right after the
  /// listened artists.
  static List<String> feedQueries({
    required OnboardingProfile? profile,
    List<String> listenedArtists = const [],
    List<String> priorityArtists = const [],
    int limit = maxFeedQueries,
  }) {
    final queries = <String>[];
    final seen = <String>{};
    void add(String? query) {
      if (query == null || queries.length >= limit) return;
      final trimmed = query.trim();
      if (trimmed.isEmpty || !seen.add(trimmed.toLowerCase())) return;
      queries.add(trimmed);
    }

    final picks = profile ?? OnboardingProfile.empty;
    // Leave room for the picks when there are any.
    final listenedShare = picks.isEmpty ? 3 : 2;
    for (final artist in listenedArtists.take(listenedShare)) {
      add('$artist popular songs');
    }

    // The priority artists get their place before the picks can fill every slot.
    for (final artist in priorityArtists) {
      add('$artist popular songs');
    }

    final artistQueries = [for (final a in picks.artists) '$a popular songs'];
    final genreQueries = [
      for (final g in picks.genres)
        if (GenreCatalog.byName(g) != null) GenreCatalog.byName(g)!.query,
    ];
    final moodQueries = [
      for (final m in picks.moods)
        for (final item in MoodCatalog.items)
          if (item['title'] == m) item['query'] as String,
    ];

    final rounds = [artistQueries.length, genreQueries.length].reduce((a, b) => a > b ? a : b);
    for (var i = 0; i < rounds; i++) {
      if (i < artistQueries.length) add(artistQueries[i]);
      if (i < genreQueries.length) add(genreQueries[i]);
    }
    for (final query in moodQueries) {
      add(query);
    }

    if (queries.isEmpty) add('popular music songs 2026');
    return queries;
  }
}
