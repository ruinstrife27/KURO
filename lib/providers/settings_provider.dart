import 'dart:ui' show PlatformDispatcher;
import 'package:flutter/material.dart';
import '../models/audio_stream_spec.dart';
import '../services/music_service.dart';
import '../services/offline_playlist_sync.dart';
import '../services/refresh_rate.dart';
import '../services/storage_service.dart';
import '../services/stream_quality.dart';
import '../utils/haptics.dart';

class ThemeModeOption {
  final String name;
  final String description;
  final Color background;
  final Color surface;
  final Color card;
  final bool isLight;

  const ThemeModeOption({
    required this.name,
    required this.description,
    required this.background,
    required this.surface,
    required this.card,
    this.isLight = false,
  });
}

class AccentColorOption {
  final String name;
  final Color primary;
  final Color light;

  const AccentColorOption({
    required this.name,
    required this.primary,
    required this.light,
  });
}

class SettingsProvider extends ChangeNotifier with WidgetsBindingObserver {
  final StorageService _storage = StorageService();

  static const List<ThemeModeOption> themeModes = [
    ThemeModeOption(
      name: 'KURO Midnight',
      description: 'Pure-black canvas with Liquid Glass and a white accent',
      background: Color(0xFF000000),
      surface: Color(0xFF0C0C0E),
      card: Color(0xFF161618),
      isLight: false,
    ),
    ThemeModeOption(
      name: 'KURO Linen',
      description:
          'Clean light gray with Liquid Glass and a graphite accent (Light)',
      background: Color(0xFFF5F5F6),
      surface: Color(0xFFECECEE),
      card: Color(0xFFE4E4E7),
      isLight: true,
    ),
  ];

  /// Order the accents were saved in before KURO Mint became the first; a saved
  /// index from then is read through this list so nobody's colour changes.
  static const List<String> _legacyAccentNames = [
    'Neon Lime',
    'EDM Cyan',
    'Phonk Slate',
    'Lo-Fi Purple',
    'Chill Emerald',
    'Rock Coral',
    'Anime Magenta',
    'Instrumental Amber',
    'Obsidian Emerald',
    'Deep Crimson',
    'Midnight Indigo',
    'Smoked Plum',
    'Dark Bronze',
    'Graphite Slate',
    'Pure Black',
  ];

  /// How many accents (from the first) are bright enough for the dark look; the
  /// rest are dark brand tones kept for Linen.
  static const int darkAccentCount = 10;

  /// The accent used until the listener picks one.
  static const String defaultAccentName = 'KURO Mono';

  static const List<AccentColorOption> accentColors = [
    AccentColorOption(
      name: 'KURO Mono',
      primary: Color(0xFFEDEDEF),
      light: Color(0xFFFFFFFF),
    ),
    AccentColorOption(
      name: 'KURO Mint',
      primary: Color(0xFF6AF688),
      light: Color(0xFF9CFAB2),
    ),
    AccentColorOption(
      name: 'Neon Lime',
      primary: Color(0xFFA3E635),
      light: Color(0xFFBEF264),
    ),
    AccentColorOption(
      name: 'EDM Cyan',
      primary: Color(0xFF06B6D4),
      light: Color(0xFF38BDF8),
    ),
    AccentColorOption(
      name: 'Phonk Slate',
      primary: Color(0xFF94A3B8),
      light: Color(0xFFCBD5E1),
    ),
    AccentColorOption(
      name: 'Lo-Fi Purple',
      primary: Color(0xFFA855F7),
      light: Color(0xFFC084FC),
    ),
    AccentColorOption(
      name: 'Chill Emerald',
      primary: Color(0xFF10B981),
      light: Color(0xFF34D399),
    ),
    AccentColorOption(
      name: 'Rock Coral',
      primary: Color(0xFFF43F5E),
      light: Color(0xFFFB7185),
    ),
    AccentColorOption(
      name: 'Anime Magenta',
      primary: Color(0xFFEC4899),
      light: Color(0xFFF472B6),
    ),
    AccentColorOption(
      name: 'Instrumental Amber',
      primary: Color(0xFFF59E0B),
      light: Color(0xFFFBBF24),
    ),
    // Darker Mood Brand Accents
    AccentColorOption(
      name: 'Obsidian Emerald',
      primary: Color(0xFF065F46),
      light: Color(0xFF047857),
    ),
    AccentColorOption(
      name: 'Deep Crimson',
      primary: Color(0xFF881337),
      light: Color(0xFF991B1B),
    ),
    AccentColorOption(
      name: 'Midnight Indigo',
      primary: Color(0xFF312E81),
      light: Color(0xFF3730A3),
    ),
    AccentColorOption(
      name: 'Smoked Plum',
      primary: Color(0xFF581C87),
      light: Color(0xFF701A75),
    ),
    AccentColorOption(
      name: 'Dark Bronze',
      primary: Color(0xFF78350F),
      light: Color(0xFF92400E),
    ),
    AccentColorOption(
      name: 'Graphite Slate',
      primary: Color(0xFF334155),
      light: Color(0xFF475569),
    ),
    // Pure Black for KURO Linen & minimalist monochromatic contrast
    AccentColorOption(
      name: 'Pure Black',
      primary: Color(0xFF000000),
      light: Color(0xFF27272A),
    ),
  ];

