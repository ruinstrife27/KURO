import 'song_model.dart';
import 'track_info.dart';
import '../services/yt_image.dart';

/// What kind of release a card on an artist page stands for.
enum ReleaseKind { album, single, ep }

/// An album, single or EP as listed on an artist page.
class AlbumSummary {
  const AlbumSummary({
    required this.browseId,
    required this.title,
    required this.kind,
    required this.thumbnailUrl,
    this.year,
  });

  /// Browse id of the album page (`MPRE…`).
  final String browseId;
  final String title;
  final ReleaseKind kind;
  final String thumbnailUrl;
  final int? year;

  /// "Album · 2024", "Single · 2025", "EP · 2026"; just the kind without a year.
  String get label {
    final name = switch (kind) {
      ReleaseKind.album => 'Album',
      ReleaseKind.single => 'Single',
      ReleaseKind.ep => 'EP',
    };
    return year == null ? name : '$name · $year';
  }
}

/// Where to start a queue from: the fields of a "watch" endpoint.
class WatchSeed {
  const WatchSeed({required this.videoId, this.playlistId, this.params});

  final String videoId;
  final String? playlistId;
  final String? params;
}

/// An artist the service lists as similar to another, with what the card shows.
class SimilarArtist {
  const SimilarArtist({required this.name, required this.browseId, this.thumbnailUrl, this.audience});

  final String name;
  final String browseId;
  final String? thumbnailUrl;

  /// "68.1M monthly audience", as the service words it.
  final String? audience;
}

/// Everything an artist page shows.
class ArtistProfile {
  const ArtistProfile({
    required this.browseId,
    required this.name,
    this.bannerUrl,
    this.monthlyAudience,
    this.totalViews,
    this.description = '',
    this.topSongs = const [],
    this.topSongInfo = const {},
    this.plays = const {},
    this.allSongsBrowseId,
    this.albums = const [],
    this.singles = const [],
    this.similar = const [],
    this.shuffle,
    this.radio,
  });

  final String browseId;
  final String name;

  /// Wide header image, as large as the service offers.
  final String? bannerUrl;

  /// "59.3M monthly audience".
  final String? monthlyAudience;

  /// "940,340,779 views".
  final String? totalViews;
  final String description;

  /// Popular songs, most played first. Durations are zero (the page gives none).
  final List<SongModel> topSongs;
  final Map<String, TrackInfo> topSongInfo;

  /// Play counts as worded by the service ("4.6M plays"), by song id.
  final Map<String, String> plays;

  /// Browse id of the full songs list behind "Show all", when offered.
  final String? allSongsBrowseId;
  final List<AlbumSummary> albums;

  /// Singles and EPs.
  final List<AlbumSummary> singles;
  final List<SimilarArtist> similar;

  /// Starts a shuffled mix of the artist's songs.
  final WatchSeed? shuffle;

  /// Starts the artist radio.
  final WatchSeed? radio;

  /// A square crop of the banner, for round avatars.
  String? portraitUrl([int size = 400]) => bannerUrl == null ? null : YtImage.square(bannerUrl!, size);

  bool get hasReleases => albums.isNotEmpty || singles.isNotEmpty;
}

/// An album, single or EP with its track list.
class AlbumPage {
  const AlbumPage({
    required this.browseId,
    required this.title,
    required this.thumbnailUrl,
    this.typeLabel = 'Album',
    this.year,
    this.artistName = '',
    this.artistId,
    this.tracks = const [],
    this.trackInfo = const {},
    this.plays = const {},
    this.trackCountText,
    this.durationText,
    this.playlistId,
  });

  final String browseId;
  final String title;
  final String thumbnailUrl;

  /// The album's track list as a playlist (`OLAK5uy_...`), the id its shared
  /// link uses; null when the page did not give it.
  final String? playlistId;

  /// "Album", "Single" or "EP", as the page words it.
  final String typeLabel;
  final int? year;
  final String artistName;
  final String? artistId;
  final List<SongModel> tracks;
  final Map<String, TrackInfo> trackInfo;
  final Map<String, String> plays;

  /// "12 songs" and "39 minutes".
  final String? trackCountText;
  final String? durationText;

  Duration get totalDuration => tracks.fold(Duration.zero, (sum, s) => sum + s.duration);
}
