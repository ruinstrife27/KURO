import 'dart:async';

import 'services/offline_lyrics.dart';
import 'services/home_widget_sync.dart';
import 'services/incoming_links.dart';
import 'services/offline_media.dart';
import 'services/download_queue.dart';
import 'services/download_reconnect.dart';
import 'services/offline_playlist_sync.dart';
import 'ui/library/playlist_pick_host.dart';
import 'ui/nav/app_navigator.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:audio_service/audio_service.dart';
import 'services/media_session.dart';
import 'services/download_notification_service.dart';
import 'services/youtube_ejs_solver.dart';
import 'theme/app_theme.dart';
import 'providers/player_provider.dart';
import 'providers/profile_provider.dart';
import 'services/yt_account.dart';
import 'services/yt_music_next_client.dart';
import 'providers/account_feed_provider.dart';
import 'providers/account_options_provider.dart';
import 'services/account_bridge.dart';
import 'providers/community_playlists_provider.dart';
import 'providers/artists_for_you_provider.dart';
import 'providers/connectivity_provider.dart';
import 'providers/home_feed_provider.dart';
import 'providers/library_provider.dart';
import 'providers/library_sync_provider.dart';
import 'providers/settings_provider.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'services/frame_jank_logger.dart';
import 'ui/display/refresh_rate_host.dart';
import 'ui/glass/liquid_mode.dart';
import 'ui/widgets/wide_screen_frame.dart';
import 'ui/screens/splash_screen.dart';
import 'providers/recommendation_provider.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  FrameJankLogger.install();
  // Links tapped or shared to KURO are taken from the start, and kept until
  // the main screen can open them.
  IncomingLinks.instance.listen();

  // Edge-to-edge transparent system navigation and status bars
  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: Brightness.light,
      systemNavigationBarColor: AppTheme.surface,
      systemNavigationBarIconBrightness: Brightness.light,
    ),
  );

  // Initialize fragment shaders and pipeline for Liquid Glass
  try {
    await LiquidGlassWidgets.initialize();
  } catch (e) {
    debugPrint('[LiquidGlass] Init error or running in test: $e');
    // Without the shaders, the Liquid glass setting keeps the flat frosted look.
    LiquidGlassSupport.shadersReady = false;
  }

  // The phone's media controls: notification, lock screen and the island on
  // some phones. They show the song and drive the player (see MediaSessionPort).
  KuroAudioHandler? mediaSession;
  if (!kIsWeb) {
    try {
      mediaSession = await AudioService.init(
        builder: KuroAudioHandler.new,
        config: const AudioServiceConfig(
          androidNotificationChannelId: 'com.music.kuro.channel.audio',
          androidNotificationChannelName: 'KURO Audio Playback',
          androidNotificationOngoing: true,
          androidStopForegroundOnPause: true,
        ),
      );
    } catch (e) {
      // Started once per process; without it the app plays but has no media controls.
      debugPrint('[MediaSession] not started: $e');
    }
  }

  // Native notifications for background and batch downloads
  if (!kIsWeb) {
    try {
      await DownloadNotificationService.instance.initialize();
      DownloadNotificationService.instance
        ..bind(DownloadQueue.shared)
        ..onOpenRequested = openDownloadsFromOutside;
    } catch (e) {
      debugPrint('[DownloadNotificationService] not started: $e');
    }
  }

  runApp(
    LiquidGlassWidgets.wrap(
      child: KuroMusicApp(mediaSession: mediaSession),
      adaptiveQuality: true,
      theme: const GlassThemeData(
        // Linen gets its own variant so glass reads on ivory, not just on black.
        light: GlassThemeVariant(
          settings: GlassThemeSettings(
            blur: 16.0,
            thickness: 28.0,
          ),
        ),
        dark: GlassThemeVariant(
          settings: GlassThemeSettings(
            blur: 16.0,
            thickness: 40.0,
          ),
        ),
      ),
    ),
  );
  if (!kIsWeb) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      Timer(const Duration(seconds: 2), () {
        unawaited(YoutubeEjsSolver.shared.warmUp());
      });
    });
  }
}

class KuroMusicApp extends StatelessWidget {
  const KuroMusicApp({super.key, this.mediaSession});

