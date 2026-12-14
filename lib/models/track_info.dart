/// What kind of item a radio entry is, as YouTube Music labels it.
enum TrackKind {
  /// Audio track published under the artist's own page (a label release).
  officialAudio,

  /// Official music video.
  officialVideo,

  /// Official source music that is neither of the above.
  officialSource,

  /// Uploaded by a regular user: covers, reposts, vlogs and the like.
  userUpload,

  /// Podcast episode.
  podcast,

  /// Labelled by the service, but with a type this app does not know.
  other,

  /// The source gave no label at all, e.g. the fallback list.
  unknown,
}

/// Facts about a queued song that decide whether it belongs in a music queue.
/// Kept apart from `SongModel`, which is stored and shown to the user.
class TrackInfo {
  const TrackInfo({
    this.kind = TrackKind.unknown,
    this.artistId,
    this.artistOfficial = false,
    this.durationKnown = true,
    this.radioSignal = 0,
    this.similarSignal = 0,
  });

  final TrackKind kind;

  /// Browse id of the first credited artist, when the source gave one.
  final String? artistId;

  /// True when the first credited artist has an artist page, as opposed to a
  /// user channel or plain text.
  final bool artistOfficial;

  /// False when the source did not report a length, so `SongModel.duration`
  /// is a placeholder and must not be used to filter.
  final bool durationKnown;

  /// How highly YouTube Music's song radio ranked this song, 0 when the radio
  /// did not offer it, otherwise in (0, 1] with 1 the best rank.
  final double radioSignal;

  /// The same for the "fans might also like" artists' songs.
  final double similarSignal;

  /// True when both sources offered the song.
  bool get inBothSources => radioSignal > 0 && similarSignal > 0;

  /// True when any source gave a rank, i.e. there is something to score.
  bool get hasSignal => radioSignal > 0 || similarSignal > 0;

  TrackInfo copyWith({double? radioSignal, double? similarSignal, bool? durationKnown}) => TrackInfo(
        kind: kind,
        artistId: artistId,
        artistOfficial: artistOfficial,
        durationKnown: durationKnown ?? this.durationKnown,
        radioSignal: radioSignal ?? this.radioSignal,
        similarSignal: similarSignal ?? this.similarSignal,
      );

  /// Maps YouTube Music's `musicVideoType` value.
  static TrackKind kindFromMusicVideoType(String? value) {
    switch (value) {
      case 'MUSIC_VIDEO_TYPE_ATV':
        return TrackKind.officialAudio;
      case 'MUSIC_VIDEO_TYPE_OMV':
        return TrackKind.officialVideo;
      case 'MUSIC_VIDEO_TYPE_OFFICIAL_SOURCE_MUSIC':
        return TrackKind.officialSource;
      case 'MUSIC_VIDEO_TYPE_UGC':
        return TrackKind.userUpload;
      case 'MUSIC_VIDEO_TYPE_PODCAST_EPISODE':
        return TrackKind.podcast;
      case null:
        return TrackKind.unknown;
      default:
        return TrackKind.other;
    }
  }
}
