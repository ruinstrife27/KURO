// The genres a listener can pick (in onboarding, later in settings) and the
// search that finds each. Data only: it fetches nothing and plays nothing.
import 'package:flutter/material.dart';

/// One genre a listener can pick.
class GenreOption {
  const GenreOption({required this.name, required this.query, required this.color, required this.blurb});

  /// Shown on cards and stored with the listener's picks.
  final String name;

  /// What to search to find this genre's music.
  final String query;
  final Color color;

  /// A few words on what it sounds like.
  final String blurb;
}

class GenreCatalog {
  const GenreCatalog._();

  // The first nine names were stored by the earlier onboarding; keep them
  // spelled exactly so picks made then still match.
  static const List<GenreOption> items = [
    GenreOption(name: 'Pop & Hits', query: 'pop hits songs', color: Color(0xFFDB2777), blurb: 'Chart songs, big hooks'),
    GenreOption(name: 'Lo-Fi & Chill', query: 'lofi chill beats songs', color: Color(0xFF6D28D9), blurb: 'Soft beats, slow evenings'),
    GenreOption(name: 'Pinoy R&B', query: 'Pinoy OPM R&B songs', color: Color(0xFFE11D48), blurb: 'Smooth, local, late-night'),
    GenreOption(name: 'Hip-Hop & Rap', query: 'hip hop rap songs', color: Color(0xFFEA580C), blurb: 'Bars, bass, swagger'),
    GenreOption(name: 'Indie & Acoustic', query: 'indie acoustic songs', color: Color(0xFF059669), blurb: 'Guitars, honest voices'),
    GenreOption(name: 'Asian Pop / K-Pop', query: 'kpop asian pop songs', color: Color(0xFF0EA5E9), blurb: 'Polished, bright, global'),
    GenreOption(name: 'Rock & Alternative', query: 'rock alternative songs', color: Color(0xFFB91C1C), blurb: 'Loud guitars, live feel'),
    GenreOption(name: 'Phonk & Drift', query: 'phonk drift songs', color: Color(0xFF4C1D95), blurb: 'Cowbells, grit, night roads'),
    GenreOption(name: 'Classical & Ambient', query: 'classical ambient instrumental music', color: Color(0xFF0F766E), blurb: 'Space to think'),
    GenreOption(name: 'Jazz & Soul', query: 'jazz soul songs', color: Color(0xFFB45309), blurb: 'Warm keys, deep groove'),
    GenreOption(name: 'Country & Folk', query: 'country folk songs', color: Color(0xFF92400E), blurb: 'Stories and strings'),
    GenreOption(name: 'Electronic & Dance', query: 'electronic dance edm songs', color: Color(0xFF2563EB), blurb: 'Built for the floor'),
    GenreOption(name: 'Latin & Reggaeton', query: 'latin reggaeton songs', color: Color(0xFFD97706), blurb: 'Rhythm that moves you'),
    GenreOption(name: 'Metal & Hard Rock', query: 'metal hard rock songs', color: Color(0xFF3F3F46), blurb: 'Heavy, fast, fearless'),
    GenreOption(name: 'OPM Classics', query: 'OPM classic Filipino songs', color: Color(0xFFBE123C), blurb: 'Songs everyone knows'),
  ];

  /// The genre called [name], or null when it is not one of ours.
  static GenreOption? byName(String name) {
    for (final genre in items) {
      if (genre.name == name) return genre;
    }
    return null;
  }
}
