// Downloading on mobile data: Wi-Fi only is on by default and then a download
// waits; with it off the listener is asked first and can say no.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kuro_music/services/network_kind.dart';
import 'package:kuro_music/services/storage_service.dart';
import 'package:kuro_music/theme/app_theme.dart';
import 'package:kuro_music/ui/player/download_gate.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  tearDown(() => NetworkType.override = null);

  Future<void> setUpApp(
    WidgetTester tester, {
    required NetworkKind kind,
    required bool wifiOnly,
    required List<bool> answers,
  }) async {
    SharedPreferences.setMockInitialValues({
      'kuro_wifi_only_downloads': wifiOnly,
    });
    StorageService().resetForTesting();
    NetworkType.override = () async => kind;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.darkTheme,
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () async =>
                    answers.add(await mayDownloadNow(context)),
                child: const Text('Download'),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> press(WidgetTester tester) async {
    await tester.runAsync(() async {
      await tester.tap(find.text('Download'));
      await Future<void>.delayed(const Duration(milliseconds: 50));
    });
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
  }

  // Lets the dialog close and the answer reach the caller.
  Future<void> settle(WidgetTester tester) async {
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    await tester.pump(const Duration(milliseconds: 400));
  }

  testWidgets('on Wi-Fi it goes ahead without a word', (tester) async {
    final answers = <bool>[];
    await setUpApp(
      tester,
      kind: NetworkKind.wifi,
      wifiOnly: true,
      answers: answers,
    );
    await press(tester);
    expect(answers, [true]);
    expect(find.byType(AlertDialog), findsNothing);
    expect(find.text('Waiting for Wi-Fi'), findsNothing);
  });

  testWidgets('Wi-Fi only on, mobile data: it waits and says so', (
    tester,
  ) async {
    final answers = <bool>[];
    await setUpApp(
      tester,
      kind: NetworkKind.cellular,
      wifiOnly: true,
      answers: answers,
    );
    await press(tester);
    expect(answers, [false]);
    expect(find.text('Waiting for Wi-Fi'), findsOneWidget);
    expect(find.byType(AlertDialog), findsNothing);
    await tester.pump(const Duration(seconds: 4));
  });

  testWidgets('Wi-Fi only off, mobile data: it asks, and Cancel stops it', (
    tester,
  ) async {
    final answers = <bool>[];
    await setUpApp(
      tester,
      kind: NetworkKind.cellular,
      wifiOnly: false,
      answers: answers,
    );
    await press(tester);
    expect(find.text('Download using mobile data?'), findsOneWidget);
    expect(answers, isEmpty, reason: 'nothing starts before the answer');

    await tester.tap(find.text('Cancel'));
    await settle(tester);
    expect(answers, [false]);
  });

  testWidgets('Wi-Fi only off, mobile data: Download goes ahead', (
    tester,
  ) async {
    final answers = <bool>[];
    await setUpApp(
      tester,
      kind: NetworkKind.cellular,
      wifiOnly: false,
      answers: answers,
    );
    await press(tester);
    await tester.tap(find.widgetWithText(TextButton, 'Download').last);
    await settle(tester);
    expect(answers, [true]);
  });

  testWidgets('Wi-Fi only off, on Wi-Fi: no question', (tester) async {
    final answers = <bool>[];
    await setUpApp(
      tester,
      kind: NetworkKind.wifi,
      wifiOnly: false,
      answers: answers,
    );
    await press(tester);
    expect(answers, [true]);
    expect(find.byType(AlertDialog), findsNothing);
  });
}
