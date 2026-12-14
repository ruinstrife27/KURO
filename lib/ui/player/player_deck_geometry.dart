import 'dart:math' as math;
import 'dart:ui';

/// Where the cover and the title row sit in the middle of the player page, for
/// any point between the full cover page (progress 0) and the page with the
/// cover folded up into a small header (progress 1).
///
/// It is plain geometry, so the page and its tests agree on the same numbers.
/// All rectangles are in the deck's own space: (0, 0) is its top-left corner.
class PlayerDeckFrame {
  const PlayerDeckFrame({
    required this.cover,
    required this.titleRow,
    required this.textInset,
    required this.textScale,
    required this.panelTop,
  });

  /// The cover.
  final Rect cover;

  /// The title row: title and artist, then the heart and the menu.
  final Rect titleRow;

  /// How far the title and artist are pushed right, to make room for the
  /// small cover beside them.
  final double textInset;

  /// The size of the title and artist, 1 at full size.
  final double textScale;

  /// Where a panel (lyrics, queue) starts, under the header.
  final double panelTop;
}

abstract final class PlayerDeckGeometry {
  /// The page's side margin; the cover, the title and the controls share it.
  static const double gutter = 30;

  /// The widest the content gets, on a tablet or in landscape.
  static const double contentMax = 560;

  /// Space between the cover and the title row.
  static const double coverGap = 20;

  /// Height of the title row.
  static const double titleRowHeight = 60;

  /// Space above the cover.
  static const double topPad = 8;

  /// Space under the title row.
  static const double bottomPad = 18;

  /// The small cover of the folded header, and the space between it and the title.
  static const double thumb = 54;
  static const double thumbGap = 12;

  /// The cover's corner when it sits on the page.
  static const double coverRadius = 8;

  /// The Cover look: the cover runs the full width from the top edge of the
  /// page, fading into the colours below, and the title sits larger under it,
  /// at the bottom of the deck.
  static const double bannerRowHeight = 92;
  static const double bannerTextScale = 1.2;

  /// The share of the banner cover, from its lower edge, that fades out.
  static const double bannerFade = 0.34;

  /// Whether a page of [page] size puts the cover and the controls side by
  /// side (a phone on its side, a tablet held wide): stacked, the cover would
  /// be squeezed to a stamp.
  static bool sideBySide(Size page) =>
      page.width >= page.height * 1.2 && page.width >= 480;

  /// The width of the content in a deck of [width].
  static double roomFor(double width) =>
      math.min(width - 2 * gutter, contentMax);

  /// The side of the cover on the full cover page: as wide as the room allows,
  /// and no taller than what is left after the gap and the title row; never
  /// smaller than the folded cover.
  static double coverSide(Size deck) {
    final free = deck.height - topPad - bottomPad - coverGap - titleRowHeight;
    final room = roomFor(deck.width);
    final side = math.min(room, free);
    return side.isNaN ? thumb : side.clamp(thumb, math.max(thumb, contentMax));
  }

  /// Where the banner cover is, in the page's own space (not the deck's), at
  /// [progress] (0 across the top of the page, 1 folded into the small header
  /// cover). [deck] is the deck's place on the page and [page] the page's size.
  /// The banner is square and as wide as the page; on a page too short for that
  /// it is as tall as the room above the title allows.
  static Rect bannerCover(Rect deck, Size page, double progress) {
    final p = progress.clamp(0.0, 1.0);
    final titleTop = deck.top + deck.height - bottomPad - bannerRowHeight;
    final side = math.min(page.width, math.max(thumb, titleTop - 8));
    final full = Rect.fromLTWH((page.width - side) / 2, 0, side, side);
    final folded = frame(deck.size, 1).cover.shift(deck.topLeft);
    return Rect.lerp(full, folded, p)!;
  }

  /// The layout at [progress] (0 full cover page, 1 folded header). With
  /// [banner] the title row is the large one under the Cover look's banner (the
  /// cover itself is then placed by [bannerCover]).
  static PlayerDeckFrame frame(
    Size deck,
    double progress, {
    bool banner = false,
  }) {
    final p = progress.clamp(0.0, 1.0);
    final room = roomFor(deck.width);
    final left = (deck.width - room) / 2;
    final side = coverSide(deck);

    // Cover and title row, centred together as one block.
    final free = deck.height - topPad - bottomPad;
    final block = side + coverGap + titleRowHeight;
    final groupTop = topPad + math.max(0.0, (free - block) / 2);
    final fullCover = Rect.fromLTWH(
      left + (room - side) / 2,
      groupTop,
      side,
      side,
    );
    final fullTitleTop = groupTop + side + coverGap;

    // Folded: the cover is a thumb at the top left, the title row centred on it.
    final foldedCover = Rect.fromLTWH(left, topPad, thumb, thumb);
    final foldedTitleTop = topPad + (thumb - titleRowHeight) / 2;

    if (banner) {
      final bannerTop = deck.height - bottomPad - bannerRowHeight;
      return PlayerDeckFrame(
        cover: Rect.lerp(fullCover, foldedCover, p)!,
        titleRow: Rect.fromLTWH(
          left,
          lerpDouble(bannerTop, foldedTitleTop, p)!,
          room,
          lerpDouble(bannerRowHeight, titleRowHeight, p)!,
        ),
        textInset: lerpDouble(0, thumb + thumbGap, p)!,
        textScale: lerpDouble(bannerTextScale, 0.8, p)!,
        panelTop: topPad + titleRowHeight,
      );
    }

    return PlayerDeckFrame(
      cover: Rect.lerp(fullCover, foldedCover, p)!,
      titleRow: Rect.fromLTWH(
        left,
        lerpDouble(fullTitleTop, foldedTitleTop, p)!,
        room,
        titleRowHeight,
      ),
      textInset: lerpDouble(0, thumb + thumbGap, p)!,
      textScale: 1 - 0.2 * p,
      panelTop: topPad + titleRowHeight,
    );
  }
}