  static const List<String> availableFonts = [
    'Default',
    'Inter',
    'Outfit',
    'Plus Jakarta Sans',
    'Space Grotesk',
  ];

  int _themeModeIndex = 0;
  int _accentColorIndex = 0;
  String _fontFamily = 'Default';
  String _dockSize = 'standard';
  String _miniPlayerSize = 'standard';
  String _playerLook = 'cover';
  String _refreshRate = RefreshRate.auto;
  List<int> _supportedRefreshRates = const [];
  bool _hapticsEnabled = true;
  bool _splashScreenEnabled = true;
  bool _liquidGlass = false;
  bool _wifiOnlyDownloads = true;
  String _audioQuality = StreamQuality.standard;
  String _downloadQuality = DownloadQuality.sameAsStreaming;
  int _downloadCapMB = 0;
  bool _chargingOnly = false;
  int _autoDownloadCount = 0;
  bool _keepFavorites = false;
  int _cacheSizeBytes = 0;
  int _downloadedSizeBytes = 0;
  int _streamCacheSizeBytes = 0;
  int _cacheBudgetMB = 1024;
  bool _smartRadioEnabled = true;
  bool _radioOfficialOnly = true;
  bool _dynamicRecommendationsEnabled = true;
  bool _pauseListeningHistory = false;
  String _mobileAudioQuality = StreamQuality.standard;
  bool _saveSearchHistory = true;
  bool _followSystemTheme = false;
  bool _keepScreenOnLyrics = true;
  bool _resumeOnHeadphones = false;
  bool _autoUpdateCheck = true;
  bool _preferPureAudio = false;
  String _preferredAudioCodec = AudioCodecPreference.opus;
  bool _showAudioBadge = false;
  bool _confirmReplaceQueue = false;
  Brightness _platformBrightness = Brightness.dark;
  bool _observingBinding = false;

  int get themeModeIndex => _themeModeIndex;
  int get accentColorIndex => _accentColorIndex;
  String get fontFamily => _fontFamily;
  String get dockSize => _dockSize;
  String get miniPlayerSize => _miniPlayerSize;

  /// 'cover' (the default), 'mesh', 'simple' or 'gradient': how the player page looks.
  String get playerLook => _playerLook;

  /// 'auto', 'system' or a number of Hz: how fast the screen is asked to redraw.
  String get refreshRate => _refreshRate;

  /// The rates this screen offers, lowest first; empty until the screen has been
  /// read, or when it cannot be.
  List<int> get supportedRefreshRates => _supportedRefreshRates;

  /// The player's cover fills the top of a phone, under the status bar.

  /// Whether the phone ticks when keys are pressed.
  bool get hapticsEnabled => _hapticsEnabled;
  bool get splashScreenEnabled => _splashScreenEnabled;

