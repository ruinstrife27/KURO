// The introduction: a welcome, who is listening, genres that gate Continue, an
// artist grid that is there at once, moments, a page on permissions, an optional
// sign-in, and a building step that saves the picks and opens the app.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:kuro_music/models/artist_hit.dart';
import 'package:kuro_music/models/artist_profile.dart';
import 'package:kuro_music/models/onboarding_profile.dart';
import 'package:kuro_music/models/song_model.dart';
import 'package:kuro_music/services/artist_pick_service.dart';
import 'package:kuro_music/services/genre_catalog.dart';
import 'package:kuro_music/services/permission_service.dart';
import 'package:kuro_music/providers/profile_provider.dart';
import 'package:kuro_music/providers/settings_provider.dart';
import 'package:kuro_music/services/priority_artists.dart';
import 'package:kuro_music/services/profile_picture_store.dart';
import 'package:kuro_music/ui/brand/kuro_logo.dart';
import 'package:kuro_music/ui/onboarding/profile_step.dart';
import 'package:kuro_music/services/storage_service.dart';
import 'package:kuro_music/ui/onboarding/artist_step.dart';
import 'package:kuro_music/ui/onboarding/building_step.dart';
import 'package:kuro_music/ui/onboarding/genre_step.dart';
import 'package:kuro_music/ui/onboarding/onboarding_finisher.dart';
import 'package:kuro_music/ui/onboarding/permissions_step.dart';
import 'package:kuro_music/ui/screens/onboarding_screen.dart';
import 'package:kuro_music/ui/widgets/kuro_loader.dart';

SongModel _song(String id, String artist) => SongModel(
  id: id,
  title: 'Song $id',
  artist: artist,
  thumbnailUrl: '',
  duration: const Duration(minutes: 3),
);

class _Recorded {
  OnboardingProfile? profile;
  List<ArtistChoice>? artists;
  int runs = 0;
}

