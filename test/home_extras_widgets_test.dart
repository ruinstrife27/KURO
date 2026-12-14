import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:kuro_music/models/artist_suggestion.dart';
import 'package:kuro_music/models/followed_artist.dart';
import 'package:kuro_music/models/song_model.dart';
import 'package:kuro_music/providers/artists_for_you_provider.dart';
import 'package:kuro_music/providers/connectivity_provider.dart';
import 'package:kuro_music/providers/library_provider.dart';
import 'package:kuro_music/providers/player_provider.dart';
import 'package:kuro_music/services/artist_discovery_service.dart';
import 'package:kuro_music/services/priority_artists.dart';
import 'package:kuro_music/services/storage_service.dart';
import 'package:kuro_music/ui/home/artists_for_you_section.dart';
import 'package:kuro_music/ui/home/home_skeletons.dart';
import 'package:kuro_music/ui/home/offline_banner.dart';
import 'package:kuro_music/ui/home/your_mixes_section.dart';

SongModel _song(String id, String artist) => SongModel(
  id: id,
  title: 'Song $id',
  artist: artist,
  thumbnailUrl: '',
  duration: const Duration(minutes: 3),
);

/// Answers when told to, instead of using the network.
class _GatedService extends ArtistDiscoveryService {
  _GatedService({super.priority = PriorityArtists.all});

  final gate = Completer<List<ArtistSuggestion>>();

  @override
  Future<List<ArtistSuggestion>> load({
    required Iterable<SongModel> favorites,
    required Iterable<SongModel> history,
    Iterable<FollowedArtist> followed = const [],
    bool force = false,
  }) => gate.future;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late LibraryProvider library;
  late PlayerProvider player;
  late ConnectivityProvider connectivity;
  var online = true;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    StorageService().resetForTesting();
    online = true;
    library = LibraryProvider();
    await pumpEventQueue();
    player = PlayerProvider();
    connectivity = ConnectivityProvider(probe: () async => online);
    addTearDown(() {
      player.dispose();
      library.dispose();
      connectivity.dispose();
    });
  });

  Future<void> pumpHome(
    WidgetTester tester,
    Widget child, {
    ArtistsForYouProvider? artists,
  }) async {
    final extra =
        artists ??
        ArtistsForYouProvider(
          service: ArtistDiscoveryService(priority: const []),
        );
    addTearDown(extra.dispose);
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<LibraryProvider>.value(value: library),
          ChangeNotifierProvider<PlayerProvider>.value(value: player),
          ChangeNotifierProvider<ConnectivityProvider>.value(
            value: connectivity,
          ),
          ChangeNotifierProvider<ArtistsForYouProvider>.value(value: extra),
        ],
        child: MaterialApp(
          home: Scaffold(body: SingleChildScrollView(child: child)),
        ),
      ),
    );
    await tester.pump();
  }

  group('your mixes', () {
    testWidgets('is absent with no taste', (tester) async {
      await pumpHome(tester, const YourMixesSection());
      expect(find.text('Your mixes'), findsNothing);
    });

    testWidgets('offers a mix for each top artist', (tester) async {
      await library.addToHistory(_song('r1', 'Rex'));
      await library.addToHistory(_song('r2', 'Rex'));
      await library.addToHistory(_song('a1', 'Air'));
      await library.addToHistory(_song('a2', 'Air'));
      await pumpHome(tester, const YourMixesSection());

      expect(find.text('Your mixes'), findsOneWidget);
      expect(find.text('Rex Mix'), findsOneWidget);
      expect(find.text('Air Mix'), findsOneWidget);
    });
  });

  group('offline banner', () {
    testWidgets('is invisible while online', (tester) async {
      await pumpHome(tester, const OfflineBanner());
      await tester.pump();
      expect(find.text("You're offline"), findsNothing);
    });

    testWidgets('appears offline, and goes away when the connection returns', (
      tester,
    ) async {
      online = false;
      await connectivity.check();
      await pumpHome(tester, const OfflineBanner());
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text("You're offline"), findsOneWidget);
      expect(find.textContaining('Connect to find new music'), findsOneWidget);

      online = true;
      await tester.tap(find.text("You're offline"));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text("You're offline"), findsNothing);
    });

    testWidgets('mentions the saved music when there is some', (tester) async {
      await library.markDownloaded(_song('d1', 'B'));
      online = false;
      await connectivity.check();
      await pumpHome(tester, const OfflineBanner());
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.textContaining('saved on this device'), findsOneWidget);
    });

    testWidgets('the offline list shows the downloaded songs', (tester) async {
      await pumpHome(
        tester,
        const SizedBox(
          height: 600,
          child: CustomScrollView(slivers: [OfflineHomeSlivers()]),
        ),
      );
      expect(find.text('Downloads'), findsNothing);

      await tester.runAsync(() async {
        await library.markDownloaded(_song('d1', 'B'));
        await library.markDownloaded(_song('d2', 'B'));
      });
      await tester.pump();
      expect(find.text('Downloads · 2'), findsOneWidget);
      expect(find.text('Song d1'), findsOneWidget);
      expect(find.text('Song d2'), findsOneWidget);
    });
  });

  group('loading placeholders', () {
    testWidgets(
      'the artists row shows a placeholder while the first list loads',
      (tester) async {
        await library.addToHistory(_song('r1', 'Rex'));
        await library.addToHistory(_song('r2', 'Rex'));
        final service = _GatedService();
        final provider = ArtistsForYouProvider(service: service);
        provider.onLibraryChanged(library);
        await pumpHome(tester, const ArtistsForYouSection(), artists: provider);
        await tester.pump();

        expect(provider.showsPlaceholder, isTrue);
        expect(find.byType(ArtistRowSkeleton), findsOneWidget);

        service.gate.complete([
          const ArtistSuggestion(
            name: 'The Walters',
            browseId: 'UC1',
            becauseOf: 'Rex',
          ),
        ]);
        await tester.pump();
        await tester.pump();
        expect(find.byType(ArtistRowSkeleton), findsNothing);
        expect(find.text('The Walters'), findsOneWidget);
      },
    );

    testWidgets(
      'a new listener sees a placeholder while the priority artists load',
      (tester) async {
        final provider = ArtistsForYouProvider(service: _GatedService());
        provider.onLibraryChanged(library);
        await pumpHome(tester, const ArtistsForYouSection(), artists: provider);
        await tester.pump();

        expect(provider.showsPlaceholder, isTrue);
        expect(find.byType(ArtistRowSkeleton), findsOneWidget);
      },
    );

    testWidgets(
      'with no priority artists, a listener with no history sees no placeholder',
      (tester) async {
        final provider = ArtistsForYouProvider(
          service: _GatedService(priority: const []),
        );
        provider.onLibraryChanged(library);
        await pumpHome(tester, const ArtistsForYouSection(), artists: provider);
        await tester.pump();

        expect(provider.showsPlaceholder, isFalse);
        expect(find.byType(ArtistRowSkeleton), findsNothing);
      },
    );

    testWidgets('the song row placeholder draws without error', (tester) async {
      await pumpHome(tester, const CarouselSkeleton());
      expect(find.byType(CarouselSkeleton), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
