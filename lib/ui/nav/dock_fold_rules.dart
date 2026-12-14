/// When the dock folds and unfolds as the listener scrolls. Pure and small so
/// the thresholds can be tested.
///
/// Scrolling down by [foldAfter] folds it; scrolling up by [unfoldAfter], or being
/// back near the top, opens it. Tiny movements are ignored, and a change of
/// direction starts counting again, so a jittery thumb does not make it flicker.
///
/// It folds only to make room for the mini player, so with no song to show it
/// stays open however the listener scrolls.
class DockFoldRules {
  static const double topZone = 24;
  static const double foldAfter = 40;
  static const double unfoldAfter = 64;
  static const double noise = 0.5;

  double _down = 0;
  double _up = 0;
  bool _folded = false;

  bool get folded => _folded;

  /// Feeds one scroll step. [pixels] is the offset from the top, [delta] how far
  /// it moved. [enabled] is false when there is no song, which keeps the dock
  /// open. Returns whether the dock should now be folded.
  bool update({required double pixels, required double delta, bool enabled = true}) {
    if (!enabled) {
      reset();
      return false;
    }
    if (pixels <= topZone) {
      _down = 0;
      _up = 0;
      _folded = false;
      return _folded;
    }
    if (delta.abs() < noise) return _folded;
    if (delta > 0) {
      _up = 0;
      _down += delta;
      if (_down >= foldAfter) _folded = true;
    } else {
      _down = 0;
      _up -= delta;
      if (_up >= unfoldAfter) _folded = false;
    }
    return _folded;
  }

  /// Opens it and forgets the scroll so far (a tab switch, a tap on the circle).
  void reset() {
    _down = 0;
    _up = 0;
    _folded = false;
  }
}