  /// Glass pieces draw as real liquid glass (Appearance). Off by default: it
  /// costs more battery than the flat frosted look.
  bool get liquidGlass => _liquidGlass;

  /// Downloads wait for Wi-Fi instead of using mobile data.
  bool get wifiOnlyDownloads => _wifiOnlyDownloads;
  String get audioQuality => _audioQuality;

  /// The quality downloads are made at: a stream quality, or
  /// [DownloadQuality.sameAsStreaming].
  String get downloadQuality => _downloadQuality;

  /// The most the downloads may take, in MB; 0 means no limit.
  int get downloadCapMB => _downloadCapMB;

  /// Fetching in the background waits until the phone is charging.
  bool get chargingOnly => _chargingOnly;

  /// How many of the most played songs are kept downloaded; 0 means none.
  int get autoDownloadCount => _autoDownloadCount;

  /// Liked songs are kept on the phone.
  bool get keepFavorites => _keepFavorites;
  int get cacheSizeBytes => _cacheSizeBytes;
  int get downloadedSizeBytes => _downloadedSizeBytes;
  int get streamCacheSizeBytes => _streamCacheSizeBytes;
  int get cacheBudgetMB => _cacheBudgetMB;
  bool get smartRadioEnabled => _smartRadioEnabled;
  bool get radioOfficialOnly => _radioOfficialOnly;
  bool get dynamicRecommendationsEnabled => _dynamicRecommendationsEnabled;
  bool get pauseListeningHistory => _pauseListeningHistory;
  String get mobileAudioQuality => _mobileAudioQuality;
  bool get saveSearchHistory => _saveSearchHistory;
  bool get followSystemTheme => _followSystemTheme;
  bool get keepScreenOnLyrics => _keepScreenOnLyrics;
  bool get resumeOnHeadphones => _resumeOnHeadphones;
  bool get autoUpdateCheck => _autoUpdateCheck;
  bool get preferPureAudio => _preferPureAudio;
  String get preferredAudioCodec => _preferredAudioCodec;
  bool get showAudioBadge => _showAudioBadge;
  bool get confirmReplaceQueue => _confirmReplaceQueue;

  int get effectiveThemeModeIndex => _followSystemTheme
      ? (_platformBrightness == Brightness.light ? 1 : 0)
      : _themeModeIndex.clamp(0, themeModes.length - 1);

  ThemeModeOption get currentThemeMode => themeModes[effectiveThemeModeIndex];

  bool get isLightMode => currentThemeMode.isLight;

  int get effectiveAccentColorIndex {
    final clamped = _accentColorIndex.clamp(0, accentColors.length - 1);
    if (_followSystemTheme && !isLightMode && clamped >= darkAccentCount) {
      return 0;
    }
    return clamped;
  }

  AccentColorOption get currentAccentColor =>
      accentColors[effectiveAccentColorIndex];

  late final Future<void> whenReady;

  SettingsProvider() {
    _attachBindingObserver();
    whenReady = _loadSettings();
  }

  void _attachBindingObserver() {
    try {
      final binding = WidgetsBinding.instance;
      _platformBrightness = binding.platformDispatcher.platformBrightness;
      binding.addObserver(this);
      _observingBinding = true;
    } catch (_) {
      _platformBrightness = PlatformDispatcher.instance.platformBrightness;
    }
  }

  @override
  void didChangePlatformBrightness() {
    final next = WidgetsBinding.instance.platformDispatcher.platformBrightness;
    if (next == _platformBrightness) return;
    _platformBrightness = next;
    if (_followSystemTheme) notifyListeners();
  }

  @visibleForTesting
  void debugSetPlatformBrightness(Brightness brightness) {
    if (_platformBrightness == brightness) return;
    _platformBrightness = brightness;
    if (_followSystemTheme) notifyListeners();
  }

