import 'dart:math' as math;

/// How many columns a grid [width] wide gets: the [base] a phone has, and more
/// as the room grows, so a tablet or an unfolded foldable shows more tiles of
/// about the same size instead of a few huge ones.
///
/// A tile is never narrower than [minTile] (which a narrow cover screen needs)
/// and the grid never has more than [max] columns.
int adaptiveColumns(
  double width, {
  int base = 2,
  double target = 180,
  double minTile = 110,
  int max = 6,
}) {
  if (!width.isFinite || width <= 0) return base;
  final wanted = math.max(base, (width / target).floor());
  final fits = math.max(1, (width / minTile).floor());
  return math.max(1, math.min(math.min(wanted, max), fits));
}

/// The widest a column of text, rows and cards gets on a big screen before it
/// is centred, so lines stay short enough to read.
const double kReadingWidth = 760;
