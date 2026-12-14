import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kuro_music/theme/app_theme.dart';
import 'package:kuro_music/ui/player/now_playing_parts.dart';
import 'package:kuro_music/ui/widgets/kuro_glass_surface.dart';

Widget _app(Widget body, {ThemeData? theme}) => MaterialApp(
  theme: theme ?? AppTheme.darkTheme,
  home: Scaffold(
    body: Padding(
      padding: const EdgeInsets.all(24),
      child: Center(child: body),
    ),
  ),
);

void main() {
  group('NowPlayingScrubber', () {
    Widget scrubber({
      Duration position = const Duration(seconds: 30),
      Duration duration = const Duration(seconds: 200),
      required ValueChanged<Duration> onSeek,
    }) => _app(
      NowPlayingScrubber(
        position: position,
        duration: duration,
        onSeek: onSeek,
      ),
    );

    testWidgets('shows the time played and the time left', (tester) async {
      await tester.pumpWidget(scrubber(onSeek: (_) {}));
      expect(find.text('0:30'), findsOneWidget);
      expect(find.text('-2:50'), findsOneWidget);
    });

    testWidgets('a tap seeks to that place on the line', (tester) async {
      Duration? sought;
      await tester.pumpWidget(scrubber(onSeek: (d) => sought = d));
      final box = tester.getRect(find.byType(NowPlayingScrubber));
      await tester.tapAt(Offset(box.left + box.width * 0.75, box.top + 20));
      expect(sought, isNotNull);
      expect(sought!.inSeconds, closeTo(150, 2));
    });

    testWidgets(
      'dragging shows where it would land, and seeks once, when the finger lifts',
      (tester) async {
        final seeks = <Duration>[];
        await tester.pumpWidget(scrubber(onSeek: seeks.add));
        final box = tester.getRect(find.byType(NowPlayingScrubber));
        final gesture = await tester.startGesture(
          Offset(box.left + 10, box.top + 20),
        );
        await gesture.moveTo(Offset(box.left + box.width * 0.5, box.top + 20));
        await tester.pump(const Duration(milliseconds: 250));

        expect(
          seeks,
          isEmpty,
          reason: 'nothing is sought while the finger is down',
        );
        expect(
          find.text('1:40'),
          findsWidgets,
          reason: 'half of 3:20, in the bubble and the label',
        );

        await gesture.up();
        await tester.pump(const Duration(milliseconds: 250));
        expect(seeks, hasLength(1));
        expect(seeks.single.inSeconds, closeTo(100, 2));
        expect(
          find.text('0:30'),
          findsOneWidget,
          reason: 'back to following the song',
        );
      },
    );

    testWidgets('dragging past either end stays inside the song', (
      tester,
    ) async {
      final seeks = <Duration>[];
      await tester.pumpWidget(scrubber(onSeek: seeks.add));
      final box = tester.getRect(find.byType(NowPlayingScrubber));
      final gesture = await tester.startGesture(
        Offset(box.center.dx, box.top + 20),
      );
      await gesture.moveTo(Offset(box.right + 200, box.top + 20));
      await gesture.up();
      await tester.pump();
      expect(seeks.single, const Duration(seconds: 200));
    });

    testWidgets('does nothing while the length is not known yet', (
      tester,
    ) async {
      final seeks = <Duration>[];
      await tester.pumpWidget(
        scrubber(
          duration: Duration.zero,
          position: Duration.zero,
          onSeek: seeks.add,
        ),
      );
      final box = tester.getRect(find.byType(NowPlayingScrubber));
      await tester.tapAt(Offset(box.center.dx, box.top + 20));
      expect(seeks, isEmpty);
      expect(find.text('-:--'), findsOneWidget);
    });

    testWidgets(
      'a screen reader can read the position and move it by ten seconds',
      (tester) async {
        final handle = tester.ensureSemantics();
        Duration? sought;
        await tester.pumpWidget(scrubber(onSeek: (d) => sought = d));

        final position = find.semantics.byLabel('Song position');
        expect(
          tester.getSemantics(find.bySemanticsLabel('Song position')).value,
          '0:30 of 3:20',
        );
        tester.semantics.increase(position);
        expect(sought, const Duration(seconds: 40));
        tester.semantics.decrease(position);
        expect(sought, const Duration(seconds: 20));
        handle.dispose();
      },
    );

    testWidgets('draws in both looks without error', (tester) async {
      for (final theme in [AppTheme.darkTheme, AppTheme.lightTheme]) {
        await tester.pumpWidget(
          _app(
            NowPlayingScrubber(
              position: const Duration(seconds: 5),
              duration: const Duration(seconds: 50),
              onSeek: (_) {},
            ),
            theme: theme,
          ),
        );
        await tester.pump();
        expect(tester.takeException(), isNull);
      }
    });
  });

  group('ViewSwitch', () {
    testWidgets('is one bare lyrics key that turns the lyrics on and off', (
      tester,
    ) async {
      var lyrics = false;
      await tester.pumpWidget(
        _app(
          StatefulBuilder(
            builder: (context, setState) => ViewSwitch(
              lyrics: lyrics,
              onChanged: (v) => setState(() => lyrics = v),
            ),
          ),
        ),
      );
      expect(find.byIcon(Icons.lyrics_outlined), findsOneWidget);

      await tester.tap(find.bySemanticsLabel('Lyrics'));
      await tester.pump(const Duration(milliseconds: 300));
      expect(lyrics, isTrue);
      expect(
        find.byIcon(Icons.lyrics_rounded),
        findsOneWidget,
        reason: 'filled while the lyrics show',
      );

      await tester.tap(find.bySemanticsLabel('Lyrics'));
      await tester.pump(const Duration(milliseconds: 300));
      expect(lyrics, isFalse, reason: 'pressed again, back to the cover');
      expect(
        find.text('Visual'),
        findsNothing,
        reason: 'there is no visualizer any more',
      );
    });
  });

  group('ToolKey', () {
    testWidgets('is a 48 dp bare icon, with no shape drawn around it', (
      tester,
    ) async {
      var taps = 0;
      await tester.pumpWidget(
        _app(
          ToolKey(
            icon: Icons.bedtime_outlined,
            label: 'Sleep timer',
            onTap: () => taps++,
          ),
        ),
      );
      expect(tester.getSize(find.byType(ToolKey)), const Size(48, 48));
      expect(
        find.descendant(
          of: find.byType(ToolKey),
          matching: find.byType(KuroGlassSurface),
        ),
        findsNothing,
      );
      expect(
        find.descendant(
          of: find.byType(ToolKey),
          matching: find.byType(DecoratedBox),
        ),
        findsNothing,
      );
      await tester.tap(find.byType(ToolKey));
      expect(taps, 1);
    });

    testWidgets('can show a word under the icon, or the word alone', (
      tester,
    ) async {
      await tester.pumpWidget(
        _app(
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              ToolKey(
                icon: Icons.bedtime_rounded,
                label: 'Sleep timer',
                text: '12m',
                on: true,
                onTap: () {},
              ),
              ToolKey(
                icon: Icons.speed_rounded,
                label: 'Playback speed',
                text: '1.25×',
                textOnly: true,
                onTap: () {},
              ),
            ],
          ),
        ),
      );
      expect(find.text('12m'), findsOneWidget);
      expect(find.byIcon(Icons.bedtime_rounded), findsOneWidget);
      expect(find.text('1.25×'), findsOneWidget);
      expect(
        find.byIcon(Icons.speed_rounded),
        findsNothing,
        reason: 'the word stands for it',
      );
    });
  });

  group('labels', () {
    test('the speed reads naturally', () {
      expect(speedLabel(1.0), '1×');
      expect(speedLabel(2.0), '2×');
      expect(speedLabel(1.25), '1.25×');
      expect(speedLabel(0.75), '0.75×');
    });

    test('the sleep timer rounds up to a whole minute', () {
      expect(sleepLabel(const Duration(minutes: 12)), '13m');
      expect(sleepLabel(const Duration(seconds: 20)), '1m');
    });
  });
}
