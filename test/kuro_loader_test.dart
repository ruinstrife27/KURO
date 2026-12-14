import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kuro_music/theme/app_theme.dart';
import 'package:kuro_music/ui/widgets/kuro_loader.dart';
import 'package:kuro_music/ui/widgets/kuro_refresh_control.dart';

Widget _app(Widget body, {ThemeData? theme, bool still = false}) => MaterialApp(
  theme: theme,
  builder: (context, child) => MediaQuery(
    data: MediaQuery.of(context).copyWith(disableAnimations: still),
    child: child!,
  ),
  home: Scaffold(body: body),
);

void main() {
  group('KuroLoader', () {
    testWidgets(
      'is a glass orb with nothing spinning inside it, and says it is loading',
      (tester) async {
        await tester.pumpWidget(_app(const Center(child: KuroLoader())));
        await tester.pump(const Duration(milliseconds: 300));

        expect(find.bySemanticsLabel('Loading'), findsOneWidget);
        expect(
          tester.hasRunningAnimations,
          isTrue,
          reason: 'the rim highlight travels',
        );
        expect(find.byType(CircularProgressIndicator), findsNothing);
      },
    );

    testWidgets(
      'can be silent when the button around it already says what is happening',
      (tester) async {
        await tester.pumpWidget(
          _app(const Center(child: KuroLoader(semanticLabel: null))),
        );
        expect(find.bySemanticsLabel('Loading'), findsNothing);
      },
    );

    testWidgets(
      'the compact orb is exactly as big as asked, the page-size one leaves room for its glow',
      (tester) async {
        await tester.pumpWidget(
          _app(const Center(child: KuroLoader(size: 18))),
        );
        expect(tester.getSize(find.byType(KuroLoader)), const Size(18, 18));
        await tester.pumpWidget(
          _app(const Center(child: KuroLoader(size: 64))),
        );
        expect(tester.getSize(find.byType(KuroLoader)), const Size(96, 96));
      },
    );

    testWidgets(
      'is a bead that has not formed yet at progress 0, and whole at 1',
      (tester) async {
        await tester.pumpWidget(
          _app(const Center(child: KuroLoader(progress: 0))),
        );
        await tester.pump();
        expect(
          tester
              .widget<Opacity>(
                find.descendant(
                  of: find.byType(KuroLoader),
                  matching: find.byType(Opacity),
                ),
              )
              .opacity,
          0,
        );

        await tester.pumpWidget(_app(const Center(child: KuroLoader())));
        await tester.pump();
        expect(
          tester
              .widget<Opacity>(
                find.descendant(
                  of: find.byType(KuroLoader),
                  matching: find.byType(Opacity),
                ),
              )
              .opacity,
          1,
        );
      },
    );

    testWidgets('rests when the phone has animations turned off', (
      tester,
    ) async {
      await tester.pumpWidget(
        _app(const Center(child: KuroLoader()), still: true),
      );
      await tester.pump(const Duration(milliseconds: 100));
      expect(tester.hasRunningAnimations, isFalse);
    });

    test('the rim highlight is dark on Linen and bright on Midnight', () {
      double luminance(ThemeData t) => KuroLoader.highlightFor(t).computeLuminance();
      expect(luminance(AppTheme.lightTheme), lessThan(0.3), reason: 'a pale arc vanishes on pale glass');
      expect(luminance(AppTheme.darkTheme), greaterThan(0.7));
    });

    testWidgets(
      'draws in both looks, compact and large, through its cycle, without error',
      (tester) async {
        for (final theme in [AppTheme.darkTheme, AppTheme.lightTheme]) {
          for (final size in [16.0, 28.0, 40.0, 96.0]) {
            await tester.pumpWidget(
              _app(
                Center(child: KuroLoader(size: size)),
                theme: theme,
              ),
            );
            for (var i = 0; i < 8; i++) {
              await tester.pump(const Duration(milliseconds: 400));
            }
            expect(tester.takeException(), isNull);
          }
        }
      },
    );
  });

  group('KuroRefreshControl', () {
    Widget list(Future<void> Function() onRefresh) => _app(
      CustomScrollView(
        physics: const AlwaysScrollableScrollPhysics(
          parent: BouncingScrollPhysics(),
        ),
        slivers: [
          KuroRefreshControl(onRefresh: onRefresh),
          SliverList.builder(
            itemCount: 30,
            itemBuilder: (_, i) => SizedBox(height: 60, child: Text('Row $i')),
          ),
        ],
      ),
    );

    testWidgets(
      'pulling far enough refreshes, shows the orb while it runs, and then goes away',
      (tester) async {
        final done = Completer<void>();
        var calls = 0;
        await tester.pumpWidget(
          list(() {
            calls++;
            return done.future;
          }),
        );

        await tester.fling(find.text('Row 1'), const Offset(0, 400), 1000);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));

        expect(calls, 1);
        expect(find.byType(KuroLoader), findsOneWidget);

        done.complete();
        await tester.pump();
        await tester.pump(const Duration(seconds: 2));
        expect(find.byType(KuroLoader), findsNothing);
      },
    );

    testWidgets('a short pull does not refresh', (tester) async {
      var calls = 0;
      await tester.pumpWidget(list(() async => calls++));

      await tester.drag(find.text('Row 1'), const Offset(0, 40));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(calls, 0);
    });

    testWidgets('while being pulled the orb is only part formed', (
      tester,
    ) async {
      await tester.pumpWidget(list(() async {}));

      final gesture = await tester.startGesture(
        tester.getCenter(find.text('Row 1')),
      );
      await gesture.moveBy(const Offset(0, 60));
      await tester.pump();
      final opacity = tester.widget<Opacity>(
        find.descendant(
          of: find.byType(KuroLoader),
          matching: find.byType(Opacity),
        ),
      );
      expect(opacity.opacity, inExclusiveRange(0, 1));
      await gesture.up();
      await tester.pump(const Duration(seconds: 2));
    });
  });
}