/// A short built-in list, so tests know who is in the grid.
const _builtIn = [
  PriorityArtist('Joji', PriorityTier.named, 'UC_joji'),
  PriorityArtist('Laufey', PriorityTier.named, 'UC_laufey'),
  PriorityArtist('Cup of Joe', PriorityTier.trending, 'UC_cup'),
  PriorityArtist('Maki', PriorityTier.trending, 'UC_maki'),
];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late List<String> searches;
  late ArtistPickService service;

  // The phone's notification permission, as the test sets it.
  late PermissionAccess access;
  late PermissionAccess answer;
  late int requests;
  late int settingsOpened;
  late PermissionService permissions;
  late ProfileProvider profile;
  late SettingsProvider settings;

  ArtistPickService makeService({
    List<PriorityArtist> artists = _builtIn,
    Future<List<SongModel>> Function(String q)? search,
    Future<List<ArtistHit>> Function(String q)? artistSearch,
    Future<ArtistProfile> Function(String id)? profile,
  }) => ArtistPickService(
    priorityArtists: artists,
    artistSearch: artistSearch ?? (_) async => const [],
    artistId: (_) async => null,
    profile: profile ?? (id) async => throw StateError('offline'),
    search:
        search ??
        (q) async {
          searches.add(q);
          // Typed searches find the artist; genre searches find a few to suggest.
          if (q.toLowerCase().contains('rex')) {
            return [_song('r1', 'Rex Orange County')];
          }
          return [
            _song('a1', 'Air'),
            _song('b1', 'Bo'),
            _song('c1', 'Cleo'),
            _song('d1', 'Dune'),
          ];
        },
  );

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    StorageService().resetForTesting();
    searches = [];
    service = makeService();
    access = PermissionAccess.denied;
    answer = PermissionAccess.granted;
    requests = 0;
    settingsOpened = 0;
    profile = ProfileProvider(
      pictures: ProfilePictureStore(
        pick: (_) async => null,
        directory: () async => throw StateError('no photos in tests'),
      ),
    );
    settings = SettingsProvider();
    addTearDown(() {
      profile.dispose();
      settings.dispose();
    });
    permissions = PermissionService.custom(
      notificationAccess: () async => access,
      requestNotifications: () async {
        requests++;
        access = answer;
        return answer;
      },
      openSettings: () async {
        settingsOpened++;
        return true;
      },
    );
  });

  Future<void> pumpScreen(
    WidgetTester tester, {
    OnboardingFinish? finish,
    Size size = const Size(390, 844),
    Duration minBuilding = Duration.zero,
    double textScale = 1,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(
            size: size,
            textScaler: TextScaler.linear(textScale),
          ),
          child: OnboardingScreen(
            artistService: service,
            permissionService: permissions,
            profile: profile,
            settings: settings,
            warmImages: false,
            finish: finish ?? (profile, artists, onPhase) async {},
            destination: (_) =>
                const Scaffold(body: Center(child: Text('THE APP'))),
            minBuilding: minBuilding,
            searchDebounce: const Duration(milliseconds: 20),
          ),
        ),
      ),
    );
    await tester.pump();
  }

  Future<void> settle(WidgetTester tester, {int steps = 12}) async {
    for (var i = 0; i < steps; i++) {
      await tester.pump(const Duration(milliseconds: 60));
    }
  }

  Future<void> tapText(WidgetTester tester, String text) async {
    await tester.tap(find.text(text).first, warnIfMissed: false);
    await settle(tester, steps: 14);
  }

  /// Past the welcome and the (skipped) profile step, onto the genres.
  Future<void> begin(WidgetTester tester) async {
    await tapText(tester, 'Get started');
    await tapText(tester, 'Skip');
  }

  /// Taps "Skip setup" (found on the genres step), getting there first when
  /// still on the welcome.
  Future<void> skipSetup(WidgetTester tester) async {
    if (find.text('Get started').evaluate().isNotEmpty) await begin(tester);
    await tapText(tester, 'Skip setup');
  }

  Future<void> pickGenres(WidgetTester tester, List<String> names) async {
    for (final name in names) {
      await tester.scrollUntilVisible(
        find.text(name),
        120,
        scrollable: find
            .descendant(
              of: find.byType(GenreStep),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await tester.ensureVisible(find.text(name));
      await tester.pump(const Duration(milliseconds: 60));
      await tester.tap(find.text(name));
      // Long enough for the button's label to finish changing (an animation
      // starts on the frame after the one that asks for it).
      await tester.pump(const Duration(milliseconds: 60));
      await tester.pump(const Duration(milliseconds: 300));
    }
  }

  Future<void> toArtists(WidgetTester tester) async {
    await begin(tester);
    await pickGenres(tester, ['Pop & Hits', 'Lo-Fi & Chill', 'Pinoy R&B']);
    await tapText(tester, 'Continue');
    await settle(tester);
  }

  /// Taps artists in the grid. A tile may sit below the fold or under the pinned
  /// search box, so each is scrolled to the middle of the screen first.
  Future<void> pickArtists(WidgetTester tester, List<String> names) async {
    for (final name in names) {
      final tile = find.descendant(
        of: find.byType(ArtistStep),
        matching: find.text(name),
      );
      await tester.scrollUntilVisible(
        tile,
        120,
        scrollable: find
            .descendant(
              of: find.byType(ArtistStep),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await tester.ensureVisible(tile);
      await tester.pump(const Duration(milliseconds: 60));
      // Out from under the pinned search box.
      final top = tester.getTopLeft(tile).dy;
      if (top < 260) {
        await tester.drag(
          find
              .descendant(
                of: find.byType(ArtistStep),
                matching: find.byType(Scrollable),
              )
              .first,
          Offset(0, 260 - top),
        );
        await tester.pump(const Duration(milliseconds: 60));
      }
      await tester.tap(tile);
      await tester.pump(const Duration(milliseconds: 60));
      await tester.pump(const Duration(milliseconds: 300));
    }
  }

  Future<void> toMoments(WidgetTester tester) async {
    await toArtists(tester);
    await pickArtists(tester, ['Joji', 'Laufey', 'Maki']);
    await tapText(tester, 'Continue · 3 picked');
  }

  Future<void> toPermissions(WidgetTester tester) async {
    await toMoments(tester);
    await tapText(tester, 'Continue');
  }

  testWidgets('opens on a small Welcome to above the KURO logo', (
    tester,
  ) async {
    await pumpScreen(tester);
    expect(find.text('Welcome to'), findsOneWidget);
    expect(find.byType(KuroLogo), findsOneWidget);
    expect(find.text('Get started'), findsOneWidget);
    expect(find.textContaining('Music that learns'), findsNothing);
    expect(find.text('Skip setup'), findsNothing);
    expect(find.byTooltip('Back'), findsNothing);
  });

  group('profile', () {
    testWidgets('asks for a name and a photo, and has no banner', (
      tester,
    ) async {
      await pumpScreen(tester);
      await tapText(tester, 'Get started');

      expect(find.byType(ProfileStep), findsOneWidget);
      expect(find.text('Make it\nyours.'), findsOneWidget);
      expect(find.text('Add a banner'), findsNothing);
      expect(find.textContaining('banner'), findsNothing);
      expect(find.text('Add a photo'), findsOneWidget);
      expect(find.text('Download over Wi-Fi only'), findsOneWidget);
      expect(find.text('Skip'), findsOneWidget);
      expect(find.byTooltip('Back'), findsOneWidget);
    });

    testWidgets(
      'typing a name replaces Skip, and the name is saved at the end',
      (tester) async {
        await pumpScreen(tester);
        await tapText(tester, 'Get started');
        await tester.enterText(find.byType(TextField), 'Raven');
        await settle(tester);
        expect(find.text('Skip'), findsNothing);

        await tapText(tester, 'Continue');
        expect(find.text('What do you\nlive on?'), findsOneWidget);

        await skipSetup(tester);
        await tapText(tester, 'Not now');
        await settle(tester, steps: 20);

        expect(profile.name, 'Raven');
        expect(await StorageService().loadProfileName(), 'Raven');
        expect(find.text('THE APP'), findsOneWidget);
      },
    );

    testWidgets('the Wi-Fi only switch is on and can be turned off', (
      tester,
    ) async {
      await pumpScreen(tester);
      await tapText(tester, 'Get started');
      expect(settings.wifiOnlyDownloads, isTrue);

      await tapText(tester, 'Download over Wi-Fi only');
      expect(settings.wifiOnlyDownloads, isFalse);
      expect(await StorageService().getWifiOnlyDownloads(), isFalse);
    });

    testWidgets('a photo that cannot be opened says so and goes on', (
      tester,
    ) async {
      final broken = ProfileProvider(
        pictures: ProfilePictureStore(
          pick: (_) async => throw StateError('no gallery'),
        ),
      );
      profile = broken;
      await pumpScreen(tester);
      await tapText(tester, 'Get started');
      await tapText(tester, 'Add a photo');
      expect(find.text('Could not open your photos'), findsOneWidget);
      expect(find.byType(ProfileStep), findsOneWidget);
      await tester.pump(const Duration(seconds: 6));
    });
  });

  group('genres', () {
    testWidgets('Continue waits for three picks and says how many are left', (
      tester,
    ) async {
      await pumpScreen(tester);
      await begin(tester);

      expect(find.text('What do you\nlive on?'), findsOneWidget);
      expect(find.text('Pick 3 more'), findsOneWidget);

      await pickGenres(tester, ['Pop & Hits']);
      expect(find.text('Pick 2 more'), findsOneWidget);
      await pickGenres(tester, ['Lo-Fi & Chill']);
      expect(find.text('Pick 1 more'), findsOneWidget);

      // Not yet: the button rests.
      await tapText(tester, 'Pick 1 more');
      expect(find.byType(GenreStep), findsOneWidget);
      expect(find.byType(ArtistStep), findsNothing);

      await pickGenres(tester, ['Pinoy R&B']);
      expect(find.text('Pick 1 more'), findsNothing);
      await tapText(tester, 'Continue');
      expect(find.text('Who is always\non repeat?'), findsOneWidget);
    });

    testWidgets('a picked card can be unpicked', (tester) async {
      await pumpScreen(tester);
      await begin(tester);
      await pickGenres(tester, ['Pop & Hits', 'Pop & Hits']);
      expect(find.text('Pick 3 more'), findsOneWidget);
    });

    testWidgets('shows every genre', (tester) async {
      await pumpScreen(tester, size: const Size(390, 3000));
      await begin(tester);
      expect(find.byType(GenreCard), findsNWidgets(GenreCatalog.items.length));
    });
  });

  group('artists', () {
    testWidgets(
      'the built-in artists are there at once, even when nothing can be reached',
      (tester) async {
        final never = Completer<List<ArtistHit>>();
        final hang = Completer<List<SongModel>>();
        service = makeService(
          artistSearch: (_) => never.future,
          search: (_) => hang.future,
        );
        await pumpScreen(tester);
        await toArtists(tester);

        for (final name in ['Joji', 'Laufey', 'Cup of Joe', 'Maki']) {
          expect(find.text(name), findsOneWidget, reason: name);
        }
        expect(
          find.byType(KuroLoader),
          findsNothing,
          reason: 'no loading state in front of the grid',
        );
        // Let the pending lookups end so no timer is left behind.
        never.complete(const []);
        hang.complete(const []);
        await settle(tester);
      },
    );

    testWidgets('nothing is searched until something is typed', (tester) async {
      await pumpScreen(tester);
      await toArtists(tester);

      // Only the quiet "based on your genres" lookups ran, never a typed one.
      expect(
        searches,
        containsAll([
          GenreCatalog.byName('Pop & Hits')!.query,
          GenreCatalog.byName('Lo-Fi & Chill')!.query,
          GenreCatalog.byName('Pinoy R&B')!.query,
        ]),
      );
      expect(searches.where((q) => q.toLowerCase().contains('rex')), isEmpty);

      await tester.enterText(find.byType(TextField), 'rex');
      await settle(tester);
      expect(searches.last, 'rex');
    });

    testWidgets(
      'artists from the picked genres come after the built-in ones and move nothing',
      (tester) async {
        final lookup = Completer<List<SongModel>>();
        service = makeService(search: (q) => lookup.future);
        await pumpScreen(tester);
        await toArtists(tester);

        double top(String name) => tester.getTopLeft(find.text(name)).dy;
        final before = {
          for (final n in ['Joji', 'Laufey', 'Cup of Joe', 'Maki']) n: top(n),
        };
        expect(find.text('Air'), findsNothing, reason: 'not loaded yet');

        lookup.complete([
          _song('a1', 'Air'),
          _song('b1', 'Bo'),
          _song('j', 'Joji'),
        ]);
        await settle(tester);

        expect(find.text('BASED ON YOUR GENRES'), findsOneWidget);
        expect(find.text('Air'), findsOneWidget);
        expect(
          find.text('Joji'),
          findsOneWidget,
          reason: 'a built-in artist is not listed twice',
        );
        for (final entry in before.entries) {
          expect(
            top(entry.key),
            entry.value,
            reason: '${entry.key} did not move',
          );
        }
        expect(top('Air'), greaterThan(top('Maki')));
      },
    );

    testWidgets('searching replaces the grid, and clearing brings it back', (
      tester,
    ) async {
      await pumpScreen(tester);
      await toArtists(tester);

      await tester.enterText(find.byType(TextField), 'rex');
      await settle(tester);
      expect(find.text('Rex Orange County'), findsOneWidget);
      expect(find.text('Joji'), findsNothing);

      await tester.tap(find.byTooltip('Clear'));
      await settle(tester);
      expect(find.text('Joji'), findsOneWidget);
      expect(find.text('Rex Orange County'), findsNothing);
    });

    testWidgets('only the last thing typed is searched once typing pauses', (
      tester,
    ) async {
      await pumpScreen(tester);
      await toArtists(tester);
      final before = searches.length;

      await tester.enterText(find.byType(TextField), 'r');
      await tester.pump(const Duration(milliseconds: 5));
      await tester.enterText(find.byType(TextField), 're');
      await tester.pump(const Duration(milliseconds: 5));
      await tester.enterText(find.byType(TextField), 'rex');
      await settle(tester);

      expect(searches.sublist(before), ['rex']);
    });

    testWidgets('the search box says what it is for', (tester) async {
      await pumpScreen(tester);
      await toArtists(tester);
      expect(find.text('Search any artist'), findsOneWidget);
    });

    testWidgets(
      'the button counts the artists picked, and unpicking takes them off',
      (tester) async {
        await pumpScreen(tester);
        await toArtists(tester);
        expect(find.text('Continue'), findsOneWidget);

        await pickArtists(tester, ['Joji']);
        expect(find.text('Continue · 1 picked'), findsOneWidget);
        await pickArtists(tester, ['Laufey']);
        expect(find.text('Continue · 2 picked'), findsOneWidget);

        await pickArtists(tester, ['Joji']);
        expect(find.text('Continue · 1 picked'), findsOneWidget);
      },
    );

    testWidgets('fewer than three picks still lets you continue', (
      tester,
    ) async {
      await pumpScreen(tester);
      await toArtists(tester);
      await pickArtists(tester, ['Joji']);
      await tapText(tester, 'Continue · 1 picked');
      expect(find.text('When does\nit play?'), findsOneWidget);
    });

    testWidgets(
      'Skip passes the step with no picks, and goes away once there is one',
      (tester) async {
        await pumpScreen(tester);
        await toArtists(tester);
        expect(find.text('Skip'), findsOneWidget);

        await pickArtists(tester, ['Joji']);
        expect(find.text('Skip'), findsNothing);
        await pickArtists(tester, ['Joji']);
        expect(find.text('Skip'), findsOneWidget);

        await tapText(tester, 'Skip');
        expect(find.text('When does\nit play?'), findsOneWidget);
      },
    );

    testWidgets(
      'an artist found by search stays in view once picked, after the search is cleared',
      (tester) async {
        await pumpScreen(tester);
        await toArtists(tester);

        await tester.enterText(find.byType(TextField), 'rex');
        await settle(tester);
        await tester.tap(find.text('Rex Orange County'));
        await settle(tester, steps: 4);
        expect(find.text('Continue · 1 picked'), findsOneWidget);

        await tester.tap(find.byTooltip('Clear'));
        await settle(tester);
        expect(find.text('Rex Orange County'), findsOneWidget);
      },
    );

    testWidgets(
      'only the first artists show at first, and Show more opens the rest',
      (tester) async {
        service = makeService(
          artists: [
            for (var i = 0; i < 25; i++)
              PriorityArtist('Artist $i', PriorityTier.trending, 'UC_$i'),
          ],
        );
        await pumpScreen(tester, size: const Size(390, 6000));
        await toArtists(tester);

        expect(find.text('Artist 17'), findsOneWidget);
        expect(find.text('Artist 18'), findsNothing);
        expect(find.text('Show 7 more'), findsOneWidget);

        await tapText(tester, 'Show 7 more');
        expect(find.text('Artist 24'), findsOneWidget);
        expect(find.textContaining('Show'), findsNothing);
      },
    );

    testWidgets(
      'a portrait that cannot load leaves the artist and their initial',
      (tester) async {
        await pumpScreen(tester);
        await toArtists(tester);
        await settle(tester);
        expect(find.text('Joji'), findsOneWidget);
        expect(find.text('J'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets('a search that finds nothing says so', (tester) async {
      service = makeService(search: (q) async => const []);
      await pumpScreen(tester);
      await toArtists(tester);
      await tester.enterText(find.byType(TextField), 'zzzz');
      await settle(tester);
      expect(
        find.textContaining('No artists found for "zzzz"'),
        findsOneWidget,
      );
    });

    testWidgets('a slow earlier search does not replace a newer one', (
      tester,
    ) async {
      final slow = Completer<List<SongModel>>();
      service = makeService(
        search: (q) {
          if (q == 'slow') return slow.future;
          if (q == 'fast') return Future.value([_song('f1', 'Fast Artist')]);
          return Future.value([_song('a1', 'Air')]);
        },
      );
      await pumpScreen(tester);
      await toArtists(tester);

      await tester.enterText(find.byType(TextField), 'slow');
      await settle(tester, steps: 3);
      await tester.enterText(find.byType(TextField), 'fast');
      await settle(tester);
      slow.complete([_song('s1', 'Slow Artist')]);
      await settle(tester);

      expect(find.text('Fast Artist'), findsOneWidget);
      expect(find.text('Slow Artist'), findsNothing);
    });
  });

  group('moments', () {
    testWidgets('are optional and can be skipped when none is picked', (
      tester,
    ) async {
      await pumpScreen(tester);
      await toMoments(tester);
      expect(find.text('On the move'), findsOneWidget);
      expect(find.text('After midnight'), findsOneWidget);
      expect(find.text('Skip'), findsOneWidget);

      await tapText(tester, 'On the move');
      expect(find.text('Skip'), findsNothing);
    });
  });

  group('permissions', () {
    testWidgets('the page says what the app needs and what is already on', (
      tester,
    ) async {
      await pumpScreen(tester);
      await toPermissions(tester);

      expect(find.byType(PermissionsStep), findsOneWidget);
      expect(find.text('Notifications'), findsOneWidget);
      expect(find.text('Unrestricted battery'), findsOneWidget);
      expect(find.text('Internet'), findsOneWidget);
      expect(find.text('Allow notifications'), findsOneWidget);
      expect(find.text('Not now'), findsOneWidget);
      expect(
        requests,
        0,
        reason: 'nothing is asked before the listener presses the button',
      );
    });

    testWidgets('the button asks for notifications, then builds the home', (
      tester,
    ) async {
      final seen = _Recorded();
      await pumpScreen(
        tester,
        finish: (profile, artists, onPhase) async => seen.runs++,
      );
      await toPermissions(tester);

      await tapText(tester, 'Allow notifications');
      await settle(tester, steps: 20);

      expect(requests, 1);
      expect(seen.runs, 1);
      expect(find.text('THE APP'), findsOneWidget);
    });

    testWidgets('a refusal does not stop the home from being built', (
      tester,
    ) async {
      answer = PermissionAccess.blocked;
      final seen = _Recorded();
      await pumpScreen(
        tester,
        finish: (profile, artists, onPhase) async => seen.runs++,
      );
      await toPermissions(tester);

      await tapText(tester, 'Allow notifications');
      await settle(tester, steps: 20);

      expect(seen.runs, 1);
      expect(find.text('THE APP'), findsOneWidget);
    });

    testWidgets('Not now builds the home without asking', (tester) async {
      final seen = _Recorded();
      await pumpScreen(
        tester,
        finish: (profile, artists, onPhase) async => seen.runs++,
      );
      await toPermissions(tester);

      await tapText(tester, 'Not now');
      await settle(tester, steps: 20);

      expect(requests, 0);
      expect(seen.runs, 1);
      expect(find.text('THE APP'), findsOneWidget);
    });

    testWidgets('when notifications are already on, there is nothing to ask', (
      tester,
    ) async {
      access = PermissionAccess.granted;
      await pumpScreen(tester);
      await toPermissions(tester);
      await settle(tester);

      expect(find.text('Build my home'), findsOneWidget);
      expect(find.text('Allow notifications'), findsNothing);
      expect(find.text('Not now'), findsNothing);

      await tapText(tester, 'Build my home');
      await settle(tester, steps: 20);
      expect(requests, 0);
      expect(find.text('THE APP'), findsOneWidget);
    });

    testWidgets(
      'when asking can no longer help, the button opens the phone settings and stays',
      (tester) async {
        access = PermissionAccess.blocked;
        final seen = _Recorded();
        await pumpScreen(
          tester,
          finish: (profile, artists, onPhase) async => seen.runs++,
        );
        await toPermissions(tester);
        await settle(tester);

        expect(find.text('Open settings'), findsWidgets);
        await tapText(tester, 'Open settings');
        await settle(tester);

        expect(settingsOpened, greaterThan(0));
        expect(requests, 0);
        expect(
          seen.runs,
          0,
          reason:
              'still on the page, so the listener can come back and allow it',
        );
        expect(find.byType(PermissionsStep), findsOneWidget);
      },
    );
  });

  group('finishing', () {
    testWidgets(
      'saves every pick, marks the first launch done, and opens the app',
      (tester) async {
        final seen = _Recorded();
        await pumpScreen(
          tester,
          finish: (profile, artists, onPhase) async {
            seen.profile = profile;
            seen.artists = artists;
            seen.runs++;
            onPhase('Finding music for you');
          },
        );
        await toArtists(tester);
        await pickArtists(tester, ['Joji', 'Laufey', 'Maki']);
        await tapText(tester, 'Continue · 3 picked');
        await tapText(tester, 'On the move');
        await tapText(tester, 'After midnight');
        await tapText(tester, 'Continue');
        await tapText(tester, 'Allow notifications');
        await settle(tester, steps: 20);

        expect(seen.runs, 1);
        expect(seen.profile!.genres, [
          'Pop & Hits',
          'Lo-Fi & Chill',
          'Pinoy R&B',
        ]);
        expect(seen.profile!.artists, ['Joji', 'Laufey', 'Maki']);
        expect(seen.profile!.moods, ['Indie Discovery', 'Late Night Drive']);
        expect(
          seen.artists!.map((a) => a.browseId),
          ['UC_joji', 'UC_laufey', 'UC_maki'],
          reason: 'ids come with the artists, no lookup',
        );

        final storage = StorageService();
        expect(await storage.isFirstLaunch(), isFalse);
        final saved = await storage.loadOnboardingProfile();
        expect(saved.artists, ['Joji', 'Laufey', 'Maki']);
        expect(find.text('THE APP'), findsOneWidget);
      },
    );

    testWidgets(
      'shows the loader and what is happening until the load is done',
      (tester) async {
        final gate = Completer<void>();
        await pumpScreen(
          tester,
          finish: (profile, artists, onPhase) async {
            onPhase('Finding music for you');
            await gate.future;
          },
        );
        await skipSetup(tester);
        await tapText(tester, 'Not now');
        await settle(tester);

        expect(find.byType(BuildingStep), findsOneWidget);
        expect(find.byType(KuroLoader), findsOneWidget);
        expect(find.text('Building your home'), findsOneWidget);
        expect(find.text('Finding music for you'), findsOneWidget);
        expect(find.text('THE APP'), findsNothing);
        expect(find.text('Skip setup'), findsNothing);
        expect(
          find.text('Not now'),
          findsNothing,
          reason: 'nothing to skip any more',
        );

        gate.complete();
        await settle(tester, steps: 20);
        expect(find.text('THE APP'), findsOneWidget);
      },
    );

    testWidgets(
      'Skip setup from the start leads to the permissions page, then builds a home with no picks',
      (tester) async {
        final seen = _Recorded();
        await pumpScreen(
          tester,
          finish: (profile, artists, onPhase) async {
            seen.profile = profile;
            seen.artists = artists;
          },
        );
        await skipSetup(tester);
        expect(
          find.byType(PermissionsStep),
          findsOneWidget,
          reason: 'the page on what the app needs is never skipped',
        );
        expect(find.text('THE APP'), findsNothing);

        await tapText(tester, 'Not now');
        await settle(tester, steps: 20);

        expect(seen.profile!.isEmpty, isTrue);
        expect(await StorageService().isFirstLaunch(), isFalse);
        expect(find.text('THE APP'), findsOneWidget);
      },
    );

    testWidgets('Skip setup later keeps what was picked so far', (
      tester,
    ) async {
      final seen = _Recorded();
      await pumpScreen(
        tester,
        finish: (profile, artists, onPhase) async => seen.profile = profile,
      );
      await begin(tester);
      await pickGenres(tester, ['Pop & Hits']);
      await skipSetup(tester);
      await tapText(tester, 'Not now');
      await settle(tester, steps: 20);

      expect(seen.profile!.genres, ['Pop & Hits']);
    });

    testWidgets('a load that fails still opens the app', (tester) async {
      await pumpScreen(
        tester,
        finish: (profile, artists, onPhase) async =>
            throw StateError('no network'),
      );
      await skipSetup(tester);
      await tapText(tester, 'Not now');
      await settle(tester, steps: 20);
      expect(find.text('THE APP'), findsOneWidget);
      expect(await StorageService().isFirstLaunch(), isFalse);
    });

    testWidgets('the building step stays for at least its minimum time', (
      tester,
    ) async {
      await pumpScreen(tester, minBuilding: const Duration(milliseconds: 1500));
      await skipSetup(tester);
      await tester.tap(find.text('Not now'));
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.text('THE APP'), findsNothing);
      await tester.pump(const Duration(milliseconds: 1200));
      await settle(tester, steps: 20);
      expect(find.text('THE APP'), findsOneWidget);
    });

    testWidgets('pressing Not now twice builds once', (tester) async {
      final seen = _Recorded();
      await pumpScreen(
        tester,
        finish: (profile, artists, onPhase) async => seen.runs++,
      );
      await skipSetup(tester);
      await tester.tap(find.text('Not now'));
      await tester.tap(find.text('Not now'), warnIfMissed: false);
      await settle(tester, steps: 20);
      expect(seen.runs, 1);
    });
  });

  group('going back', () {
    testWidgets(
      'the back button returns to the step before, keeping the picks',
      (tester) async {
        await pumpScreen(tester);
        await begin(tester);
        await pickGenres(tester, ['Pop & Hits', 'Lo-Fi & Chill', 'Pinoy R&B']);
        await tapText(tester, 'Continue');
        await settle(tester);
        expect(find.text('Who is always\non repeat?'), findsOneWidget);

        await tester.tap(find.byTooltip('Back'));
        await settle(tester);
        expect(find.text('What do you\nlive on?'), findsOneWidget);
        expect(
          find.text('Pick 3 more'),
          findsNothing,
          reason: 'the three genres are still picked',
        );
      },
    );
  });

  group('small phones and large text', () {
    for (final scale in [1.0, 1.6]) {
      testWidgets('every step fits a 360x640 screen at text scale $scale', (
        tester,
      ) async {
        await pumpScreen(tester, size: const Size(360, 640), textScale: scale);
        expect(tester.takeException(), isNull);

        await begin(tester);
        expect(tester.takeException(), isNull, reason: 'genres');

        await pickGenres(tester, ['Pop & Hits', 'Lo-Fi & Chill', 'Pinoy R&B']);
        await tapText(tester, 'Continue');
        await settle(tester);
        expect(tester.takeException(), isNull, reason: 'artists');

        await pickArtists(tester, ['Joji', 'Laufey', 'Maki']);
        await tapText(tester, 'Continue · 3 picked');
        await settle(tester);
        expect(tester.takeException(), isNull, reason: 'moments');

        await tapText(tester, 'Continue');
        await settle(tester);
        expect(find.byType(PermissionsStep), findsOneWidget);
        expect(tester.takeException(), isNull, reason: 'permissions');

        await tapText(tester, 'Not now');
        await settle(tester, steps: 10);
        expect(tester.takeException(), isNull, reason: 'building');
      });
    }
  });
}
