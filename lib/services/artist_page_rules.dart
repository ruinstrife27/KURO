import '../models/artist_profile.dart';

/// The small calculations behind the artist and album pages, kept apart from
/// the widgets so they can be tested.
class ArtistPageRules {
  const ArtistPageRules._();

  /// How far the header has collapsed, 0 (fully open) to 1 (only the bar left).
  static double collapse(double shrinkOffset, double maxExtent, double minExtent) {
    final range = maxExtent - minExtent;
    if (range <= 0) return 1;
    return (shrinkOffset / range).clamp(0.0, 1.0);
  }

  /// Opacity of the big name: fully visible when open, gone by [end].
  static double nameOpacity(double collapse, {double end = 0.55}) => (1 - collapse / end).clamp(0.0, 1.0);

  /// Opacity of the compact bar's title: appears between [from] and 1.
  static double barOpacity(double collapse, {double from = 0.7}) =>
      ((collapse - from) / (1 - from)).clamp(0.0, 1.0);

  /// Splits "59.3M monthly audience" into the number and its label, so the
  /// number can be shown large. Without a space the whole text is the value.
  static ({String value, String label}) stat(String text) {
    final trimmed = text.trim();
    final space = trimmed.indexOf(' ');
    if (space <= 0) return (value: trimmed, label: '');
    return (value: trimmed.substring(0, space), label: trimmed.substring(space + 1).trim());
  }

  /// True when a description is long enough to need a "More" toggle.
  static bool needsMore(String description, {int threshold = 180}) => description.trim().length > threshold;

  /// "Album · 2026 · 12 songs · 39 min", from whatever the page gave.
  static String albumMeta(AlbumPage album) {
    final parts = <String>[
      album.typeLabel,
      if (album.year != null) '${album.year}',
      if (album.trackCountText != null) album.trackCountText!,
      ?_duration(album),
    ];
    return parts.join(' · ');
  }

  static String? _duration(AlbumPage album) {
    final text = album.durationText;
    if (text != null && text.isNotEmpty) {
      return text.replaceFirst(RegExp(r'\bminutes?\b'), 'min').replaceFirst(RegExp(r'\bhours?\b'), 'hr');
    }
    final minutes = album.totalDuration.inMinutes;
    return minutes > 0 ? '$minutes min' : null;
  }
}
