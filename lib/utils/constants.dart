class AppConstants {
  static const String appName = 'KURO';
  static const String appSubtitle = 'Aesthetic Music Player';

  // Default placeholder image (Dark minimalist)
  static const String defaultArtUrl =
      'https://images.unsplash.com/photo-1511671782779-c97d3d27a1d4?w=500&auto=format&fit=crop&q=60';

  // Storage Keys
  static const String keyFavorites = 'kuro_favorites';
  static const String keyPlaylists = 'kuro_playlists';
  static const String keyLastPlaylistId = 'kuro_last_playlist_id';
  static const String keyHistory = 'kuro_history';
  static const String keyHistoryPlayedAt = 'kuro_history_played_at';
  static const String keyAudioQuality = 'kuro_audio_quality';
  static const String keyRenderUrl = 'kuro_render_url';
  static const String keyRenderClientKey = 'kuro_render_key';
  static const String keyAmoledTheme = 'kuro_amoled_theme';
  static const String keyDownloadedSongs = 'kuro_downloaded_songs';
  static const String keyDownloadQueue = 'kuro_download_queue';
  static const String keyFailedDownloads = 'kuro_failed_downloads';
  static const String keyFailedDownloadReasons = 'kuro_failed_download_reasons';
  static const String keyPinnedPlaylists = 'kuro_pinned_playlists';
  static const String keyLibraryView = 'kuro_library_view';
  static const String keyHomeLayout = 'kuro_home_layout';
  static const String keyOfflineSkipped = 'kuro_offline_skipped';
  static const String keyCacheBudgetMB = 'kuro_cache_budget_mb';
  static const String keyLastPlayedSong = 'kuro_last_played_song';
  static const String keyLastPlayedPositionMs = 'kuro_last_played_position_ms';
  static const String keyHomeCache = 'kuro_home_cache';
  static const String keySmartRadio = 'kuro_smart_radio';
  static const String keyRadioOfficialOnly = 'kuro_radio_official_only';
  static const String keyRadioTargetSize = 'kuro_radio_target_size';
  static const String keySkipMemory = 'kuro_skip_memory';
  static const String keyArtistIds = 'kuro_artist_ids';
  static const String keyFollowedArtists = 'kuro_followed_artists';
  static const String keyBlockedArtists = 'kuro_blocked_artists';
  static const String keyBlockedSongs = 'kuro_blocked_songs';
  static const String keyArtistSuggestions = 'kuro_artist_suggestions';
  static const String keyPriorityCards = 'kuro_priority_cards';
  static const String keyLyricsPrefs = 'kuro_lyrics_prefs';
  static const String keyRecentSearches = 'kuro_recent_searches';
  static const String keyDynamicRecommendations =
      'kuro_dynamic_recommendations';
  // Persistent playback queue & state
  static const String keyQueue = 'kuro_queue';
  static const String keyPlaybackState = 'kuro_playback_state';
  static const String keyArtistPortraits = 'kuro_artist_portraits';
  static const String keyWrappedArchive = 'kuro_wrapped_archive';
  static const String keyWrappedBannerDismissedYear =
      'kuro_wrapped_banner_dismissed_year';
  static const String keyWrappedNotifiedYear = 'kuro_wrapped_notified_year';
  static const String keyFirstLaunch = 'kuro_first_launch';
  static const String keyUserVibes = 'kuro_user_vibes';
  static const String keyOnboardingProfile = 'kuro_onboarding_profile';
  static const String keyProfileName = 'kuro_profile_name';
  static const String keyProfileSince = 'kuro_profile_since';
  static const String keyProfilePicture = 'kuro_profile_picture';
  static const String keyProfileBanner = 'kuro_profile_banner';
  static const String keyListeningStats = 'kuro_listening_stats';
  static const String keyCommunityCache = 'kuro_community_playlists';
  static const String keyMoodCovers = 'kuro_mood_covers';
  static const String keySplashScreenEnabled = 'kuro_splash_enabled';
  static const String keyLiquidGlass = 'kuro_liquid_glass';
  static const String keyFontFamily = 'kuro_font_family';
  static const String keyLyricsSize = 'kuro_lyrics_size';
  static const String keyDockSize = 'kuro_dock_size';
  static const String keyMiniPlayerSize = 'kuro_mini_player_size';
  static const String keyPlayerLook = 'kuro_player_look';
  static const String keyPlayerLookBanner = 'kuro_player_look_banner';
  static const String keyRefreshRate = 'kuro_refresh_rate';
  static const String keyHaptics = 'kuro_haptics';
  static const String keySkipSilence = 'kuro_skip_silence';
  static const String keyAgeAlternate = 'kuro_age_alternate';
  static const String keyPlaybackAlerts = 'kuro_playback_alerts';
  static const String keySleepDefault = 'kuro_sleep_default_minutes';
  static const String keySleepFade = 'kuro_sleep_fade_out';
  static const String keyWifiOnlyDownloads = 'kuro_wifi_only_downloads';
  static const String keyDownloadQuality = 'kuro_download_quality';
  static const String keyDownloadCapMB = 'kuro_download_cap_mb';
  static const String keyChargingOnly = 'kuro_downloads_charging_only';
  static const String keyAutoDownloadCount = 'kuro_auto_download_count';
  static const String keyKeepFavorites = 'kuro_keep_favorites_offline';
  static const String keySongFade = 'kuro_song_fade_seconds';
  static const String keyPlayCounts = 'kuro_play_counts';
  static const String keyListeningHabits = 'kuro_listening_habits';
  static const String keyPublishedPlaylists = 'kuro_published_playlists';
  static const String keyEqualizerEnabled = 'kuro_equalizer_enabled';
  static const String keyEqualizerPreset = 'kuro_equalizer_preset';
  static const String keyEqualizerBands = 'kuro_equalizer_bands';
  static const String keyLastUpdateCheck = 'kuro_last_update_check';
  static const String keySkippedUpdate = 'kuro_skipped_update';
  static const String keyPendingUpdate = 'kuro_pending_update';
  static const String keyLastSeenVersion = 'kuro_last_seen_version';
  static const String keyCachedReleaseNotes = 'kuro_cached_release_notes';
  static const String keyAutoUpdateCheck = 'kuro_auto_update_check';
  static const String keyPauseListeningHistory =
      'kuro_pause_listening_history';
  static const String keyMobileAudioQuality = 'kuro_mobile_audio_quality';
  static const String keySaveSearchHistory = 'kuro_save_search_history';
  static const String keyFollowSystemTheme = 'kuro_follow_system_theme';
  static const String keyKeepScreenOnLyrics = 'kuro_keep_screen_on_lyrics';
  static const String keyResumeOnHeadphones = 'kuro_resume_on_headphones';
  static const String keyPreferPureAudio = 'kuro_prefer_pure_audio';
  static const String keyPreferredAudioCodec = 'kuro_preferred_audio_codec';
  static const String keyVolumeNormalization = 'kuro_volume_normalization';
  static const String keyShowAudioBadge = 'kuro_show_audio_badge';
  static const String keyNaturalPitch = 'kuro_natural_pitch';
  static const String keyAudioFocusMode = 'kuro_audio_focus_mode';
  static const String keyPrefetchAhead = 'kuro_prefetch_ahead';
  static const String keyConfirmReplaceQueue = 'kuro_confirm_replace_queue';
  static const String keyEqualizerPreampDb = 'kuro_equalizer_preamp_db';
  static const String keyEqualizerPreventClipping =
      'kuro_equalizer_prevent_clipping';
  static const String keyCustomEqualizerPresets = 'kuro_custom_eq_presets';
  static const String keyDownloadedStreamSpecs =
      'kuro_downloaded_stream_specs';

  // Optional Fallback Backend URL & Client Key (supplied at build time via --dart-define-from-file)
  static const String defaultRenderUrl =
      String.fromEnvironment('KURO_RENDER_URL', defaultValue: '');
  static const String defaultRenderClientKey =
      String.fromEnvironment('KURO_RENDER_KEY', defaultValue: '');
}
