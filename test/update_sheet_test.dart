// The update sheet (what it says, in-app APK progress & installer states, and
// browser fallback) plus the "Check for updates" action in Settings.
import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:kuro_music/models/app_update.dart';
import 'package:kuro_music/services/apk_updater.dart';
import 'package:kuro_music/services/storage_service.dart';
import 'package:kuro_music/services/update_checker.dart';
import 'package:kuro_music/services/update_watch.dart';
import 'package:kuro_music/theme/app_theme.dart';
import 'package:kuro_music/ui/settings/update_sheet.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/readability.dart';

const _update = AppUpdate(
  version: '1.1.0',
  title: 'KURO 1.1.0',
  notes: '# Highlights\n\n- Faster start\n\n- Fewer stalls',
  pageUrl: 'https://github.com/ruinstrife27/KURO/releases/tag/v1.1.0',
  apkUrl:
      'https://github.com/ruinstrife27/KURO/releases/download/v1.1.0/kuro.apk',
  apkSizeBytes: 20971520,
);

/// Fake `ApkUpdater` so widget tests can drive progress, cancellation,
/// permission prompts, and installer outcomes deterministically.
class _ControllableApkUpdater extends ApkUpdater {
  _ControllableApkUpdater({
    this.supported = true,
    required this.onDownload,
    this.onInstallCached,
    this.canInstall = false,
  }) : super(supportedPlatform: () => supported);

  final bool supported;
  final Future<ApkUpdateResult> Function(
    AppUpdate update,
    void Function(ApkDownloadProgress)? onProgress,
    ApkDownloadToken? token,
  ) onDownload;
  final Future<ApkInstallOutcome> Function(String apkPath)? onInstallCached;
  bool canInstall;

  @override
  Future<bool> canInstallPackages() async => canInstall;

  @override
  Future<ApkUpdateResult> downloadAndInstall(
    AppUpdate update, {
    void Function(ApkDownloadProgress progress)? onProgress,
    ApkDownloadToken? token,
  }) => onDownload(update, onProgress, token);

  @override
  Future<ApkInstallOutcome> installDownloadedApk(String apkPath) async {
    final handler = onInstallCached;
    if (handler != null) return handler(apkPath);
    return ApkInstallOutcome.launched;
  }
}

http.Response _release({String tag = 'v1.1.0'}) => http.Response.bytes(
  utf8.encode(
    jsonEncode({
      'tag_name': tag,
      'name': 'KURO $tag',
      'body': 'Faster start',
      'html_url': 'https://github.com/ruinstrife27/KURO/releases/tag/$tag',
    }),
  ),
  200,
  headers: {'content-type': 'application/json'},
);

UpdateWatch _watch(Future<http.Response> Function(http.Request) handler) =>
    UpdateWatch(checker: UpdateChecker.withClient(MockClient(handler)));

Widget _host(Widget child, {bool light = false}) => MaterialApp(
  theme: light ? AppTheme.lightTheme : AppTheme.darkTheme,
  home: Scaffold(body: Center(child: child)),
);

/// Opens the update sheet from a button, so its own route is there to close.
Future<void> _openSheet(
  WidgetTester tester, {
  required UpdateWatch watch,
  AppUpdate update = _update,
  ApkUpdater? updater,
  bool light = false,
}) async {
  await tester.pumpWidget(
    _host(
      Builder(
        builder: (context) => TextButton(
          onPressed: () => showUpdateSheet(
            context,
            update: update,
            current: '1.0.0',
            watch: watch,
            updater: updater,
          ),
          child: const Text('open'),
        ),
      ),
      light: light,
    ),
  );
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
}

