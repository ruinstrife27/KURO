import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../utils/constants.dart';

/// What a backup file holds, for showing before it is restored.
class BackupSummary {
  const BackupSummary({
    required this.createdAt,
    required this.appVersion,
    required this.favorites,
    required this.playlists,
    required this.history,
    required this.artists,
    required this.settings,
  });

  final DateTime? createdAt;
  final String appVersion;
  final int favorites;
  final int playlists;
  final int history;
  final int artists;

  /// How many settings are in the file.
  final int settings;
}

/// Saves the listener's library and settings to one file and puts them back,
/// so a new phone (or a reinstall) starts where the old one stopped.
///
/// It works on the saved values themselves, not on the providers, so it needs
/// no knowledge of how each is shaped. Only the keys in [libraryKeys] and
/// [settingKeys] are written and read: downloaded songs (they are files on the
/// phone), caches, the account sign-in and the optional backend address are not
/// part of a backup.
class LibraryBackup {
  const LibraryBackup._();

  /// Bumped when the file's shape changes in a way old versions cannot read.
  static const format = 1;

  /// The marker that says a file is a KURO backup.
  static const app = 'kuro';

  /// Favourites, playlists, history, followed artists, stats and the profile.
  static const libraryKeys = [
    AppConstants.keyFavorites,
    AppConstants.keyPlaylists,
    AppConstants.keyPinnedPlaylists,
    AppConstants.keyHistory,
    AppConstants.keyHistoryPlayedAt,
    AppConstants.keyFollowedArtists,
    AppConstants.keyBlockedArtists,
    AppConstants.keyBlockedSongs,
    AppConstants.keyArtistIds,
    AppConstants.keyListeningStats,
    AppConstants.keyPlayCounts,
    AppConstants.keyListeningHabits,
    AppConstants.keyWrappedArchive,
    AppConstants.keyPublishedPlaylists,
    AppConstants.keyLyricsPrefs,
    AppConstants.keyRecentSearches,
    AppConstants.keyUserVibes,
    AppConstants.keyOnboardingProfile,
    AppConstants.keyProfileName,
    AppConstants.keyProfileSince,
    AppConstants.keyCustomEqualizerPresets,
  ];

  /// Looks, sound, playback and download choices.
  static const settingKeys = [
    'kuro_theme_mode',
    'kuro_accent_name',
    'kuro_accent_color',
    'kuro_prefetch_ahead',
    AppConstants.keyHomeLayout,
    AppConstants.keyAmoledTheme,
    AppConstants.keyLiquidGlass,
    AppConstants.keyFontFamily,
    AppConstants.keyLyricsSize,
    AppConstants.keyDockSize,
    AppConstants.keyMiniPlayerSize,
    AppConstants.keyPlayerLook,
    AppConstants.keyPlayerLookBanner,
    AppConstants.keyRefreshRate,
    AppConstants.keySplashScreenEnabled,
    AppConstants.keyHaptics,
    AppConstants.keyAudioQuality,
    AppConstants.keySkipSilence,
    AppConstants.keyAgeAlternate,
    AppConstants.keyPlaybackAlerts,
    AppConstants.keySleepDefault,
    AppConstants.keySleepFade,
    AppConstants.keySongFade,
    AppConstants.keySmartRadio,
    AppConstants.keyRadioOfficialOnly,
    AppConstants.keyRadioTargetSize,
    AppConstants.keyDynamicRecommendations,
    AppConstants.keyWifiOnlyDownloads,
    AppConstants.keyDownloadQuality,
    AppConstants.keyDownloadCapMB,
    AppConstants.keyChargingOnly,
    AppConstants.keyAutoDownloadCount,
    AppConstants.keyKeepFavorites,
    AppConstants.keyCacheBudgetMB,
    AppConstants.keyEqualizerEnabled,
    AppConstants.keyEqualizerPreset,
    AppConstants.keyEqualizerBands,
    AppConstants.keyEqualizerPreampDb,
    AppConstants.keyEqualizerPreventClipping,
    AppConstants.keyLibraryView,
    AppConstants.keyAutoUpdateCheck,
    AppConstants.keyPauseListeningHistory,
    AppConstants.keyMobileAudioQuality,
    AppConstants.keySaveSearchHistory,
    AppConstants.keyFollowSystemTheme,
    AppConstants.keyKeepScreenOnLyrics,
    AppConstants.keyResumeOnHeadphones,
    AppConstants.keyPreferPureAudio,
    AppConstants.keyPreferredAudioCodec,
    AppConstants.keyVolumeNormalization,
    AppConstants.keyShowAudioBadge,
    AppConstants.keyNaturalPitch,
    AppConstants.keyAudioFocusMode,
    AppConstants.keyConfirmReplaceQueue,
  ];

