// Backup and restore: the file holds the library and settings and nothing
// private, reads back the same, refuses files that are not KURO's, and the two
// Settings rows drive it.

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kuro_music/providers/library_provider.dart';
import 'package:kuro_music/providers/player_provider.dart';
import 'package:kuro_music/providers/settings_provider.dart';
import 'package:kuro_music/services/library_backup.dart';
import 'package:kuro_music/services/storage_service.dart';
import 'package:kuro_music/theme/app_theme.dart';
import 'package:kuro_music/ui/settings/backup_actions.dart';
import 'package:kuro_music/ui/screens/settings_screen.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

final _favorites = jsonEncode([
  {'id': 'a', 'title': 'A'},
  {'id': 'b', 'title': 'B'},
]);

Map<String, Object> _phone() => {
  'kuro_favorites': _favorites,
  'kuro_playlists': jsonEncode([
    {'id': 'p1'},
  ]),
  'kuro_haptics': false,
  'kuro_sleep_default_minutes': 90,
  'kuro_accent_name': 'Mint',
  'kuro_equalizer_bands': ['0.0', '1.5', '0.0'],
  // Things a backup must leave out:
  'kuro_render_url': 'https://private.example',
  'kuro_render_key': 'secret-key',
  'kuro_downloaded_songs': '[{"id":"zz"}]',
  'kuro_home_cache': 'cache',
  'kuro_profile_picture': '/data/user/0/pic.jpg',
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late SharedPreferences prefs;

  Future<void> phone([Map<String, Object>? values]) async {
    SharedPreferences.setMockInitialValues(values ?? _phone());
    StorageService().resetForTesting();
    prefs = await SharedPreferences.getInstance();
  }

  group('export', () {
    test('holds the library and settings, marked as KURO', () async {
      await phone();
      final json =
          jsonDecode(
                await LibraryBackup.export(
                  appVersion: '1.0.0',
                  prefs: prefs,
                  now: DateTime.utc(2026, 1, 2, 3, 4),
                ),
              )
              as Map<String, dynamic>;
      expect(json['app'], 'kuro');
      expect(json['format'], LibraryBackup.format);
      expect(json['version'], '1.0.0');
      expect(json['createdAt'], '2026-01-02T03:04:00.000Z');
      final data = json['data'] as Map<String, dynamic>;
      expect(data['kuro_favorites'], _favorites);
      expect(data['kuro_haptics'], false);
      expect(data['kuro_sleep_default_minutes'], 90);
      expect(data['kuro_equalizer_bands'], ['0.0', '1.5', '0.0']);
    });

    test('leaves out downloads, caches, the backend and the sign-in', () async {
      await phone();
      final text = await LibraryBackup.export(appVersion: 'v', prefs: prefs);
      for (final private in [
        'private.example',
        'secret-key',
        'kuro_downloaded_songs',
        'kuro_home_cache',
        '/data/user/0/pic.jpg',
      ]) {
        expect(text, isNot(contains(private)), reason: private);
      }
    });
  });

  group('inspect', () {
    test('counts what is inside', () async {
      await phone();
      final summary = LibraryBackup.inspect(
        await LibraryBackup.export(appVersion: '1.0.0', prefs: prefs),
      )!;
      expect(summary.favorites, 2);
      expect(summary.playlists, 1);
      expect(summary.history, 0);
      expect(summary.settings, 4);
      expect(summary.appVersion, '1.0.0');
      expect(summary.createdAt, isNotNull);
    });

    test('files that are not KURO backups are refused', () {
      expect(LibraryBackup.inspect('not json'), isNull);
      expect(LibraryBackup.inspect('[1,2]'), isNull);
      expect(
        LibraryBackup.inspect('{"app":"other","format":1,"data":{}}'),
        isNull,
      );
      expect(LibraryBackup.inspect('{"app":"kuro","format":1}'), isNull);
    });

    test('a newer format than this version knows is refused', () {
      expect(
        LibraryBackup.inspect('{"app":"kuro","format":99,"data":{}}'),
        isNull,
      );
    });
  });

  group('restore', () {
    test('puts back every kind of value on another phone', () async {
      await phone();
      final text = await LibraryBackup.export(appVersion: 'v', prefs: prefs);

      await phone({
        'kuro_haptics': true,
        'kuro_render_url': 'https://mine.example',
      });
      final written = await LibraryBackup.restore(text, prefs: prefs);
      expect(written, 6);
      expect(prefs.getString('kuro_favorites'), _favorites);
      expect(prefs.getBool('kuro_haptics'), false);
      expect(prefs.getInt('kuro_sleep_default_minutes'), 90);
      expect(prefs.getString('kuro_accent_name'), 'Mint');
      expect(prefs.getStringList('kuro_equalizer_bands'), [
        '0.0',
        '1.5',
        '0.0',
      ]);
    });

    test('this phone\'s own backend address is not touched', () async {
      await phone();
      final text = await LibraryBackup.export(appVersion: 'v', prefs: prefs);
      await phone({'kuro_render_url': 'https://mine.example'});
      await LibraryBackup.restore(text, prefs: prefs);
      expect(prefs.getString('kuro_render_url'), 'https://mine.example');
    });

    test('keys outside the list in a hand-edited file are ignored', () async {
      await phone({});
      final text = jsonEncode({
        'app': 'kuro',
        'format': 1,
        'data': {
          'kuro_haptics': false,
          'kuro_render_key': 'planted',
          'something_else': 'x',
        },
      });
      final written = await LibraryBackup.restore(text, prefs: prefs);
      expect(written, 1);
      expect(prefs.getString('kuro_render_key'), isNull);
      expect(prefs.getString('something_else'), isNull);
    });

    test('a file that is not a backup writes nothing and says so', () async {
      await phone({'kuro_haptics': true});
      await expectLater(
        LibraryBackup.restore('{"app":"x"}', prefs: prefs),
        throwsFormatException,
      );
      expect(prefs.getBool('kuro_haptics'), true);
    });

    test(
      'a value of a strange type is skipped, the rest still restore',
      () async {
        await phone({});
        final text = jsonEncode({
          'app': 'kuro',
          'format': 1,
          'data': {
            'kuro_haptics': {'nested': true},
            'kuro_skip_silence': true,
          },
        });
        expect(await LibraryBackup.restore(text, prefs: prefs), 1);
        expect(prefs.getBool('kuro_skip_silence'), true);
      },
    );
  });

  test('the file name sorts by time', () {
    expect(
      LibraryBackup.fileName(DateTime(2026, 1, 2, 3, 4)),
      'kuro-backup-20260102-0304.json',
    );
  });

  group('in Settings > Storage', () {
    late SettingsProvider settings;
    late PlayerProvider player;
    late LibraryProvider library;

    setUp(() async {
      await phone({'kuro_smart_radio': false, ..._phone()});
      settings = SettingsProvider();
      library = LibraryProvider();
      player = PlayerProvider(
        hooks: PlayerTestHooks(loadAudio: (s, i, p) async => true),
      );
      addTearDown(() {
        player.dispose();
        library.dispose();
      });
    });

    Future<void> openStorage(WidgetTester tester) async {
      tester.view.physicalSize = const Size(390, 3000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<SettingsProvider>.value(value: settings),
            ChangeNotifierProvider<PlayerProvider>.value(value: player),
            ChangeNotifierProvider<LibraryProvider>.value(value: library),
          ],
          child: MaterialApp(
            theme: AppTheme.darkTheme,
            home: const SettingsScreen(),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(find.text('Storage').first);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
    }

    testWidgets('both rows are there', (tester) async {
      await openStorage(tester);
      expect(find.text('Back up library'), findsOneWidget);
      expect(find.text('Restore backup'), findsOneWidget);
    });
  });

  group('the two actions', () {
    Future<void> open(
      WidgetTester tester, {
      required Future<void> Function(BuildContext) tap,
    }) async {
      tester.view.physicalSize = const Size(390, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.darkTheme,
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => tap(context),
                child: const Text('go'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('go'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
    }

    testWidgets('Back up hands a named file to the share sheet', (
      tester,
    ) async {
      await tester.runAsync(phone);
      String? name;
      String? text;
      await tester.runAsync(() async {
        await open(
          tester,
          tap: (c) => BackupActions.backUp(
            c,
            version: '1.0.0',
            now: DateTime(2026, 1, 2, 3, 4),
            share: (n, t) async {
              name = n;
              text = t;
            },
          ),
        );
        await Future<void>.delayed(const Duration(milliseconds: 200));
      });
      expect(name, 'kuro-backup-20260102-0304.json');
      expect(LibraryBackup.inspect(text!)!.favorites, 2);
    });

    testWidgets('Restore: a file that is not a backup is refused', (
      tester,
    ) async {
      await tester.runAsync(() => phone({'kuro_haptics': true}));
      await tester.runAsync(() async {
        await open(
          tester,
          tap: (c) => BackupActions.restore(c, pick: () async => 'nonsense'),
        );
      });
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('That is not a KURO backup'), findsOneWidget);
      expect(find.text('Restore this backup?'), findsNothing);
      await tester.pump(const Duration(seconds: 5));
    });

    testWidgets('Restore: cancelling the picker does nothing', (tester) async {
      await tester.runAsync(phone);
      await tester.runAsync(() async {
        await open(
          tester,
          tap: (c) => BackupActions.restore(c, pick: () async => null),
        );
      });
      expect(find.byType(AlertDialog), findsNothing);
    });

    testWidgets('Restore: it asks, then writes, then closes KURO', (
      tester,
    ) async {
      late String backup;
      await tester.runAsync(() async {
        await phone();
        backup = await LibraryBackup.export(appVersion: 'v', prefs: prefs);
        await phone({'kuro_haptics': true});
      });
      var closed = false;
      await tester.runAsync(() async {
        await open(
          tester,
          tap: (c) => BackupActions.restore(
            c,
            pick: () async => backup,
            close: () async => closed = true,
          ),
        );
      });
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('Restore this backup?'), findsOneWidget);
      expect(find.textContaining('2 favourites'), findsOneWidget);
      expect(find.textContaining('1 playlist'), findsOneWidget);
      expect(prefs.getBool('kuro_haptics'), true, reason: 'not yet');

      await tester.runAsync(() async {
        await tester.tap(find.text('Restore'));
        await Future<void>.delayed(const Duration(milliseconds: 200));
      });
      await tester.pump(const Duration(milliseconds: 400));
      expect(prefs.getBool('kuro_haptics'), false);
      expect(find.text('Backup restored'), findsOneWidget);

      await tester.runAsync(() async {
        await tester.tap(find.text('Close KURO'));
        await Future<void>.delayed(const Duration(milliseconds: 100));
      });
      expect(closed, isTrue);
    });

    testWidgets('Restore: saying no writes nothing', (tester) async {
      late String backup;
      await tester.runAsync(() async {
        await phone();
        backup = await LibraryBackup.export(appVersion: 'v', prefs: prefs);
        await phone({'kuro_haptics': true});
      });
      await tester.runAsync(() async {
        await open(
          tester,
          tap: (c) => BackupActions.restore(c, pick: () async => backup),
        );
      });
      await tester.pump(const Duration(milliseconds: 400));
      await tester.tap(find.text('Cancel'));
      await tester.pump(const Duration(milliseconds: 400));
      expect(prefs.getBool('kuro_haptics'), true);
      expect(find.text('Backup restored'), findsNothing);
    });
  });
}
