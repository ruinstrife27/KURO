/// Every number that decides how radio candidates are ranked. All of them are
/// starting guesses meant to be tuned; nothing else in the ranking code holds
/// a magic number.
///
///   score = radio * radioSignal
///         + similarArtist * similarSignal
///         + taste * artistAffinity
///         + agreementBonus            (offered by both sources)
///         - skipPenalty * skips       (capped at [maxCountedSkips])
///         - recentPenalty             (played lately)
///         + jitter * random(-1..1)
class RadioScoreWeights {
  const RadioScoreWeights({
    this.radio = 0.50,
    this.similarArtist = 0.30,
    this.taste = 0.20,
    this.agreementBonus = 0.15,
    this.skipPenalty = 0.15,
    this.maxCountedSkips = 3,
    this.recentPenalty = 0.30,
    this.jitter = 0.03,
    this.rankDecay = 0.04,
    this.sharpness = 8.0,
    this.sameArtistDecay = 0.5,
  });

  /// Weight of a song's rank in YouTube Music's song radio.
  final double radio;

  /// Weight of a song's rank among the "fans might also like" artists.
  final double similarArtist;

  /// Weight of how much the listener already likes the artist.
  final double taste;

  /// Added when both sources offer the song: two independent signals agree.
  final double agreementBonus;

  /// Taken off per recent skip of the song's artist.
  final double skipPenalty;
  final int maxCountedSkips;

  /// Taken off a song the listener played recently.
  final double recentPenalty;

  /// Size of the random nudge, so equal scores do not always tie the same way.
  final double jitter;

  /// How fast the rank signal falls with position: `1 / (1 + position * rankDecay)`.
  /// 0 is the best rank (signal 1); position 25 gives 0.5.
  final double rankDecay;

  /// How strongly the weighted draw favours high scores. Higher is closer to
  /// a plain sort by score; 0 is a uniform shuffle.
  final double sharpness;

  /// Multiplier on a song's chance for each song of the same artist already
  /// picked in this batch.
  final double sameArtistDecay;

  /// Signal in (0, 1] for a song at [position] (0 = first) in a source's list.
  double rankSignal(int position) => 1 / (1 + position * rankDecay);
}
