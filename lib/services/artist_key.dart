import '../models/song_model.dart';

/// The first credited artist of a song, lower-cased, so "Daniel Caesar, H.E.R."
/// and "daniel caesar" count as one artist. Used wherever songs are grouped by
/// artist: caps, spacing and taste.
String primaryArtistKey(String artist) =>
    artist.split(',').first.trim().toLowerCase();

/// The first credited artist's display name, keeping its casing.
String primaryArtistName(String artist) {
  final first = artist
      .split(
        RegExp(
          r',|\s+&\s+|\s+(?:feat\.?|ft\.?|featuring)\s+',
          caseSensitive: false,
        ),
      )
      .first
      .trim();
  return first.isEmpty ? artist.trim() : first;
}

/// Normalizes an artist name for exact credit matching while preserving
/// internal punctuation needed for names like "H.E.R." or "Tyler, The Creator".
String normalizeArtistKey(String name) =>
    name.trim().replaceAll(RegExp(r'\s+'), ' ').toLowerCase();

/// Letters and digits only, used to match minor punctuation differences such as
/// "Jay-Z" vs "JAY Z" when at least four characters long.
String alphanumericArtistKey(String name) =>
    name.replaceAll(RegExp(r'[^\p{L}\p{N}]+', unicode: true), '').toLowerCase();

final RegExp _creditSplitPattern = RegExp(
  r',|\s+&\s+|\s+(?:feat\.?|ft\.?|featuring|duet with|with|x)\s+',
  caseSensitive: false,
);

final RegExp _bracketedFeaturePattern = RegExp(
  r'[\(\[]\s*(?:feat\.?|ft\.?|featuring|duet with|with)\s+([^\)\]]+)[\)\]]',
  caseSensitive: false,
);

final RegExp _trailingFeaturePattern = RegExp(
  r'\s+(?:feat\.?|ft\.?|featuring)\s+([^\(\)\[\]]+)$',
  caseSensitive: false,
);

final RegExp _featureGuestSplitPattern = RegExp(
  r',|\s+&\s+|\s+and\s+',
  caseSensitive: false,
);

/// Every normalized artist key credited on [song], including the full artist
/// field, co-credited artists ("A, B", "A & B"), and featured artists in the
/// artist string or song title ("(feat. B)", "ft. B", "(with B)").
Set<String> creditedArtistKeys(SongModel song) {
  final keys = <String>{};
  void add(String raw) {
    final clean = normalizeArtistKey(raw);
    if (clean.isNotEmpty) keys.add(clean);
  }

  add(song.artist);
  for (final part in song.artist.split(_creditSplitPattern)) {
    add(part);
  }

  final title = song.title;
  for (final match in _bracketedFeaturePattern.allMatches(title)) {
    final group = match.group(1);
    if (group == null) continue;
    add(group);
    for (final part in group.split(_featureGuestSplitPattern)) {
      add(part);
    }
  }
  final trailing = _trailingFeaturePattern.firstMatch(title);
  if (trailing != null) {
    final group = trailing.group(1)!;
    add(group);
    for (final part in group.split(_featureGuestSplitPattern)) {
      add(part);
    }
  }
  return keys;
}

/// True when [song]'s artist line or featured title credits contain
/// [compoundArtistKey] (an artist name that itself contains `,` or `&`, such as
/// "tyler, the creator") on a credit boundary.
bool songMentionsCompoundArtist(SongModel song, String compoundArtistKey) {
  final target = normalizeArtistKey(compoundArtistKey);
  if (target.isEmpty) return false;
  final pattern = RegExp(
    '(?:^|,\\s*|\\s+&\\s+|\\s+(?:feat\\.?|ft\\.?|featuring|with)\\s+|'
    '[\\(\\[]\\s*(?:feat\\.?|ft\\.?|featuring|with)\\s+)'
    '${RegExp.escape(target)}'
    r'(?:$|,\s*|\s+&\s+|\s+and\s+|[\)\]])',
    caseSensitive: false,
  );
  final artist = normalizeArtistKey(song.artist);
  if (pattern.hasMatch(artist)) return true;
  final title = song.title.trim().replaceAll(RegExp(r'\s+'), ' ').toLowerCase();
  return pattern.hasMatch(title);
}