void main() {
  late List<Uri> opened;
  late bool opens;
  late Future<bool> Function(Uri) realOpener;

  setUpAll(() => realOpener = ReleaseOpener.open);
  tearDownAll(() => ReleaseOpener.open = realOpener);

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    StorageService().resetForTesting();
    opened = [];
    opens = true;
    ReleaseOpener.open = (url) async {
      opened.add(url);
      return opens;
    };
  });

  for (final light in [false, true]) {
    final look = light ? 'Linen' : 'Midnight';

    testWidgets('$look: the sheet says what is new and what it would replace', (
      tester,
    ) async {
      await _openSheet(
        tester,
        watch: _watch((_) async => _release()),
        light: light,
      );

      expect(find.text('Update available'), findsOneWidget);
      expect(find.text('Version 1.1.0'), findsOneWidget);
      expect(find.text('You have 1.0.0'), findsOneWidget);
      expect(find.text('Highlights'), findsOneWidget);
      expect(find.text('Faster start'), findsOneWidget);
      expect(find.text('Fewer stalls'), findsOneWidget);
      expect(find.text('•'), findsNWidgets(2));
      expect(find.text('Update'), findsOneWidget);
      expect(find.text('Skip this version'), findsOneWidget);
      expect(find.text('Later'), findsOneWidget);
      expect(unreadableTexts(tester), isEmpty);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('renders subtitle, date, APK size, inline markdown, and Show full notes', (
    tester,
  ) async {
    final richUpdate = AppUpdate(
      version: '1.2.0',
      title: 'KURO 1.2.0 — Streaming Overhaul',
      notes: [
        '## Fixes',
        for (var i = 1; i <= 9; i++) '- **Fix $i** via `sandbox`',
      ].join('\n'),
      pageUrl: 'https://github.com/ruinstrife27/KURO/releases/tag/v1.2.0',
      apkUrl: 'https://github.com/ruinstrife27/KURO/releases/download/v1.2.0/kuro.apk',
      apkSizeBytes: 25794969,
      publishedAt: DateTime(2026, 12, 14),
    );
    await _openSheet(
      tester,
      watch: _watch((_) async => _release(tag: 'v1.2.0')),
      update: richUpdate,
    );

    expect(find.text('Streaming Overhaul'), findsOneWidget);
    expect(find.text('Dec 14, 2026 · 24.6 MB APK'), findsOneWidget);
    expect(find.text('Fixes'), findsOneWidget);
    expect(find.text('Fix 1 via sandbox'), findsOneWidget);
    expect(find.text('Fix 8 via sandbox'), findsNothing);
    expect(find.text('Show full notes'), findsOneWidget);

    await tester.tap(find.text('Show full notes'));
    await tester.pumpAndSettle();
    expect(find.text('Fix 9 via sandbox'), findsOneWidget);
    expect(find.text('Show less'), findsOneWidget);
  });

  testWidgets('Android in-app Update shows live progress bar, remembers notes, and launches system installer without browser', (
    tester,
  ) async {
    final finishDownload = Completer<ApkUpdateResult>();
    void Function(ApkDownloadProgress)? emitProgress;

    final updater = _ControllableApkUpdater(
      onDownload: (_, onProgress, _) {
        emitProgress = onProgress;
        return finishDownload.future;
      },
    );

    await _openSheet(
      tester,
      watch: _watch((_) async => _release()),
      updater: updater,
    );

    await tester.tap(find.text('Update'));
    await tester.pump();

    expect(find.text('Downloading update…'), findsOneWidget);
    expect(find.text('0%'), findsOneWidget);
    expect(find.text('Cancel'), findsOneWidget);

    emitProgress?.call(
      const ApkDownloadProgress(
        receivedBytes: 10485760,
        totalBytes: 20971520,
      ),
    );
    await tester.pump();

    expect(find.text('50%'), findsOneWidget);
    expect(find.text('10.0 MB of 20.0 MB'), findsOneWidget);
    expect(unreadableTexts(tester), isEmpty);

    finishDownload.complete(
      const ApkUpdateResult(
        outcome: ApkInstallOutcome.launched,
        apkPath: '/cache/kuro_updates/kuro-update-1.1.0.apk',
      ),
    );
    await tester.pumpAndSettle();

    // Never opened the external browser; closed the sheet and saved WhatsNew notes.
    expect(opened, isEmpty);
    expect(find.text('Version 1.1.0'), findsNothing);
    final kept = await StorageService().loadPendingUpdate();
    expect(kept?['version'], '1.1.0');
    expect(kept?['notes'], contains('Faster start'));
  });

  testWidgets('Cancel stops an in-flight APK download and returns to idle', (
    tester,
  ) async {
    ApkDownloadToken? capturedToken;
    final finishDownload = Completer<ApkUpdateResult>();

    final updater = _ControllableApkUpdater(
      onDownload: (_, _, token) {
        capturedToken = token;
        return finishDownload.future;
      },
    );

    await _openSheet(
      tester,
      watch: _watch((_) async => _release()),
      updater: updater,
    );

    await tester.tap(find.text('Update'));
    await tester.pump();
    expect(find.text('Downloading update…'), findsOneWidget);

    await tester.tap(find.text('Cancel'));
    await tester.pump();

    expect(capturedToken?.isCancelled, isTrue);
    expect(find.text('Update'), findsOneWidget);
    expect(find.text('Downloading update…'), findsNothing);

    finishDownload.complete(
      const ApkUpdateResult(outcome: ApkInstallOutcome.cancelled),
    );
    await tester.pumpAndSettle();
  });

  testWidgets('needsPermission keeps downloaded APK ready for instant Install update', (
    tester,
  ) async {
    var cachedInstallCalls = 0;
    final updater = _ControllableApkUpdater(
      onDownload: (_, _, _) async => const ApkUpdateResult(
        outcome: ApkInstallOutcome.needsPermission,
        apkPath: '/cache/kuro_updates/kuro-update-1.1.0.apk',
      ),
      onInstallCached: (path) async {
        cachedInstallCalls++;
        expect(path, '/cache/kuro_updates/kuro-update-1.1.0.apk');
        return ApkInstallOutcome.launched;
      },
    );

    await _openSheet(
      tester,
      watch: _watch((_) async => _release()),
      updater: updater,
    );

    await tester.tap(find.text('Update'));
    await tester.pumpAndSettle();

    expect(find.text('Update downloaded'), findsOneWidget);
    expect(find.text('Install update'), findsOneWidget);
    expect(unreadableTexts(tester), isEmpty);

    await tester.tap(find.text('Install update'));
    await tester.pumpAndSettle();

    expect(cachedInstallCalls, 1);
    expect(find.text('Version 1.1.0'), findsNothing);
  });

  testWidgets('returning from system settings with install permission closes waiting sheet', (
    tester,
  ) async {
    final updater = _ControllableApkUpdater(
      canInstall: false,
      onDownload: (_, _, _) async => const ApkUpdateResult(
        outcome: ApkInstallOutcome.needsPermission,
        apkPath: '/cache/kuro_updates/kuro-update-1.1.0.apk',
      ),
    );

    await _openSheet(
      tester,
      watch: _watch((_) async => _release()),
      updater: updater,
    );

    await tester.tap(find.text('Update'));
    await tester.pumpAndSettle();
    expect(find.text('Update downloaded'), findsOneWidget);

    updater.canInstall = true;
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();

    expect(find.text('Version 1.1.0'), findsNothing);
  });

  testWidgets('failed in-app download offers Try again and Open in browser fallback', (
    tester,
  ) async {
    final updater = _ControllableApkUpdater(
      onDownload: (_, _, _) async =>
          const ApkUpdateResult(outcome: ApkInstallOutcome.failed),
    );

    await _openSheet(
      tester,
      watch: _watch((_) async => _release()),
      updater: updater,
    );

    await tester.tap(find.text('Update'));
    await tester.pumpAndSettle();

    expect(find.text('Could not download update'), findsOneWidget);
    expect(find.text('Try again'), findsOneWidget);
    expect(find.text('Open in browser'), findsOneWidget);
    expect(unreadableTexts(tester), isEmpty);

    await tester.tap(find.text('Open in browser'));
    await tester.pumpAndSettle();

    expect(opened.single.toString(), endsWith('kuro.apk'));
    expect(find.text('Version 1.1.0'), findsNothing);
  });

  testWidgets('non-Android or non-APK release falls back to browser and handles browser error', (
    tester,
  ) async {
    final unsupported = _ControllableApkUpdater(
      supported: false,
      onDownload: (_, _, _) async =>
          const ApkUpdateResult(outcome: ApkInstallOutcome.failed),
    );

    opens = false;
    await _openSheet(
      tester,
      watch: _watch((_) async => _release()),
      updater: unsupported,
    );
    await tester.tap(find.text('Update'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.text('Could not open the download page'), findsOneWidget);
    expect(find.text('Version 1.1.0'), findsOneWidget);

    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();
  });

  testWidgets('Skip this version clears available badge; Later keeps it', (tester) async {
    final watch1 = _watch((_) async => _release());
    watch1.noteAvailable(_update);
    await _openSheet(tester, watch: watch1);
    await tester.tap(find.text('Skip this version'));
    await tester.pumpAndSettle();
    expect(await StorageService().loadSkippedUpdate(), '1.1.0');
    expect(watch1.available.value, isNull);

    SharedPreferences.setMockInitialValues({});
    StorageService().resetForTesting();
    final watch2 = _watch((_) async => _release());
    await _openSheet(tester, watch: watch2);
    await tester.tap(find.text('Later'));
    await tester.pumpAndSettle();
    expect(await StorageService().loadSkippedUpdate(), isNull);
    expect(watch2.available.value?.version, '1.1.0');
  });

  group('the check the listener asks for', () {
    Future<void> check(WidgetTester tester, UpdateWatch watch) async {
      await tester.pumpWidget(
        _host(
          Builder(
            builder: (context) => TextButton(
              onPressed: () =>
                  runUpdateCheck(context, current: '1.0.0', watch: watch),
              child: const Text('check'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('check'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
    }

    testWidgets('a newer release opens the sheet', (tester) async {
      await check(tester, _watch((_) async => _release()));
      await tester.pumpAndSettle();

      expect(find.text('Update available'), findsOneWidget);
      expect(find.text('Version 1.1.0'), findsOneWidget);
    });

    testWidgets('the newest build already installed says so', (tester) async {
      await check(tester, _watch((_) async => _release(tag: 'v1.0.0')));

      expect(find.text('KURO is up to date'), findsOneWidget);
      expect(find.text('Update available'), findsNothing);
      await tester.pump(const Duration(seconds: 4));
      await tester.pumpAndSettle();
    });

    testWidgets('nothing published yet is up to date, not a failure', (
      tester,
    ) async {
      await check(
        tester,
        _watch((_) async => http.Response('{"message":"Not Found"}', 404)),
      );

      expect(find.text('KURO is up to date'), findsOneWidget);
      expect(find.text('Could not check for updates'), findsNothing);
      await tester.pump(const Duration(seconds: 4));
      await tester.pumpAndSettle();
    });

    testWidgets('a check that does not get through says so', (tester) async {
      await check(tester, _watch((_) async => http.Response('no', 500)));

      expect(find.text('Could not check for updates'), findsOneWidget);
      await tester.pump(const Duration(seconds: 4));
      await tester.pumpAndSettle();
    });
  });
}
