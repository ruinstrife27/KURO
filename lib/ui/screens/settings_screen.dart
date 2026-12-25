import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../models/app_update.dart';
import '../../models/audio_stream_spec.dart';
import '../../providers/account_options_provider.dart';
import '../../providers/permissions_state.dart';
import '../../providers/player_provider.dart';
import '../../providers/settings_provider.dart';
import '../../services/yt_account.dart';
import '../account/account_sheet.dart';
import '../../theme/kuro_colors.dart';
import '../../utils/haptics.dart';
import '../glass/glass_kit.dart';
import '../glass/liquid_mode.dart';
import '../permissions/permission_rows.dart';
import '../player/player_backdrop.dart';
import '../settings/settings_widgets.dart';
import '../widgets/custom_equalizer_sheet.dart';
import '../widgets/liquid_glass_toast.dart';
import '../debug/debug_screen.dart';
import '../../providers/library_provider.dart';
import '../settings/about_sheet.dart';
import '../settings/backup_actions.dart';
import '../settings/blocked_content_screen.dart';
import '../settings/update_sheet.dart';
import '../settings/whats_new_sheet.dart';
import '../widgets/kuro_loader.dart';
import '../../services/download_queue.dart';
import '../../services/refresh_rate.dart';
import '../../services/sleep_timer_rules.dart';
import '../../services/song_fade_rules.dart';
import '../../services/storage_service.dart';
import '../../services/stream_quality.dart';
import '../../services/update_watch.dart';
import '../../services/whats_new.dart';
import 'playlist_storage_screen.dart';

/// The app's version, the same as `version:` in pubspec.yaml (a test checks).
const String kuroVersion = '1.1.2';

/// The version shown at the foot of the settings and in About.
const String kuroVersionLabel = 'KURO · v$kuroVersion';

/// The groups the settings are sorted into.
enum SettingsGroup {
  appearance('Appearance', 'Look, accent, font, dock', Icons.palette_outlined),
  playback(
    'Playback',
    'Player look, haptics, quality, equalizer',
    Icons.play_circle_outline_rounded,
  ),
  radio(
    'Radio',
    'Autoplay, recommendations, YouTube Music',
    Icons.auto_awesome_outlined,
  ),
  storage('Storage', 'Downloads and cache', Icons.sd_storage_outlined),
  permissions(
    'Permissions',
    'What KURO may do on the phone',
    Icons.verified_user_outlined,
  ),
  about('About', 'Version and credits', Icons.info_outline_rounded);

  const SettingsGroup(this.title, this.summary, this.icon);

  final String title;
  final String summary;
  final IconData icon;
}

/// One thing the search can find, and the group it lives in.
class _Entry {
  const _Entry(this.title, this.group, [this.words = '']);

  final String title;

  /// The page the setting lives on, or null for a row on the settings page
  /// itself.
  final SettingsGroup? group;

  final String words;

  bool matches(String query) {
    final q = query.trim().toLowerCase();
    return q.isNotEmpty &&
        ('${title.toLowerCase()} ${words.toLowerCase()} ${group?.title.toLowerCase() ?? ''}')
            .contains(q);
  }
}

