/// The first credited artist of a song, lower-cased, so "Daniel Caesar, H.E.R."
/// and "daniel caesar" count as one artist. Used wherever songs are grouped by
/// artist: caps, spacing and taste.
String primaryArtistKey(String artist) => artist.split(',').first.trim().toLowerCase();