  static final Set<String> _allowed = {...libraryKeys, ...settingKeys};

  /// The backup as text: everything saved under the keys above.
  static Future<String> export({
    required String appVersion,
    SharedPreferences? prefs,
    DateTime? now,
  }) async {
    final p = prefs ?? await SharedPreferences.getInstance();
    final data = <String, Object?>{};
    for (final key in _allowed) {
      final value = p.get(key);
      if (value != null) data[key] = value;
    }
    return const JsonEncoder.withIndent('  ').convert({
      'app': app,
      'format': format,
      'version': appVersion,
      'createdAt': (now ?? DateTime.now()).toUtc().toIso8601String(),
      'data': data,
    });
  }

  /// What [text] holds, or null when it is not a backup this version can read.
  static BackupSummary? inspect(String text) {
    final data = _read(text);
    if (data == null) return null;
    final map = data.$2;
    int settings = 0;
    for (final key in settingKeys) {
      if (map.containsKey(key)) settings++;
    }
    return BackupSummary(
      createdAt: DateTime.tryParse('${data.$1['createdAt']}'),
      appVersion: '${data.$1['version'] ?? ''}',
      favorites: _count(map[AppConstants.keyFavorites]),
      playlists: _count(map[AppConstants.keyPlaylists]),
      history: _count(map[AppConstants.keyHistory]),
      artists: _count(map[AppConstants.keyFollowedArtists]),
      settings: settings,
    );
  }

  /// Puts the backup in [text] back. Every value in the file replaces the saved
  /// one; anything the file does not mention stays as it is. Returns how many
  /// values were written. Throws a [FormatException] when [text] is not a
  /// backup this version can read; nothing is written then.
  static Future<int> restore(String text, {SharedPreferences? prefs}) async {
    final data = _read(text);
    if (data == null) {
      throw const FormatException('This is not a KURO backup.');
    }
    final p = prefs ?? await SharedPreferences.getInstance();
    var written = 0;
    for (final entry in data.$2.entries) {
      final value = entry.value;
      final ok = switch (value) {
        final String s => await p.setString(entry.key, s),
        final bool b => await p.setBool(entry.key, b),
        final int i => await p.setInt(entry.key, i),
        final double d => await p.setDouble(entry.key, d),
        final List<dynamic> l when l.every((e) => e is String) =>
          await p.setStringList(entry.key, l.cast<String>()),
        _ => false,
      };
      if (ok) written++;
    }
    return written;
  }

  /// The header and the allowed values of a backup, or null if [text] is not
  /// one (not JSON, another app's file, a newer format).
  static (Map<String, dynamic>, Map<String, Object?>)? _read(String text) {
    try {
      final json = jsonDecode(text);
      if (json is! Map<String, dynamic>) return null;
      if (json['app'] != app) return null;
      final version = json['format'];
      if (version is! int || version < 1 || version > format) return null;
      final raw = json['data'];
      if (raw is! Map) return null;
      return (
        json,
        {
          for (final e in raw.entries)
            if (e.key is String && _allowed.contains(e.key))
              e.key as String: e.value,
        },
      );
    } catch (_) {
      return null;
    }
  }

  /// How many items a saved value holds: the length of a list, whether kept as
  /// a list or as JSON text.
  static int _count(Object? value) {
    if (value is List) return value.length;
    if (value is String && value.isNotEmpty) {
      try {
        final decoded = jsonDecode(value);
        if (decoded is List) return decoded.length;
        if (decoded is Map) return decoded.length;
      } catch (_) {}
    }
    return 0;
  }

  /// A file name that sorts by time: `kuro-backup-20260102.json`.
  static String fileName(DateTime at) {
    String two(int n) => n.toString().padLeft(2, '0');
    return 'kuro-backup-${at.year}${two(at.month)}${two(at.day)}-'
        '${two(at.hour)}${two(at.minute)}.json';
  }
}
