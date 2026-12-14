// Permissions: the state behind the page and Settings, the rows both show, and
// the introduction's bottom bar and progress.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:kuro_music/providers/permissions_state.dart';
import 'package:kuro_music/providers/settings_provider.dart';
import 'package:kuro_music/services/onboarding_rules.dart';
import 'package:kuro_music/services/permission_service.dart';
import 'package:kuro_music/services/storage_service.dart';
import 'package:kuro_music/theme/app_theme.dart';
import 'package:kuro_music/ui/onboarding/onboarding_chrome.dart';
import 'package:kuro_music/ui/onboarding/welcome_step.dart';
import 'package:kuro_music/ui/permissions/permission_rows.dart';
import 'package:kuro_music/ui/screens/settings_screen.dart';

import 'support/readability.dart';
import 'support/real_fonts.dart';

class _Phone {
  PermissionAccess access = PermissionAccess.denied;
  PermissionAccess answer = PermissionAccess.granted;
  int requests = 0;
  int settings = 0;

  late final PermissionService service = PermissionService.custom(
    notificationAccess: () async => access,
    requestNotifications: () async {
      requests++;
      access = answer;
      return answer;
    },
    openSettings: () async {
      settings++;
      return true;
    },
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  var realFonts = false;
  setUpAll(() async => realFonts = await loadRealFonts());

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    StorageService().resetForTesting();
  });

  group('PermissionsState', () {
    test('reads whether notifications are on', () async {
      final phone = _Phone()..access = PermissionAccess.granted;
      final state = PermissionsState(service: phone.service);
      expect(state.loaded, isFalse);
      await state.refresh();
      expect(state.loaded, isTrue);
      expect(state.notificationsOn, isTrue);
      expect(state.needsSettings, isFalse);
      state.dispose();
    });

    test(
      'asks once; a refusal then sends the listener to the phone settings',
      () async {
        final phone = _Phone()..answer = PermissionAccess.denied;
        final state = PermissionsState(service: phone.service);
        await state.refresh();
        expect(
          state.needsSettings,
          isFalse,
          reason: 'the system can still ask',
        );

        expect(await state.allowNotifications(), isFalse);
        expect(phone.requests, 1);
        expect(
          state.needsSettings,
          isTrue,
          reason: 'asked once and still not allowed',
        );

        expect(await state.allowNotifications(), isFalse);
        expect(phone.requests, 1, reason: 'not asked again');
        expect(phone.settings, 1);
        state.dispose();
      },
    );

    test(
      'a permission refused for good goes straight to the phone settings',
      () async {
        final phone = _Phone()..access = PermissionAccess.blocked;
        final state = PermissionsState(service: phone.service);
        await state.refresh();
        expect(state.needsSettings, isTrue);

        await state.allowNotifications();
        expect(phone.requests, 0);
        expect(phone.settings, 1);
        state.dispose();
      },
    );

    test(
      'allowed in the dialog is on afterwards, and asks for nothing more',
      () async {
        final phone = _Phone();
        final state = PermissionsState(service: phone.service);
        await state.refresh();

        expect(await state.allowNotifications(), isTrue);
        expect(state.notificationsOn, isTrue);
        expect(await state.allowNotifications(), isTrue);
        expect(phone.requests, 1);
        state.dispose();
      },
    );

    test(
      'coming back from the phone settings with it allowed is seen by refresh',
      () async {
        final phone = _Phone()..access = PermissionAccess.blocked;
        final state = PermissionsState(service: phone.service);
        await state.refresh();
        expect(state.notificationsOn, isFalse);

        phone.access = PermissionAccess.granted;
        await state.refresh();
        expect(state.notificationsOn, isTrue);
        expect(state.needsSettings, isFalse);
        state.dispose();
      },
    );

    test(
      'answers that arrive after it is let go change nothing and throw nothing',
      () async {
        final phone = _Phone();
        final state = PermissionsState(service: phone.service);
        final pending = state.refresh();
        state.dispose();
        await pending;
      },
    );

    test('tells its listeners when it changes', () async {
      final phone = _Phone();
      final state = PermissionsState(service: phone.service);
      var told = 0;
      state.addListener(() => told++);
      await state.refresh();
      await state.allowNotifications();
      expect(told, greaterThanOrEqualTo(3));
      state.dispose();
    });
  });

  group('PermissionsPanel', () {
    Future<void> pump(
      WidgetTester tester,
      PermissionsState state, {
      bool light = false,
    }) async {
      if (!realFonts) {
        final previous = FlutterError.onError;
        FlutterError.onError = (d) {
          if (d.exceptionAsString().contains('overflowed')) return;
          previous?.call(d);
        };
        addTearDown(() => FlutterError.onError = previous);
      }
      tester.view.physicalSize = const Size(390, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          theme: light ? AppTheme.lightTheme : AppTheme.darkTheme,
          home: Scaffold(
            body: SingleChildScrollView(
              padding: const EdgeInsets.all(20),
              child: PermissionsPanel(state: state),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
    }

    testWidgets('lists what can be changed and what is already on', (
      tester,
    ) async {
      final state = PermissionsState(service: _Phone().service);
      await pump(tester, state);

      for (final title in [
        'Notifications',
        'Unrestricted battery',
        'Internet',
        'Play in the background',
        'Stay awake while playing',
      ]) {
        expect(find.text(title), findsOneWidget, reason: title);
      }
      expect(find.text('Off'), findsOneWidget);
      expect(find.text('On'), findsNWidgets(3));
      state.dispose();
    });

    testWidgets('Allow asks, and the row turns on', (tester) async {
      final phone = _Phone();
      final state = PermissionsState(service: phone.service);
      await pump(tester, state);

      await tester.tap(find.text('Allow'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(phone.requests, 1);
      expect(find.text('Allow'), findsNothing);
      expect(find.text('On'), findsNWidgets(4));
      state.dispose();
    });

    testWidgets('a refused permission offers the phone settings instead', (
      tester,
    ) async {
      final phone = _Phone()..access = PermissionAccess.blocked;
      final state = PermissionsState(service: phone.service);
      await pump(tester, state);

      expect(find.text('Allow'), findsNothing);
      await tester.tap(find.text('Open settings'));
      await tester.pump();
      expect(phone.settings, 1);
      state.dispose();
    });

    testWidgets('the battery row opens the phone settings', (tester) async {
      final phone = _Phone();
      final state = PermissionsState(service: phone.service);
      await pump(tester, state);

      await tester.tap(find.text('Battery settings'));
      await tester.pump();
      expect(phone.settings, 1);
      state.dispose();
    });

    testWidgets(
      'checks again when the app comes back from the phone settings',
      (tester) async {
        final phone = _Phone()..access = PermissionAccess.blocked;
        final state = PermissionsState(service: phone.service);
        await pump(tester, state);
        expect(find.text('Off'), findsOneWidget);

        phone.access = PermissionAccess.granted;
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.inactive,
        );
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));
        expect(find.text('Off'), findsNothing);
        expect(find.text('On'), findsNWidgets(4));
        state.dispose();
      },
    );

    for (final light in [false, true]) {
      testWidgets(
        '${light ? 'Linen' : 'Midnight'}: reads well, allowed or not',
        (tester) async {
          final phone = _Phone();
          final state = PermissionsState(service: phone.service);
          await pump(tester, state, light: light);
          expect(unreadableTexts(tester), isEmpty);

          phone.access = PermissionAccess.granted;
          await state.refresh();
          await tester.pump(const Duration(milliseconds: 100));
          expect(unreadableTexts(tester), isEmpty);
          state.dispose();
        },
      );
    }
  });

  group('Settings', () {
    testWidgets('shows the permissions, where notifications can be allowed', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(390, 3600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      if (!realFonts) {
        final previous = FlutterError.onError;
        FlutterError.onError = (d) {
          if (d.exceptionAsString().contains('overflowed')) return;
          previous?.call(d);
        };
        addTearDown(() => FlutterError.onError = previous);
      }
      final settings = SettingsProvider();
      await tester.pumpWidget(
        ChangeNotifierProvider<SettingsProvider>.value(
          value: settings,
          child: MaterialApp(
            theme: AppTheme.darkTheme,
            home: const SettingsScreen(),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(find.text('Permissions'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text('Notifications'), findsOneWidget);
      expect(find.text('Unrestricted battery'), findsOneWidget);
      expect(find.text('Internet'), findsOneWidget);
    });
  });

  group('OnboardingProgress', () {
    testWidgets(
      'has a pill for each step but building, and the current one is the long one',
      (tester) async {
        Future<List<double>> widths(OnboardingStep step) async {
          await tester.pumpWidget(
            MaterialApp(
              theme: AppTheme.darkTheme,
              home: Scaffold(body: OnboardingProgress(step: step)),
            ),
          );
          await tester.pump(const Duration(seconds: 1));
          return [
            for (final box in tester.widgetList<AnimatedContainer>(
              find.byType(AnimatedContainer),
            ))
              (box.constraints?.maxWidth ?? 0),
          ];
        }

        final onArtists = await widths(OnboardingStep.artists);
        expect(onArtists, hasLength(OnboardingStep.values.length - 1));
        expect(onArtists[OnboardingStep.artists.index], 24);
        expect(onArtists.where((w) => w == 7), hasLength(onArtists.length - 1));

        final building = await widths(OnboardingStep.building);
        expect(
          building.where((w) => w == 24),
          isEmpty,
          reason: 'all done, none current',
        );
      },
    );

    testWidgets('says which step it is on', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.darkTheme,
          home: const Scaffold(
            body: OnboardingProgress(step: OnboardingStep.genres),
          ),
        ),
      );
      expect(find.bySemanticsLabel('Step 3 of 6'), findsOneWidget);
    });
  });

  group('OnboardingBottomBar', () {
    Future<void> pump(WidgetTester tester, OnboardingBottomBar bar) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.darkTheme,
          home: Scaffold(
            body: Align(alignment: Alignment.bottomCenter, child: bar),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 400));
    }

    testWidgets('the main button fills the width and presses', (tester) async {
      var pressed = 0;
      await pump(
        tester,
        OnboardingBottomBar(label: 'Continue', onPrimary: () => pressed++),
      );
      final size = tester.getSize(find.text('Continue').first);
      expect(size.width, lessThan(200));
      await tester.tap(find.text('Continue'));
      expect(pressed, 1);
      // 20 dp of padding each side of a 800 dp wide test screen.
      final button = tester.getSize(
        find
            .ancestor(
              of: find.text('Continue'),
              matching: find.byType(AnimatedSwitcher),
            )
            .first,
      );
      expect(button.width, 800 - 40);
    });

    testWidgets(
      'a resting button does nothing, and Back and the quiet button appear when given',
      (tester) async {
        var back = 0, quiet = 0;
        await pump(
          tester,
          OnboardingBottomBar(
            label: 'Pick 2 more',
            onPrimary: null,
            onBack: () => back++,
            quietLabel: 'Skip',
            onQuiet: () => quiet++,
          ),
        );
        await tester.tap(find.text('Pick 2 more'), warnIfMissed: false);
        await tester.tap(find.byTooltip('Back'));
        await tester.tap(find.text('Skip'));
        expect(back, 1);
        expect(quiet, 1);
      },
    );

    testWidgets('keeps the same height with or without the quiet button', (
      tester,
    ) async {
      await pump(
        tester,
        const OnboardingBottomBar(label: 'Continue', onPrimary: null),
      );
      final without = tester.getSize(find.byType(OnboardingBottomBar)).height;
      await pump(
        tester,
        OnboardingBottomBar(
          label: 'Continue',
          onPrimary: null,
          quietLabel: 'Skip',
          onQuiet: () {},
        ),
      );
      expect(tester.getSize(find.byType(OnboardingBottomBar)).height, without);
    });
  });

  group('SignalBars', () {
    test(
      'every bar has a height between a sliver and the full height, and the middle is the tallest',
      () {
        const count = 29;
        final shapes = [
          for (var i = 0; i < count; i++) SignalBars.shape(i, count),
        ];
        expect(shapes.every((h) => h >= 0.12 && h <= 1.0), isTrue);
        final tallest = shapes.reduce((a, b) => a > b ? a : b);
        expect(
          shapes.indexOf(tallest),
          inInclusiveRange(count ~/ 2 - 6, count ~/ 2 + 6),
        );
        expect(shapes.first, lessThan(tallest));
        expect(shapes.last, lessThan(tallest));
      },
    );

    testWidgets('rises once and then rests, so nothing keeps animating', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.darkTheme,
          home: const Scaffold(body: SignalBars()),
        ),
      );
      await tester.pump(const Duration(milliseconds: 100));
      expect(tester.hasRunningAnimations, isTrue);
      await tester.pump(const Duration(seconds: 3));
      expect(tester.hasRunningAnimations, isFalse);
    });
  });
}
