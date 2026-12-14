import 'package:flutter/widgets.dart';

/// The height of a row of cards whose text grows with the phone's text size.
///
/// [height] is the height at the normal text size. [text] is the sum of the font
/// sizes of the lines of text in one card (a 15 and a 14 point line make 29). A
/// bigger text size, or a system font with taller lines, grows the row by the
/// extra the lines need, plus a little room, so a card is never cut off and the
/// page never shows an overflow.
double scaledRowHeight(
  BuildContext context,
  double height, {
  required double text,
}) {
  final grown = MediaQuery.textScalerOf(context).scale(text) - text;
  return height + (grown > 0 ? grown * 1.4 : 0) + 4;
}
