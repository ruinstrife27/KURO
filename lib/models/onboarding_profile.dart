import '../services/genre_catalog.dart';
import '../services/mood_catalog.dart';

/// What the listener told KURO about their taste in the introduction. Kept on
/// the device and used to shape the first home screen and the Moods & Moments.
class OnboardingProfile {
  const OnboardingProfile({this.genres = const [], this.moods = const [], this.artists = const []});

  /// Genre names from [GenreCatalog].
  final List<String> genres;

  /// Mood titles from [MoodCatalog], from the moments they listen in.
  final List<String> moods;

  /// Artist names they picked. Also followed when the service knows the artist.
  final List<String> artists;

  static const empty = OnboardingProfile();

  bool get isEmpty => genres.isEmpty && moods.isEmpty && artists.isEmpty;

  /// Genres then moods in one list: the shape saved by the earlier
  /// introduction, which Moods & Moments and the recommendations still read.
  List<String> get vibes => [...genres, ...moods];

  Map<String, Object?> toMap() => {'genres': genres, 'moods': moods, 'artists': artists};

  /// Null for anything unreadable.
  static OnboardingProfile? fromMap(Object? raw) {
    if (raw is! Map) return null;
    List<String> strings(Object? value) => [
          if (value is List)
            for (final item in value)
              if (item is String && item.trim().isNotEmpty) item,
        ];
    return OnboardingProfile(genres: strings(raw['genres']), moods: strings(raw['moods']), artists: strings(raw['artists']));
  }

  /// A profile from the single list the earlier introduction saved: names it
  /// does not recognise are dropped.
  factory OnboardingProfile.fromVibes(List<String> vibes) {
    final genres = <String>[];
    final moods = <String>[];
    for (final vibe in vibes) {
      if (GenreCatalog.byName(vibe) != null) {
        if (!genres.contains(vibe)) genres.add(vibe);
      } else if (MoodCatalog.items.any((mood) => mood['title'] == vibe)) {
        if (!moods.contains(vibe)) moods.add(vibe);
      }
    }
    return OnboardingProfile(genres: genres, moods: moods);
  }
}