  Future<void> _loadSettings() async {
    final savedIndex = await _storage.getThemeModeIndex();
    _themeModeIndex = savedIndex.clamp(0, themeModes.length - 1);
    _followSystemTheme = await _storage.getFollowSystemTheme();
    _accentColorIndex = await _loadAccentIndex();
    _audioQuality = StreamQuality.normalise(await _storage.getAudioQuality());
    _mobileAudioQuality = StreamQuality.normalise(
      await _storage.getMobileAudioQuality(),
    );
    _cacheBudgetMB = await _storage.getCacheBudgetMB();
    _smartRadioEnabled = await _storage.getSmartRadio();
    _radioOfficialOnly = await _storage.getRadioOfficialOnly();
    _dynamicRecommendationsEnabled = await _storage.getDynamicRecommendations();
    _fontFamily = await _storage.getFontFamily();
    _dockSize = await _storage.getDockSize();
    _miniPlayerSize = await _storage.getMiniPlayerSize();
    _playerLook = await _storage.getPlayerLook();
    _refreshRate = RefreshRate.normalise(await _storage.getRefreshRate());
    _hapticsEnabled = await _storage.getHaptics();
    KuroHaptics.enabled = _hapticsEnabled;
    _splashScreenEnabled = await _storage.getSplashScreenEnabled();
    _liquidGlass = await _storage.getLiquidGlass();
    _wifiOnlyDownloads = await _storage.getWifiOnlyDownloads();
    _downloadQuality = await _storage.getDownloadQuality();
    _downloadCapMB = await _storage.getDownloadCapMB();
    _chargingOnly = await _storage.getChargingOnly();
    _autoDownloadCount = await _storage.getAutoDownloadCount();
    _keepFavorites = await _storage.getKeepFavorites();
    _pauseListeningHistory = await _storage.getPauseListeningHistory();
    _saveSearchHistory = await _storage.getSaveSearchHistory();
    _keepScreenOnLyrics = await _storage.getKeepScreenOnLyrics();
    _resumeOnHeadphones = await _storage.getResumeOnHeadphones();
    _autoUpdateCheck = await _storage.getAutoUpdateCheck();
    _preferPureAudio = await _storage.getPreferPureAudio();
    _preferredAudioCodec = await _storage.getPreferredAudioCodec();
    _showAudioBadge = await _storage.getShowAudioBadge();
    _confirmReplaceQueue = await _storage.getConfirmReplaceQueue();
    await refreshCacheSize();
    notifyListeners();
  }

  /// The saved accent, found by name. Older installs saved a position in the old
  /// list instead, so that is translated; a fresh install gets KURO Mint.
  Future<int> _loadAccentIndex() async {
    var name = await _storage.getAccentColorName();
    if (name == null) {
      final legacy = await _storage.getLegacyAccentColorIndex();
      if (legacy != null && legacy >= 0 && legacy < _legacyAccentNames.length) {
        name = _legacyAccentNames[legacy];
        await _storage.setAccentColorName(name);
      }
    }
    final index = accentColors.indexWhere(
      (a) => a.name == (name ?? defaultAccentName),
    );
    return index < 0 ? 0 : index;
  }

  // Each setter tells the screen first and saves afterwards, so a toggle moves
  // at once instead of waiting for the disk.
  Future<void> setFontFamily(String family) async {
    _fontFamily = family;
    notifyListeners();
    await _storage.setFontFamily(family);
  }

  Future<void> setDockSize(String size) async {
    _dockSize = size;
    notifyListeners();
    await _storage.setDockSize(size);
  }

  Future<void> setMiniPlayerSize(String size) async {
    _miniPlayerSize = size;
    notifyListeners();
    await _storage.setMiniPlayerSize(size);
  }

  Future<void> setRefreshRate(String value) async {
    _refreshRate = RefreshRate.normalise(value);
    notifyListeners();
    await _storage.setRefreshRate(_refreshRate);
  }

  /// Told by the screen host which rates the screen offers.
  void setSupportedRefreshRates(List<int> rates) {
    if (_supportedRefreshRates.length == rates.length &&
        _supportedRefreshRates.every(rates.contains)) {
      return;
    }
    _supportedRefreshRates = List.unmodifiable(rates);
    notifyListeners();
  }