  /// The phone's media controls, or null (tests, web).
  final MediaSessionPort? mediaSession;

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider<SettingsProvider>(create: (_) => SettingsProvider()),
        // Library first: the player reports finished-enough plays to its history,
        // so songs the radio plays are remembered too.
        ChangeNotifierProvider(
          create: (_) {
            final library = LibraryProvider();
            // Downloads are saved through the library; songs left waiting
            // when the app was last closed are picked up here.
            DownloadQueue.shared.useLibrary(library);
            // Retry on a notification that started the app waits for the queue.
            unawaited(
              DownloadNotificationService.instance.runLaunchAction(
                DownloadQueue.shared,
              ),
            );
            // Playlists marked "Keep offline" fetch their missing songs.
            OfflinePlaylistSync.attach(library);
            // Downloaded songs keep their cover and details on the phone.
            OfflineMedia.attach(
              loaded: library.isLoading
                  ? library.loadLibraryData()
                  : Future<void>.value(),
              ids: () => library.downloadedSongIds,
              downloaded: () => library.downloadedSongs,
            );
            // Their lyrics too, so they show with no network.
            OfflineLyrics.attach(
              loaded: library.isLoading
                  ? library.loadLibraryData()
                  : Future<void>.value(),
              ids: () => library.downloadedSongIds,
              downloaded: () => library.downloadedSongs,
            );
            return library;
          },
        ),
        // Playlists other people made, searched from the listener's taste.
        ChangeNotifierProvider(create: (_) => CommunityPlaylistsProvider()),
        // The listener's name and the day the profile began.
        ChangeNotifierProvider(create: (_) => ProfileProvider()),
        ProxyProvider2<ProfileProvider, LibraryProvider, void>(
          lazy: false,
          update: (_, profile, library, _) {
            if (profile.loaded) {
              library.syncProfileName(profile.name);
            }
          },
        ),
        ChangeNotifierProvider(
          create: (_) => YtAccountProvider(
            infoLoader: (headers) =>
                YtMusicNextClient.shared.accountInfo(headers),
          )..refresh(),
        ),
        // What the listener allows their account to be used for.
        ChangeNotifierProvider(create: (_) => AccountOptions()),
        ChangeNotifierProxyProvider2<YtAccountProvider, AccountOptions, AccountFeedProvider>(
          create: (_) => AccountFeedProvider(),
          update: (_, account, options, feed) =>
              (feed ?? AccountFeedProvider())..sync(account, useHistory: options.useHistory),
        ),
        // Lets an age-restricted song play as the account and passes a like on
        // to YouTube, each only when the listener allowed it.
        ProxyProvider3<YtAccountProvider, AccountOptions, LibraryProvider, AccountBridge>(
          lazy: false,
          update: (_, account, options, library, bridge) =>
              (bridge ?? AccountBridge())..bind(account, options, library),
        ),
        // Copies the signed-in listener's YouTube Music library onto the phone
        // (reading only), once after signing in and then at most once a day.
        ChangeNotifierProxyProvider2<YtAccountProvider, LibraryProvider, LibrarySyncProvider>(
          create: (_) => LibrarySyncProvider(),
          update: (_, account, library, sync) =>
              (sync ?? LibrarySyncProvider())..follow(account, library),
        ),
        // The home rows, loaded at start-up before Home opens.
        ChangeNotifierProvider(create: (_) => HomeFeedProvider()),
        // Lets the home screen adapt when the device has no connection.
        ChangeNotifierProvider(
          create: (_) {
            final connectivity = ConnectivityProvider(interval: const Duration(seconds: 30), retryEvery: const Duration(seconds: 5));
            // Downloads that failed for want of a connection start again once
            // it is back. Lives as long as the app, like the queue.
            DownloadReconnect(queue: DownloadQueue.shared, connectivity: connectivity);
            return connectivity;
          },
        ),
        ChangeNotifierProvider(
          create: (context) {
            final library = context.read<LibraryProvider>();
            late final PlayerProvider player;
            player = PlayerProvider()
              ..onSongPlayed = ((song) =>
                  library.addToHistory(song, queueLabel: player.queueLabel))
              ..isSongDownloaded = ((id) => library.downloadedSongIds.contains(id))
              ..isSongBlocked = library.isSongBlocked
              ..onListenedTo = (listened, song) {
                library.addListened(
                  listened,
                  artist: song.artist,
                  queueLabel: player.queueLabel,
                );
              }
              ..lyricsHints = () => [
                    for (final a in library.followedArtists) a.name,
                    for (final s in library.favorites.take(60)) s.artist,
                    for (final s in library.history.take(60)) s.artist,
                  ];
            final session = mediaSession;
            if (session != null) {
              player.attachMediaSession(
                session,
                isFavorite: library.isFavorite,
                toggleFavorite: library.toggleFavorite,
              );
              // The heart in the controls follows the favourites.
              library.addListener(player.refreshMediaSession);
              // The home-screen widget shows what plays.
              HomeWidgetSync().attach(player);
            }
            return player;
          },
        ),
          ChangeNotifierProvider(create: (_) => RecommendationProvider()),
        // Follows the library: a new list is fetched only when the listener's
        // top artists change.
        ChangeNotifierProxyProvider2<LibraryProvider, AccountFeedProvider, ArtistsForYouProvider>(
          create: (_) => ArtistsForYouProvider(),
          update: (_, library, feed, provider) => (provider ?? ArtistsForYouProvider())
            ..setYoutubeHistory(feed.history)
            ..onLibraryChanged(library),
        ),
      ],
      // Only what the theme is made from is watched, so a toggle such as
      // Haptics or Player look does not rebuild the whole app's theme.
      child: Selector<SettingsProvider, (ThemeModeOption, AccentColorOption, String)>(
        selector: (_, s) => (s.currentThemeMode, s.currentAccentColor, s.fontFamily),
        builder: (context, look, child) {
          final (mode, accent, fontFamily) = look;

          final themeData = AppTheme.createTheme(
            background: mode.background,
            surface: mode.surface,
            cardSurface: mode.card,
            primary: accent.primary,
            primaryLight: accent.light,
            isLight: mode.isLight,
            fontFamily: fontFamily,
          );

          return MaterialApp(
            navigatorKey: appNavigatorKey,
            title: 'KURO',
            debugShowCheckedModeBanner: false,
            theme: themeData,
            // A cross-fade of the whole theme re-lays-out every page kept alive
            // behind this one on each frame; the change is instant instead.
            themeAnimationDuration: Duration.zero,
            // The Liquid glass choice reaches every glass piece, sheets and
            // toasts included, from here.
            // The phone's text size is followed, up to a limit the layouts are
            // built and tested for (a few phones are set far beyond it).
            builder: (context, child) => MediaQuery.withClampedTextScaling(
              minScaleFactor: 0.85,
              maxScaleFactor: 1.5,
              // On a wide screen the app is a centred column.
              child: WideScreenFrame(
                child: RefreshRateHost(
                  child: LiquidGlassModeScope(
                    // The "add songs" bar floats over every page while it runs.
                    child: PlaylistPickHost(
                      child: child ?? const SizedBox.shrink(),
                    ),
                  ),
                ),
              ),
            ),
            home: const SplashScreen(),
          );
        },
      ),
    );
  }
}
