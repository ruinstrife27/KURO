import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kuro_music/models/artist_hit.dart';
import 'package:kuro_music/models/artist_profile.dart';
import 'package:kuro_music/models/followed_artist.dart';
import 'package:kuro_music/models/listening_habits.dart';
import 'package:kuro_music/models/listening_stats.dart';
import 'package:kuro_music/models/lyric_line.dart';
import 'package:kuro_music/models/play_counts.dart';
import 'package:kuro_music/models/playlist_model.dart';
import 'package:kuro_music/models/search_results.dart';
import 'package:kuro_music/models/song_model.dart';
import 'package:kuro_music/models/year_wrapped.dart';
import 'package:kuro_music/services/yt_music_home_parser.dart';
import 'package:kuro_music/services/yt_music_next_parser.dart';
import 'package:kuro_music/services/yt_music_playlist_parser.dart';
import 'package:kuro_music/providers/account_feed_provider.dart';
import 'package:kuro_music/providers/artists_for_you_provider.dart';
import 'package:kuro_music/providers/community_playlists_provider.dart';
import 'package:kuro_music/providers/connectivity_provider.dart';
import 'package:kuro_music/providers/home_feed_provider.dart';
import 'package:kuro_music/providers/library_provider.dart';
import 'package:kuro_music/providers/player_provider.dart';
import 'package:kuro_music/providers/profile_provider.dart';
import 'package:kuro_music/providers/settings_provider.dart';
import 'package:kuro_music/services/artist_details_filler.dart';
import 'package:kuro_music/services/artist_discovery_service.dart';
import 'package:kuro_music/services/download_notification_service.dart';
import 'package:kuro_music/services/storage_service.dart';
import 'package:kuro_music/services/wrapped_artist_resolver.dart';
import 'package:kuro_music/services/wrapped_notification_service.dart';
import 'package:kuro_music/services/wrapped_soundtrack.dart';
import 'package:kuro_music/services/yt_account.dart';
import 'package:kuro_music/theme/app_theme.dart';
import 'package:kuro_music/ui/home/wrapped_banner.dart';
import 'package:kuro_music/ui/profile/wrapped_poster_card.dart';
import 'package:kuro_music/ui/profile/wrapped_slides.dart';
import 'package:kuro_music/ui/profile/wrapped_stage.dart';
import 'package:kuro_music/ui/profile/wrapped_story_screen.dart';
import 'package:kuro_music/ui/screens/home_screen.dart';
import 'package:kuro_music/ui/screens/profile_screen.dart';
import 'package:kuro_music/ui/brand/kuro_logo.dart';
import 'package:kuro_music/ui/widgets/artist_avatar.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fake_account_cookies.dart';

SongModel _song(
  String id,
  String artist, {
  String album = 'Single',
  String thumb = '',
}) => SongModel(
  id: id,
  title: 'Track $id',
  artist: artist,
  album: album,
  thumbnailUrl: thumb,
  duration: const Duration(minutes: 3, seconds: 20),
);

class _FakeAudioSink implements WrappedAudioSink {
  final List<String> playedUris = [];
  final List<Duration> playedPositions = [];
  final List<double> volumeHistory = [];
  double lastVolume = 1.0;
  Duration lastStartPosition = Duration.zero;
  bool _playing = false;
  bool disposed = false;

  @override
  bool get isPlaying => _playing;

  @override
  Future<void> playUri(
    String uri,
    double volume, {
    Duration startPosition = Duration.zero,
  }) async {
    playedUris.add(uri);
    playedPositions.add(startPosition);
    lastStartPosition = startPosition;
    lastVolume = volume;
    volumeHistory.add(volume);
    _playing = true;
  }

  @override
  Future<void> setVolume(double volume) async {
    lastVolume = volume;
    volumeHistory.add(volume);
  }

  @override
  Future<void> pause() async => _playing = false;

  @override
  Future<void> resume() async => _playing = true;

  @override
  Future<void> stop() async => _playing = false;

  @override
  Future<void> dispose() async => disposed = true;
}

