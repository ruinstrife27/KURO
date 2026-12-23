/// How strictly a type of song is accepted into a radio queue.
enum CurationLevel {
  /// Official audio tracks and official music videos.
  strict,

  /// Also official-source music.
  standard,

  /// Also user uploads whose credited artist has an artist page.
  lenient,
}

/// One rung of the ladder the curator climbs when too few songs qualify.
class CurationStep {
  const CurationStep(this.level, {this.extraPerArtist = 0});

  final CurationLevel level;

  /// Added to the per-artist cap at this step.
  final int extraPerArtist;
}

/// Every number and switch that decides what a radio queue may contain.
/// Rules read from here, so changing a limit is a one-line change.
class CurationPolicy {
  const CurationPolicy({
    this.targetSize = 40,
    this.minDuration = const Duration(seconds: 60),
    this.maxDuration = const Duration(minutes: 10),
    this.maxPerArtist = 3,
    this.maxFromSeedArtist = 2,
    this.officialOnly = true,
    this.dropAlternateVersions = true,
    this.avoidIds = const {},
    this.blockedSongIds = const {},
    this.blockedArtistKeys = const {},
  });

  /// Queue length to aim for, seed included.
  final int targetSize;

  /// Songs outside this range are dropped. Only applied when the source
  /// reported a length.
  final Duration minDuration;
  final Duration maxDuration;

  /// Songs allowed per artist.
  final int maxPerArtist;

  /// Songs allowed from the seed's own artist, in addition to the seed.
  final int maxFromSeedArtist;

  /// When true the ladder never admits user uploads.
  final bool officialOnly;

  /// Drops sped-up, slowed, live, cover and similar versions unless the seed
  /// itself is one.
  final bool dropAlternateVersions;

  /// Songs left out whatever else is true: what the listener played a moment
  /// ago, so a radio does not hand it straight back.
  final Set<String> avoidIds;

  /// Songs the listener explicitly blocked ("Don't play this song").
  final Set<String> blockedSongIds;

  /// Normalized artist keys the listener explicitly blocked ("Don't play this
  /// artist"), checked across lead, co-credited, and featured artists.
  final Set<String> blockedArtistKeys;

  /// The steps to try, in order, when the queue is short.
  List<CurationStep> get ladder => [
        const CurationStep(CurationLevel.strict),
        const CurationStep(CurationLevel.standard),
        if (!officialOnly) const CurationStep(CurationLevel.lenient),
        // Last resort: let one artist take a few more slots.
        CurationStep(officialOnly ? CurationLevel.standard : CurationLevel.lenient, extraPerArtist: 2),
      ];

  CurationPolicy copyWith({
    int? targetSize,
    bool? officialOnly,
    Set<String>? avoidIds,
    Set<String>? blockedSongIds,
    Set<String>? blockedArtistKeys,
  }) => CurationPolicy(
    targetSize: targetSize ?? this.targetSize,
    minDuration: minDuration,
    maxDuration: maxDuration,
    maxPerArtist: maxPerArtist,
    maxFromSeedArtist: maxFromSeedArtist,
    officialOnly: officialOnly ?? this.officialOnly,
    dropAlternateVersions: dropAlternateVersions,
    avoidIds: avoidIds ?? this.avoidIds,
    blockedSongIds: blockedSongIds ?? this.blockedSongIds,
    blockedArtistKeys: blockedArtistKeys ?? this.blockedArtistKeys,
  );
}