  Future<void> setPlayerLook(String look) async {
    _playerLook = look;
    notifyListeners();
    await _storage.setPlayerLook(look);
  }

  Future<void> setHapticsEnabled(bool on) async {
    _hapticsEnabled = on;
    KuroHaptics.enabled = on;
    notifyListeners();
    await _storage.setHaptics(on);
  }

  Future<void> setWifiOnlyDownloads(bool on) async {
    _wifiOnlyDownloads = on;
    notifyListeners();
    await _storage.setWifiOnlyDownloads(on);
  }

  Future<void> setDownloadQuality(String quality) async {
    _downloadQuality = DownloadQuality.normalise(quality);
    notifyListeners();
    await _storage.setDownloadQuality(_downloadQuality);
  }

  /// Sets the storage limit for downloads (0 = none). A lower limit deletes the
  /// least played downloads at once.
  Future<void> setDownloadCapMB(int mb) async {
    _downloadCapMB = mb < 0 ? 0 : mb;
    notifyListeners();
    await _storage.setDownloadCapMB(_downloadCapMB);
    await OfflinePlaylistSync.shared?.settingsChanged();
    await refreshCacheSize();
  }

  Future<void> setChargingOnly(bool on) async {
    _chargingOnly = on;
    notifyListeners();
    await _storage.setChargingOnly(on);
    await OfflinePlaylistSync.shared?.sync();
  }

  Future<void> setKeepFavorites(bool on) async {
    _keepFavorites = on;
    notifyListeners();
    await _storage.setKeepFavorites(on);
    await OfflinePlaylistSync.shared?.settingsChanged();
  }

  Future<void> setAutoDownloadCount(int count) async {
    _autoDownloadCount = count < 0 ? 0 : count;
    notifyListeners();
    await _storage.setAutoDownloadCount(_autoDownloadCount);
    await OfflinePlaylistSync.shared?.settingsChanged();
  }

  Future<void> setLiquidGlass(bool on) async {
    _liquidGlass = on;
    notifyListeners();
    await _storage.setLiquidGlass(on);
  }

  Future<void> setSplashScreenEnabled(bool enabled) async {
    _splashScreenEnabled = enabled;
    notifyListeners();
    await _storage.setSplashScreenEnabled(enabled);
  }

  Future<void> setThemeMode(int index) async {
    _themeModeIndex = index.clamp(0, themeModes.length - 1);
    final clearFollow = _followSystemTheme;
    _followSystemTheme = false;
    var saveAccent = false;
    if (!_themeModesIsLight(_themeModeIndex) &&
        _accentColorIndex >= darkAccentCount) {
      _accentColorIndex = 0;
      saveAccent = true;
    }
    notifyListeners();
    if (clearFollow) await _storage.setFollowSystemTheme(false);
    if (saveAccent) await _storage.setAccentColorName(accentColors[0].name);
    await _storage.setThemeModeIndex(_themeModeIndex);
  }

  Future<void> setFollowSystemTheme(bool enabled) async {
    if (_followSystemTheme == enabled) return;
    _followSystemTheme = enabled;
    if (_observingBinding) {
      _platformBrightness =
          WidgetsBinding.instance.platformDispatcher.platformBrightness;
    }
    notifyListeners();
    await _storage.setFollowSystemTheme(enabled);
  }

  bool _themeModesIsLight(int index) => themeModes[index].isLight;

  Future<void> setAccentColor(int index) async {
    _accentColorIndex = index.clamp(0, accentColors.length - 1);
    notifyListeners();
    await _storage.setAccentColorName(accentColors[_accentColorIndex].name);
  }

  Future<void> setAudioQuality(String quality) async {
    _audioQuality = StreamQuality.normalise(quality);
    notifyListeners();
    await _storage.setAudioQuality(_audioQuality);
    // Addresses kept for reuse were chosen for the old quality.
    MusicService().forgetStreams();
  }

  Future<void> setMobileAudioQuality(String quality) async {
    _mobileAudioQuality = StreamQuality.normalise(quality);
    notifyListeners();
    await _storage.setMobileAudioQuality(_mobileAudioQuality);
    MusicService().forgetStreams();
  }

