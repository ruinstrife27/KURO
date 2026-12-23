import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kuro_music/models/artist_profile.dart';
import 'package:kuro_music/models/song_model.dart';
import 'package:kuro_music/providers/library_provider.dart';
import 'package:kuro_music/providers/player_provider.dart';
import 'package:kuro_music/services/storage_service.dart';
import 'package:kuro_music/ui/artist/artist_actions.dart';
import 'package:kuro_music/ui/settings/blocked_content_screen.dart';
import 'package:kuro_music/ui/widgets/liquid_glass_toast.dart';
import 'package:kuro_music/ui/widgets/song_quick_actions.dart';
import 'package:kuro_music/ui/widgets/song_tile.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

SongModel _song(String id, {String title = 'Track', String artist = 'Artist'}) =>
    SongModel(
      id: id,
      title: title,
      artist: artist,
      thumbnailUrl: '',
      duration: const Duration(minutes: 3),
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late LibraryProvider library;
  late PlayerProvider player;

  setUp(() async {
    SharedPreferences.setMockInitialValues({
      'kuro_smart_radio': false,
    });
    StorageService().resetForTesting();
    LiquidGlassToast.hide();
    library = LibraryProvider();
    await library.loadLibraryData();
    player = PlayerProvider(
      hooks: PlayerTestHooks(
        loadAudio: (song, isStale, progress) async => true,
        loadStallTimeout: const Duration(hours: 1),
      ),
    )..isSongBlocked = library.isSongBlocked;
  });

  tearDown(() {
    LiquidGlassToast.hide();
    player.dispose();
    library.dispose();
  });

  Future<void> pumpWithProviders(WidgetTester tester, Widget child) async {
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<LibraryProvider>.value(value: library),
          ChangeNotifierProvider<PlayerProvider>.value(value: player),
        ],
        child: MaterialApp(home: child),
      ),
    );
    await tester.pump();
  }

  Future<void> drainToasts(WidgetTester tester) async {
    await tester.pump(const Duration(seconds: 6));
    await tester.pump(const Duration(milliseconds: 500));
  }

  testWidgets('dimmed blocked SongTile refuses tap playback, shows Unblock toast, and plays on Unblock', (
    tester,
  ) async {
    final track = _song('b_1', title: 'Hidden Gem', artist: 'Quiet Band');
    await library.blockSong(track);

    await pumpWithProviders(
      tester,
      Scaffold(body: SongTile(song: track)),
    );

    final dimmed = tester
        .widgetList<Opacity>(find.byType(Opacity))
        .any((o) => o.opacity == 0.45);
    expect(dimmed, isTrue);

    // Direct tap refuses playback and offers one-tap Unblock
    await tester.tap(find.text('Hidden Gem'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));

    expect(player.currentSong, isNull);
    expect(find.text("Blocked · Won't play"), findsOneWidget);
    expect(find.text('Unblock'), findsOneWidget);

    // Tapping Unblock unblocks and starts playback immediately
    await tester.tap(find.text('Unblock'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(library.isSongBlocked(track), isFalse);
    expect(player.currentSong?.id, 'b_1');
    await drainToasts(tester);
  });

  testWidgets('SongQuickActions blocks song and Undo restores it', (
    tester,
  ) async {
    final track = _song('q_1', title: 'Skip Me', artist: 'Loud Artist');
    await library.toggleFavorite(track);

    await pumpWithProviders(
      tester,
      Scaffold(
        body: Builder(
          builder: (ctx) => TextButton(
            onPressed: () => showSongQuickActions(ctx, track),
            child: const Text('Open menu'),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Open menu'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    expect(find.text("Don't play this song"), findsOneWidget);
    expect(find.text("Don't play Loud Artist"), findsOneWidget);

    await tester.tap(find.text("Don't play this song"));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(library.isSongIdBlocked('q_1'), isTrue);
    expect(library.isFavorite('q_1'), isFalse);
    expect(find.text('Undo'), findsOneWidget);

    await tester.tap(find.text('Undo'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(library.isSongIdBlocked('q_1'), isFalse);
    expect(library.isFavorite('q_1'), isTrue);
    await drainToasts(tester);
  });

  testWidgets('ArtistActions shows Blocked pill for blocked artist and unblocks on tap', (
    tester,
  ) async {
    await library.blockArtist(name: 'Muted Star', browseId: 'UC_star');

    final profile = ArtistProfile(
      browseId: 'UC_star',
      name: 'Muted Star',
      topSongs: [_song('st_1', title: 'Hit 1', artist: 'Muted Star')],
    );

    await pumpWithProviders(
      tester,
      Scaffold(body: ArtistActions(profile: profile)),
    );

    expect(find.text('Blocked'), findsOneWidget);
    expect(find.text('Follow'), findsNothing);

    // Tapping Play while blocked prompts Unblock instead of playing immediately
    await tester.tap(find.byTooltip('Play'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(player.currentSong, isNull);
    expect(find.text('Muted Star is blocked'), findsOneWidget);
    LiquidGlassToast.hide();
    await tester.pump();

    // Tapping the Blocked pill unblocks the artist and restores Follow
    await tester.tap(find.text('Blocked'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(
      library.isArtistBlocked(name: 'Muted Star', browseId: 'UC_star'),
      isFalse,
    );
    expect(find.text('Follow'), findsOneWidget);
    await drainToasts(tester);
  });

  testWidgets('BlockedContentScreen lists blocked artists and songs and unblocks them', (
    tester,
  ) async {
    await library.blockArtist(name: 'Noisy Band', browseId: 'UC_noisy');
    await library.blockSong(
      _song('ns_1', title: 'Overplayed Song', artist: 'Pop Singer'),
    );

    expect(formatBlockedSummary(library), '1 artist · 1 song');

    await pumpWithProviders(tester, const BlockedContentScreen());

    expect(find.text('Noisy Band'), findsOneWidget);
    expect(find.text('Overplayed Song'), findsOneWidget);
    expect(find.text('Unblock'), findsNWidgets(2));

    await tester.tap(find.text('Unblock').first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byKey(const ValueKey('blocked_artist_noisy band')), findsNothing);

    await tester.tap(find.text('Unblock').first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byKey(const ValueKey('blocked_song_ns_1')), findsNothing);
    expect(find.text('Nothing blocked'), findsOneWidget);
    expect(formatBlockedSummary(library), 'None');
    await drainToasts(tester);
  });
}
