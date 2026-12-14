// The profile page's own pictures (round photo and banner), and the artists on
// it: followed artists saved without a portrait get one, and the top artist
// shows a cover and what is known about them.
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kuro_music/models/artist_hit.dart';
import 'package:kuro_music/models/artist_profile.dart';
import 'package:kuro_music/models/followed_artist.dart';
import 'package:kuro_music/models/song_model.dart';
import 'package:kuro_music/providers/library_provider.dart';
import 'package:kuro_music/providers/profile_provider.dart';
import 'package:kuro_music/services/artist_details_filler.dart';
import 'package:kuro_music/services/profile_picture_store.dart';
import 'package:kuro_music/services/storage_service.dart';
import 'package:kuro_music/theme/app_theme.dart';
import 'package:kuro_music/ui/profile/profile_parts.dart';
import 'package:kuro_music/ui/screens/profile_screen.dart';
import 'package:kuro_music/ui/widgets/kuro_image.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:kuro_music/services/yt_account.dart';
import 'support/fake_account_cookies.dart';
import 'support/readability.dart';
import 'support/test_png.dart';

/// A 1x1 picture, so a "chosen photo" is a real file.
final _png = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg==',
);

SongModel _song(String id, String artist) => SongModel(
  id: id,
  title: 'Song $id',
  artist: artist,
  thumbnailUrl: '',
  duration: const Duration(minutes: 3),
);

ArtistProfile _page(
  String id,
  String name, {
  String? banner,
  String? audience,
}) => ArtistProfile(
  browseId: id,
  name: name,
  bannerUrl: banner,
  monthlyAudience: audience,
);

