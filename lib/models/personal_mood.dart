import 'package:flutter/material.dart';

import 'song_model.dart';

/// What a Moods & Moments tile is built from.
enum MoodKind {
  /// Around one of the listener's top or followed artists.
  artist,

  /// Suited to the time of day.
  timeOfDay,

  /// The listener's own favourites or recent plays, back again.
  replay,

  /// A genre the listener picked.
  genre,

  /// A mood from the shared catalog.
  catalog,
}

/// One tile of Moods & Moments, already decided: what it is called, why it is
/// there, what it plays, and what it looks like.
class PersonalMood {
  const PersonalMood({
    required this.id,
    required this.kind,
    required this.title,
    required this.subtitle,
    required this.tag,
    required this.query,
    required this.color,
    this.covers = const [],
    this.seed,
    this.songs = const [],
  });

  /// Stable across rebuilds (`artist:rex`, `genre:Pinoy R&B`), so saved covers
  /// can be found again.
  final String id;
  final MoodKind kind;
  final String title;

  /// Why it is here, in a few words.
  final String subtitle;

  /// A short label in capitals, such as `RIGHT NOW`.
  final String tag;

  /// What to search for its songs. Empty when [songs] is the whole list.
  final String query;
  final Color color;

  /// Up to four cover images; fewer when little is known. Empty gives drawn art.
  final List<String> covers;

  /// A song to start a radio from, to mix with the search.
  final SongModel? seed;

  /// The songs themselves, for tiles built from the listener's own music.
  final List<SongModel> songs;
}