const _entries = [
  _Entry('Theme', SettingsGroup.appearance, 'midnight linen dark light'),
  _Entry(
    'Match phone',
    SettingsGroup.appearance,
    'system auto day night brightness dark light theme',
  ),
  _Entry('Accent colour', SettingsGroup.appearance, 'color brand'),
  _Entry('Typography', SettingsGroup.appearance, 'font'),
  _Entry('Dock density', SettingsGroup.appearance, 'navigation tabs'),
  _Entry('Mini-player size', SettingsGroup.appearance),
  _Entry('Show splash screen', SettingsGroup.appearance, 'startup'),
  _Entry(
    'Refresh rate',
    SettingsGroup.appearance,
    'smooth fps hertz hz 60 90 120 144 screen display lag',
  ),
  _Entry(
    'Liquid glass',
    SettingsGroup.appearance,
    'glass real refraction blur',
  ),
  _Entry(
    'Player look',
    SettingsGroup.playback,
    'background mesh gradient cover',
  ),
  _Entry('Haptics', SettingsGroup.playback, 'vibration touch feedback'),
  _Entry(
    'Keep screen on for lyrics',
    SettingsGroup.playback,
    'awake wake timeout display dim words',
  ),
  _Entry(
    'Resume on headphones',
    SettingsGroup.playback,
    'bluetooth earbuds headset plug wired auto play connect',
  ),
  _Entry('Stream quality', SettingsGroup.playback, 'bitrate data audio wifi'),
  _Entry(
    'Mobile data quality',
    SettingsGroup.playback,
    'cellular data saver bitrate 4g 5g',
  ),
  _Entry(
    'Prefer pure audio streams',
    SettingsGroup.playback,
    'audiophile opus aac 160 256 lossless sound only',
  ),
  _Entry(
    'Preferred audio codec',
    SettingsGroup.playback,
    'opus aac m4a webm format container',
  ),
  _Entry(
    'Volume normalization',
    SettingsGroup.playback,
    'loudness replaygain lufs match quiet loud',
  ),
  _Entry(
    'Show audio codec & bitrate',
    SettingsGroup.playback,
    'signal path badge stats kbps khz',
  ),
  _Entry(
    'Natural pitch with speed',
    SettingsGroup.playback,
    'tape slowed nightcore analog pitch',
  ),
  _Entry(
    "Other apps' sound",
    SettingsGroup.playback,
    'audio focus duck notifications navigation pause',
  ),
  _Entry(
    'Pre-buffer upcoming songs',
    SettingsGroup.playback,
    'prefetch lookahead gapless instant next',
  ),
  _Entry(
    'Ask before replacing queue',
    SettingsGroup.playback,
    'protect queue confirm accidental tap',
  ),
  _Entry('Equalizer', SettingsGroup.playback, 'bass treble sound preamp'),
  _Entry('Skip silence', SettingsGroup.playback, 'gaps quiet'),
  _Entry(
    'Fade between songs',
    SettingsGroup.playback,
    'crossfade transition gapless fade out in',
  ),
  _Entry(
    'Age-restricted songs',
    SettingsGroup.playback,
    'video explicit 18 skip',
  ),
  _Entry('Playback alerts', SettingsGroup.playback, 'toast skipped notice'),
  _Entry(
    'Sleep timer length',
    SettingsGroup.playback,
    'default minutes hour stop night end of song',
  ),
  _Entry(
    'Fade out',
    SettingsGroup.playback,
    'sleep timer volume lower quiet last seconds',
  ),
  _Entry('Smart radio', SettingsGroup.radio, 'infinite autoplay'),
  _Entry('Official artists only', SettingsGroup.radio, 'radio'),
  _Entry('Taste recommendations', SettingsGroup.radio, 'dynamic quick picks'),
  _Entry(
    'Blocked artists & songs',
    SettingsGroup.radio,
    'block blocked hidden mute dont play artist song unblock',
  ),
  _Entry(
    'YouTube Music account',
    SettingsGroup.radio,
    'google sign in login account',
  ),
  _Entry(
    'Send my likes to YouTube',
    SettingsGroup.radio,
    'google account sync favourites favorites hearts',
  ),
  _Entry(
    'Use my YouTube history',
    SettingsGroup.radio,
    'google account recommendations played',
  ),
  _Entry(
    'Age-restricted songs with my account',
    SettingsGroup.radio,
    'google account explicit 18 sign in',
  ),
  _Entry('Downloads', SettingsGroup.storage, 'offline saved'),
  _Entry(
    'Back up library',
    SettingsGroup.storage,
    'backup export save file favourites playlists move phone',
  ),
  _Entry(
    'Restore backup',
    SettingsGroup.storage,
    'import restore file new phone',
  ),
  _Entry('Cached music', SettingsGroup.storage, 'clear audio cache'),
  _Entry(
    'Keep favourites offline',
    SettingsGroup.storage,
    'liked hearts auto download wifi charging',
  ),
  _Entry('Cache limit', SettingsGroup.storage, 'budget size off disable'),
  _Entry(
    'Download over Wi-Fi only',
    SettingsGroup.storage,
    'mobile data cellular',
  ),
  _Entry(
    'Download quality',
    SettingsGroup.storage,
    'bitrate size saving offline high low opus aac',
  ),
  _Entry(
    'Upgrade lower-quality downloads',
    SettingsGroup.storage,
    'redownload opus high quality bitrate offline upgrade',
  ),
  _Entry(
    'Storage limit for downloads',
    SettingsGroup.storage,
    'cap gb space delete least played',
  ),
  _Entry(
    'Only while charging',
    SettingsGroup.storage,
    'battery charger power keep offline',
  ),
  _Entry(
    'Download my most played',
    SettingsGroup.storage,
    'auto automatic favourites offline',
  ),
  _Entry(
    'Pause listening history',
    SettingsGroup.storage,
    'privacy incognito private stats recommendations',
  ),
  _Entry(
    'Clear listening history',
    SettingsGroup.storage,
    'privacy recent played',
  ),
  _Entry(
    'Save search history',
    SettingsGroup.storage,
    'privacy recent queries remember searches',
  ),
  _Entry(
    'Clear search history',
    SettingsGroup.storage,
    'privacy recent queries delete searches',
  ),
  _Entry(
    'Debug console',
    SettingsGroup.storage,
    'logs youtube blocked connection check',
  ),
  _Entry('Notifications', SettingsGroup.permissions),
  _Entry('Unrestricted battery', SettingsGroup.permissions, 'background'),
  _Entry('Internet', SettingsGroup.permissions),
  _Entry(
    'About KURO',
    SettingsGroup.about,
    'version credits created legal licence license copyright gpl disclaimer',
  ),
  _Entry(
    'Automatic update checks',
    null,
    'background startup github release',
  ),
  _Entry(
    'Check for updates',
    null,
    'version upgrade newer build release github download',
  ),
  _Entry(
    "What's new",
    null,
    'changelog release notes changes version whats new',
  ),
];

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  final PermissionsState _permissions = PermissionsState();
  final TextEditingController _query = TextEditingController();

  /// True while GitHub is being asked about a newer build.
  bool _checkingUpdate = false;
  bool _loadingWhatsNew = false;

  Future<void> _checkForUpdates() async {
    if (_checkingUpdate) return;
    setState(() => _checkingUpdate = true);
    await runUpdateCheck(context, current: kuroVersion);
    if (mounted) setState(() => _checkingUpdate = false);
  }

  Future<void> _openWhatsNew() async {
    if (_loadingWhatsNew) return;
    setState(() => _loadingWhatsNew = true);
    String? notes;
    try {
      notes = await WhatsNew(
        fetchRelease: UpdateWatch.shared.checker.forTag,
      ).notesForVersion(kuroVersion);
    } finally {
      if (mounted) setState(() => _loadingWhatsNew = false);
    }
    if (!mounted) return;
    if (notes == null) {
      LiquidGlassToast.show(
        context,
        message: 'No release notes saved for v$kuroVersion',
        subtitle: 'Connect to the internet to fetch them from GitHub',
        icon: Icons.info_outline_rounded,
      );
      return;
    }
    await showWhatsNewSheet(context, version: kuroVersion, notes: notes);
  }

  @override
  void dispose() {
    _query.dispose();
    _permissions.dispose();
    super.dispose();
  }

  void _open(SettingsGroup group) {
    // About is a small sheet, not a page of rows.
    if (group == SettingsGroup.about) {
      showAboutSheet(context, version: kuroVersionLabel);
      return;
    }
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) =>
            SettingsGroupPage(group: group, permissions: _permissions),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final kuro = context.kuro;
    final settings = context.watch<SettingsProvider?>();
    final found = [
      for (final e in _entries)
        if (e.matches(_query.text)) e,
    ];
    final searching = _query.text.trim().isNotEmpty;

    return SettingsFrame(
      title: 'Settings',
      children: [
        Container(
          height: 48,
          margin: const EdgeInsets.only(top: 4),
          padding: const EdgeInsets.symmetric(horizontal: 14),
          decoration: BoxDecoration(
            color: kuro.tint(0.10),
            borderRadius: BorderRadius.circular(14),
          ),
          child: Row(
            children: [
              Icon(Icons.search_rounded, size: 22, color: kuro.inkMuted),
              const SizedBox(width: 10),
              Expanded(
                child: TextField(
                  controller: _query,
                  onChanged: (_) => setState(() {}),
                  style: TextStyle(color: kuro.ink, fontSize: 17),
                  cursorColor: kuro.ink,
                  textInputAction: TextInputAction.search,
                  decoration: InputDecoration(
                    isCollapsed: true,
                    border: InputBorder.none,
                    enabledBorder: InputBorder.none,
                    focusedBorder: InputBorder.none,
                    filled: false,
                    hintText: 'Search settings',
                    hintStyle: TextStyle(color: kuro.inkMuted, fontSize: 17),
                  ),
                ),
              ),
              if (searching)
                GlassIconButton(
                  icon: Icons.close_rounded,
                  label: 'Clear search',
                  size: 40,
                  onTap: () => setState(_query.clear),
                ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        if (searching && found.isEmpty)
          Padding(
            padding: const EdgeInsets.all(24),
            child: Center(
              child: Text(
                'Nothing matches "${_query.text.trim()}"',
                style: TextStyle(color: kuro.inkMuted, fontSize: 15),
              ),
            ),
          )
        else if (searching)
          SettingsCard(
            children: [
              for (final entry in found)
                SettingsRow(
                  title: entry.title,
                  detail: entry.group?.title ?? 'Updates',
                  icon: entry.group?.icon ?? Icons.system_update_alt_rounded,
                  onTap: () {
                    final group = entry.group;
                    if (group != null) {
                      _open(group);
                    } else if (entry.title == "What's new") {
                      unawaited(_openWhatsNew());
                    } else if (entry.title == 'Automatic update checks') {
                      setState(_query.clear);
                    } else {
                      unawaited(_checkForUpdates());
                    }
                  },
                ),
            ],
          )
        else ...[
          SettingsCard(
            children: [
              for (final group in SettingsGroup.values)
                SettingsRow(
                  title: group.title,
                  detail: group.summary,
                  icon: group.icon,
                  onTap: () => _open(group),
                ),
            ],
          ),
          ValueListenableBuilder<AppUpdate?>(
            valueListenable: UpdateWatch.shared.available,
            builder: (context, pendingUpdate, _) {
              final hasPending = pendingUpdate != null;
              return SettingsCard(
                children: [
                  if (settings != null)
                    SettingsRow(
                      title: 'Automatic update checks',
                      icon: Icons.autorenew_rounded,
                      detail: 'Check GitHub quietly when KURO opens',
                      value: settings.autoUpdateCheck ? 'On' : 'Off',
                      chevron: false,
                      semanticsToggled: settings.autoUpdateCheck,
                      onTap: () {
                        final next = !settings.autoUpdateCheck;
                        if (!next) UpdateWatch.shared.stop();
                        unawaited(settings.setAutoUpdateCheck(next));
                      },
                    ),
                  SettingsRow(
                    title: 'Check for updates',
                    icon: Icons.system_update_alt_rounded,
                    detail: hasPending
                        ? 'Version ${pendingUpdate.version} is ready to install'
                        : 'Look for a newer build on GitHub',
                    chevron: false,
                    trailing: _checkingUpdate
                        ? KuroLoader(
                            size: 18,
                            color: kuro.inkMuted,
                            semanticLabel: 'Checking for updates',
                          )
                        : hasPending
                        ? Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: kuro.accent,
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Text(
                              'v${pendingUpdate.version}',
                              style: TextStyle(
                                color: kuro.onAccent,
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          )
                        : null,
                    onTap: _checkingUpdate
                        ? null
                        : hasPending
                        ? () => showUpdateSheet(
                            context,
                            update: pendingUpdate,
                            current: kuroVersion,
                          )
                        : _checkForUpdates,
                  ),
                  SettingsRow(
                    title: "What's new",
                    icon: Icons.auto_awesome_outlined,
                    detail: 'Changes in version $kuroVersion',
                    chevron: !_loadingWhatsNew,
                    trailing: _loadingWhatsNew
                        ? KuroLoader(
                            size: 18,
                            color: kuro.inkMuted,
                            semanticLabel: 'Loading release notes',
                          )
                        : null,
                    onTap: _loadingWhatsNew ? null : _openWhatsNew,
                  ),
                ],
              );
            },
          ),
          Padding(
            padding: const EdgeInsets.only(top: 28),
            child: Center(
              child: Text(
                kuroVersionLabel,
                style: TextStyle(color: kuro.inkMuted, fontSize: 13),
              ),
            ),
          ),
        ],
      ],
    );
  }
}

/// One group of settings, on its own page.
class SettingsGroupPage extends StatelessWidget {
  const SettingsGroupPage({
    super.key,
    required this.group,
    required this.permissions,
  });

  final SettingsGroup group;
  final PermissionsState permissions;

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SettingsProvider>();
    return SettingsFrame(
      title: group.title,
      onBack: () => Navigator.of(context).maybePop(),
      children: switch (group) {
        SettingsGroup.appearance => _appearance(context, settings),
        SettingsGroup.playback => _playback(context, settings),
        SettingsGroup.radio => _radio(context, settings),
        SettingsGroup.storage => _storage(context, settings),
        SettingsGroup.permissions => [PermissionsPanel(state: permissions)],
        SettingsGroup.about => const <Widget>[], // opens a sheet instead
      },
    );
  }

  List<Widget> _appearance(BuildContext context, SettingsProvider settings) {
    return [
      const SettingsCaption('THEME'),
      _ThemeCards(settings: settings),
      const SettingsCaption('ACCENT'),
      _AccentColors(settings: settings),
      const SettingsCaption('GLASS'),
      SettingsCard(
        children: [
          SettingsSwitchRow(
            title: 'Liquid glass',
            icon: Icons.water_drop_outlined,
            detail: 'Bars, sheets, buttons and cards bend the light',
            value: settings.liquidGlass,
            onChanged: settings.setLiquidGlass,
          ),
        ],
      ),
      SettingsFooter(
        !LiquidGlassSupport.shadersReady
            ? 'Not available on this phone, so the frosted look stays.'
            : settings.liquidGlass
            ? 'Uses more battery. Slower phones fall back to a lighter glass.'
            : 'Off keeps the lighter frosted look.',
      ),
      const SettingsCaption('SCREEN'),
      SettingsCard(
        children: [
          SettingsRow(
            title: 'Refresh rate',
            icon: Icons.speed_rounded,
            detail: 'How smoothly the screen moves',
            value: RefreshRate.label(settings.refreshRate),
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => SettingsChoicePage<String>(
                  title: 'Refresh rate',
                  options: [
                    (RefreshRate.auto, RefreshRate.label(RefreshRate.auto)),
                    for (final hz in settings.supportedRefreshRates)
                      ('$hz', RefreshRate.label('$hz')),
                    (RefreshRate.system, RefreshRate.label(RefreshRate.system)),
                  ],
                  selected: () => RefreshRate.normalise(settings.refreshRate),
                  onChosen: settings.setRefreshRate,
                  footer: _refreshRateFooter(settings.supportedRefreshRates),
                ),
              ),
            ),
          ),
          SettingsSwitchRow(
            title: 'Match phone',
            icon: Icons.brightness_auto_rounded,
            detail: 'Use Linen in light mode and Midnight in dark mode',
            value: settings.followSystemTheme,
            onChanged: settings.setFollowSystemTheme,
          ),
        ],
      ),
      const SettingsCaption('LAYOUT'),
      SettingsCard(
        children: [
          SettingsRow(
            title: 'Typography',
            icon: Icons.font_download_rounded,
            value: settings.fontFamily,
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => SettingsChoicePage<String>(
                  title: 'Typography',
                  options: [
                    for (final f in SettingsProvider.availableFonts) (f, f),
                  ],
                  selected: () => settings.fontFamily,
                  onChosen: settings.setFontFamily,
                ),
              ),
            ),
          ),
          SettingsChoiceRow<String>(
            title: 'Dock density',
            icon: Icons.space_bar_rounded,
            options: const [
              ('compact', 'Compact'),
              ('standard', 'Standard'),
              ('spacious', 'Spacious'),
            ],
            selected: settings.dockSize,
            onChanged: settings.setDockSize,
          ),
          SettingsChoiceRow<String>(
            title: 'Mini-player size',
            icon: Icons.music_note_rounded,
            options: const [('compact', 'Compact'), ('standard', 'Standard')],
            selected: settings.miniPlayerSize,
            onChanged: settings.setMiniPlayerSize,
          ),
          SettingsSwitchRow(
            title: 'Show splash screen',
            icon: Icons.hourglass_empty_rounded,
            value: settings.splashScreenEnabled,
            onChanged: settings.setSplashScreenEnabled,
          ),
        ],
      ),
    ];
  }

  static String _refreshRateFooter(List<int> rates) => rates.length < 2
      ? 'This screen offers one refresh rate, so nothing changes.'
      : 'Auto asks for the highest the screen offers (${rates.last} Hz). '
            'The phone can still lower it, for example in battery saver. '
            'Higher rates use more battery.';

  List<Widget> _playback(BuildContext context, SettingsProvider settings) {
    return [
      const SettingsCaption('PLAYER'),
      SettingsCard(
        children: [
          SettingsChoiceRow<String>(
            title: 'Player look',
            icon: Icons.blur_on_rounded,
            options: const [
              (PlayerLook.mesh, 'Mesh'),
              (PlayerLook.simple, 'Simple'),
              (PlayerLook.gradient, 'Gradient'),
              (PlayerLook.cover, 'Cover'),
            ],
            selected: PlayerLook.normalise(settings.playerLook),
            onChanged: settings.setPlayerLook,
          ),
        ],
      ),
      SettingsFooter(switch (PlayerLook.normalise(settings.playerLook)) {
        PlayerLook.simple => 'The cover itself, blurred, behind the player.',
        PlayerLook.gradient => 'Two colours from the cover, top to bottom.',
        PlayerLook.cover =>
          'The cover across the top, fading into the colours below.',
        _ => 'A soft field of colours taken from the cover.',
      }),
      const SizedBox(height: 4),
      SettingsCard(
        children: [
          SettingsSwitchRow(
            title: 'Haptics',
            icon: Icons.vibration_rounded,
            value: settings.hapticsEnabled,
            onChanged: settings.setHapticsEnabled,
          ),
          if (settings.hapticsEnabled)
            SettingsRow(
              title: 'Feel it',
              detail: 'A tick, a click and a thump',
              chevron: false,
              onTap: KuroHaptics.demo,
            ),
        ],
      ),
      const SettingsFooter(
        'A small tap when you press keys, switch tabs and scrub.',
      ),
      const SizedBox(height: 4),
      SettingsCard(
        children: [
          SettingsSwitchRow(
            title: 'Keep screen on for lyrics',
            icon: Icons.lyrics_outlined,
            detail: 'Hold the screen awake while lyrics play',
            value: settings.keepScreenOnLyrics,
            onChanged: settings.setKeepScreenOnLyrics,
          ),
          SettingsSwitchRow(
            title: 'Resume on headphones',
            icon: Icons.headphones_rounded,
            detail: 'Continue a paused song when headphones connect',
            value: settings.resumeOnHeadphones,
            onChanged: settings.setResumeOnHeadphones,
          ),
        ],
      ),
      const SettingsCaption('SOUND'),
      SettingsCard(
        children: [
          SettingsChoiceRow<String>(
            title: 'Stream quality',
            icon: Icons.high_quality_rounded,
            options: const [
              (StreamQuality.low, 'Low'),
              (StreamQuality.standard, 'Standard'),
              (StreamQuality.high, 'High'),
            ],
            selected: StreamQuality.normalise(settings.audioQuality),
            onChanged: settings.setAudioQuality,
          ),
          SettingsRow(
            title: 'Mobile data quality',
            icon: Icons.signal_cellular_alt_rounded,
            detail: 'Used on cellular instead of Wi-Fi',
            value: _mobileQualitySummary(settings.mobileAudioQuality),
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => SettingsChoicePage<String>(
                  title: 'Mobile data quality',
                  options: const [
                    (StreamQuality.low, 'Low (about 64 kbps)'),
                    (StreamQuality.standard, 'Standard (about 128 kbps)'),
                    (StreamQuality.high, 'High (best available)'),
                  ],
                  selected: () =>
                      StreamQuality.normalise(settings.mobileAudioQuality),
                  onChosen: settings.setMobileAudioQuality,
                  footer:
                      'Lower cellular quality saves data on the road without '
                      'changing how music plays on Wi-Fi.',
                ),
              ),
            ),
          ),
          SettingsSwitchRow(
            title: 'Prefer pure audio streams',
            icon: Icons.graphic_eq_rounded,
            detail:
                'Prioritize 160–256 kbps Opus/AAC ahead of fast-start muxed streams',
            value: settings.preferPureAudio,
            onChanged: settings.setPreferPureAudio,
          ),
          SettingsRow(
            title: 'Preferred audio codec',
            icon: Icons.memory_rounded,
            detail: 'Used when choosing among pure audio streams and downloads',
            value: settings.preferredAudioCodec == AudioCodecPreference.aac
                ? 'AAC (M4A)'
                : 'Opus (48 kHz)',
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => SettingsChoicePage<String>(
                  title: 'Preferred audio codec',
                  options: const [
                    (AudioCodecPreference.opus, 'Opus (48 kHz · highest detail per MB)'),
                    (AudioCodecPreference.aac, 'AAC (M4A · widest compatibility)'),
                  ],
                  selected: () => settings.preferredAudioCodec,
                  onChosen: settings.setPreferredAudioCodec,
                  footer:
                      'Opus delivers cleaner highs at 160–256 kbps (48 kHz) '
                      'and smaller offline files; AAC uses standard M4A.',
                ),
              ),
            ),
          ),
        ],
      ),
      SettingsFooter(
        '${switch (StreamQuality.normalise(settings.audioQuality)) {
          StreamQuality.low => 'About 64 kbps. Uses the least data.',
          StreamQuality.standard => 'About 128 kbps. Good for most songs.',
          _ => 'The best the song offers (up to 160–256 kbps Opus). Uses the most data.',
        }}\nOpus delivers higher detail per MB at 48 kHz; AAC offers wide '
        'hardware compatibility.',
      ),
      const SizedBox(height: 4),
      SettingsCard(
        children: [
          SettingsRow(
            title: 'Equalizer',
            icon: Icons.equalizer_rounded,
            detail: 'Five-band hardware EQ, pre-amp and saved profiles',
            onTap: () => CustomEqualizerSheet.show(context),
          ),
          SettingsSwitchRow(
            title: 'Volume normalization',
            icon: Icons.tune_rounded,
            detail:
                'Attenuate over-loud masters so volume stays even across tracks',
            value: context.select<PlayerProvider, bool>(
              (p) => p.volumeNormalization,
            ),
            onChanged: context.read<PlayerProvider>().setVolumeNormalization,
          ),
          SettingsSwitchRow(
            title: 'Show audio codec & bitrate',
            icon: Icons.insights_rounded,
            detail: 'Live signal-path pill beneath the player seek bar',
            value: settings.showAudioBadge,
            onChanged: settings.setShowAudioBadge,
          ),
          SettingsSwitchRow(
            title: 'Skip silence',
            icon: Icons.fast_forward_rounded,
            detail: 'Jump over quiet gaps in songs',
            value: context.select<PlayerProvider, bool>((p) => p.skipSilence),
            onChanged: context.read<PlayerProvider>().setSkipSilence,
          ),
          SettingsSwitchRow(
            title: 'Natural pitch with speed',
            icon: Icons.album_outlined,
            detail: 'Shift pitch naturally like tape when playback speed changes',
            value: context.select<PlayerProvider, bool>((p) => p.naturalPitch),
            onChanged: context.read<PlayerProvider>().setNaturalPitch,
          ),
          SettingsChoiceRow<int>(
            title: 'Fade between songs',
            icon: Icons.swap_horiz_rounded,
            options: [
              for (final s in SongFadeRules.choices)
                (s, SongFadeRules.label(s)),
            ],
            selected: context.select<PlayerProvider, int>(
              (p) => p.songFadeSeconds,
            ),
            onChanged: context.read<PlayerProvider>().setSongFadeSeconds,
          ),
        ],
      ),
      const SettingsCaption('SLEEP TIMER'),
      SettingsCard(
        children: [
          SettingsChoiceRow<int>(
            title: 'Sleep timer length',
            icon: Icons.bedtime_outlined,
            options: [
              (SleepTimerRules.endOfSong, 'End'),
              for (final m in SleepTimerRules.choices)
                (m, SleepTimerRules.shortLabel(m)),
            ],
            selected: context.select<PlayerProvider, int>(
              (p) => p.sleepDefaultMinutes,
            ),
            onChanged: context.read<PlayerProvider>().setSleepDefaultMinutes,
          ),
          SettingsSwitchRow(
            title: 'Fade out',
            icon: Icons.volume_down_rounded,
            detail: 'Lower the volume over the last 30 seconds',
            value: context.select<PlayerProvider, bool>((p) => p.sleepFadeOut),
            onChanged: context.read<PlayerProvider>().setSleepFadeOut,
          ),
        ],
      ),
      const SettingsFooter(
        'The length marked in the sleep timer sheet. Any other length is one '
        'tap away there, or choose a custom time.',
      ),
      const SettingsCaption("WHEN A SONG WON'T PLAY"),
      SettingsCard(
        children: [
          SettingsChoiceRow<bool>(
            title: 'Age-restricted songs',
            icon: Icons.explicit_outlined,
            options: const [(true, 'Play the video'), (false, 'Skip')],
            selected: context.select<PlayerProvider, bool>(
              (p) => p.ageAlternate,
            ),
            onChanged: context.read<PlayerProvider>().setAgeAlternate,
          ),
          SettingsSwitchRow(
            title: 'Playback alerts',
            icon: Icons.notifications_active_outlined,
            detail: 'Say when a song is skipped or switched',
            value: context.select<PlayerProvider, bool>(
              (p) => p.playbackAlerts,
            ),
            onChanged: context.read<PlayerProvider>().setPlaybackAlerts,
          ),
        ],
      ),
      const SettingsFooter(
        'Some songs need a signed-in adult account on YouTube. KURO can play '
        'the open video of the same song instead.',
      ),
      const SettingsCaption('QUEUE & FOCUS'),
      SettingsCard(
        children: [
          SettingsChoiceRow<String>(
            title: "Other apps' sound",
            icon: Icons.notifications_paused_outlined,
            options: const [
              (AudioFocusMode.duck, 'Duck volume'),
              (AudioFocusMode.pause, 'Pause music'),
            ],
            selected: context.select<PlayerProvider, String>(
              (p) => p.audioFocusMode,
            ),
            onChanged: context.read<PlayerProvider>().setAudioFocusMode,
          ),
          SettingsChoiceRow<int>(
            title: 'Pre-buffer upcoming songs',
            icon: Icons.bolt_rounded,
            options: const [
              (0, 'Off'),
              (1, '1'),
              (3, '3'),
              (5, '5'),
            ],
            selected: context.select<PlayerProvider, int>(
              (p) => p.prefetchAhead,
            ),
            onChanged: context.read<PlayerProvider>().setPrefetchAhead,
          ),
          SettingsSwitchRow(
            title: 'Ask before replacing queue',
            icon: Icons.playlist_play_rounded,
            detail: 'Prompt when tapping a song would wipe upcoming tracks',
            value: settings.confirmReplaceQueue,
            onChanged: settings.setConfirmReplaceQueue,
          ),
        ],
      ),
    ];
  }

  List<Widget> _radio(BuildContext context, SettingsProvider settings) {
    return [
      SettingsCard(
        children: [
          SettingsSwitchRow(
            title: 'Smart radio',
            icon: Icons.radio_rounded,
            detail: 'Keeps playing matching songs when the queue ends',
            value: settings.smartRadioEnabled,
            onChanged: (enabled) {
              settings.setSmartRadio(enabled);
              // Switching off also removes the songs radio added to the queue.
              if (!enabled) context.read<PlayerProvider>().stopRadio();
            },
          ),
          SettingsSwitchRow(
            title: 'Official artists only',
            icon: Icons.verified_rounded,
            detail: 'Radio skips uploads, covers and non-music',
            value: settings.radioOfficialOnly,
            onChanged: settings.setRadioOfficialOnly,
          ),
          SettingsSwitchRow(
            title: 'Taste recommendations',
            icon: Icons.auto_awesome_rounded,
            detail: 'Picks for you from the artists you play lately',
            value: settings.dynamicRecommendationsEnabled,
            onChanged: settings.setDynamicRecommendations,
          ),
          if (context.watch<LibraryProvider?>() case final library?)
            SettingsRow(
              title: 'Blocked artists & songs',
              icon: Icons.block_rounded,
              detail: 'Artists and songs KURO skips and hides',
              value: formatBlockedSummary(library),
              onTap: () => openBlockedContent(context),
            ),
        ],
      ),
      // Optional: signing in lets KURO use what YouTube Music recommends to
      // the account. A page without the account provider skips it.
      if (context.watch<YtAccountProvider?>() case final account?) ...[
        const SettingsCaption('ACCOUNT'),
        SettingsCard(
          children: [
            SettingsRow(
              title: 'YouTube Music',
              icon: Icons.account_circle_outlined,
              detail: account.signedIn
                  ? 'Signed in${account.info == null ? '' : ' as ${account.info!.name}'}. '
                        'Home also shows what YouTube Music picked for you.'
                  : 'Sign in for your own recommendations',
              value: account.signedIn
                  ? (account.info?.handle ?? 'Signed in')
                  : 'Not signed in',
              onTap: () => showYtAccountSheet(context),
            ),
            if (context.watch<AccountOptions?>() case final options?
                when account.signedIn) ...[
              SettingsSwitchRow(
                title: 'Age-restricted songs with my account',
                icon: Icons.explicit_outlined,
                detail:
                    'Play the song itself, asking YouTube as you. Reads only',
                value: options.ageWithAccount,
                onChanged: options.setAgeWithAccount,
              ),
              SettingsSwitchRow(
                title: 'Stream fallback with my account',
                icon: Icons.verified_user_outlined,
                detail:
                    'Try playing with your account when YouTube limits or blocks direct requests. Reads only',
                value: options.streamFallbackWithAccount,
                onChanged: options.setStreamFallbackWithAccount,
              ),
              SettingsSwitchRow(
                title: 'Use my YouTube history',
                icon: Icons.history_rounded,
                detail:
                    'What you played there helps pick artists and songs for you. Reads only',
                value: options.useHistory,
                onChanged: options.setUseHistory,
              ),
              SettingsSwitchRow(
                title: 'Send my likes to YouTube',
                icon: Icons.favorite_border_rounded,
                detail:
                    'Off: nothing in your account is ever changed. On: a song you like or un-like in KURO is liked or un-liked on YouTube Music too',
                value: options.sendLikes,
                onChanged: (on) {
                  options.setSendLikes(on);
                  LiquidGlassToast.show(
                    context,
                    message: on
                        ? 'Songs you like in KURO are now liked on YouTube Music too'
                        : 'Your YouTube account will not be changed',
                    icon: Icons.favorite_border_rounded,
                  );
                },
              ),
            ],
          ],
        ),
        if (account.signedIn)
          const SettingsFooter(
            'Your sign-in stays on this phone and goes only to YouTube. Nothing is shared with KURO or anyone else.',
          ),
      ],
    ];
  }

  List<Widget> _storage(BuildContext context, SettingsProvider settings) {
    return [
      SettingsCard(
        children: [
          SettingsRow(
            title: 'Downloads',
            icon: Icons.download_done_rounded,
            detail: 'See which playlist takes the room',
            value: _formatBytes(settings.downloadedSizeBytes),
            onTap: () => openPlaylistStorage(context),
          ),
          SettingsRow(
            title: 'Cached music',
            icon: Icons.pie_chart_rounded,
            detail: settings.cacheBudgetMB < 0
                ? '${_formatBytes(settings.streamCacheSizeBytes)} · caching off'
                : '${_formatBytes(settings.streamCacheSizeBytes)} of ${_budgetLabel(settings.cacheBudgetMB)}',
            trailing: FlatTextButton(
              label: 'Clear',
              color: context.kuro.danger,
              onTap: () => _confirmClear(context, settings),
            ),
          ),
          SettingsRow(
            title: 'Cache limit',
            icon: Icons.storage_rounded,
            value: _budgetLabel(settings.cacheBudgetMB),
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => SettingsChoicePage<int>(
                  title: 'Cache limit',
                  options: const [
                    (-1, 'Off'),
                    (500, '500 MB'),
                    (1024, '1.0 GB'),
                    (2048, '2.0 GB'),
                  ],
                  selected: () => settings.cacheBudgetMB,
                  onChosen: settings.setCacheBudgetMB,
                  footer:
                      'Off stops KURO from saving streamed songs to the cache. '
                      'Songs you explicitly download still save as normal.',
                ),
              ),
            ),
          ),
        ],
      ),
      const SettingsFooter(
        'KURO keeps songs you played on the phone so replays start faster and '
        'use less data. When the limit is reached, the least recently used '
        'ones go first. Downloads are never removed to make room, unless you '
        'set a storage limit for them below.',
      ),
      const SizedBox(height: 4),
      SettingsCard(
        children: [
          SettingsSwitchRow(
            title: 'Download over Wi-Fi only',
            icon: Icons.wifi_rounded,
            detail: 'Downloads and saving songs wait for Wi-Fi',
            value: settings.wifiOnlyDownloads,
            onChanged: settings.setWifiOnlyDownloads,
          ),
          SettingsChoiceRow<String>(
            title: 'Download quality',
            icon: Icons.high_quality_rounded,
            options: const [
              (DownloadQuality.sameAsStreaming, 'Auto'),
              (StreamQuality.low, 'Low'),
              (StreamQuality.standard, 'Standard'),
              (StreamQuality.high, 'High'),
            ],
            selected: settings.downloadQuality,
            onChanged: settings.setDownloadQuality,
          ),
          if (context.watch<LibraryProvider?>() case final library?)
            SettingsRow(
              title: 'Upgrade lower-quality downloads',
              icon: Icons.upgrade_rounded,
              detail:
                  'Re-download older muxed or low-bitrate tracks as pure Opus/AAC',
              onTap: () => _upgradeDownloads(context, library),
            ),
          SettingsRow(
            title: 'Storage limit for downloads',
            icon: Icons.sd_storage_rounded,
            detail:
                '${_formatBytes(settings.downloadedSizeBytes)} used'
                '${settings.downloadCapMB == 0 ? '' : ' of ${_budgetLabel(settings.downloadCapMB)}'}',
            value: settings.downloadCapMB == 0
                ? 'No limit'
                : _budgetLabel(settings.downloadCapMB),
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => SettingsChoicePage<int>(
                  title: 'Storage limit for downloads',
                  options: const [
                    (0, 'No limit'),
                    (1024, '1.0 GB'),
                    (2048, '2.0 GB'),
                    (5120, '5.0 GB'),
                    (10240, '10 GB'),
                    (20480, '20 GB'),
                  ],
                  selected: () => settings.downloadCapMB,
                  onChosen: settings.setDownloadCapMB,
                ),
              ),
            ),
          ),
          SettingsSwitchRow(
            title: 'Only while charging',
            icon: Icons.battery_charging_full_rounded,
            detail: 'Keep offline and most played wait for the charger',
            value: settings.chargingOnly,
            onChanged: settings.setChargingOnly,
          ),
          SettingsSwitchRow(
            title: 'Keep favourites offline',
            icon: Icons.favorite_border_rounded,
            detail: 'Download songs you like, on Wi-Fi, in the background',
            value: settings.keepFavorites,
            onChanged: settings.setKeepFavorites,
          ),
          SettingsRow(
            title: 'Download my most played',
            icon: Icons.trending_up_rounded,
            detail: 'On Wi-Fi, once a song has been played twice',
            value: settings.autoDownloadCount == 0
                ? 'Off'
                : '${settings.autoDownloadCount} songs',
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => SettingsChoicePage<int>(
                  title: 'Download my most played',
                  options: const [
                    (0, 'Off'),
                    (10, '10 songs'),
                    (25, '25 songs'),
                    (50, '50 songs'),
                    (100, '100 songs'),
                  ],
                  selected: () => settings.autoDownloadCount,
                  onChosen: settings.setAutoDownloadCount,
                ),
              ),
            ),
          ),
        ],
      ),
      const SettingsFooter(
        'Download quality: Auto uses your Stream quality (~64 kbps Low · ~1.5 MB, '
        '~128 kbps Standard · ~3.5 MB, ~160–256 kbps High Opus · ~4.5 MB per song); '
        'it only changes new or upgraded downloads. Favourites download before '
        'the most played. When the storage limit is passed, the downloads you '
        'play least go first, oldest first. Playlists kept offline and songs '
        'saved in the last day are never removed for it.',
      ),
      const SettingsCaption('BACKUP'),
      SettingsCard(
        children: [
          SettingsRow(
            title: 'Back up library',
            icon: Icons.ios_share_rounded,
            detail: 'Favourites, playlists, history and settings in one file',
            chevron: false,
            onTap: () => BackupActions.backUp(context, version: kuroVersion),
          ),
          SettingsRow(
            title: 'Restore backup',
            icon: Icons.settings_backup_restore_rounded,
            detail: 'Read a file made by Back up library',
            chevron: false,
            onTap: () => BackupActions.restore(context),
          ),
        ],
      ),
      const SettingsFooter(
        'Downloaded songs are not in the file; download them again on the new '
        'phone. The sign-in to YouTube Music is not saved either.',
      ),
      const SettingsCaption('PRIVACY'),
      SettingsCard(
        children: [
          SettingsSwitchRow(
            title: 'Pause listening history',
            icon: Icons.pause_circle_outline_rounded,
            detail:
                'Stop recording plays in Recently played, Wrapped and picks',
            value: settings.pauseListeningHistory,
            onChanged: settings.setPauseListeningHistory,
          ),
          SettingsRow(
            title: 'Clear listening history',
            icon: Icons.history_rounded,
            detail: 'Recently played and what your picks are made from',
            chevron: false,
            onTap: () => _confirmClearHistory(context),
          ),
          SettingsSwitchRow(
            title: 'Save search history',
            icon: Icons.manage_search_rounded,
            detail: 'Remember what you searched for on the Search tab',
            value: settings.saveSearchHistory,
            onChanged: settings.setSaveSearchHistory,
          ),
          SettingsRow(
            title: 'Clear search history',
            icon: Icons.search_off_rounded,
            detail: 'Forget saved search queries',
            chevron: false,
            onTap: () => _confirmClearSearches(context, settings),
          ),
        ],
      ),
      const SettingsCaption('DIAGNOSTICS'),
      SettingsCard(
        children: [
          SettingsRow(
            title: 'Debug console',
            icon: Icons.bug_report_outlined,
            detail: 'YouTube access, connection check and logs',
            onTap: () => DebugScreen.open(context),
          ),
        ],
      ),
    ];
  }

  /// Scans downloaded songs for older muxed or low-bitrate saves and queues
  /// pure high-bitrate replacements while keeping current files intact.
  Future<void> _upgradeDownloads(
    BuildContext context,
    LibraryProvider library,
  ) async {
    final overlay = Overlay.maybeOf(context);
    final upgradeable = await StorageService().findUpgradeableDownloads(
      library.downloadedSongs,
    );
    if (!context.mounted) return;
    if (upgradeable.isEmpty) {
      LiquidGlassToast.show(
        context,
        overlay: overlay,
        message: 'Downloads are already high-bitrate pure audio',
        icon: Icons.check_circle_outline_rounded,
      );
      return;
    }
    final noun = upgradeable.length == 1
        ? '1 download'
        : '${upgradeable.length} downloads';
    final sure = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text('Upgrade $noun?'),
        content: const Text(
          'KURO will download pure high-bitrate audio in the background. '
          'Your existing offline copies stay playable until each upgrade finishes.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialog).pop(false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialog).pop(true),
            child: const Text('Upgrade'),
          ),
        ],
      ),
    );
    if (sure != true || !context.mounted) return;
    final queued = DownloadQueue.shared.enqueueUpgrades(upgradeable);
    LiquidGlassToast.show(
      context,
      overlay: overlay,
      message: 'Upgrading $queued ${queued == 1 ? "song" : "songs"}',
      subtitle: 'Pure high-bitrate audio',
      icon: Icons.upgrade_rounded,
    );
  }

  /// Asks first, then forgets what was played.
  Future<void> _confirmClearHistory(BuildContext context) async {
    final library = context.read<LibraryProvider>();
    final sure = await _askSure(
      context,
      title: 'Clear listening history?',
      body:
          'Recently played goes, your week on the profile page starts '
          'again, and your picks start again from what you like and play '
          'next. Favourites and playlists stay.',
    );
    if (!sure) return;
    await library.clearHistory();
    if (context.mounted) {
      LiquidGlassToast.show(context, message: 'Listening history cleared');
    }
  }

  static Future<bool> _askSure(
    BuildContext context, {
    required String title,
    required String body,
  }) async {
    final sure = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text(title),
        content: Text(body),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialog).pop(false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialog).pop(true),
            child: const Text('Clear'),
          ),
        ],
      ),
    );
    return sure == true;
  }

  /// Asks first, then clears the cached songs. Downloads are left alone.
  Future<void> _confirmClear(
    BuildContext context,
    SettingsProvider settings,
  ) async {
    final sure = await _askSure(
      context,
      title: 'Clear cached music?',
      body:
          'Songs you downloaded stay. Cached songs load again the next time '
          'you play them.',
    );
    if (!sure) return;
    await settings.clearStreamCache();
    if (context.mounted) {
      LiquidGlassToast.show(context, message: 'Cached music cleared');
    }
  }

  Future<void> _confirmClearSearches(
    BuildContext context,
    SettingsProvider settings,
  ) async {
    final sure = await _askSure(
      context,
      title: 'Clear search history?',
      body: 'Recent searches on the Search tab will be removed.',
    );
    if (!sure) return;
    await settings.clearSearchHistory();
    if (context.mounted) {
      LiquidGlassToast.show(context, message: 'Search history cleared');
    }
  }

  static String _mobileQualitySummary(String quality) =>
      switch (StreamQuality.normalise(quality)) {
        StreamQuality.low => '64 kbps',
        StreamQuality.standard => '128 kbps',
        _ => 'Best',
      };

  static String _budgetLabel(int mb) {
    if (mb < 0) return 'Off';
    return switch (mb) {
      1024 => '1.0 GB',
      2048 => '2.0 GB',
      5120 => '5.0 GB',
      10240 => '10 GB',
      20480 => '20 GB',
      _ => '$mb MB',
    };
  }

  static String _formatBytes(int bytes) {
    if (bytes <= 0) return '0 MB';
    final mb = bytes / (1024 * 1024);
    if (mb < 1.0) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    return '${mb.toStringAsFixed(1)} MB';
  }
}

