// The shared glass pieces: touch size, labels, states, the sheet, and the rule
// that small surfaces are flat (only a few large ones blur).

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kuro_music/theme/app_theme.dart';
import 'package:kuro_music/theme/kuro_colors.dart';
import 'package:kuro_music/ui/glass/glass_kit.dart';
import 'package:kuro_music/ui/widgets/kuro_glass_surface.dart';

Widget _host(Widget child, {bool light = false}) => MaterialApp(
  theme: light ? AppTheme.lightTheme : AppTheme.darkTheme,
  home: Scaffold(body: Center(child: child)),
);

void main() {
  for (final light in [false, true]) {
    final look = light ? 'Linen' : 'Midnight';

    testWidgets('$look: an icon button is a 48 dp target, labelled, and taps', (
      tester,
    ) async {
      var taps = 0;
      await tester.pumpWidget(
        _host(
          GlassIconButton(
            icon: Icons.tune_rounded,
            label: 'Settings',
            size: 36,
            onTap: () => taps++,
          ),
          light: light,
        ),
      );
      final box = tester.getSize(find.byType(GlassIconButton));
      expect(box.width, greaterThanOrEqualTo(48));
      expect(box.height, greaterThanOrEqualTo(48));
      expect(find.bySemanticsLabel('Settings'), findsOneWidget);
      await tester.tap(find.byType(GlassIconButton));
      expect(taps, 1);
    });

    testWidgets(
      '$look: an icon button is flat: only the icon, no container behind it',
      (tester) async {
        await tester.pumpWidget(
          _host(
            GlassIconButton(
              icon: Icons.tune_rounded,
              label: 'Settings',
              onTap: () {},
            ),
            light: light,
          ),
        );
        expect(
          find.descendant(
            of: find.byType(GlassIconButton),
            matching: find.byType(KuroGlassSurface),
          ),
          findsNothing,
        );
        expect(
          find.descendant(
            of: find.byType(GlassIconButton),
            matching: find.byType(DecoratedBox),
          ),
          findsNothing,
        );
        expect(
          find.descendant(
            of: find.byType(GlassIconButton),
            matching: find.byIcon(Icons.tune_rounded),
          ),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      '$look: a selected icon button is drawn in the accent, an unselected one in the ink',
      (tester) async {
        await tester.pumpWidget(
          _host(
            Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                GlassIconButton(
                  icon: Icons.favorite_rounded,
                  label: 'On',
                  selected: true,
                  onTap: () {},
                ),
                GlassIconButton(
                  icon: Icons.favorite_border_rounded,
                  label: 'Off',
                  onTap: () {},
                ),
              ],
            ),
            light: light,
          ),
        );
        final kuro = tester.element(find.byType(Column).first).kuro;
        expect(
          tester.widget<Icon>(find.byIcon(Icons.favorite_rounded)).color,
          kuro.accent,
        );
        expect(
          tester.widget<Icon>(find.byIcon(Icons.favorite_border_rounded)).color,
          kuro.ink,
        );
      },
    );

    testWidgets(
      '$look: a text button is only its words, is 48 dp tall, taps, and a disabled one does not',
      (tester) async {
        var taps = 0;
        await tester.pumpWidget(
          _host(
            Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                FlatTextButton(label: 'Allow', onTap: () => taps++),
                const FlatTextButton(label: 'Off', onTap: null),
              ],
            ),
            light: light,
          ),
        );
        expect(
          tester.getSize(find.byType(FlatTextButton).first).height,
          greaterThanOrEqualTo(48),
        );
        expect(
          find.descendant(
            of: find.byType(FlatTextButton),
            matching: find.byType(KuroGlassSurface),
          ),
          findsNothing,
        );
        expect(find.bySemanticsLabel('Allow'), findsOneWidget);
        await tester.tap(find.text('Allow'));
        await tester.tap(find.text('Off'));
        expect(taps, 1);
      },
    );

    testWidgets(
      '$look: a button is at least 48 dp tall and a disabled one does not tap',
      (tester) async {
        var taps = 0;
        await tester.pumpWidget(
          _host(
            Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                GlassButton(
                  label: 'Play',
                  primary: true,
                  icon: Icons.play_arrow_rounded,
                  onTap: () => taps++,
                ),
                const GlassButton(label: 'Off', onTap: null),
              ],
            ),
            light: light,
          ),
        );
        expect(
          tester.getSize(find.byType(GlassButton).first).height,
          greaterThanOrEqualTo(48),
        );
        await tester.tap(find.text('Play'));
        expect(taps, 1);
        await tester.tap(find.text('Off'));
        expect(taps, 1);
      },
    );

    testWidgets('$look: a chip shows its state and taps', (tester) async {
      var on = false;
      await tester.pumpWidget(
        _host(
          StatefulBuilder(
            builder: (context, set) => GlassChip(
              label: 'Chill',
              selected: on,
              onTap: () => set(() => on = !on),
            ),
          ),
          light: light,
        ),
      );
      await tester.tap(find.text('Chill'));
      await tester.pump(const Duration(milliseconds: 300));
      expect(on, isTrue);
    });

    testWidgets(
      '$look: the selected chip is filled solid with the main text colour, with text that reads on it',
      (tester) async {
        await tester.pumpWidget(
          _host(
            Row(
              children: [
                GlassChip(label: 'Chosen', selected: true, onTap: () {}),
                GlassChip(label: 'Other', selected: false, onTap: () {}),
              ],
            ),
            light: light,
          ),
        );
        await tester.pump(const Duration(milliseconds: 300));
        final kuro = tester.element(find.text('Chosen')).kuro;

        Color? fill(String label) =>
            (tester
                        .widget<AnimatedContainer>(
                          find
                              .ancestor(
                                of: find.text(label),
                                matching: find.byType(AnimatedContainer),
                              )
                              .first,
                        )
                        .decoration
                    as BoxDecoration)
                .color;
        expect(fill('Chosen'), kuro.ink);
        expect(fill('Other'), isNot(kuro.ink));
        expect(
          tester.widget<Text>(find.text('Chosen')).style!.color,
          kuro.background,
        );
      },
    );

    testWidgets(
      '$look: the sheet opens with its title and closes on a barrier tap',
      (tester) async {
        await tester.pumpWidget(
          _host(
            Builder(
              builder: (context) => TextButton(
                onPressed: () => showGlassSheet<void>(
                  context,
                  title: 'Options',
                  builder: (_) => const Text('Body'),
                ),
                child: const Text('open'),
              ),
            ),
            light: light,
          ),
        );
        await tester.tap(find.text('open'));
        await tester.pump(const Duration(milliseconds: 500));
        expect(find.text('Options'), findsOneWidget);
        expect(find.text('Body'), findsOneWidget);
        await tester.tapAt(const Offset(5, 5));
        await tester.pump(const Duration(milliseconds: 500));
        expect(find.text('Body'), findsNothing);
      },
    );
  }

  testWidgets('a glass surface is flat by default and blurs only when asked', (
    tester,
  ) async {
    await tester.pumpWidget(
      _host(
        const Column(
          children: [
            KuroGlassSurface(width: 40, height: 40, child: SizedBox()),
            KuroGlassSurface(
              width: 40,
              height: 40,
              blurSigma: 12,
              child: SizedBox(),
            ),
          ],
        ),
      ),
    );
    // Only the one that asked for a blur has a live filter.
    expect(
      find.descendant(
        of: find.byType(KuroGlassSurface).first,
        matching: find.byType(BackdropFilter),
      ),
      findsNothing,
    );
    expect(
      find.descendant(
        of: find.byType(KuroGlassSurface).last,
        matching: find.byType(BackdropFilter),
      ),
      findsOneWidget,
    );
  });
}
