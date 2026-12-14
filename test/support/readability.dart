import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kuro_music/theme/kuro_colors.dart';

double contrastRatio(Color a, Color b) {
  final la = a.computeLuminance();
  final lb = b.computeLuminance();
  final hi = la > lb ? la : lb;
  final lo = la > lb ? lb : la;
  return (hi + 0.05) / (lo + 0.05);
}

/// Text on screen that is hard to read against what it is drawn on.
///
/// Text is measured against the nearest solid card behind it, or the page.
/// Text over pictures, on a gradient, on an accent fill (checked separately), or
/// inside one of [skip] (tiles that paint their own backdrop) is left out.
List<String> unreadableTexts(
  WidgetTester tester, {
  double minimum = 2.0,
  List<Type> skip = const [],
}) {
  final context = tester.element(find.byType(Scaffold).first);
  final kuro = context.kuro;
  final page = kuro.background;
  final bad = <String>[];
  for (final element in find.byType(Text).evaluate()) {
    final text = element.widget as Text;
    final data = text.data ?? text.textSpan?.toPlainText() ?? '';
    if (data.trim().isEmpty) continue;
    final style = DefaultTextStyle.of(element).style.merge(text.style);
    final color = style.color;
    if (color == null || color == kuro.onAccent) continue;

    var skipped = false;
    var backdrop = page;
    var found = false;
    element.visitAncestorElements((a) {
      final w = a.widget;
      if (w is Image || skip.contains(w.runtimeType) || w.runtimeType.toString().contains('KuroImage')) {
        skipped = true;
        return false;
      }
      if (!found && w is Container && w.decoration is BoxDecoration) {
        final d = w.decoration as BoxDecoration;
        if (d.gradient != null) {
          skipped = true;
          return false;
        }
        final fill = d.color;
        if (fill != null && fill.a >= 0.9) {
          backdrop = fill;
          found = true;
        }
      }
      return true;
    });
    if (skipped) continue;
    final shown = Color.alphaBlend(color, backdrop);
    if (contrastRatio(shown, backdrop) < minimum) {
      bad.add('"$data" ${color.toARGB32().toRadixString(16)}');
    }
  }
  return bad;
}