YearWrappedSummary _sampleSummary() {
  final stats = ListeningStats();
  final habits = ListeningHabits();
  final counts = PlayCounts();

  final d1 = DateTime(2026, 2, 3, 10, 10);
  final d2 = DateTime(2026, 4, 12, 22, 15);
  final d3 = DateTime(2026, 8, 19, 23, 5);
  final d4 = DateTime(2026, 8, 20, 23, 30);

  for (var i = 0; i < 6; i++) {
    final t = i == 0 ? d1 : d2;
    stats.recordPlay('Arthur Nery', t);
    habits.recordPlay(_song('s1', 'Arthur Nery', album: 'Letters Never Sent'), t);
    counts.record(_song('s1', 'Arthur Nery', album: 'Letters Never Sent'), at: t);
  }
  stats.recordListened(const Duration(minutes: 95), d2, artist: 'Arthur Nery');
  habits.recordListened(const Duration(minutes: 95), d2);

  for (var i = 0; i < 4; i++) {
    stats.recordPlay('Ben&Ben', d3);
    habits.recordPlay(_song('s2', 'Ben&Ben', album: 'Pebble House'), d3);
    counts.record(_song('s2', 'Ben&Ben', album: 'Pebble House'), at: d3);
  }
  stats.recordListened(const Duration(minutes: 60), d3, artist: 'Ben&Ben');
  habits.recordListened(const Duration(minutes: 60), d3);

  for (var i = 0; i < 3; i++) {
    stats.recordPlay('NIKI', d4);
    habits.recordPlay(_song('s3', 'NIKI', album: 'Buzz'), d4);
    counts.record(_song('s3', 'NIKI', album: 'Buzz'), at: d4);
  }
  stats.recordListened(const Duration(minutes: 25), d4, artist: 'NIKI');
  habits.recordListened(const Duration(minutes: 25), d4);

  return YearWrappedBuilder.build(
    year: 2026,
    stats: stats,
    habits: habits,
    playCounts: counts,
    followed: const [
      FollowedArtist(
        browseId: 'UC1',
        name: 'Arthur Nery',
        audience: '5.2M monthly listeners',
      ),
    ],
    now: DateTime(2026, 12, 7),
    listenerName: 'Raven',
    preferredVibes: const ['OPM', 'R&B', 'Late Night'],
    playlists: [
      PlaylistModel(
        id: 'pl_1',
        title: 'Late Night OPM',
        songs: [
          _song('s1', 'Arthur Nery', album: 'Letters Never Sent'),
          _song('s2', 'Ben&Ben', album: 'Pebble House'),
        ],
      ),
      PlaylistModel(
        id: 'pl_2',
        title: 'Sunday Soft Pop',
        songs: [
          _song('s3', 'NIKI', album: 'Buzz'),
        ],
      ),
    ],
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({'kuro_smart_radio': false});
    StorageService().resetForTesting();
  });

  group('YearWrappedBuilder, FirstSong, Albums & Archive', () {
    test('captures first song, album crate, artist days, devotion, and ranks by time', () {
      final stats = ListeningStats();
      final habits = ListeningHabits();
      final counts = PlayCounts();

      final oldDay = DateTime(2025, 11, 20, 10);
      stats.recordPlay('Old Artist', oldDay);
      stats.recordListened(const Duration(minutes: 300), oldDay, artist: 'Old Artist');
      habits.recordPlay(_song('old', 'Old Artist', album: 'Yesterday'), oldDay);

      final firstDay = DateTime(2026, 2, 3, 10, 10);
      final day = DateTime(2026, 6, 5, 23);

      for (var i = 0; i < 5; i++) {
        final at = i == 0 ? firstDay : day;
        stats.recordPlay('Artist B', at);
        habits.recordPlay(_song('b1', 'Artist B', album: 'Midnight Album'), at);
        counts.record(_song('b1', 'Artist B', album: 'Midnight Album'), at: at);
      }
      stats.recordListened(const Duration(minutes: 10), day, artist: 'Artist B');

      for (var i = 0; i < 2; i++) {
        stats.recordPlay('Artist A', day);
        habits.recordPlay(_song('a1', 'Artist A', album: 'Single'), day);
        counts.record(_song('a1', 'Artist A', album: 'Single'), at: day);
      }
      stats.recordListened(const Duration(minutes: 90), day, artist: 'Artist A');
      habits.recordListened(const Duration(minutes: 100), day);

      final wrapped = YearWrappedBuilder.build(
        year: 2026,
        stats: stats,
        habits: habits,
        playCounts: counts,
        now: DateTime(2026, 12, 7),
        listenerName: 'Raven',
        preferredVibes: const ['Indie', 'Chill'],
      );

      expect(wrapped.year, 2026);
      expect(wrapped.listenerName, 'Raven');
      expect(wrapped.preferredVibes, ['Indie', 'Chill']);
      expect(wrapped.topGenres.first.name, 'Dream Pop');
      expect(wrapped.topSoundLabel, 'Dream Pop');
      expect(wrapped.minutes, 100);
      expect(wrapped.plays, 7);
      expect(wrapped.firstSong?.song.id, 'b1');
      expect(wrapped.firstSong?.playedAt, firstDay);
      expect(wrapped.topAlbums.map((a) => a.title), ['Midnight Album']);
      expect(wrapped.topArtists.map((a) => a.name), ['Artist A', 'Artist B']);
      expect(wrapped.topArtists[1].daysListened, 2);
      expect(wrapped.topArtists[1].firstHeard, DateTime(2026, 2, 3));
      expect(wrapped.topArtists.first.topSongTitle, 'Track a1');
      expect(wrapped.topArtists.first.devotionScore, inInclusiveRange(1, 999));
      expect(wrapped.topSongs.first.song.id, 'b1');
      expect(wrapped.persona.id, 'devoted_repeat');
      expect(WrappedTier.forMinutes(15000), WrappedTier.obsessed);
    });

    test('WrappedArchive and ListeningHabits serialize all extended fields cleanly', () {
      final summary = _sampleSummary();
      final encoded = WrappedArchive.encode({2026: summary});
      final decoded = WrappedArchive.decode(encoded);
      expect(decoded.keys, [2026]);
      final restored = decoded[2026]!;
      expect(restored.minutes, summary.minutes);
      expect(restored.listenerName, 'Raven');
      expect(restored.preferredVibes, ['OPM', 'R&B', 'Late Night']);
      expect(restored.firstSong?.song.id, 's1');
      expect(restored.topAlbums.length, 3);
      expect(restored.topArtists.first.name, 'Arthur Nery');
      expect(restored.topArtists.first.daysListened, 2);
      expect(restored.topSongs.first.song.id, 's1');
      expect(restored.hourMinutes, summary.hourMinutes);
      expect(restored.weekdayMinutes, summary.weekdayMinutes);
      expect(restored.sprintSong?.song.id, summary.sprintSong?.song.id);
      expect(restored.anchorSong?.song.id, summary.anchorSong?.song.id);
      expect(restored.hasRhythmData, isTrue);
      expect(restored.hasPhases, isTrue);

      final habits = ListeningHabits();
      final t = DateTime(2026, 1, 14, 9, 45);
      habits.recordPlay(_song('h1', 'Air'), t);
      habits.recordListened(const Duration(minutes: 18), t);
      final h2 = ListeningHabits.fromJson(habits.toJson());
      expect(h2.firstSongForYear(2026)?.song.id, 'h1');
      expect(h2.firstSongForYear(2026)?.playedAt, t);
      expect(h2.hourMinutesForYear(2026)[9], 18);
    });

    test('LibraryProvider archives prior year, deduplicates Wrapped playlist saves, and clears on clearHistory', () async {
      var now = DateTime(2025, 12, 20, 21);
      final lib2025 = LibraryProvider(clock: () => now);
      await Future<void>.delayed(const Duration(milliseconds: 40));
      await lib2025.addToHistory(_song('x1', 'Air'));
      await lib2025.addListened(const Duration(minutes: 40), artist: 'Air');
      await lib2025.addToHistory(_song('x2', 'Air'));
      lib2025.dispose();

      now = DateTime(2026, 12, 7, 14);
      final lib2026 = LibraryProvider(clock: () => now);
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(lib2026.wrappedYears, contains(2025));
      expect(lib2026.wrappedForYear(2025).plays, 2);

      final firstSave = await lib2026.saveWrappedPlaylist(
        year: 2025,
        songs: [_song('x1', 'Air')],
      );
      final secondSave = await lib2026.saveWrappedPlaylist(
        year: 2025,
        songs: [_song('x1', 'Air')],
      );
      expect(firstSave.created, isTrue);
      expect(secondSave.created, isFalse);
      expect(secondSave.id, firstSave.id);

      await lib2026.clearHistory();
      expect(lib2026.wrappedYears, isEmpty);
      lib2026.dispose();
    });

    test('preserves earliest PlayCounts song over newer ListeningHabits firstSong and backfills on load', () async {
      final stats = ListeningStats();
      final habits = ListeningHabits();
      final counts = PlayCounts();

      final jan = DateTime(2026, 1, 5, 8, 15);
      final dec = DateTime(2026, 12, 6, 20, 30);

      // Legacy user already had a Jan play in PlayCounts, while newly added
      // ListeningHabits._firstSongs only captured a Dec play first.
      counts.record(_song('jan1', 'Early Bird'), at: jan);
      stats.recordPlay('Early Bird', jan);
      habits.recordPlay(_song('dec1', 'Late Track'), dec);
      stats.recordPlay('Late Track', dec);
      counts.record(_song('dec1', 'Late Track'), at: dec);

      final summary = YearWrappedBuilder.build(
        year: 2026,
        stats: stats,
        habits: habits,
        playCounts: counts,
        now: DateTime(2026, 12, 7),
      );
      expect(summary.firstSong?.song.id, 'jan1');
      expect(summary.firstSong?.playedAt, jan);

      // Persist mismatched data and verify LibraryProvider backfills habits on load.
      final storage = StorageService();
      await storage.savePlayCounts(counts);
      await storage.saveListeningHabits(habits);
      await storage.saveListeningStats(stats);

      final lib = LibraryProvider(clock: () => DateTime(2026, 12, 7));
      addTearDown(lib.dispose);
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(lib.habits.firstSongForYear(2026)?.song.id, 'jan1');
      expect(lib.wrappedForYear(2026).firstSong?.song.id, 'jan1');
    });

    test('WrappedSoundtrackController pauses on lifecycle background and resumes on return', () async {
      final sink = _FakeAudioSink();
      final audio = WrappedSoundtrackController(
        enabled: true,
        audioSink: sink,
        streamResolver: (song) async => ['https://example.com/${song.id}.mp3'],
      );
      addTearDown(audio.dispose);

      await audio.playTrack(_song('t1', 'Air'));
      expect(audio.playing.value, isTrue);
      expect(sink.isPlaying, isTrue);

      await audio.pauseForLifecycle();
      expect(audio.isLifecyclePaused, isTrue);
      expect(audio.playing.value, isFalse);
      expect(sink.isPlaying, isFalse);

      await audio.resumeFromLifecycle();
      expect(audio.isLifecyclePaused, isFalse);
      expect(audio.playing.value, isTrue);
      expect(sink.isPlaying, isTrue);
    });

    test('WrappedSoundtrackController tracks mute, active track, and cancels stale resolutions', () async {
      final sink = _FakeAudioSink();
      var calls = 0;
      final audio = WrappedSoundtrackController(
        enabled: true,
        audioSink: sink,
        streamResolver: (song) async {
          calls++;
          if (song.id == 'slow') {
            await Future<void>.delayed(const Duration(milliseconds: 50));
          }
          return ['https://example.com/${song.id}.mp3'];
        },
      );
      await audio.toggleMute();
      expect(audio.muted.value, isTrue);

      final slowFuture = audio.playTrack(_song('slow', 'Air'));
      await audio.playTrack(_song('fast', 'NIKI'));
      await slowFuture;

      expect(audio.currentTrack.value?.id, 'fast');
      expect(calls, 2);
      expect(sink.playedUris, ['https://example.com/fast.mp3']);
      expect(sink.lastVolume, 0.0);

      await audio.toggleMute();
      expect(sink.lastVolume, greaterThan(0.0));

      await audio.stop();
      expect(audio.playing.value, isFalse);
      await audio.dispose();
      expect(sink.disposed, isTrue);
    });

    test('WrappedSoundtrackController fades in incoming tracks and cancels fade cleanly on mute or switch', () async {
      final sink = _FakeAudioSink();
      final audio = WrappedSoundtrackController(
        enabled: true,
        audioSink: sink,
        fadeDuration: const Duration(milliseconds: 240),
        fadeOutDuration: const Duration(milliseconds: 50),
        streamResolver: (song) async => ['https://example.com/${song.id}.mp3'],
      );
      addTearDown(audio.dispose);

      await audio.playTrack(_song('a1', 'Arthur Nery'));
      expect(sink.volumeHistory.first, 0.0);

      await Future<void>.delayed(const Duration(milliseconds: 360));
      expect(sink.volumeHistory.length, greaterThan(4));
      expect(sink.lastVolume, closeTo(0.62, 0.02));
      for (var i = 1; i < sink.volumeHistory.length; i++) {
        expect(sink.volumeHistory[i], greaterThanOrEqualTo(sink.volumeHistory[i - 1]));
      }

      // Advancing to next track starts a fresh fade-in from 0.0 and mute cancels it.
      sink.volumeHistory.clear();
      await audio.playTrack(_song('b2', 'NIKI'));
      await audio.toggleMute();
      await Future<void>.delayed(const Duration(milliseconds: 300));
      expect(sink.lastVolume, 0.0);
    });
  });

  group('WrappedSchedule & Availability Notification', () {
    test('enforces Dec 1 through Jan 7 drop window cleanly', () {
      final summary2026 = _sampleSummary();
      expect(WrappedSchedule.isDropWindow(DateTime(2026, 11, 30)), isFalse);
      expect(WrappedSchedule.isDropWindow(DateTime(2026, 12, 1)), isTrue);
      expect(WrappedSchedule.isDropWindow(DateTime(2026, 12, 31)), isTrue);
      expect(WrappedSchedule.isDropWindow(DateTime(2027, 1, 7)), isTrue);
      expect(WrappedSchedule.isDropWindow(DateTime(2027, 1, 8)), isFalse);

      expect(WrappedSchedule.targetYear(DateTime(2026, 12, 7)), 2026);
      expect(WrappedSchedule.targetYear(DateTime(2027, 1, 4)), 2026);

      expect(
        WrappedSchedule.isHomeVisible(
          now: DateTime(2026, 11, 30),
          summary: summary2026,
        ),
        isFalse,
      );
      expect(
        WrappedSchedule.isHomeVisible(
          now: DateTime(2026, 12, 7),
          summary: summary2026,
        ),
        isTrue,
      );
      expect(
        WrappedSchedule.isHomeVisible(
          now: DateTime(2027, 1, 5),
          summary: summary2026,
        ),
        isTrue,
      );
      expect(
        WrappedSchedule.isHomeVisible(
          now: DateTime(2027, 1, 8),
          summary: summary2026,
        ),
        isFalse,
      );
    });

    test('WrappedNotificationCoordinator notifies once per year inside drop window and routes payload taps', () async {
      var now = DateTime(2026, 11, 30, 12);
      final lib = LibraryProvider(clock: () => now);
      addTearDown(lib.dispose);
      await Future<void>.delayed(const Duration(milliseconds: 40));
      for (var i = 0; i < 6; i++) {
        await lib.addToHistory(_song('n$i', 'Arthur Nery'));
      }

      var sentCount = 0;
      int? sentYear;
      String? sentArtist;

      final novCoordinator = WrappedNotificationCoordinator(
        clock: () => DateTime(2026, 11, 30),
        send: ({required int year, String? topArtist}) async {
          sentCount++;
          return true;
        },
      );
      expect(await novCoordinator.maybeNotify(lib), isFalse);
      expect(sentCount, 0);

      final decCoordinator = WrappedNotificationCoordinator(
        clock: () => DateTime(2026, 12, 7),
        send: ({required int year, String? topArtist}) async {
          sentCount++;
          sentYear = year;
          sentArtist = topArtist;
          return true;
        },
      );
      expect(await decCoordinator.maybeNotify(lib), isTrue);
      expect(sentCount, 1);
      expect(sentYear, 2026);
      expect(sentArtist, 'Arthur Nery');

      // Second launch in the same year must not re-notify.
      expect(await decCoordinator.maybeNotify(lib), isFalse);
      expect(sentCount, 1);

      // Notification tap payload routes directly to Wrapped year handler.
      final service = DownloadNotificationService(isTesting: true);
      int? routedYear;
      var openedDownloads = false;
      service.onOpenRequested = () => openedDownloads = true;
      service.onOpenWrappedRequested = (y) => routedYear = y;
      service.handleResponse(
        const NotificationResponse(
          notificationResponseType:
              NotificationResponseType.selectedNotification,
          payload: 'wrapped:2026',
        ),
      );
      expect(routedYear, 2026);
      expect(openedDownloads, isFalse);
    });
  });

  group('WrappedArtistResolver', () {
    test('uses followed portraits first, caches search hits on disk, and avoids duplicate lookups', () async {
      var searches = 0;
      var profileCalls = 0;
      final filler = ArtistDetailsFiller(
        search: (name) async {
          searches++;
          return [
            ArtistHit(
              name: name,
              browseId: 'UC_$name',
              photoUrl: 'https://img.example/$name.jpg',
              audience: '1.2M monthly listeners',
            ),
          ];
        },
        profile: (id) async {
          profileCalls++;
          return ArtistProfile(browseId: id, name: 'Ben&Ben');
        },
      );

      final resolver = WrappedArtistResolver(
        filler: filler,
        profileLoader: (id) async {
          profileCalls++;
          return ArtistProfile(
            browseId: id,
            name: id,
            bannerUrl: 'https://lh3.googleusercontent.com/banner=w1200',
            monthlyAudience: '3M monthly audience',
          );
        },
      );

      final firstPass = await resolver.resolveForNames(
        ['Arthur Nery', 'Ben&Ben', 'NIKI'],
        followed: const [
          FollowedArtist(
            browseId: 'UC1',
            name: 'Arthur Nery',
            imageUrl: 'https://followed.example/arthur.jpg',
            audience: '5M monthly listeners',
          ),
        ],
      );

      expect(firstPass['arthur nery']?.photoUrl, 'https://followed.example/arthur.jpg');
      expect(firstPass['ben&ben']?.photoUrl, 'https://img.example/Ben&Ben.jpg');
      expect(firstPass['niki']?.photoUrl, 'https://img.example/NIKI.jpg');
      expect(searches, 2);
      expect(profileCalls, 0);

      final secondPass = await resolver.resolveForNames(['Ben&Ben', 'NIKI']);
      expect(secondPass['ben&ben']?.photoUrl, 'https://img.example/Ben&Ben.jpg');
      expect(secondPass['niki']?.photoUrl, 'https://img.example/NIKI.jpg');
      expect(searches, 2);
    });
  });

  group('WrappedStoryScreen & WrappedBanner UI', () {
    Widget wrapApp(
      Widget child, {
      double scale = 1.0,
      LibraryProvider? library,
      ProfileProvider? profile,
    }) {
      final player = PlayerProvider(
        hooks: PlayerTestHooks(loadAudio: (_, _, _) async => true),
      );
      final lib = library ?? LibraryProvider();
      final prof = profile ?? ProfileProvider();
      addTearDown(() {
        player.dispose();
        if (library == null) lib.dispose();
        if (profile == null) prof.dispose();
      });
      return MultiProvider(
        providers: [
          ChangeNotifierProvider<PlayerProvider>.value(value: player),
          ChangeNotifierProvider<LibraryProvider>.value(value: lib),
          ChangeNotifierProvider<ProfileProvider>.value(value: prof),
        ],
        child: MaterialApp(
          theme: AppTheme.darkTheme,
          builder: (context, c) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(scale)),
            child: c!,
          ),
          home: child,
        ),
      );
    }

    testWidgets('navigates all 12 editorial chapters, cover-scroll slides, flips 3D cards, and shows revisit poster deck', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final audio = WrappedSoundtrackController(enabled: false);
      addTearDown(audio.dispose);

      final summary = _sampleSummary();
      await tester.pumpWidget(
        wrapApp(
          WrappedStoryScreen(
            summary: summary,
            audioController: audio,
            autoAdvance: false,
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 200));

      // Ch 1: Opener (KURO logo, unboxed play counter, no generic icons)
      expect(find.byType(KuroLogo), findsAtLeastNWidgets(1));
      expect(find.byKey(const ValueKey('wrapped_minimal_progress_bar')), findsOneWidget);
      expect(find.text('EXIT'), findsOneWidget);
      expect(find.text('2026'), findsOneWidget);
      expect(find.text('Wrapped.'), findsOneWidget);
      expect(find.text('plays captured'), findsOneWidget);
      expect(find.byType(Icon), findsNothing);

      // Ch 2: First Song
      await tester.tap(find.byKey(const ValueKey('wrapped_next_chapter')));
      await tester.pumpAndSettle();
      expect(find.text('Track s1'), findsAtLeastNWidgets(1));
      expect(find.byType(Icon), findsNothing);

      // Ch 3: Minutes Odometer (now owns Loudest day alongside streak & active days)
      await tester.tap(find.byKey(const ValueKey('wrapped_next_chapter')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('wrapped_total_minutes')), findsOneWidget);
      expect(find.text('Loudest day'), findsOneWidget);
      expect(find.byType(Icon), findsNothing);

      // Ch 4: Your day in sound (Topographic 24-hour horizon + weekly pace)
      await tester.tap(find.byKey(const ValueKey('wrapped_next_chapter')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('wrapped_rhythm_chapter')), findsOneWidget);
      expect(find.text('Your day in sound'), findsOneWidget);
      expect(find.text('PEAK WINDOW'), findsOneWidget);
      expect(find.text('WEEKLY PACE'), findsOneWidget);
      await tester.drag(
        find.byKey(const ValueKey('wrapped_rhythm_horizon')),
        const Offset(-140, 0),
      );
      await tester.pumpAndSettle();
      expect(find.byType(Icon), findsNothing);

      // Ch 5: Loudest Months (interactive Jan-Dec bars + #1 cover spotlight)
      await tester.tap(find.byKey(const ValueKey('wrapped_next_chapter')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('wrapped_peak_timeline')), findsOneWidget);
      expect(find.text('Your loudest months'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('wrapped_month_bar_2')));
      await tester.pumpAndSettle();
      expect(find.text('February #1'), findsOneWidget);
      expect(find.byType(Icon), findsNothing);

      // Ch 6: How your year moved (The Sprint vs. The Anchor split liner)
      await tester.tap(find.byKey(const ValueKey('wrapped_next_chapter')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('wrapped_phases_chapter')), findsOneWidget);
      expect(find.text('How your year moved'), findsOneWidget);
      expect(find.byKey(const ValueKey('wrapped_phase_sprint')), findsOneWidget);
      expect(find.byKey(const ValueKey('wrapped_phase_anchor')), findsOneWidget);
      expect(find.byType(Icon), findsNothing);

      // Ch 7: Top Songs Countdown -> horizontal swipe switches active audio preview
      await tester.tap(find.byKey(const ValueKey('wrapped_next_chapter')));
      await tester.pumpAndSettle();
      expect(audio.currentTrack.value?.id, 's3');
      expect(find.text('03'), findsWidgets);
      expect(find.byType(Icon), findsNothing);

      final songPager = find.byKey(const ValueKey('wrapped_song_pager'));
      await tester.drag(songPager, const Offset(-320, 0));
      await tester.pumpAndSettle();
      expect(audio.currentTrack.value?.id, 's2');
      expect(find.text('02'), findsWidgets);

      await tester.drag(songPager, const Offset(-320, 0));
      await tester.pumpAndSettle();
      expect(audio.currentTrack.value?.id, 's1');
      expect(find.text('01'), findsWidgets);

      // Swipe to Full Index page
      await tester.drag(songPager, const Offset(-320, 0));
      await tester.pumpAndSettle();
      expect(find.text('Your Top Songs'), findsOneWidget);
      expect(find.text('PLAY TOP SONGS'), findsOneWidget);
      expect(find.text('SAVE PLAYLIST'), findsOneWidget);
      expect(find.byType(Icon), findsNothing);

      // Ch 8: Albums you lived in (horizontal filmstrip -> sleeve stack)
      await tester.tap(find.byKey(const ValueKey('wrapped_next_chapter')));
      await tester.pumpAndSettle();
      expect(find.text('Albums you lived in'), findsOneWidget);
      expect(find.textContaining('Swipe the sleeve for the next one'), findsOneWidget);
      expect(find.byKey(const ValueKey('wrapped_crate_stack')), findsOneWidget);
      // Ch 8: Albums you lived in (carousel + List toggle)
      await tester.drag(
        find.byKey(const ValueKey('wrapped_crate_stack')),
        const Offset(-220, 0),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('2 of '), findsOneWidget);
      await tester.tap(find.text('List'));
      await tester.pumpAndSettle();
      expect(find.text('Letters Never Sent'), findsWidgets);
      await tester.tap(find.text('Cards'));
      await tester.pumpAndSettle();
      expect(find.byType(Icon), findsNothing);

      // Ch 9: Your top genres (editorial ranked list with interactive audio switch)
      await tester.tap(find.byKey(const ValueKey('wrapped_next_chapter')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('wrapped_top_genres')), findsOneWidget);
      expect(find.text('Your top genres'), findsOneWidget);
      expect(find.text('Pinoy R&B'), findsOneWidget);
      expect(find.text('OPM'), findsOneWidget);
      expect(find.byType(Icon), findsNothing);

      // Ch 10: Your favorite playlists (distinct spotlight + tracks + mini-cover switcher)
      await tester.tap(find.byKey(const ValueKey('wrapped_next_chapter')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('wrapped_favorite_playlist')), findsOneWidget);
      expect(find.text('Your favorite playlists'), findsOneWidget);
      expect(find.text('Late Night OPM'), findsWidgets);
      expect(find.text('Sunday Soft Pop'), findsOneWidget);
      expect(find.byType(Icon), findsNothing);

      // Ch 11: Listening Identity (merged 3D wall backdrop + Vibe Shift + Orbit Scope)
      await tester.tap(find.byKey(const ValueKey('wrapped_next_chapter')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('wrapped_sound_dna')), findsOneWidget);
      expect(find.text('Your listening identity'), findsOneWidget);
      expect(find.text('Devoted Repeat'), findsOneWidget);
      expect(find.text('VIBE SHIFT'), findsOneWidget);
      expect(find.text('TOP LOYALTY'), findsOneWidget);
      expect(find.text('ORBIT SCOPE'), findsOneWidget);
      expect(find.byType(Icon), findsNothing);

      // Ch 15: Top Artist Trading Cards + bounded proportions + 3D Flip + Collage toggle
      await tester.tap(find.byKey(const ValueKey('wrapped_next_chapter')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('wrapped_top_artist_avatar')), findsOneWidget);
      expect(
        tester.getSize(find.byKey(const ValueKey('wrapped_artist_card_1'))).height,
        lessThanOrEqualTo(376.0),
      );
      await tester.tap(find.byKey(const ValueKey('wrapped_artist_card_1')));
      await tester.pumpAndSettle();
      expect(find.text('DEVOTION SCORE'), findsOneWidget);
      await tester.tap(find.text('Collage'));
      await tester.pumpAndSettle();
      expect(find.byType(ArtistAvatar), findsNWidgets(3));
      expect(find.byType(Icon), findsNothing);

      // Ch 13: Revisit KURO Collector Poster + Mix Deck
      await tester.tap(find.byKey(const ValueKey('wrapped_next_chapter')));
      await tester.pumpAndSettle();
      expect(find.text('Revisit your Wrapped'), findsOneWidget);
      expect(find.text('Your summary'), findsOneWidget);
      expect(find.text('Top Artists'), findsWidgets);
      expect(find.text('Top Songs'), findsWidgets);
      expect(find.text('Minutes Listened'), findsWidgets);
      expect(find.text('Replay'), findsOneWidget);
      expect(find.text('Share Card'), findsOneWidget);
      expect(find.text('Full Breakdown'), findsOneWidget);
      expect(find.text('Prism'), findsOneWidget);
      expect(find.text('Chrome'), findsOneWidget);
      expect(find.text('Acid'), findsOneWidget);
      expect(find.text('Glacier'), findsOneWidget);
      expect(find.text('Mix'), findsOneWidget);
      expect(find.textContaining('KURO.MUSIC'), findsWidgets);
      final kuroBrand = find.textContaining('KURO.MUSIC').first;
      final summaryLabel = find.text('Your summary');
      final replayBtn = find.text('Replay');
      expect(
        tester.getBottomLeft(summaryLabel).dy,
        lessThanOrEqualTo(tester.getTopLeft(kuroBrand).dy),
      );
      expect(
        tester.getBottomLeft(kuroBrand).dy,
        lessThanOrEqualTo(tester.getTopLeft(replayBtn).dy),
      );
      expect(find.byType(Icon), findsNothing);
      final navErr = tester.takeException();
      expect(navErr, isNull, reason: '$navErr');
    });

    testWidgets('updates Hey (name) immediately when ProfileProvider name changes', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      SharedPreferences.setMockInitialValues({'kuro_profile_name': 'OldName'});
      StorageService().resetForTesting();

      final lib = LibraryProvider(clock: () => DateTime(2026, 12, 7));
      final prof = ProfileProvider();
      final audio = WrappedSoundtrackController(enabled: false);
      addTearDown(() {
        lib.dispose();
        prof.dispose();
        audio.dispose();
      });

      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 50));
        await lib.addToHistory(_song('p1', 'Arthur Nery'));
        await lib.addListened(const Duration(minutes: 30), artist: 'Arthur Nery');
        await prof.setName('NewName');
      });

      final quietResolver = WrappedArtistResolver(
        filler: ArtistDetailsFiller(
          search: (_) async => const [],
          profile: (id) async => ArtistProfile(browseId: id, name: 'x'),
        ),
      );

      await tester.pumpWidget(
        wrapApp(
          WrappedStoryScreen(
            resolver: quietResolver,
            audioController: audio,
            autoAdvance: false,
            enableAudio: false,
          ),
          library: lib,
          profile: prof,
        ),
      );
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.text('Hey NewName.'), findsOneWidget);
      expect(find.text('Hey OldName.'), findsNothing);
    });

    testWidgets('plays quick-load opener with loadbar, cover scroll-zoom teaser, centered foil pack, and #1 reveal when autoAdvance is enabled', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final audio = WrappedSoundtrackController(enabled: false);
      addTearDown(audio.dispose);

      await tester.pumpWidget(
        wrapApp(
          WrappedStoryScreen(
            summary: _sampleSummary(),
            audioController: audio,
            autoAdvance: true,
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 120));
      expect(find.textContaining('Hey Raven.'), findsOneWidget);
      expect(find.byKey(const ValueKey('wrapped_opener_loadbar')), findsOneWidget);

      await tester.pump(const Duration(milliseconds: 500));
      // Intro remains in quick-load beat past 620ms before switching promptly.
      expect(find.byKey(const ValueKey('wrapped_opener_loadbar')), findsOneWidget);
      expect(find.text('Wrapped.'), findsNothing);

      await tester.pump(const Duration(milliseconds: 700));
      await tester.pump(const Duration(milliseconds: 350));
      expect(find.text('Wrapped.'), findsOneWidget);

      while (find.byKey(const ValueKey('wrapped_booster_pack')).evaluate().isEmpty) {
        await tester.tap(find.byKey(const ValueKey('wrapped_next_chapter')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 450));
      }

      final boosterPack = find.byKey(const ValueKey('wrapped_booster_pack'));
      expect(boosterPack, findsOneWidget);
      final packCenterY = tester.getCenter(boosterPack).dy;
      await tester.drag(boosterPack, const Offset(180, 0));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 450));
      final artistCard = find.byKey(const ValueKey('wrapped_artist_card_1'));
      expect(artistCard, findsOneWidget);
      // Booster pack center matches the vertical band of revealed artist cards.
      expect((packCenterY - tester.getCenter(artistCard).dy).abs(), lessThan(48.0));
      expect(find.byKey(const ValueKey('wrapped_top_artist_avatar')), findsOneWidget);
      // Bottom #1..#5 tabs removed from Top Artists chapter (page #3 offscreen).
      expect(find.text('#3'), findsNothing);
      await tester.pump(const Duration(milliseconds: 900));
      expect(tester.takeException(), isNull);
    });

    testWidgets('shows Time Machine chapter across multiple recorded years', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      var now = DateTime(2025, 11, 20, 21);
      final lib = LibraryProvider(clock: () => now);
      addTearDown(lib.dispose);
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 30));
        await lib.addToHistory(_song('y25', 'Old Artist', album: 'Legacy'));
        await lib.addListened(const Duration(minutes: 45), artist: 'Old Artist');
        now = DateTime(2026, 8, 19, 23);
        for (var i = 0; i < 4; i++) {
          await lib.addToHistory(_song('y26_$i', 'Arthur Nery', album: 'Album $i'));
        }
        await lib.addListened(const Duration(minutes: 90), artist: 'Arthur Nery');
      });

      final audio = WrappedSoundtrackController(enabled: false);
      addTearDown(audio.dispose);
      final quietResolver = WrappedArtistResolver(
        filler: ArtistDetailsFiller(
          search: (_) async => const [],
          profile: (id) async => ArtistProfile(browseId: id, name: 'x'),
        ),
      );

      await tester.pumpWidget(
        wrapApp(
          WrappedStoryScreen(
            resolver: quietResolver,
            audioController: audio,
            autoAdvance: false,
            enableAudio: false,
          ),
          library: lib,
        ),
      );
      await tester.pump(const Duration(milliseconds: 200));

      while (find.text('Your KURO timeline').evaluate().isEmpty &&
          find.byKey(const ValueKey('wrapped_next_chapter')).evaluate().isNotEmpty) {
        await tester.tap(find.byKey(const ValueKey('wrapped_next_chapter')));
        await tester.pumpAndSettle();
      }
      expect(find.text('Your KURO timeline'), findsOneWidget);
      expect(find.text('2025'), findsAtLeastNWidgets(1));
      final tmErr = tester.takeException();
      expect(tmErr, isNull, reason: '$tmErr');
    });

    testWidgets('holds up at 1.5x text scale on 320px narrow screen across all chapters', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(320, 720);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final audio = WrappedSoundtrackController(enabled: false);
      addTearDown(audio.dispose);

      await tester.pumpWidget(
        wrapApp(
          WrappedStoryScreen(
            summary: _sampleSummary(),
            audioController: audio,
            autoAdvance: false,
          ),
          scale: 1.5,
        ),
      );
      await tester.pump(const Duration(milliseconds: 200));

      var step = 0;
      while (find.byKey(const ValueKey('wrapped_next_chapter')).evaluate().isNotEmpty) {
        final stepErr = tester.takeException();
        expect(
          stepErr,
          isNull,
          reason: 'Unexpected layout error at chapter $step: $stepErr',
        );
        step++;
        await tester.tap(find.byKey(const ValueKey('wrapped_next_chapter')));
        await tester.pumpAndSettle();
      }
      expect(find.text('Share Card'), findsOneWidget);
      final finaleErr = tester.takeException();
      expect(
        finaleErr,
        isNull,
        reason: 'Unexpected layout error on finale chapter $step: $finaleErr',
      );
    });

    testWidgets(
      'WrappedBanner renders centered hero container throughout Dec 1 – Jan 7 and hides after Jan 7',
      (tester) async {
      final lib = LibraryProvider(clock: () => DateTime(2026, 12, 7));
      addTearDown(lib.dispose);
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 30));
        for (var i = 0; i < 6; i++) {
          await lib.addToHistory(_song('t$i', 'Artist $i'));
        }
        await lib.addListened(const Duration(minutes: 25), artist: 'Artist 0');
      });

      final quietResolver = WrappedArtistResolver(
        filler: ArtistDetailsFiller(
          search: (_) async => const [],
          profile: (id) async => ArtistProfile(browseId: id, name: 'x'),
        ),
      );

      // Before Dec 1 drop window, banner stays hidden on Home.
      await tester.pumpWidget(
        wrapApp(
          Scaffold(
            body: WrappedBanner(
              resolver: quietResolver,
              clock: () => DateTime(2026, 11, 20),
            ),
          ),
          library: lib,
        ),
      );
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byKey(const ValueKey('home_wrapped_banner')), findsNothing);

      // Inside Dec 1 – Jan 7 drop window, banner stays visible with hero copy & CTA.
      await tester.pumpWidget(
        wrapApp(
          Scaffold(
            body: WrappedBanner(
              resolver: quietResolver,
              clock: () => DateTime(2026, 12, 7),
            ),
          ),
          library: lib,
        ),
      );
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byKey(const ValueKey('home_wrapped_banner')), findsOneWidget);
      expect(find.byKey(const ValueKey('home_wrapped_banner_glow')), findsOneWidget);
      expect(find.text('Your 2026 Wrapped'), findsOneWidget);
      expect(find.text('Dive into your year in listening.'), findsOneWidget);
      expect(find.text("Let's go"), findsOneWidget);
      expect(find.byType(Icon), findsNothing);

      // Still visible in early January before the season ends on Jan 8.
      await tester.pumpWidget(
        wrapApp(
          Scaffold(
            body: WrappedBanner(
              resolver: quietResolver,
              clock: () => DateTime(2027, 1, 4),
            ),
          ),
          library: lib,
        ),
      );
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byKey(const ValueKey('home_wrapped_banner')), findsOneWidget);
      expect(find.byKey(const ValueKey('home_wrapped_banner_glow')), findsOneWidget);
      expect(find.text('Your 2026 Wrapped'), findsOneWidget);

      // Once Wrapped season ends (Jan 8+), the Home banner hides automatically.
      await tester.pumpWidget(
        wrapApp(
          Scaffold(
            body: WrappedBanner(
              resolver: quietResolver,
              clock: () => DateTime(2027, 1, 8),
            ),
          ),
          library: lib,
        ),
      );
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byKey(const ValueKey('home_wrapped_banner')), findsNothing);
    });

    testWidgets('tapping Let\'s go launches WrappedStoryScreen with custom route transition', (
      tester,
    ) async {
      final lib = LibraryProvider(clock: () => DateTime(2026, 12, 7));
      addTearDown(lib.dispose);
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 30));
        for (var i = 0; i < 6; i++) {
          await lib.addToHistory(_song('lg_$i', 'Hale'));
        }
      });

      final quietResolver = WrappedArtistResolver(
        filler: ArtistDetailsFiller(
          search: (_) async => const [],
          profile: (id) async => ArtistProfile(browseId: id, name: 'x'),
        ),
      );

      await tester.pumpWidget(
        wrapApp(
          Scaffold(
            body: WrappedBanner(
              resolver: quietResolver,
              clock: () => DateTime(2026, 12, 7),
              animate: false,
            ),
          ),
          library: lib,
        ),
      );
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text("Let's go"), findsOneWidget);

      await tester.tap(find.text("Let's go"));
      await tester.pump();
      // Mid-transition (~260ms of 620ms): clean card-to-canvas expansion + OverflowBox active.
      await tester.pump(const Duration(milliseconds: 260));
      expect(find.byType(WrappedStoryScreen), findsOneWidget);
      expect(find.byType(OverflowBox), findsWidgets);
      expect(find.byKey(const ValueKey('wrapped_card_expansion')), findsOneWidget);
      expect(find.byKey(const ValueKey('wrapped_dive_vortex')), findsNothing);
      // Settled past 620ms: expansion unmounts cleanly and opener teaser is crisp.
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byKey(const ValueKey('wrapped_card_expansion')), findsNothing);
      expect(find.byKey(const ValueKey('wrapped_opener_loadbar')), findsOneWidget);
      // First slide statement reveals promptly after the transition settles.
      await tester.pump(const Duration(milliseconds: 950));
      expect(find.text('Wrapped.'), findsOneWidget);
      expect(tester.takeException(), isNull);

      // Exiting smoothly folds back down into the Home banner cleanly.
      await tester.tap(find.text('EXIT'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.byType(WrappedStoryScreen), findsOneWidget);
      expect(find.byKey(const ValueKey('wrapped_card_expansion')), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 260));
      expect(find.byType(WrappedStoryScreen), findsNothing);
      expect(find.text("Let's go"), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('WrappedStoryScreen pauses soundtrack on minimize and resumes on foreground return', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final sink = _FakeAudioSink();
      final audio = WrappedSoundtrackController(
        enabled: true,
        audioSink: sink,
        streamResolver: (song) async => ['https://example.com/${song.id}.mp3'],
      );
      addTearDown(audio.dispose);

      await tester.pumpWidget(
        wrapApp(
          WrappedStoryScreen(
            summary: _sampleSummary(),
            audioController: audio,
            autoAdvance: false,
            enableAudio: true,
          ),
        ),
      );
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pump();
      expect(audio.playing.value, isTrue);

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump();
      expect(audio.playing.value, isFalse);
      expect(sink.isPlaying, isFalse);

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump();
      expect(audio.playing.value, isTrue);
      expect(sink.isPlaying, isTrue);
    });

    testWidgets('HomeScreen places WrappedBanner directly above Continue Listening banner', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(412, 1200);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final lib = LibraryProvider(clock: () => DateTime(2026, 12, 7));
      final player = PlayerProvider(
        hooks: PlayerTestHooks(loadAudio: (_, _, _) async => true),
      );
      final connectivity = ConnectivityProvider(probe: () async => true);
      final artists = ArtistsForYouProvider(
        service: ArtistDiscoveryService(priority: const []),
      );
      final community = CommunityPlaylistsProvider(
        search: (_) async => SearchResults.empty,
      );
      final accountFeed = AccountFeedProvider(loader: (_) async => const []);
      final feed = HomeFeedProvider(
        loader: () async => (
          quickPicks: const <SongModel>[],
          trending: const <SongModel>[],
          fresh: const <SongModel>[],
        ),
      );
      addTearDown(() {
        lib.dispose();
        player.dispose();
        connectivity.dispose();
        artists.dispose();
        community.dispose();
        accountFeed.dispose();
        feed.dispose();
      });

      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 40));
        for (var i = 0; i < 6; i++) {
          await lib.addToHistory(_song('h$i', 'Artist $i'));
        }
        await lib.addListened(const Duration(minutes: 25), artist: 'Artist 0');
        await feed.load();
      });

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<LibraryProvider>.value(value: lib),
            ChangeNotifierProvider<PlayerProvider>.value(value: player),
            ChangeNotifierProvider<ConnectivityProvider>.value(value: connectivity),
            ChangeNotifierProvider<ArtistsForYouProvider>.value(value: artists),
            ChangeNotifierProvider<CommunityPlaylistsProvider>.value(value: community),
            ChangeNotifierProvider<HomeFeedProvider>.value(value: feed),
            ChangeNotifierProvider<AccountFeedProvider>.value(value: accountFeed),
          ],
          child: MaterialApp(
            theme: AppTheme.darkTheme,
            home: HomeScreen(clock: () => DateTime(2026, 12, 7)),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 200));

      final bannerFinder = find.byKey(const ValueKey('home_wrapped_banner'));
      final heroFinder = find.text('CONTINUE LISTENING');
      expect(bannerFinder, findsOneWidget);
      expect(heroFinder, findsOneWidget);
      expect(
        tester.getTopLeft(bannerFinder).dy,
        lessThan(tester.getTopLeft(heroFinder).dy),
      );
    });

    test('ChorusSeekResolver detects repeating synced chorus and duration fallback accurately', () async {
      final synced = [
        LyricLine(timestamp: const Duration(seconds: 8), text: 'Quiet morning verse one'),
        LyricLine(timestamp: const Duration(seconds: 18), text: 'Walking through the empty street'),
        LyricLine(timestamp: const Duration(seconds: 44), text: 'Hold me close inside the light'),
        LyricLine(timestamp: const Duration(seconds: 50), text: 'Never let the rhythm fade'),
        LyricLine(timestamp: const Duration(seconds: 86), text: 'Second verse starts softer now'),
        LyricLine(timestamp: const Duration(seconds: 112), text: 'Hold me close inside the light'),
        LyricLine(timestamp: const Duration(seconds: 118), text: 'Never let the rhythm fade'),
      ];
      final detected = ChorusSeekResolver.detectFromSyncedLines(
        synced,
        trackDuration: const Duration(minutes: 3, seconds: 10),
      );
      expect(detected, const Duration(milliseconds: 43600));
      expect(ChorusSeekResolver.fallbackPosition(const Duration(minutes: 3, seconds: 20)), const Duration(seconds: 60));
      expect(ChorusSeekResolver.fallbackPosition(const Duration(seconds: 16)), Duration.zero);

      final sink = _FakeAudioSink();
      final audio = WrappedSoundtrackController(
        enabled: true,
        audioSink: sink,
        streamResolver: (song) async => ['https://example.com/${song.id}.mp3'],
        fadeDuration: Duration.zero,
        fadeOutDuration: Duration.zero,
      );
      addTearDown(audio.dispose);
      await audio.playTrack(_song('chorus1', 'Arthur Nery'));
      expect(sink.lastStartPosition, const Duration(seconds: 60));
    });

    test('ArtistDetailsFiller matches normalized suffix variants and summary backfills fallback cover', () async {
      final filler = ArtistDetailsFiller(
        profile: (_) async => throw StateError('offline'),
        search: (_) async => const [
          ArtistHit(name: 'Unrelated Artist', browseId: 'UC0', photoUrl: 'https://img/0.jpg'),
          ArtistHit(name: 'LONOWN - Topic', browseId: 'UC1', photoUrl: 'https://img/lonown.jpg'),
        ],
      );
      final matched = await filler.byName('LONOWN');
      expect(matched.photoUrl, 'https://img/lonown.jpg');

      const missingPhotoArtist = WrappedArtist(
        key: 'lonown',
        name: 'LONOWN',
        seconds: 600,
        plays: 12,
        topSongTitle: 'starly',
      );
      final base = YearWrappedSummary(
        year: 2026,
        topArtists: const [missingPhotoArtist],
        topSongs: [
          WrappedSong(
            song: _song('st1', 'LONOWN', thumb: 'https://img/starly.jpg'),
            plays: 12,
          ),
        ],
      );
      final enriched = base.withFallbackArtistArtwork(const []);
      expect(enriched.topArtists.first.displayImageUrl, 'https://img/starly.jpg');
      expect(enriched.topArtists.first.topSong?.id, 'st1');
    });

    testWidgets('does not auto-advance slides and emphasizes Next after 10 seconds idle', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final audio = WrappedSoundtrackController(enabled: false);
      addTearDown(audio.dispose);

      await tester.pumpWidget(
        wrapApp(
          WrappedStoryScreen(
            summary: _sampleSummary(),
            audioController: audio,
            autoAdvance: true,
            idlePromptDuration: const Duration(seconds: 10),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(seconds: 9));
      expect(find.text('Wrapped.'), findsOneWidget);
      expect(find.text('Your first song of 2026'), findsNothing);
      expect(find.byKey(const ValueKey('wrapped_next_idle')), findsOneWidget);
      expect(find.byKey(const ValueKey('wrapped_next_emphasized')), findsNothing);

      await tester.pump(const Duration(seconds: 2));
      await tester.pump();
      expect(find.text('Wrapped.'), findsOneWidget);
      expect(find.text('Your first song of 2026'), findsNothing);
      expect(find.byKey(const ValueKey('wrapped_next_emphasized')), findsOneWidget);
      expect(find.text('Swipe up for more'), findsOneWidget);
      expect(find.byKey(const ValueKey('wrapped_swipe_up_prompt')), findsOneWidget);

      await tester.tapAt(const Offset(200, 300));
      await tester.pump();
      expect(find.byKey(const ValueKey('wrapped_next_idle')), findsOneWidget);
    });

    testWidgets('shows horizontal left/right idle chevrons only for valid swipe directions on horizontal slides', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final audio = WrappedSoundtrackController(enabled: false);
      addTearDown(audio.dispose);

      await tester.pumpWidget(
        wrapApp(
          WrappedStoryScreen(
            summary: _sampleSummary(),
            audioController: audio,
            autoAdvance: true,
            idlePromptDuration: const Duration(seconds: 3),
          ),
        ),
      );
      // Advance directly to Top Songs Countdown (#03 at sub-page 0).
      while (find.byKey(const ValueKey('wrapped_song_pager')).evaluate().isEmpty) {
        await tester.tap(find.byKey(const ValueKey('wrapped_next_chapter')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
      }
      expect(find.byKey(const ValueKey('wrapped_song_pager')), findsOneWidget);

      // First countdown sub-page (#03): idle reveals only RIGHT chevron, no LEFT.
      await tester.pump(const Duration(seconds: 4));
      await tester.pump();
      expect(find.byKey(const ValueKey('wrapped_idle_chevron_left')), findsNothing);
      expect(find.byKey(const ValueKey('wrapped_idle_chevron_right')), findsOneWidget);

      // Tap right chevron -> advances horizontally to middle sub-page (#02).
      await tester.tap(find.byKey(const ValueKey('wrapped_idle_chevron_right')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump(const Duration(seconds: 4));
      await tester.pump();
      expect(find.byKey(const ValueKey('wrapped_idle_chevron_left')), findsOneWidget);
      expect(find.byKey(const ValueKey('wrapped_idle_chevron_right')), findsOneWidget);
    });

    testWidgets('Top Artists slide plays the active artist most-played song across cards', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final stats = ListeningStats();
      final habits = ListeningHabits();
      final counts = PlayCounts();
      final t1 = DateTime(2026, 4, 10, 21);
      final t2 = DateTime(2026, 5, 11, 21);

      // Viral Artist B has the single most-played track, while #1 Artist A has
      // far more listening time across two tracks (top track a1 < viral b1).
      for (var i = 0; i < 10; i++) {
        stats.recordPlay('Artist B', t1);
        habits.recordPlay(_song('viral_b', 'Artist B', album: 'Single'), t1);
        counts.record(_song('viral_b', 'Artist B', album: 'Single'), at: t1);
      }
      stats.recordListened(const Duration(minutes: 25), t1, artist: 'Artist B');

      for (var i = 0; i < 6; i++) {
        stats.recordPlay('Artist A', t2);
        habits.recordPlay(_song('top_a1', 'Artist A', album: 'LP One'), t2);
        counts.record(_song('top_a1', 'Artist A', album: 'LP One'), at: t2);
      }
      for (var i = 0; i < 4; i++) {
        stats.recordPlay('Artist A', t2);
        habits.recordPlay(_song('top_a2', 'Artist A', album: 'LP One'), t2);
        counts.record(_song('top_a2', 'Artist A', album: 'LP One'), at: t2);
      }
      stats.recordListened(const Duration(minutes: 180), t2, artist: 'Artist A');
      habits.recordListened(const Duration(minutes: 205), t2);

      final customSummary = YearWrappedBuilder.build(
        year: 2026,
        stats: stats,
        habits: habits,
        playCounts: counts,
        now: DateTime(2026, 12, 7),
      );
      expect(customSummary.topSongs.first.song.id, 'viral_b');
      expect(customSummary.topArtists.first.name, 'Artist A');
      expect(customSummary.topArtists.first.topSong?.id, 'top_a1');

      final sink = _FakeAudioSink();
      final audio = WrappedSoundtrackController(
        enabled: true,
        audioSink: sink,
        fadeDuration: Duration.zero,
        fadeOutDuration: Duration.zero,
        streamResolver: (song) async => ['https://example.com/${song.id}.mp3'],
      );
      addTearDown(audio.dispose);

      await tester.pumpWidget(
        wrapApp(
          WrappedStoryScreen(
            summary: customSummary,
            audioController: audio,
            autoAdvance: false,
            enableAudio: true,
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 120));

      while (find.byKey(const ValueKey('wrapped_top_artist_avatar')).evaluate().isEmpty) {
        await tester.tap(find.byKey(const ValueKey('wrapped_next_chapter')));
        await tester.pumpAndSettle();
      }
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pump();
      expect(audio.currentTrack.value?.id, 'top_a1');

      await tester.drag(
        find.byKey(const ValueKey('wrapped_artist_card_1')),
        const Offset(-320, 0),
      );
      await tester.pumpAndSettle();
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pump();
      expect(audio.currentTrack.value?.id, 'viral_b');
    });

    test('adaptiveHeaderInk preserves header contrast against bright thermal backdrops', () {
      const darkLowContrast = Color(0xFF282032);
      final safe = WrappedChapterPalette.adaptiveHeaderInk(
        darkLowContrast,
        backdropColors: const [
          Color(0xFF0B0A0C),
          Color(0xFF282032),
          Color(0xFF47C7A5),
          Color(0xFFE5A48E),
        ],
      );
      expect(safe.computeLuminance(), greaterThanOrEqualTo(0.42));
    });

    testWidgets('ProfileScreen gates full Wrapped story behind 5 plays with a warming-up teaser card', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(412, 2600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final lib = LibraryProvider(clock: () => DateTime(2026, 12, 7));
      final player = PlayerProvider(
        hooks: PlayerTestHooks(loadAudio: (_, _, _) async => true),
      );
      final profile = ProfileProvider(clock: () => DateTime(2026, 12, 7));
      final settings = SettingsProvider();
      final account = YtAccountProvider(cookies: FakeAccountCookies());
      final connectivity = ConnectivityProvider(probe: () async => true);
      final artists = ArtistsForYouProvider(
        service: ArtistDiscoveryService(priority: const []),
      );
      final feed = HomeFeedProvider(
        loader: () async => (
          quickPicks: const <SongModel>[],
          trending: const <SongModel>[],
          fresh: const <SongModel>[],
        ),
      );
      addTearDown(() {
        lib.dispose();
        player.dispose();
        profile.dispose();
        settings.dispose();
        account.dispose();
        connectivity.dispose();
        artists.dispose();
        feed.dispose();
      });

      Widget buildProfile() => MultiProvider(
        providers: [
          ChangeNotifierProvider<LibraryProvider>.value(value: lib),
          ChangeNotifierProvider<PlayerProvider>.value(value: player),
          ChangeNotifierProvider<ProfileProvider>.value(value: profile),
          ChangeNotifierProvider<SettingsProvider>.value(value: settings),
          ChangeNotifierProvider<YtAccountProvider>.value(value: account),
          ChangeNotifierProvider<ConnectivityProvider>.value(
            value: connectivity,
          ),
          ChangeNotifierProvider<ArtistsForYouProvider>.value(value: artists),
          ChangeNotifierProvider<CommunityPlaylistsProvider>(
            create: (_) => CommunityPlaylistsProvider(
              search: (_) async => SearchResults.empty,
            ),
          ),
          ChangeNotifierProvider<AccountFeedProvider>(
            create: (_) => AccountFeedProvider(loader: (_) async => const []),
          ),
          ChangeNotifierProvider<HomeFeedProvider>.value(value: feed),
        ],
        child: MaterialApp(
          theme: AppTheme.darkTheme,
          home: const ProfileScreen(),
        ),
      );

      // 0 plays: neither launch card nor warming-up card appears.
      await tester.pumpWidget(buildProfile());
      await tester.pump(const Duration(milliseconds: 120));
      expect(find.byKey(const ValueKey('profile_wrapped_card')), findsNothing);
      expect(find.byKey(const ValueKey('profile_wrapped_warming_up')), findsNothing);

      // 3 plays (< 5 plays and < 10 minutes): warming-up teaser shows instead of full launch.
      await tester.runAsync(() async {
        for (var i = 0; i < 3; i++) {
          await lib.addToHistory(_song('n$i', 'New Artist'));
        }
      });
      await tester.pump(const Duration(milliseconds: 120));
      expect(find.byKey(const ValueKey('profile_wrapped_warming_up')), findsOneWidget);
      expect(find.byKey(const ValueKey('profile_wrapped_card')), findsNothing);
      expect(find.text('WARMING UP'), findsOneWidget);

      // Reaching 5 plays unlocks full Wrapped card.
      await tester.runAsync(() async {
        for (var i = 3; i < 5; i++) {
          await lib.addToHistory(_song('n$i', 'New Artist'));
        }
      });
      await tester.pump(const Duration(milliseconds: 120));
      expect(find.byKey(const ValueKey('profile_wrapped_card')), findsOneWidget);
      expect(find.byKey(const ValueKey('profile_wrapped_warming_up')), findsNothing);
    });

    testWidgets('WrappedPhasesChapter contrasts Sprint vs Anchor and previews each tapped track', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final sink = _FakeAudioSink();
      final audio = WrappedSoundtrackController(
        enabled: true,
        audioSink: sink,
        fadeDuration: Duration.zero,
        fadeOutDuration: Duration.zero,
        streamResolver: (song) async => ['https://example.com/${song.id}.mp3'],
      );
      addTearDown(audio.dispose);

      await tester.pumpWidget(
        wrapApp(
          WrappedStoryScreen(
            summary: _sampleSummary(),
            audioController: audio,
            autoAdvance: false,
            enableAudio: true,
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 120));

      while (find.byKey(const ValueKey('wrapped_phases_chapter')).evaluate().isEmpty) {
        await tester.tap(find.byKey(const ValueKey('wrapped_next_chapter')));
        await tester.pumpAndSettle();
      }
      expect(find.text('How your year moved'), findsOneWidget);
      expect(audio.currentTrack.value?.id, 's2');

      await tester.tap(find.byKey(const ValueKey('wrapped_phase_anchor')));
      await tester.pumpAndSettle();
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pump();
      expect(audio.currentTrack.value?.id, 's1');
      expect(find.byType(Icon), findsNothing);
    });

    testWidgets('WrappedTopSongsChapter opens directly into countdown without Blind Sleeve Pull', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final sink = _FakeAudioSink();
      final audio = WrappedSoundtrackController(
        enabled: true,
        audioSink: sink,
        fadeDuration: Duration.zero,
        fadeOutDuration: Duration.zero,
        streamResolver: (song) async => ['https://example.com/${song.id}.mp3'],
      );
      addTearDown(audio.dispose);

      await tester.pumpWidget(
        wrapApp(
          WrappedStoryScreen(
            summary: _sampleSummary(),
            audioController: audio,
            autoAdvance: true,
            enableAudio: true,
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 120));

      while (find.byKey(const ValueKey('wrapped_song_pager')).evaluate().isEmpty) {
        await tester.tap(find.byKey(const ValueKey('wrapped_next_chapter')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));
      }
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 40)));
      await tester.pump();

      expect(find.byKey(const ValueKey('wrapped_blind_sleeve_pull')), findsNothing);
      expect(find.textContaining('One of these ran'), findsNothing);
      expect(find.byKey(const ValueKey('wrapped_song_pager')), findsOneWidget);
      expect(audio.currentTrack.value?.id, 's3');
      expect(audio.playing.value, isTrue);
      expect(find.byKey(const ValueKey('wrapped_hud_share')), findsOneWidget);
      expect(find.byType(Icon), findsNothing);
    });

    test('WrappedPeakMonth separates songMinutes from month total minutes and scopes hourly data per year', () {
      final stats = ListeningStats();
      final habits = ListeningHabits();
      final counts = PlayCounts();

      // Year 2025: 9 AM peak hour
      stats.recordPlay('Old Artist', DateTime(2025, 10, 5, 9));
      stats.recordListened(const Duration(minutes: 40), DateTime(2025, 10, 5, 9), artist: 'Old Artist');
      habits.recordListened(const Duration(minutes: 40), DateTime(2025, 10, 5, 9));

      // Year 2026: Oksihina played 15 times (~50 min) in November alongside 2,628 min total in Nov.
      final oksihina = SongModel(
        id: 'ok1',
        title: 'Oksihina',
        artist: 'Dionela',
        thumbnailUrl: 'https://img/ok.jpg',
        duration: const Duration(minutes: 3, seconds: 20),
      );
      final novDay = DateTime(2026, 11, 14, 21);
      for (var i = 0; i < 15; i++) {
        stats.recordPlay('Dionela', novDay);
        habits.recordPlay(oksihina, novDay);
        counts.record(oksihina, at: novDay);
      }
      stats.recordListened(const Duration(minutes: 2628), novDay, artist: 'Dionela');
      habits.recordListened(const Duration(minutes: 120), novDay);

      final s2026 = YearWrappedBuilder.build(
        year: 2026,
        stats: stats,
        habits: habits,
        playCounts: counts,
        now: DateTime(2026, 12, 8),
      );
      final s2025 = YearWrappedBuilder.build(
        year: 2025,
        stats: stats,
        habits: habits,
        playCounts: counts,
        now: DateTime(2026, 12, 8),
      );

      expect(s2026.peakMonths.first.plays, 15);
      expect(s2026.peakMonths.first.minutes, 2628);
      expect(s2026.peakMonths.first.songMinutes, 50);
      expect(s2026.busiestHour, 21);
      expect(s2025.busiestHour, 9);
    });

    testWidgets('PlayerProvider increments play count on each RepeatMode.one completion loop and flushes tail seconds on stop', (
      tester,
    ) async {
      final played = <SongModel>[];
      final listened = <Duration>[];
      final player = PlayerProvider(
        hooks: PlayerTestHooks(
          loadAudio: (_, _, _) async => true,
          loadStallTimeout: const Duration(hours: 1),
        ),
      )
        ..onSongPlayed = played.add
        ..onListened = listened.add;
      addTearDown(player.dispose);

      final song = SongModel(
        id: 'rep1',
        title: 'Repeat Song',
        artist: 'Artist',
        thumbnailUrl: '',
        duration: const Duration(minutes: 3),
      );
      await tester.runAsync(() async {
        await player.playSong(song, newQueue: [song], label: 'x');
        await pumpEventQueue(times: 40);
      });
      await tester.pump(const Duration(milliseconds: 800));
      expect(player.isPlaying, isTrue);

      player.toggleRepeat(); // -> RepeatMode.all
      player.toggleRepeat(); // -> RepeatMode.one
      expect(player.repeatMode, RepeatMode.one);

      player.positionChangedForTesting(const Duration(seconds: 31));
      expect(played.length, 1);

      player.completeTrackForTesting();
      player.positionChangedForTesting(const Duration(seconds: 31));
      expect(played.length, 2);

      // Accumulate 5s (< 20s listen flush threshold) and verify stop flushes it cleanly.
      for (var s = 32; s <= 37; s++) {
        player.positionChangedForTesting(Duration(seconds: s));
      }
      await player.stop();
      final totalFlushedSeconds = listened.fold<int>(0, (sum, d) => sum + d.inSeconds);
      expect(totalFlushedSeconds, greaterThanOrEqualTo(5));
    });
  });

  group('Album Extraction, Genres, Favorite Playlists & Editorial Interactive Chapters', () {
    test('extracts real albums from Home, Up Next, and Playlist parsers while filtering views & Singles', () {
      final homeSongs = YtMusicHomeParser.songs({
        'contents': [
          {
            'musicResponsiveListItemRenderer': {
              'playlistItemData': {'videoId': 'hm1'},
              'flexColumns': [
                {
                  'musicResponsiveListItemFlexColumnRenderer': {
                    'text': {
                      'runs': [
                        {'text': 'Pagsamo'},
                      ],
                    },
                  },
                },
                {
                  'musicResponsiveListItemFlexColumnRenderer': {
                    'text': {
                      'runs': [
                        {'text': 'Song'},
                        {'text': '•'},
                        {'text': 'Arthur Nery'},
                        {'text': '•'},
                        {
                          'text': 'Letters Never Sent',
                          'navigationEndpoint': {
                            'browseEndpoint': {
                              'browseId': 'MPREb_1234',
                              'browseEndpointContextSupportedConfigs': {
                                'browseEndpointContextMusicConfig': {
                                  'pageType': 'MUSIC_PAGE_TYPE_ALBUM',
                                },
                              },
                            },
                          },
                        },
                      ],
                    },
                  },
                },
              ],
            },
          },
          {
            'musicTwoRowItemRenderer': {
              'navigationEndpoint': {
                'watchEndpoint': {'videoId': 'hm2'},
              },
              'title': {
                'runs': [
                  {'text': 'Marilag'},
                ],
              },
              'subtitle': {
                'runs': [
                  {'text': 'Dionela'},
                  {'text': '•'},
                  {'text': '1.2M views'},
                ],
              },
            },
          },
        ],
      });
      expect(homeSongs, hasLength(2));
      expect(homeSongs[0].album, 'Letters Never Sent');
      expect(homeSongs[1].album, 'Single');

      final nextPanel = YtMusicNextParser.parse({
        'contents': {
          'singleColumnMusicWatchNextResultsRenderer': {
            'tabbedRenderer': {
              'watchNextTabbedResultsRenderer': {
                'tabs': [
                  {
                    'tabRenderer': {
                      'content': {
                        'musicQueueRenderer': {
                          'content': {
                            'playlistPanelRenderer': {
                              'contents': [
                                {
                                  'playlistPanelVideoRenderer': {
                                    'videoId': 'nx1',
                                    'title': {
                                      'runs': [
                                        {'text': 'Sining'},
                                      ],
                                    },
                                    'lengthText': {
                                      'runs': [
                                        {'text': '3:28'},
                                      ],
                                    },
                                    'longBylineText': {
                                      'runs': [
                                        {'text': 'Dionela'},
                                        {'text': ' • '},
                                        {
                                          'text': '1989',
                                          'navigationEndpoint': {
                                            'browseEndpoint': {
                                              'browseId': 'MPREb_1989',
                                              'browseEndpointContextSupportedConfigs': {
                                                'browseEndpointContextMusicConfig': {
                                                  'pageType': 'MUSIC_PAGE_TYPE_ALBUM',
                                                },
                                              },
                                            },
                                          },
                                        },
                                        {'text': ' • '},
                                        {'text': '2024'},
                                      ],
                                    },
                                  },
                                },
                              ],
                            },
                          },
                        },
                      },
                    },
                  },
                ],
              },
            },
          },
        },
      });
      expect(nextPanel.songs.first.album, '1989');

      final playlistTracks = YtMusicPlaylistParser.tracksOf([
        {
          'musicResponsiveListItemRenderer': {
            'playlistItemData': {'videoId': 'pl1'},
            'flexColumns': [
              {
                'musicResponsiveListItemFlexColumnRenderer': {
                  'text': {
                    'runs': [
                      {'text': 'Track One'},
                    ],
                  },
                },
              },
              {
                'musicResponsiveListItemFlexColumnRenderer': {
                  'text': {
                    'runs': [
                      {'text': 'Some Artist'},
                    ],
                  },
                },
              },
              {
                'musicResponsiveListItemFlexColumnRenderer': {
                  'text': {
                    'runs': [
                      {'text': '4.8M views'},
                    ],
                  },
                },
              },
            ],
          },
        },
      ]);
      expect(playlistTracks.first.album, isEmpty);
    });

    test('PlayCounts & ListeningHabits preserve richer albums and repairSongAlbums backfills Singles', () async {
      final lib = LibraryProvider(clock: () => DateTime(2026, 6, 15, 22));
      addTearDown(lib.dispose);
      await Future<void>.delayed(const Duration(milliseconds: 25));

      final withAlbum = _song('alb1', 'Arthur Nery', album: 'Letters Never Sent');
      final fromHome = _song('alb1', 'Arthur Nery', album: 'Single');
      await lib.addToHistory(withAlbum);
      await lib.addToHistory(fromHome);
      await lib.addToHistory(_song('alb2', 'Ben&Ben', album: 'Single'));

      // Replay from Home must not downgrade an already known album.
      expect(lib.playTallyOf('alb1')?.song.album, 'Letters Never Sent');
      // Repair fills previously missing Single albums.
      final changed = await lib.repairSongAlbums({'alb2': 'Pebble House'});
      expect(changed, isTrue);
      final wrapped = lib.wrappedForYear(2026);
      expect(wrapped.topAlbums.map((a) => a.title), containsAll(['Letters Never Sent', 'Pebble House']));
    });

    test('ListeningStats & YearWrappedBuilder compute topGenres and favorite playlists accurately', () {
      final stats = ListeningStats();
      final habits = ListeningHabits();
      final counts = PlayCounts();
      final day = DateTime(2026, 11, 10, 23);

      // Ignore generic shelves, count actual playlist labels.
      expect(ListeningStats.isTrackablePlaylistLabel('Quick picks', songArtist: 'Arthur Nery'), isFalse);
      expect(ListeningStats.isTrackablePlaylistLabel('Arthur Nery', songArtist: 'Arthur Nery'), isFalse);
      expect(ListeningStats.isTrackablePlaylistLabel('Late Night Mix', songArtist: 'Arthur Nery'), isTrue);

      for (var i = 0; i < 4; i++) {
        final s = _song('g1', 'Arthur Nery', album: 'Letters Never Sent');
        stats.recordPlay(s.artist, day, playlistTitle: 'Late Night Mix');
        habits.recordPlay(s, day);
        counts.record(s, at: day);
      }
      stats.recordListened(
        const Duration(minutes: 40),
        day,
        artist: 'Arthur Nery',
        playlistTitle: 'Late Night Mix',
      );
      for (var i = 0; i < 2; i++) {
        final s = _song('g2', 'Kordhell', album: 'Phonk Tape');
        stats.recordPlay(s.artist, day, playlistTitle: 'Quick picks');
        habits.recordPlay(s, day);
        counts.record(s, at: day);
      }
      stats.recordListened(
        const Duration(minutes: 15),
        day,
        artist: 'Kordhell',
        playlistTitle: 'Quick picks',
      );

      final summary = YearWrappedBuilder.build(
        year: 2026,
        stats: stats,
        habits: habits,
        playCounts: counts,
        now: DateTime(2026, 12, 8),
      );
      expect(summary.topGenres.map((g) => g.name), containsAllInOrder(['Pinoy R&B', 'Phonk']));
      expect(summary.topPlaylists, hasLength(1));
      expect(summary.topPlaylists.first.title, 'Late Night Mix');
      expect(summary.topPlaylists.first.estimatedMinutes, 40);
    });

    testWidgets('omits Albums slide instead of showing peak months when topAlbums is empty and switches tracks in Top Genres', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final stats = ListeningStats();
      final habits = ListeningHabits();
      final counts = PlayCounts();
      final d = DateTime(2026, 11, 14, 21);
      for (var i = 0; i < 3; i++) {
        final s = _song('ns1', 'Arthur Nery', album: 'Single');
        stats.recordPlay(s.artist, d);
        habits.recordPlay(s, d);
        counts.record(s, at: d);
      }
      for (var i = 0; i < 2; i++) {
        final s = _song('ns2', 'Kordhell', album: 'Single');
        stats.recordPlay(s.artist, d);
        habits.recordPlay(s, d);
        counts.record(s, at: d);
      }
      stats.recordListened(const Duration(minutes: 30), d, artist: 'Arthur Nery');

      final noAlbumSummary = YearWrappedBuilder.build(
        year: 2026,
        stats: stats,
        habits: habits,
        playCounts: counts,
        now: DateTime(2026, 12, 8),
      );
      expect(noAlbumSummary.topAlbums, isEmpty);

      final sink = _FakeAudioSink();
      final audio = WrappedSoundtrackController(
        enabled: true,
        audioSink: sink,
        fadeDuration: Duration.zero,
        fadeOutDuration: Duration.zero,
        streamResolver: (song) async => ['https://example.com/${song.id}.mp3'],
      );
      addTearDown(audio.dispose);

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.darkTheme,
          home: WrappedStoryScreen(
            summary: noAlbumSummary,
            audioController: audio,
            autoAdvance: false,
            enableAudio: true,
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 200));

      while (find.byKey(const ValueKey('wrapped_top_genres')).evaluate().isEmpty) {
        expect(find.text('Albums you lived in'), findsNothing);
        expect(find.text('Peak months'), findsNothing);
        await tester.tap(find.byKey(const ValueKey('wrapped_next_chapter')));
        await tester.pumpAndSettle();
      }
      expect(find.text('Your top genres'), findsOneWidget);
      expect(find.text('Tap to change tracks'), findsOneWidget);
      await tester.tap(find.text('Phonk'));
      await tester.pumpAndSettle();
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 40)));
      await tester.pump();
      expect(audio.currentTrack.value?.id, 'ns2');
      expect(find.byType(Icon), findsNothing);
    });

    test('filters 1-track band/title artifacts from topAlbums and stores topSong on WrappedAlbum', () {
      final stats = ListeningStats();
      final habits = ListeningHabits();
      final counts = PlayCounts();
      final day = DateTime(2026, 10, 5, 20);

      // 1-track self-titled artist artifact (e.g. album == artist) should be excluded.
      final bandArtifact = SongModel(
        id: 'hale_1',
        title: 'The Day You Said Goodnight',
        artist: 'Hale',
        album: 'Hale',
        thumbnailUrl: '',
        duration: const Duration(minutes: 4, seconds: 50),
      );
      for (var i = 0; i < 12; i++) {
        stats.recordPlay(bandArtifact.artist, day);
        habits.recordPlay(bandArtifact, day);
        counts.record(bandArtifact, at: day);
      }

      // 1-track single artifact (album == title) should also be excluded.
      final singleArtifact = SongModel(
        id: 'sin_1',
        title: 'TAKE ALL THE LOVE',
        artist: 'Arthur Nery',
        album: 'TAKE ALL THE LOVE',
        thumbnailUrl: '',
        duration: const Duration(minutes: 3, seconds: 27),
      );
      for (var i = 0; i < 11; i++) {
        stats.recordPlay(singleArtifact.artist, day);
        habits.recordPlay(singleArtifact, day);
        counts.record(singleArtifact, at: day);
      }

      // Genuine album whose tracks sit outside topSongs (top 20) must still keep topSong.
      for (var i = 0; i < 20; i++) {
        final filler = _song('top_$i', 'Artist $i', album: 'Single');
        for (var p = 0; p < 5; p++) {
          stats.recordPlay(filler.artist, day);
          habits.recordPlay(filler, day);
          counts.record(filler, at: day);
        }
      }
      final deepAlbumTrack1 = _song('deep_a1', 'Cup of Joe', album: 'Silakbo');
      final deepAlbumTrack2 = _song('deep_a2', 'Cup of Joe', album: 'Silakbo');
      for (var i = 0; i < 3; i++) {
        stats.recordPlay(deepAlbumTrack1.artist, day);
        habits.recordPlay(deepAlbumTrack1, day);
        counts.record(deepAlbumTrack1, at: day);
      }
      stats.recordPlay(deepAlbumTrack2.artist, day);
      habits.recordPlay(deepAlbumTrack2, day);
      counts.record(deepAlbumTrack2, at: day);

      final summary = YearWrappedBuilder.build(
        year: 2026,
        stats: stats,
        habits: habits,
        playCounts: counts,
        now: DateTime(2026, 12, 8),
      );

      expect(summary.topAlbums.map((a) => a.title), ['Silakbo']);
      expect(summary.topAlbums.first.topSong?.id, 'deep_a1');
      expect(summary.topSongs.any((s) => s.song.id == 'deep_a1'), isFalse);

      // Serialization round-trip preserves WrappedAlbum.topSong.
      final restored = YearWrappedSummary.fromMap(summary.toMap())!;
      expect(restored.topAlbums.first.topSong?.id, 'deep_a1');
    });

    testWidgets('WrappedPosterCard shows computed Top Genre instead of onboarding Lo-Fi & Chill', (
      tester,
    ) async {
      final stats = ListeningStats();
      final habits = ListeningHabits();
      final counts = PlayCounts();
      final day = DateTime(2026, 11, 20, 21);

      final song = SongModel(
        id: 'opm_1',
        title: 'The Day You Said Goodnight',
        artist: 'Hale',
        album: 'Twilight',
        thumbnailUrl: '',
        duration: const Duration(minutes: 4, seconds: 50),
      );
      for (var i = 0; i < 6; i++) {
        stats.recordPlay(song.artist, day);
        habits.recordPlay(song, day);
        counts.record(song, at: day);
      }
      stats.recordListened(const Duration(minutes: 30), day, artist: 'Hale');

      final summary = YearWrappedBuilder.build(
        year: 2026,
        stats: stats,
        habits: habits,
        playCounts: counts,
        preferredVibes: const ['Lo-Fi & Chill', 'Late Night Drive'],
        now: DateTime(2026, 12, 8),
      );

      expect(summary.topGenres.first.name, 'OPM');
      expect(summary.topSoundLabel, 'OPM');

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.darkTheme,
          home: Scaffold(
            body: Center(child: WrappedPosterCard(summary: summary)),
          ),
        ),
      );
      expect(find.text('Top Genre'), findsOneWidget);
      expect(find.text('OPM'), findsOneWidget);
      expect(find.text('Lo-Fi & Chill'), findsNothing);
    });

    testWidgets(
      'opener plays deep cut, finale plays #1 artist, and chapters keep distinct soundtracks',
      (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final stats = ListeningStats();
      final habits = ListeningHabits();
      final counts = PlayCounts();
      final d1 = DateTime(2026, 1, 10, 10);
      final d2 = DateTime(2026, 5, 12, 20);
      final d3 = DateTime(2026, 8, 15, 22);

      // First song (played earliest, low total plays).
      final first = _song('first_1', 'Intro Artist', album: 'Dawn LP');
      stats.recordPlay(first.artist, d1);
      habits.recordPlay(first, d1);
      counts.record(first, at: d1);

      // Viral #1 song by Artist B (12 plays, short listening minutes).
      final viralOne = _song('viral_1', 'Viral Artist', album: 'Viral LP');
      for (var i = 0; i < 12; i++) {
        stats.recordPlay(viralOne.artist, d2);
        habits.recordPlay(viralOne, d2);
        counts.record(viralOne, at: d2);
      }
      stats.recordListened(const Duration(minutes: 20), d2, artist: viralOne.artist);

      // #1 Artist overall (highest listening minutes across multiple tracks,
      // concentrated in May so May is peakMonths[0] and August is peakMonths[1]).
      final topArtist1 = _song('a1_top', 'Hale', album: 'Twilight');
      final topArtist2 = _song('a1_sec', 'Hale', album: 'Twilight');
      for (var i = 0; i < 9; i++) {
        stats.recordPlay(topArtist1.artist, d2);
        habits.recordPlay(topArtist1, d2);
        counts.record(topArtist1, at: d2);
      }
      for (var i = 0; i < 6; i++) {
        stats.recordPlay(topArtist2.artist, d3);
        habits.recordPlay(topArtist2, d3);
        counts.record(topArtist2, at: d3);
      }
      stats.recordListened(const Duration(minutes: 180), d2, artist: 'Hale');
      stats.recordListened(const Duration(minutes: 60), d3, artist: 'Hale');

      // Rank #3, #4, #5 songs + deeper cuts #6..#12.
      for (var i = 3; i <= 12; i++) {
        final s = _song(
          'deep_$i',
          i == 5 ? 'Ben&Ben' : 'Artist $i',
          album: i <= 5 ? 'Second Album' : 'Third Album',
        );
        final plays = 14 - i; // 11 down to 2, capped at 8 so order stays strict.
        final capped = plays > 8 ? 8 : plays;
        for (var p = 0; p < capped; p++) {
          stats.recordPlay(s.artist, d2);
          habits.recordPlay(s, d2);
          counts.record(s, at: d2);
        }
      }

      final summary = YearWrappedBuilder.build(
        year: 2026,
        stats: stats,
        habits: habits,
        playCounts: counts,
        now: DateTime(2026, 12, 8),
      );
      expect(summary.firstSong?.song.id, 'first_1');
      expect(summary.topSongs.first.song.id, 'viral_1');
      expect(summary.topArtists.first.name, 'Hale');
      expect(summary.topAlbums.length, greaterThanOrEqualTo(2));
      expect(summary.peakMonths.length, greaterThanOrEqualTo(2));
      final loudestMonthSongId = summary.peakMonths.first.topSong.id;

      final sink = _FakeAudioSink();
      final audio = WrappedSoundtrackController(
        enabled: true,
        audioSink: sink,
        fadeDuration: Duration.zero,
        fadeOutDuration: Duration.zero,
        streamResolver: (song) async => ['https://example.com/${song.id}.mp3'],
      );
      addTearDown(audio.dispose);

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.darkTheme,
          home: WrappedStoryScreen(
            summary: summary,
            audioController: audio,
            autoAdvance: false,
            enableAudio: true,
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 120));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
      await tester.pump();

      // Slide 1 (opener): must play an unused deep cut (not #1 'viral_1', not 'first_1').
      final openerSongId = audio.currentTrack.value?.id;
      expect(openerSongId, isNotNull);
      expect(openerSongId, isNot('viral_1'));
      expect(openerSongId, isNot('first_1'));
      expect(find.byKey(const ValueKey('wrapped_hud_share')), findsNothing);

      String? minutesTrack;
      String? peakTimelineTrack;
      String? dnaTrack;

      var sawFirstSong = false;
      var sawTopSongs = false;
      var sawTradingCards = false;
      while (find.byKey(const ValueKey('wrapped_next_chapter')).evaluate().isNotEmpty) {
        await tester.tap(find.byKey(const ValueKey('wrapped_next_chapter')));
        await tester.pumpAndSettle();
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
        await tester.pump();

        if (find.byType(WrappedFirstSongChapter).evaluate().isNotEmpty) {
          sawFirstSong = true;
          expect(find.byKey(const ValueKey('wrapped_hud_share')), findsOneWidget);
        } else if (find.byKey(const ValueKey('wrapped_total_minutes')).evaluate().isNotEmpty) {
          minutesTrack = audio.currentTrack.value?.id;
          expect(find.byKey(const ValueKey('wrapped_hud_share')), findsOneWidget);
        } else if (find.byKey(const ValueKey('wrapped_rhythm_chapter')).evaluate().isNotEmpty) {
          expect(find.byKey(const ValueKey('wrapped_hud_share')), findsOneWidget);
        } else if (find.byKey(const ValueKey('wrapped_peak_timeline')).evaluate().isNotEmpty) {
          peakTimelineTrack = audio.currentTrack.value?.id;
          expect(find.byKey(const ValueKey('wrapped_hud_share')), findsNothing);
        } else if (find.byKey(const ValueKey('wrapped_phases_chapter')).evaluate().isNotEmpty) {
          expect(find.byKey(const ValueKey('wrapped_hud_share')), findsOneWidget);
        } else if (find.byKey(const ValueKey('wrapped_song_pager')).evaluate().isNotEmpty) {
          sawTopSongs = true;
          expect(find.byKey(const ValueKey('wrapped_hud_share')), findsOneWidget);
        } else if (find.byKey(const ValueKey('wrapped_crate_stack')).evaluate().isNotEmpty) {
          expect(find.byKey(const ValueKey('wrapped_hud_share')), findsNothing);
          final firstAlbumSong = audio.currentTrack.value?.id;
          await tester.drag(
            find.byKey(const ValueKey('wrapped_crate_stack')),
            const Offset(-220, 0),
          );
          await tester.pumpAndSettle();
          await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
          await tester.pump();
          final secondAlbumSong = audio.currentTrack.value?.id;
          expect(secondAlbumSong, isNotNull);
          expect(secondAlbumSong, isNot(firstAlbumSong));
        } else if (find.byKey(const ValueKey('wrapped_top_genres')).evaluate().isNotEmpty) {
          expect(find.byKey(const ValueKey('wrapped_hud_share')), findsNothing);
        } else if (find.byKey(const ValueKey('wrapped_sound_dna')).evaluate().isNotEmpty) {
          dnaTrack = audio.currentTrack.value?.id;
          expect(find.byKey(const ValueKey('wrapped_hud_share')), findsOneWidget);
        } else if (find.byType(WrappedTradingCardsChapter).evaluate().isNotEmpty) {
          sawTradingCards = true;
          expect(find.byKey(const ValueKey('wrapped_hud_share')), findsOneWidget);
        }
      }
      expect(sawFirstSong, isTrue);
      expect(sawTopSongs, isTrue);
      expect(sawTradingCards, isTrue);

      // Opener, minutes, and soundDna each get distinct deep cuts.
      expect({openerSongId, minutesTrack, dnaTrack}.length, 3);
      expect(peakTimelineTrack, loudestMonthSongId);

      // Finale keeps its bottom 'Share Card' CTA (no redundant HUD 'SHARE') and
      // plays the #1 artist's ('Hale') top song ('a1_top'), not 'viral_1'.
      expect(find.text('Revisit your Wrapped'), findsOneWidget);
      expect(find.byKey(const ValueKey('wrapped_hud_share')), findsNothing);
      expect(audio.currentTrack.value?.id, 'a1_top');
    });

    testWidgets(
      'selecting another month on loudest months updates spotlight track and HUD SHARE handles tap cleanly',
      (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final stats = ListeningStats();
      final habits = ListeningHabits();
      final counts = PlayCounts();
      final may = DateTime(2026, 5, 12, 20);
      final aug = DateTime(2026, 8, 15, 22);

      final maySong = _song('may_1', 'Hale', album: 'Twilight');
      for (var i = 0; i < 8; i++) {
        stats.recordPlay(maySong.artist, may);
        habits.recordPlay(maySong, may);
        counts.record(maySong, at: may);
      }
      stats.recordListened(const Duration(minutes: 120), may, artist: maySong.artist);

      final augSong = _song('aug_1', 'Ben&Ben', album: 'Limasawa');
      for (var i = 0; i < 5; i++) {
        stats.recordPlay(augSong.artist, aug);
        habits.recordPlay(augSong, aug);
        counts.record(augSong, at: aug);
      }
      stats.recordListened(const Duration(minutes: 50), aug, artist: augSong.artist);

      final summary = YearWrappedBuilder.build(
        year: 2026,
        stats: stats,
        habits: habits,
        playCounts: counts,
        now: DateTime(2026, 12, 8),
      );
      expect(summary.peakMonths.length, 2);

      final sink = _FakeAudioSink();
      final audio = WrappedSoundtrackController(
        enabled: true,
        audioSink: sink,
        fadeDuration: Duration.zero,
        fadeOutDuration: Duration.zero,
        streamResolver: (song) async => ['https://example.com/${song.id}.mp3'],
      );
      addTearDown(audio.dispose);

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.darkTheme,
          home: WrappedStoryScreen(
            summary: summary,
            audioController: audio,
            autoAdvance: false,
            enableAudio: true,
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 120));

      // Step to firstSong and tap contextual HUD SHARE button.
      await tester.tap(find.byKey(const ValueKey('wrapped_next_chapter')));
      await tester.pumpAndSettle();
      expect(find.byType(WrappedFirstSongChapter), findsOneWidget);
      expect(find.text('SHARE'), findsOneWidget);
      await tester.tap(find.text('SHARE'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      // Step until peakTimeline ("Your loudest months").
      while (find.byKey(const ValueKey('wrapped_peak_timeline')).evaluate().isEmpty) {
        await tester.tap(find.byKey(const ValueKey('wrapped_next_chapter')));
        await tester.pumpAndSettle();
      }
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
      await tester.pump();
      expect(audio.currentTrack.value?.id, 'may_1');

      // Tap August bar: audio switches to August's top song and updates spotlight.
      await tester.tap(find.byKey(const ValueKey('wrapped_month_bar_8')));
      await tester.pumpAndSettle();
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
      await tester.pump();
      expect(audio.currentTrack.value?.id, 'aug_1');
      expect(find.text('August #1'), findsOneWidget);
      expect(find.text('Track aug_1'), findsAtLeastNWidgets(1));
    });

    test('computes weekday rhythm ratios and omits phases when only one month is recorded', () {
      final stats = ListeningStats();
      final habits = ListeningHabits();
      final counts = PlayCounts();

      // Single month (Saturday + Monday) -> no multi-month phases yet, but weekday ratio works.
      final mon = DateTime(2026, 6, 1, 9); // Monday
      final sat = DateTime(2026, 6, 6, 22); // Saturday
      for (var i = 0; i < 4; i++) {
        stats.recordPlay('Hale', mon);
        habits.recordPlay(_song('m1', 'Hale', album: 'Dawn'), mon);
        counts.record(_song('m1', 'Hale', album: 'Dawn'), at: mon);
      }
      stats.recordListened(const Duration(minutes: 50), mon, artist: 'Hale');
      habits.recordListened(const Duration(minutes: 50), mon);

      for (var i = 0; i < 5; i++) {
        stats.recordPlay('Ben&Ben', sat);
        habits.recordPlay(_song('s1', 'Ben&Ben', album: 'Pebble'), sat);
        counts.record(_song('s1', 'Ben&Ben', album: 'Pebble'), at: sat);
      }
      stats.recordListened(const Duration(minutes: 100), sat, artist: 'Ben&Ben');
      habits.recordListened(const Duration(minutes: 100), sat);

      final singleMonth = YearWrappedBuilder.build(
        year: 2026,
        stats: stats,
        habits: habits,
        playCounts: counts,
        now: DateTime(2026, 12, 10),
      );
      expect(singleMonth.hasRhythmData, isTrue);
      expect(singleMonth.hourMinutes[9], 50);
      expect(singleMonth.hourMinutes[22], 100);
      expect(singleMonth.busiestWeekday, 5); // Saturday
      expect(singleMonth.weekendBoostRatio, closeTo(5.0, 0.01));
      expect(singleMonth.hasPhases, isFalse);

      // Add a second active month for 'm1' so 'm1' becomes Anchor and 's1' is Sprint.
      final aug = DateTime(2026, 8, 12, 20);
      for (var i = 0; i < 3; i++) {
        stats.recordPlay('Hale', aug);
        habits.recordPlay(_song('m1', 'Hale', album: 'Dawn'), aug);
        counts.record(_song('m1', 'Hale', album: 'Dawn'), at: aug);
      }
      final multiMonth = YearWrappedBuilder.build(
        year: 2026,
        stats: stats,
        habits: habits,
        playCounts: counts,
        now: DateTime(2026, 12, 10),
      );
      expect(multiMonth.hasPhases, isTrue);
      expect(multiMonth.anchorSong?.song.id, 'm1');
      expect(multiMonth.anchorSong?.monthsActive, 2);
      expect(multiMonth.sprintSong?.song.id, 's1');
      expect(multiMonth.sprintSong?.monthsActive, 1);
    });

    test('LibraryProvider.wrappedForYear caches summaries and invalidates on updates', () async {
      var now = DateTime(2026, 12, 10, 12);
      final lib = LibraryProvider(clock: () => now);
      addTearDown(lib.dispose);
      await Future<void>.delayed(const Duration(milliseconds: 30));

      await lib.addToHistory(_song('c1', 'Arthur Nery'));
      final first = lib.wrappedForYear(2026);
      final second = lib.wrappedForYear(2026);
      expect(identical(first, second), isTrue);

      // Mutating listening minutes invalidates cached summary immediately.
      await lib.addListened(const Duration(minutes: 15), artist: 'Arthur Nery');
      final afterListened = lib.wrappedForYear(2026);
      expect(identical(first, afterListened), isFalse);
      expect(afterListened.minutes, greaterThan(first.minutes));

      // Changing profile name invalidates cached summary immediately.
      lib.syncProfileName('Raven');
      final afterName = lib.wrappedForYear(2026);
      expect(identical(afterListened, afterName), isFalse);
      expect(afterName.listenerName, 'Raven');

      // Advancing calendar day updates rolling/date-keyed cache entry safely.
      now = DateTime(2026, 12, 11, 12);
      final nextDay = lib.wrappedForYear(2026);
      expect(identical(afterName, nextDay), isFalse);
    });

    testWidgets('WrappedStoryScreen.route starts Slide 1 soundtrack immediately during opening expansion', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      var resolveCalls = 0;
      final sink = _FakeAudioSink();
      final audio = WrappedSoundtrackController(
        enabled: true,
        audioSink: sink,
        fadeDuration: Duration.zero,
        fadeOutDuration: Duration.zero,
        streamResolver: (song) async {
          resolveCalls++;
          return ['https://example.com/${song.id}.mp3'];
        },
      );
      addTearDown(audio.dispose);

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.darkTheme,
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: ElevatedButton(
                  onPressed: () => Navigator.of(context).push(
                    WrappedStoryScreen.route(
                      summary: _sampleSummary(),
                      audioController: audio,
                      enableAudio: true,
                    ),
                  ),
                  child: const Text('Open Wrapped'),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open Wrapped'));
      await tester.pump();
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
      await tester.pump(const Duration(milliseconds: 120));
      expect(resolveCalls, 1);
      expect(sink.playedUris, hasLength(1));

      // Completing the 620ms card-to-canvas expansion must not re-resolve audio.
      await tester.pump(const Duration(milliseconds: 560));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
      await tester.pump();
      expect(resolveCalls, 1);
      expect(sink.playedUris, hasLength(1));
    });

    test('WrappedSoundtrackController.prepareTrack deduplicates stream lookup and playTrack never stalls on slow chorus', () async {
      var resolveCalls = 0;
      final gate = Completer<List<String>>();
      final slowChorus = Completer<Duration>();
      final sink = _FakeAudioSink();
      final audio = WrappedSoundtrackController(
        enabled: true,
        audioSink: sink,
        fadeDuration: Duration.zero,
        fadeOutDuration: Duration.zero,
        streamResolver: (_) {
          resolveCalls++;
          return gate.future;
        },
        chorusResolver: (_) => slowChorus.future,
      );
      addTearDown(audio.dispose);

      final track = _song('fast_1', 'Arthur Nery');
      audio.prepareTrack(track);
      expect(resolveCalls, 1);

      final watch = Stopwatch()..start();
      final playFuture = audio.playTrack(track);
      gate.complete(const ['https://example.com/fast_1.mp3']);
      await playFuture;
      watch.stop();

      expect(resolveCalls, 1);
      expect(sink.playedUris, ['https://example.com/fast_1.mp3']);
      expect(sink.lastStartPosition, const Duration(seconds: 60));
      expect(watch.elapsedMilliseconds, lessThan(450));
      if (!slowChorus.isCompleted) {
        slowChorus.complete(const Duration(seconds: 45));
      }
    });

    testWidgets('WrappedStoryScreen prefers downloaded unused deep cut for Slide 1 opener', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      var now = DateTime(2026, 2, 1, 20);
      final lib = LibraryProvider(clock: () => now);
      final player = PlayerProvider(
        hooks: PlayerTestHooks(loadAudio: (_, _, _) async => true),
      );
      final profile = ProfileProvider();
      addTearDown(() {
        player.dispose();
        profile.dispose();
        lib.dispose();
      });

      late SongModel deepCut7;
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 30));
        await lib.addToHistory(_song('first_1', 'Intro Artist', album: 'First Album'));
        now = DateTime(2026, 4, 15, 20);
        for (var p = 0; p < 10; p++) {
          await lib.addToHistory(_song('top_1', 'Artist 1', album: 'Album 1'));
        }
        for (var i = 2; i <= 7; i++) {
          final song = _song('deep_$i', 'Artist $i', album: 'Album $i');
          if (i == 7) deepCut7 = song;
          final plays = 9 - i;
          for (var p = 0; p < plays; p++) {
            await lib.addToHistory(song);
          }
        }
        await lib.addListened(const Duration(minutes: 90), artist: 'Artist 1');
        await lib.markDownloaded(deepCut7);
      });

      final quietResolver = WrappedArtistResolver(
        filler: ArtistDetailsFiller(
          search: (_) async => const [],
          profile: (id) async => ArtistProfile(browseId: id, name: 'x'),
        ),
      );
      final sink = _FakeAudioSink();
      final audio = WrappedSoundtrackController(
        enabled: true,
        audioSink: sink,
        fadeDuration: Duration.zero,
        fadeOutDuration: Duration.zero,
        streamResolver: (song) async => ['https://example.com/${song.id}.mp3'],
      );
      addTearDown(audio.dispose);

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<PlayerProvider>.value(value: player),
            ChangeNotifierProvider<LibraryProvider>.value(value: lib),
            ChangeNotifierProvider<ProfileProvider>.value(value: profile),
          ],
          child: MaterialApp(
            theme: AppTheme.darkTheme,
            home: WrappedStoryScreen(
              resolver: quietResolver,
              audioController: audio,
              autoAdvance: false,
              enableAudio: true,
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 60));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
      await tester.pump();

      expect(audio.currentTrack.value?.id, 'deep_7');
      expect(sink.playedUris, ['https://example.com/deep_7.mp3']);
    });
  });
}
