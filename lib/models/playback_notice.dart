/// Something the listener should be told about playback: a song that cannot be
/// played, or one that plays from another upload.
class PlaybackNotice {
  const PlaybackNotice({
    required this.id,
    required this.message,
    this.detail,
    this.problem = true,
  });

  /// Grows with every notice, so two alike in a row both show.
  final int id;

  /// One short line: "Age-restricted on YouTube".
  final String message;

  /// What happened or what the app did about it.
  final String? detail;

  /// True when nothing is playing because of it; false for good news (a song
  /// that plays from another upload).
  final bool problem;
}