  Future<void> setPauseListeningHistory(bool paused) async {
    _pauseListeningHistory = paused;
    notifyListeners();
    await _storage.setPauseListeningHistory(paused);
  }

  Future<void> setSaveSearchHistory(bool enabled) async {
    _saveSearchHistory = enabled;
    notifyListeners();
    await _storage.setSaveSearchHistory(enabled);
  }

  Future<void> clearSearchHistory() async {
    await _storage.clearRecentSearches();
  }

  Future<void> setKeepScreenOnLyrics(bool enabled) async {
    _keepScreenOnLyrics = enabled;
    notifyListeners();
    await _storage.setKeepScreenOnLyrics(enabled);
  }

  Future<void> setResumeOnHeadphones(bool enabled) async {
    _resumeOnHeadphones = enabled;
    notifyListeners();
    await _storage.setResumeOnHeadphones(enabled);
  }

  Future<void> setAutoUpdateCheck(bool enabled) async {
    _autoUpdateCheck = enabled;
    notifyListeners();
    await _storage.setAutoUpdateCheck(enabled);
  }

  Future<void> setPreferPureAudio(bool enabled) async {
    if (_preferPureAudio == enabled) return;
    _preferPureAudio = enabled;
    notifyListeners();
    await _storage.setPreferPureAudio(enabled);
    MusicService().forgetStreams();
  }

  Future<void> setPreferredAudioCodec(String codec) async {
    final clean = AudioCodecPreference.normalise(codec);
    if (_preferredAudioCodec == clean) return;
    _preferredAudioCodec = clean;
    notifyListeners();
    await _storage.setPreferredAudioCodec(clean);
    MusicService().forgetStreams();
  }

  Future<void> setShowAudioBadge(bool enabled) async {
    if (_showAudioBadge == enabled) return;
    _showAudioBadge = enabled;
    notifyListeners();
    await _storage.setShowAudioBadge(enabled);
  }

  Future<void> setConfirmReplaceQueue(bool enabled) async {
    if (_confirmReplaceQueue == enabled) return;
    _confirmReplaceQueue = enabled;
    notifyListeners();
    await _storage.setConfirmReplaceQueue(enabled);
  }

  Future<void> setSmartRadio(bool enabled) async {
    _smartRadioEnabled = enabled;
    notifyListeners();
    await _storage.setSmartRadio(enabled);
  }

  Future<void> setRadioOfficialOnly(bool enabled) async {
    _radioOfficialOnly = enabled;
    notifyListeners();
    await _storage.setRadioOfficialOnly(enabled);
  }

  Future<void> setDynamicRecommendations(bool enabled) async {
    _dynamicRecommendationsEnabled = enabled;
    notifyListeners();
    await _storage.setDynamicRecommendations(enabled);
  }

  bool _disposed = false;

  @override
  void notifyListeners() {
    // Storage answers can arrive after the provider is gone (a screen closed,
    // a test finished); they have nobody to tell then.
    if (!_disposed) super.notifyListeners();
  }

  @override
  void dispose() {
    if (_observingBinding) {
      try {
        WidgetsBinding.instance.removeObserver(this);
      } catch (_) {}
      _observingBinding = false;
    }
    _disposed = true;
    super.dispose();
  }

  Future<void> refreshCacheSize() async {
    _cacheSizeBytes = await _storage.getCacheSizeBytes();
    _downloadedSizeBytes = await _storage.getDownloadedCacheSizeBytes();
    _streamCacheSizeBytes = await _storage.getStreamCacheSizeBytes();
    notifyListeners();
  }

  Future<void> setCacheBudgetMB(int mb) async {
    _cacheBudgetMB = mb;
    await _storage.setCacheBudgetMB(mb);
    await refreshCacheSize();
  }

  Future<void> clearStreamCache() async {
    await _storage.clearStreamCache();
    await refreshCacheSize();
  }

  Future<void> clearCache() async {
    await _storage.clearAudioCache();
    await refreshCacheSize();
  }
}
