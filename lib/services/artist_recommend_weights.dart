/// Every number behind "Artists you might like". Starting guesses meant to be
/// tuned; nothing else in the artist ranking holds a magic number.
///
/// Each of the listener's top artists (a "seed") has a list of similar artists.
/// A candidate's score is the sum over the seeds that list it:
///
///   score = sum( seedAffinity / (1 + position * rankDecay) )
///         + agreementBonus * (supporters - 1)     (capped at [maxAgreeing])
///         - knownPenalty * affinity               (already listened to a bit)
///         - skipPenalty * skips                   (capped at [maxCountedSkips])
///         + priorityBoost * boost                 (a priority artist, while the listener is new)
class ArtistRecommendWeights {
  const ArtistRecommendWeights({
    this.seedCount = 6,
    this.recentSeedCount = 3,
    this.rotationPool = 2,
    this.minSeedAffinity = 0.15,
    this.rankDecay = 0.15,
    this.agreementBonus = 0.25,
    this.maxAgreeing = 3,
    this.knownCutoff = 0.5,
    this.knownPenalty = 0.5,
    this.skipPenalty = 0.2,
    this.maxCountedSkips = 3,
    this.perReasonCap = 4,
    this.limit = 60,
    this.priorityBoost = 0.4,
  });

  /// How many of the listener's top artists are asked for similar artists.
  final int seedCount;

  /// How many of those seats go to the artists played most recently, whatever
  /// their total. The rest go to the strongest overall. Without this the seats
  /// all go to artists with many favourites, and listening to somebody new
  /// never changes the row.
  final int recentSeedCount;

  /// The seats left for the strongest artists are drawn from this many times
  /// as many of them: the very strongest always has one, the others rotate
  /// with the day, so the row is not the same every morning.
  final int rotationPool;

  /// An artist needs at least this much affinity (0..1) to be a seed.
  final double minSeedAffinity;

  /// How fast a similar artist's weight falls with its position in the list:
  /// `1 / (1 + position * rankDecay)`.
  final double rankDecay;

  /// Added for each extra seed that also lists the candidate.
  final double agreementBonus;
  final int maxAgreeing;

  /// Candidates the listener already likes at least this much (affinity 0..1)
  /// are not suggested: they are the listener's own artists.
  final double knownCutoff;

  /// Taken off, times the affinity, for candidates listened to a little.
  final double knownPenalty;

  /// Taken off per recent skip of the candidate; seeds skipped this many times
  /// ([maxCountedSkips]) do not seed at all.
  final double skipPenalty;
  final int maxCountedSkips;

  /// Most suggestions that may share one "because you listen to X" reason
  /// before others are preferred, so one artist cannot fill the whole row.
  final int perReasonCap;

  /// Most suggestions returned. Home shows the first dozen; the page of
  /// "Artists you might like" lists them all.
  final int limit;

  /// Added, times the artist's boost (0..1, from `PriorityArtists`), to a priority
  /// artist's score, so they rank higher while the listener has little history.
  final double priorityBoost;
}
