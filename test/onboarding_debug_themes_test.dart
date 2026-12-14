// The introduction and the debug console in both looks: they draw without
// errors and their text can be read on the page (Midnight and Linen).

import 'package:flutter/material.dart';
import 'package:kuro_music/providers/profile_provider.dart';
import 'package:kuro_music/providers/settings_provider.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:kuro_music/models/song_model.dart';
import 'package:kuro_music/services/artist_pick_service.dart';
import 'package:kuro_music/services/debug_log_service.dart';
import 'package:kuro_music/services/permission_service.dart';
import 'package:kuro_music/services/storage_service.dart';
import 'package:kuro_music/theme/app_theme.dart';
import 'package:kuro_music/ui/screens/onboarding_screen.dart';
import 'package:kuro_music/services/youtube_access.dart';
import 'package:kuro_music/ui/debug/debug_screen.dart';

import 'support/readability.dart';
import 'support/real_fonts.dart';

SongModel _song(String id, String artist) => SongModel(
  id: id,
  title: 'Song $id',
  artist: artist,
  thumbnailUrl: '',
  duration: const Duration(minutes: 3),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  var realFonts = false;
  setUpAll(() async => realFonts = await loadRealFonts());

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    StorageService().resetForTesting();
  });

  void ignoreOverflowWithoutRealFonts() {
    if (realFonts) return;
    final previous = FlutterError.onError;
    FlutterError.onError = (d) {
      if (d.exceptionAsString().contains('overflowed')) return;
      previous?.call(d);
    };
    addTearDown(() => FlutterError.onError = previous);
  }

  for (final light in [false, true]) {
    final look = light ? 'Linen' : 'Midnight';

    testWidgets('$look: the introduction steps are readable', (tester) async {
      ignoreOverflowWithoutRealFonts();
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final service = ArtistPickService(
        artistId: (_) async => null,
        artistSearch: (_) async => const [],
        profile: (_) async => throw StateError('offline'),
        search: (q) async => [_song('a', 'Air'), _song('b', 'Bo')],
      );
      final permissions = PermissionService.custom(
        notificationAccess: () async => PermissionAccess.denied,
        requestNotifications: () async => PermissionAccess.denied,
        openSettings: () async => true,
      );
      final profile = ProfileProvider();
      final settings = SettingsProvider();
      addTearDown(() {
        profile.dispose();
        settings.dispose();
      });
      await tester.pumpWidget(
        MaterialApp(
          theme: light ? AppTheme.lightTheme : AppTheme.darkTheme,
          home: OnboardingScreen(
            artistService: service,
            permissionService: permissions,
            profile: profile,
            settings: settings,
            warmImages: false,
            finish: (profile, artists, onPhase) async {},
            destination: (_) => const Scaffold(body: SizedBox()),
            minBuilding: Duration.zero,
            searchDebounce: const Duration(milliseconds: 20),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 600));

      // Welcome, then the genre step (cards paint their own dark gradient).
      // The selected tab label sits on its own light pill, not on the page.
      List<String> unreadable() => [
        for (final t in unreadableTexts(tester))
          if (!RegExp(r'^"(Overview|Logs|Requests)"').hasMatch(t)) t,
      ];
      var bad = unreadable();
      expect(bad, isEmpty, reason: 'welcome: ${bad.take(6).join(', ')}');

      Future<void> settle() async {
        for (var i = 0; i < 12; i++) {
          await tester.pump(const Duration(milliseconds: 60));
        }
      }

      await tester.tap(find.text('Get started'));
      await settle();
      bad = unreadable();
      expect(bad, isEmpty, reason: 'profile: ${bad.take(6).join(', ')}');

      await tester.tap(find.text('Skip'));
      await settle();
      bad = unreadable();
      expect(bad, isEmpty, reason: 'genres: ${bad.take(6).join(', ')}');

      // One genre picked (a filled pill), to read the picked look too.
      await tester.tap(find.text('Pop & Hits'));
      await tester.pump(const Duration(milliseconds: 60));
      await tester.pump(const Duration(milliseconds: 400));
      bad = unreadable();
      expect(bad, isEmpty, reason: 'a picked genre: ${bad.take(6).join(', ')}');

      for (final genre in ['Lo-Fi & Chill', 'Pinoy R&B']) {
        await tester.ensureVisible(find.text(genre));
        await tester.tap(find.text(genre));
        await tester.pump(const Duration(milliseconds: 100));
      }
      await tester.tap(find.text('Continue'));
      await settle();
      bad = unreadable();
      expect(bad, isEmpty, reason: 'artists: ${bad.take(6).join(', ')}');

      await tester.tap(find.text('Joji'));
      await tester.pump(const Duration(milliseconds: 60));
      await tester.pump(const Duration(milliseconds: 400));
      bad = unreadable();
      expect(
        bad,
        isEmpty,
        reason: 'a picked artist: ${bad.take(6).join(', ')}',
      );

      await tester.tap(find.text('Continue · 1 picked'));
      await settle();
      bad = unreadable();
      expect(bad, isEmpty, reason: 'moments: ${bad.take(6).join(', ')}');

      await tester.tap(find.text('On the move'));
      await tester.pump(const Duration(milliseconds: 60));
      await tester.pump(const Duration(milliseconds: 400));
      bad = unreadable();
      expect(
        bad,
        isEmpty,
        reason: 'a picked moment: ${bad.take(6).join(', ')}',
      );

      await tester.tap(find.text('Continue'));
      await settle();
      expect(find.text('Allow notifications'), findsOneWidget);
      bad = unreadable();
      expect(bad, isEmpty, reason: 'permissions: ${bad.take(6).join(', ')}');
    });

    testWidgets('$look: the debug screen is readable on every tab', (
      tester,
    ) async {
      ignoreOverflowWithoutRealFonts();
      tester.view.physicalSize = const Size(780, 1688);
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.reset);
      DebugLogService().error(
        'Test',
        'Something failed',
        error: 'details here',
      );
      DebugLogService().stream('Test', 'Resolved a stream');
      DebugLogService().network('Test', 'Slow response');
      final monitor = YoutubeAccessMonitor();
      monitor.recordSuccess('Stream lookup');
      monitor.recordBlock(
        'Stream lookup',
        YoutubeBlockKind.rateLimited,
        'HTTP 429',
      );
      monitor.recordBlock(
        'YouTube Music',
        YoutubeBlockKind.botCheck,
        'Sign in to confirm',
      );
      await tester.pumpWidget(
        MaterialApp(
          theme: light ? AppTheme.lightTheme : AppTheme.darkTheme,
          home: DebugScreen(monitor: monitor),
        ),
      );
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.text('YouTube is blocking requests'), findsOneWidget);
      // The selected tab label sits on its own light pill, not on the page.
      List<String> unreadable() => [
        for (final t in unreadableTexts(tester))
          if (!RegExp(r'^"(Overview|Logs|Requests)"').hasMatch(t)) t,
      ];
      var bad = unreadable();
      expect(bad, isEmpty, reason: 'overview: ${bad.take(6).join(', ')}');

      await tester.tap(find.text('Logs'));
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('Something failed'), findsOneWidget);
      bad = unreadable();
      expect(bad, isEmpty, reason: 'logs: ${bad.take(6).join(', ')}');

      await tester.tap(find.text('Requests'));
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.textContaining('Bot check'), findsWidgets);
      bad = unreadable();
      expect(bad, isEmpty, reason: 'requests: ${bad.take(6).join(', ')}');
    });
  }
}