/// Waits until [profile] has read its saved pictures (checking a file takes real time).
Future<void> ready(ProfileProvider profile) async {
  for (var i = 0; i < 400 && !profile.loaded; i++) {
    await Future<void>.delayed(const Duration(milliseconds: 5));
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory home;
  late File source;
  var asked = <double>[];
  var cancelled = false;

  ProfilePictureStore store() => ProfilePictureStore(
    pick: (side) async {
      asked.add(side);
      return cancelled ? null : source.path;
    },
    directory: () async => home,
  );

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    StorageService().resetForTesting();
    home = Directory.systemTemp.createTempSync('kuro_profile_test');
    source = File('${home.path}${Platform.pathSeparator}source.png')
      ..writeAsBytesSync(_png);
    asked = [];
    cancelled = false;
    // The image cache looks for a folder; give it the temporary one.
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          (call) async => home.path,
        );
  });

  tearDown(() {
    // A picture still held open by the image cache can block deleting on Windows.
    try {
      if (home.existsSync()) home.deleteSync(recursive: true);
    } catch (_) {}
  });

  group('followed artists keep their details', () {
    test('a saved artist reads back with its audience; an old one without', () {
      const artist = FollowedArtist(
        browseId: 'UC1',
        name: 'Rex',
        imageUrl: 'https://img/rex',
        audience: '1.2M monthly listeners',
      );
      final back = FollowedArtist.fromMap(artist.toMap())!;
      expect(back.audience, '1.2M monthly listeners');
      expect(back.imageUrl, 'https://img/rex');

      final old = FollowedArtist.fromMap({
        'browseId': 'UC1',
        'name': 'Rex',
        'imageUrl': 'x',
      })!;
      expect(old.audience, isNull);
      expect(old.needsDetails, isTrue);
      expect(back.needsDetails, isFalse);
    });
  });

  group('the details filler', () {
    test('reads the portrait and audience from the artist page', () async {
      final filler = ArtistDetailsFiller(
        profile: (id) async => _page(
          id,
          'Rex',
          banner: 'https://img/a=w1200-h1200',
          audience: '5M monthly audience',
        ),
        search: (_) async => throw StateError('not needed'),
      );
      final found = await filler.forFollowed(
        const FollowedArtist(browseId: 'UC1', name: 'Rex'),
      );
      expect(found.photoUrl, 'https://img/a=w400-h400');
      expect(found.audience, '5M monthly listeners');
    });

    test(
      'falls back to searching the name when the page cannot be read',
      () async {
        var searches = 0;
        final filler = ArtistDetailsFiller(
          profile: (_) async => throw StateError('gone'),
          search: (query) async {
            searches++;
            return [
              const ArtistHit(
                name: 'Someone Else',
                browseId: 'UC9',
                photoUrl: 'https://img/other',
              ),
              const ArtistHit(
                name: 'rex',
                browseId: 'UC1',
                photoUrl: 'https://img/rex',
                audience: '2M monthly audience',
              ),
            ];
          },
        );
        final found = await filler.forFollowed(
          const FollowedArtist(browseId: 'UC1', name: 'Rex'),
        );
        expect(found.photoUrl, 'https://img/rex');
        expect(found.audience, '2M monthly listeners');
        await filler.byName('Rex');
        expect(searches, 1, reason: 'one name is looked up once');
      },
    );

    test('an artist nobody can find gets nothing, without an error', () async {
      final filler = ArtistDetailsFiller(
        profile: (_) async => throw StateError('gone'),
        search: (_) async => throw StateError('offline'),
      );
      final found = await filler.forFollowed(
        const FollowedArtist(browseId: 'UC1', name: 'Rex'),
      );
      expect(found.isEmpty, isTrue);
    });
  });

  group('the library fills in followed artists', () {
    test('saves what was found and leaves complete artists alone', () async {
      final library = LibraryProvider();
      addTearDown(library.dispose);
      await library.toggleFollow(
        const FollowedArtist(browseId: 'UC1', name: 'Rex'),
      );
      await library.toggleFollow(
        const FollowedArtist(
          browseId: 'UC2',
          name: 'Air',
          imageUrl: 'https://img/air',
          audience: '1M monthly listeners',
        ),
      );
      final asked = <String>[];
      final filler = ArtistDetailsFiller(
        profile: (id) async {
          asked.add(id);
          return _page(
            id,
            'Rex',
            banner: 'https://img/r=w1200-h1200',
            audience: '9M monthly audience',
          );
        },
      );

      await library.completeFollowedArtists(filler);

      expect(asked, ['UC1'], reason: 'Air already has everything');
      final rex = library.followedArtists.firstWhere(
        (a) => a.browseId == 'UC1',
      );
      expect(rex.imageUrl, 'https://img/r=w400-h400');
      expect(rex.audience, '9M monthly listeners');

      StorageService().resetForTesting();
      final saved = await StorageService().loadFollowedArtists();
      expect(saved.firstWhere((a) => a.browseId == 'UC1').imageUrl, isNotNull);
    });

    test('keeps a portrait the artist already had', () async {
      final library = LibraryProvider();
      addTearDown(library.dispose);
      await library.toggleFollow(
        const FollowedArtist(
          browseId: 'UC1',
          name: 'Rex',
          imageUrl: 'https://img/mine',
        ),
      );
      final filler = ArtistDetailsFiller(
        profile: (id) async => _page(
          id,
          'Rex',
          banner: 'https://img/new=w1200-h1200',
          audience: '9M monthly audience',
        ),
      );
      await library.completeFollowedArtists(filler);
      final rex = library.followedArtists.single;
      expect(rex.imageUrl, 'https://img/mine');
      expect(rex.audience, '9M monthly listeners');
    });

    test('an artist that could not be read is asked again next time', () async {
      final library = LibraryProvider();
      addTearDown(library.dispose);
      await library.toggleFollow(
        const FollowedArtist(browseId: 'UC1', name: 'Rex'),
      );
      var online = false;
      var calls = 0;
      final filler = ArtistDetailsFiller(
        profile: (id) async {
          calls++;
          if (!online) throw StateError('offline');
          return _page(id, 'Rex', banner: 'https://img/r=w1200-h1200');
        },
        search: (_) async => const [],
      );
      await library.completeFollowedArtists(filler);
      expect(library.followedArtists.single.hasImage, isFalse);
      online = true;
      await library.completeFollowedArtists(filler);
      expect(library.followedArtists.single.hasImage, isTrue);
      expect(calls, 2);
    });
  });

  group('the profile pictures', () {
    test(
      'the store keeps a copy, asks for a larger banner, and says null when cancelled',
      () async {
        final s = store();
        final photo = await s.choose();
        expect(photo, isNotNull);
        expect(File(photo!).existsSync(), isTrue);
        expect(photo, isNot(source.path), reason: 'a copy, not the original');
        expect(asked.single, ProfilePictureStore.maxSide);

        final banner = await s.choose(banner: true);
        expect(banner, contains('banner'));
        expect(asked.last, ProfilePictureStore.maxBannerSide);

        cancelled = true;
        expect(await s.choose(), isNull);
      },
    );

    test(
      'a chosen photo is kept, shown after a restart and replaced cleanly',
      () async {
        final profile = ProfileProvider(
          pictures: store(),
          clock: () => DateTime(2026, 11, 8),
        );
        addTearDown(profile.dispose);
        await ready(profile);
        expect(profile.picturePath, isNull);

        expect(await profile.changePicture(), isTrue);
        final first = profile.picturePath!;
        expect(File(first).existsSync(), isTrue);

        // After a restart it is still there.
        StorageService().resetForTesting();
        final again = ProfileProvider(pictures: store());
        addTearDown(again.dispose);
        await ready(again);
        expect(again.picturePath, first);

        // A new one replaces it and the old copy goes.
        await Future<void>.delayed(const Duration(milliseconds: 5));
        expect(await again.changePicture(), isTrue);
        expect(again.picturePath, isNot(first));
        expect(File(first).existsSync(), isFalse);

        final second = again.picturePath!;
        await again.removePicture();
        expect(again.picturePath, isNull);
        expect(File(second).existsSync(), isFalse);
      },
    );

    test(
      'a framed picture is what is kept, not the one that was picked',
      () async {
        final s = store();
        final framed = Uint8List.fromList([1, 2, 3, 4, 5]);
        String? framedPath;
        final kept = await s.choose(
          banner: true,
          crop: (path) async {
            framedPath = path;
            return framed;
          },
        );
        expect(
          framedPath,
          source.path,
          reason: 'the picked file is what is framed',
        );
        expect(File(kept!).readAsBytesSync(), framed);
        expect(kept, contains('banner'));
      },
    );

    test('backing out of the crop keeps nothing', () async {
      final s = store();
      final before = home.listSync().length;
      expect(await s.choose(crop: (path) async => null), isNull);
      expect(await s.choose(crop: (path) async => Uint8List(0)), isNull);
      expect(home.listSync().length, before, reason: 'no file was written');
    });

    test('backing out of the crop leaves the picture that was there', () async {
      final profile = ProfileProvider(pictures: store());
      addTearDown(profile.dispose);
      await ready(profile);
      expect(await profile.changePicture(), isTrue);
      final first = profile.picturePath!;

      await Future<void>.delayed(const Duration(milliseconds: 5));
      expect(await profile.changePicture(crop: (path) async => null), isFalse);
      expect(profile.picturePath, first);
      expect(File(first).existsSync(), isTrue);

      expect(await profile.changeBanner(crop: (path) async => null), isFalse);
      expect(profile.bannerPath, isNull);
    });

    test(
      'backing out changes nothing; a vanished file is no picture',
      () async {
        final profile = ProfileProvider(pictures: store());
        addTearDown(profile.dispose);
        await ready(profile);
        cancelled = true;
        expect(await profile.changePicture(), isFalse);
        expect(await profile.changeBanner(), isFalse);

        cancelled = false;
        await profile.changePicture();
        await profile.changeBanner();
        File(profile.picturePath!).deleteSync();
        File(profile.bannerPath!).deleteSync();

        StorageService().resetForTesting();
        final again = ProfileProvider(pictures: store());
        addTearDown(again.dispose);
        await ready(again);
        expect(again.picturePath, isNull);
        expect(again.bannerPath, isNull);
      },
    );

    test('the banner is kept and removed separately from the photo', () async {
      final profile = ProfileProvider(pictures: store());
      addTearDown(profile.dispose);
      await ready(profile);
      await profile.changePicture();
      await Future<void>.delayed(const Duration(milliseconds: 5));
      await profile.changeBanner();
      final photo = profile.picturePath!;
      final banner = profile.bannerPath!;
      expect(photo, isNot(banner));

      await profile.removeBanner();
      expect(profile.bannerPath, isNull);
      expect(File(banner).existsSync(), isFalse);
      expect(profile.picturePath, photo);
      expect(File(photo).existsSync(), isTrue);
    });

    testWidgets('the avatar draws the photo, and the letter when it cannot', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.darkTheme,
          home: Scaffold(
            body: Column(
              children: [
                ProfileAvatar(initial: 'R', imagePath: source.path),
                const ProfileAvatar(
                  initial: 'R',
                  imagePath: '/no/such/file.jpg',
                ),
              ],
            ),
          ),
        ),
      );
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 100)),
      );
      await tester.pump();
      expect(find.byType(Image), findsNWidgets(2));
      expect(
        find.text('R'),
        findsOneWidget,
        reason: 'only the broken one falls back to the letter',
      );
    });
  });

  group('the page', () {
    late LibraryProvider library;
    late ProfileProvider profile;

    setUp(() async {
      library = LibraryProvider();
      profile = ProfileProvider(
        pictures: store(),
        clock: () => DateTime(2026, 11, 8),
      );
      await ready(profile);
      addTearDown(() {
        library.dispose();
        profile.dispose();
      });
    });

    Future<void> pump(
      WidgetTester tester,
      ArtistDetailsFiller filler, {
      bool light = false,
    }) async {
      tester.view.physicalSize = const Size(1080, 6000);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<LibraryProvider>.value(value: library),
            ChangeNotifierProvider<ProfileProvider>.value(value: profile),
            ChangeNotifierProvider<YtAccountProvider>(
              create: (_) => YtAccountProvider(cookies: FakeAccountCookies()),
            ),
          ],
          child: MaterialApp(
            theme: light ? AppTheme.lightTheme : AppTheme.darkTheme,
            home: ProfileScreen(detailsFiller: filler),
          ),
        ),
      );
      // Let the post-frame loading and its answers finish.
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 150)),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
    }

    ArtistDetailsFiller quiet() => ArtistDetailsFiller(
      profile: (_) async => throw StateError('offline'),
      search: (_) async => const [],
    );

    testWidgets(
      'the top artist shows the cover, the plays and the audience of a followed artist',
      (tester) async {
        await tester.runAsync(() async {
          await library.toggleFollow(
            const FollowedArtist(
              browseId: 'UC1',
              name: 'Rex',
              imageUrl: 'https://img/rex',
              audience: '1.2M monthly listeners',
            ),
          );
          await library.addToHistory(_song('1', 'Rex'));
          await library.addToHistory(_song('2', 'Rex'));
        });
        await pump(tester, quiet());

        final portrait = find.byKey(const ValueKey('top_artist_portrait'));
        expect(portrait, findsOneWidget);
        expect(
          find.descendant(of: portrait, matching: find.byType(KuroImage)),
          findsOneWidget,
        );
        expect(
          tester
              .widget<KuroImage>(
                find.descendant(of: portrait, matching: find.byType(KuroImage)),
              )
              .url,
          'https://img/rex',
        );
        expect(find.text('2 plays'), findsOneWidget);
        expect(find.text('1.2M monthly listeners'), findsWidgets);
        expect(find.text('Top artist'), findsOneWidget);
      },
    );

    testWidgets('a top artist who is not followed is looked up by name', (
      tester,
    ) async {
      await tester.runAsync(
        () => library.addToHistory(_song('1', 'Lonely Star')),
      );
      final filler = ArtistDetailsFiller(
        profile: (_) async => throw StateError('unused'),
        search: (query) async => [
          const ArtistHit(
            name: 'Lonely Star',
            browseId: 'UC7',
            photoUrl: 'https://img/star',
            audience: '300K monthly audience',
          ),
        ],
      );
      await pump(tester, filler);

      final portrait = find.byKey(const ValueKey('top_artist_portrait'));
      expect(
        tester
            .widget<KuroImage>(
              find.descendant(of: portrait, matching: find.byType(KuroImage)),
            )
            .url,
        'https://img/star',
      );
      expect(find.text('300K monthly listeners'), findsOneWidget);
      expect(find.text('1 play'), findsOneWidget);
    });

    testWidgets(
      'with nothing found the top artist still has a letter, not a blank',
      (tester) async {
        await tester.runAsync(
          () => library.addToHistory(_song('1', 'Lonely Star')),
        );
        await pump(tester, quiet());
        final portrait = find.byKey(const ValueKey('top_artist_portrait'));
        expect(
          find.descendant(of: portrait, matching: find.text('L')),
          findsOneWidget,
        );
        // In the week's top artist (the song is also under Top songs by
        // month).
        expect(
          find.descendant(
            of: find.byType(WeekStatsRow),
            matching: find.text('Lonely Star'),
          ),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'followed artists saved without a portrait get it, with their audience',
      (tester) async {
        await tester.runAsync(
          () => library.toggleFollow(
            const FollowedArtist(browseId: 'UC1', name: 'Rex'),
          ),
        );
        final filler = ArtistDetailsFiller(
          profile: (id) async => _page(
            id,
            'Rex',
            banner: 'https://img/r=w1200-h1200',
            audience: '68.1M monthly audience',
          ),
        );
        await pump(tester, filler);

        final image = find.byWidgetPredicate(
          (w) => w is KuroImage && w.url == 'https://img/r=w400-h400',
        );
        expect(image, findsOneWidget);
        expect(
          find.text('68.1M listeners'),
          findsOneWidget,
          reason: 'the tile drops the word monthly to fit',
        );
        expect(library.followedArtists.single.hasImage, isTrue);
      },
    );

    for (final light in [false, true]) {
      testWidgets(
        '${light ? 'Linen' : 'Midnight'}: the banner header is readable with and without a banner',
        (tester) async {
          await tester.runAsync(() async {
            await library.toggleFollow(
              const FollowedArtist(
                browseId: 'UC1',
                name: 'Rex',
                imageUrl: 'https://img/rex',
                audience: '1M monthly listeners',
              ),
            );
            await library.addToHistory(_song('1', 'Rex'));
            await profile.setName('Rvn');
          });
          await pump(tester, quiet(), light: light);
          expect(find.text('Rvn'), findsWidgets);
          expect(find.byTooltip('Edit profile'), findsOneWidget);
          expect(unreadableTexts(tester), isEmpty);
          expect(tester.takeException(), isNull);
        },
      );
    }

    // Opens the one menu behind the button at the top right of the banner.
    Future<void> openMenu(WidgetTester tester) async {
      await tester.tap(find.byTooltip('Edit profile'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
    }

    // A picture big enough to be framed (the 1x1 one cannot be cropped).
    Future<void> useBigPicture(WidgetTester tester) => tester.runAsync(
      () async => source.writeAsBytes(await makeTestPng(160, 160)),
    );

    // Taps a menu entry and lets the picking and saving finish: each file or
    // storage step takes real time, so wait (a little at a time) for [done].
    // A picture is framed on the crop page first; Save is tapped when it opens.
    Future<void> choose(
      WidgetTester tester,
      String entry, {
      bool Function()? done,
    }) async {
      await tester.runAsync(() async {
        await tester.tap(find.text(entry));
        await Future<void>.delayed(const Duration(milliseconds: 30));
      });
      var saved = false;
      for (var i = 0; i < 120; i++) {
        await tester.pump(const Duration(milliseconds: 100));
        final save = find.widgetWithText(TextButton, 'Save');
        if (!saved &&
            save.evaluate().isNotEmpty &&
            tester.widget<TextButton>(save).onPressed != null) {
          await tester.tap(save);
          saved = true;
        }
        if (done != null && done()) break;
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 30)),
        );
      }
      await tester.pump(const Duration(milliseconds: 500));
    }

    testWidgets('one button on the banner opens one menu with everything', (
      tester,
    ) async {
      await pump(tester, quiet());
      // Nothing else on the page changes the profile: the old row of buttons is gone.
      expect(find.text('Change photo'), findsNothing);
      expect(find.text('Add photo'), findsNothing);
      expect(find.text('Add your name'), findsNothing);
      expect(find.byTooltip('Edit profile'), findsOneWidget);

      await openMenu(tester);
      expect(find.text('Add your name'), findsOneWidget);
      expect(find.text('Add photo'), findsOneWidget);
      expect(find.text('Add banner'), findsOneWidget);
      expect(find.text('Remove photo'), findsNothing, reason: 'none to remove');
      expect(
        find.text('Remove banner'),
        findsNothing,
        reason: 'none to remove',
      );
    });

    testWidgets('the menu sets the banner and Remove banner clears it', (
      tester,
    ) async {
      await useBigPicture(tester);
      await pump(tester, quiet());
      expect(profile.bannerPath, isNull);

      await openMenu(tester);
      await choose(
        tester,
        'Add banner',
        done: () => profile.bannerPath != null,
      );
      expect(profile.bannerPath, isNotNull);
      expect(asked.last, ProfilePictureStore.maxBannerSide);

      await openMenu(tester);
      expect(find.text('Change banner'), findsOneWidget);
      await choose(
        tester,
        'Remove banner',
        done: () => profile.bannerPath == null,
      );
      expect(profile.bannerPath, isNull);
      // Reading the banner's colour leaves a short timer behind.
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 600)),
      );
      // The palette reader gives up after 15 seconds if it never answers.
      await tester.pump(const Duration(seconds: 20));
    });

    testWidgets('the menu sets the photo and Remove photo takes it off', (
      tester,
    ) async {
      await useBigPicture(tester);
      await pump(tester, quiet());

      await openMenu(tester);
      await choose(
        tester,
        'Add photo',
        done: () => profile.picturePath != null,
      );
      expect(profile.picturePath, isNotNull);
      expect(asked.last, ProfilePictureStore.maxSide);

      await openMenu(tester);
      expect(find.text('Change photo'), findsOneWidget);
      await choose(
        tester,
        'Remove photo',
        done: () => profile.picturePath == null,
      );
      expect(profile.picturePath, isNull);
    });

    testWidgets('the round photo opens the same menu', (tester) async {
      await pump(tester, quiet());
      await tester.tap(find.byType(ProfileAvatar));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text('Add banner'), findsOneWidget);
    });

    testWidgets('the menu changes the name', (tester) async {
      await pump(tester, quiet());
      await openMenu(tester);
      await tester.tap(find.text('Add your name'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text('Your name'), findsOneWidget);
    });

    testWidgets('when the photos cannot be opened the listener is told', (
      tester,
    ) async {
      profile.dispose();
      profile = ProfileProvider(
        pictures: ProfilePictureStore(
          pick: (_) async => throw StateError('no access'),
          directory: () async => home,
        ),
      );
      await tester.runAsync(() => ready(profile));
      await pump(tester, quiet());
      await openMenu(tester);
      await choose(
        tester,
        'Add photo',
        done: () =>
            find.text('Could not open your photos').evaluate().isNotEmpty,
      );
      expect(find.text('Could not open your photos'), findsOneWidget);
      await tester.pump(const Duration(seconds: 5));
    });
  });
}