/// KURO Midnight and KURO Linen as two small previews that paint their own
/// colours; the chosen one is ringed and ticked.
class _ThemeCards extends StatelessWidget {
  const _ThemeCards({required this.settings});

  final SettingsProvider settings;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: List.generate(SettingsProvider.themeModes.length, (index) {
        final mode = SettingsProvider.themeModes[index];
        final isSelected = settings.effectiveThemeModeIndex == index;
        final onPreview = mode.isLight
            ? const Color(0xFF1A1918)
            : const Color(0xFFFFFFFF);
        return Expanded(
          child: Padding(
            padding: EdgeInsets.only(
              right: index == 0 ? 8 : 0,
              left: index == 1 ? 8 : 0,
            ),
            child: SettingsPress(
              onTap: () => settings.setThemeMode(index),
              child: Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: mode.background,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                    color: isSelected
                        ? context.kuro.ink
                        : (mode.isLight
                              ? const Color(0x1F000000)
                              : const Color(0x1FFFFFFF)),
                    width: isSelected ? 2 : 1,
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Icon(
                          mode.isLight
                              ? Icons.light_mode_rounded
                              : Icons.dark_mode_rounded,
                          color: onPreview,
                          size: 22,
                        ),
                        if (isSelected)
                          Icon(
                            Icons.check_circle_rounded,
                            size: 22,
                            color: onPreview,
                          ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    Text(
                      mode.name,
                      style: TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 14,
                        color: onPreview,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      mode.isLight ? 'Neutral light gray' : 'Pure black dark',
                      style: TextStyle(
                        fontSize: 11,
                        color: mode.isLight
                            ? const Color(0xFF6B6660)
                            : const Color(0x8AFFFFFF),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      }),
    );
  }
}

/// The accent swatches. Each paints its own colour.
class _AccentColors extends StatelessWidget {
  const _AccentColors({required this.settings});

  final SettingsProvider settings;

  @override
  Widget build(BuildContext context) {
    final kuro = context.kuro;
    return SettingsCard(
      padding: const EdgeInsets.all(16),
      children: [
        Wrap(
          spacing: 12,
          runSpacing: 12,
          children: [
            for (final entry in SettingsProvider.accentColors.asMap().entries)
              if (settings.isLightMode ||
                  entry.key < SettingsProvider.darkAccentCount)
                SettingsPress(
                  onTap: () => settings.setAccentColor(entry.key),
                  child: Tooltip(
                    message: entry.value.name,
                    child: Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(
                        color: entry.value.primary,
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: settings.effectiveAccentColorIndex == entry.key
                              ? kuro.ink
                              : kuro.divider,
                          width: settings.effectiveAccentColorIndex == entry.key
                              ? 2.5
                              : 0.8,
                        ),
                      ),
                      child: settings.effectiveAccentColorIndex == entry.key
                          ? Center(
                              child: Icon(
                                Icons.check,
                                size: 18,
                                color:
                                    entry.value.primary.computeLuminance() > 0.4
                                    ? const Color(0xFF000000)
                                    : const Color(0xFFFFFFFF),
                              ),
                            )
                          : null,
                    ),
                  ),
                ),
          ],
        ),
      ],
    );
  }
}
