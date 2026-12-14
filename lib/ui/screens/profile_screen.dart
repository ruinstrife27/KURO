import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../models/followed_artist.dart';
import '../../models/onboarding_profile.dart';
import '../../models/playlist_model.dart';
import '../../providers/home_feed_provider.dart';
import '../../providers/library_provider.dart';
import '../../providers/player_provider.dart';
import '../../providers/profile_provider.dart';
import '../../services/artist_details_filler.dart';
import '../../services/artist_key.dart';
import '../../services/artist_pick_service.dart';
import '../../services/home_extras_rules.dart';
import '../../services/storage_service.dart';
import '../../services/wrapped_artist_resolver.dart';
import '../../services/yt_account.dart';
import '../account/account_profile_card.dart';
import '../account/account_sheet.dart';
import '../../theme/kuro_colors.dart';
import '../../theme/color_palette.dart';
import '../artist/artist_header.dart';
import '../glass/glass_kit.dart';
import '../widgets/bouncing_widget.dart';
import '../profile/image_crop_screen.dart';
import '../profile/profile_insights.dart';
import '../profile/profile_habits.dart';
import '../profile/profile_parts.dart';
import '../profile/recap_screen.dart';
import '../profile/wrapped_poster_card.dart';
import '../profile/wrapped_stage.dart';
import '../profile/wrapped_story_screen.dart';
import '../settings/settings_widgets.dart';
import '../widgets/liquid_glass_toast.dart';
import 'artist_screen.dart';
import 'playlist_detail_screen.dart';
import 'settings_screen.dart';

/// How tall the banner is when the page is at the top.
double _headerHeight(Size screen) => (screen.height * 0.4).clamp(280.0, 380.0);

/// The banner's shape, width over height, on a screen of this [screen] size.
double _bannerAspect(Size screen) => screen.width / _headerHeight(screen);

const _months = [
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'May',
  'Jun',
  'Jul',
  'Aug',
  'Sep',
  'Oct',
  'Nov',
  'Dec',
];

/// The listener's page, opened from Home: a name, their week in numbers, the
/// artists they follow, shortcuts to their music and their taste. Everything
/// here stays on the phone.
class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key, this.detailsFiller, this.signIn});

  /// Opens Google's sign-in page; a test passes its own.
  final Future<bool> Function(BuildContext context)? signIn;

  /// Finds the portraits of followed artists and of the top artist; a test
  /// passes its own.
  final ArtistDetailsFiller? detailsFiller;

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  OnboardingProfile _taste = OnboardingProfile.empty;
  bool _editingArtists = false;
  late final ArtistDetailsFiller _filler =
      widget.detailsFiller ?? ArtistDetailsFiller();

  /// The colour taken from the banner picture, once read.
  Color? _tint;
  String? _tintFor;

  /// Reads the banner's colour once per picture.
  Future<void> _readTint(String? path) async {
    if (path == _tintFor) return;
    _tintFor = path;
    if (path == null) {
      if (_tint != null) setState(() => _tint = null);
      return;
    }
    final isLight = Theme.of(context).brightness == Brightness.light;
    final color = await DynamicPalette.tintOfFile(path, isLight: isLight);
    if (mounted && _tintFor == path) setState(() => _tint = color);
  }

  /// The optional Google sign-in for YouTube Music.
  Future<void> _accountSheet() =>
      showYtAccountSheet(context, signIn: widget.signIn);

  /// The one menu behind the button on the banner: name, photo and banner.
  Future<void> _profileMenu(ProfileProvider profile) async {
    final choice = await showGlassSheet<String>(
      context,
      title: 'Edit profile',
      builder: (sheet) {
        final kuro = sheet.kuro;
        Widget tile(
          String key,
          IconData icon,
          String label, {
          bool danger = false,
        }) {
          return ListTile(
            leading: Icon(icon, color: danger ? kuro.danger : kuro.ink),
            title: Text(
              label,
              style: TextStyle(
                fontWeight: FontWeight.w700,
                color: danger ? kuro.danger : kuro.ink,
              ),
            ),
            onTap: () => Navigator.of(sheet).pop(key),
          );
        }

        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            tile(
              'name',
              Icons.edit_rounded,
              profile.name.isEmpty ? 'Add your name' : 'Change name',
            ),
            tile(
              'photo',
              Icons.account_circle_outlined,
              profile.picturePath == null ? 'Add photo' : 'Change photo',
            ),
            tile(
              'banner',
              Icons.panorama_outlined,
              profile.bannerPath == null ? 'Add banner' : 'Change banner',
            ),
            if (profile.picturePath != null)
              tile(
                'removePhoto',
                Icons.person_remove_outlined,
                'Remove photo',
                danger: true,
              ),
            if (profile.bannerPath != null)
              tile(
                'removeBanner',
                Icons.hide_image_outlined,
                'Remove banner',
                danger: true,
              ),
          ],
        );
      },
    );
    if (!mounted) return;
    switch (choice) {
      case 'name':
        await _rename(profile);
      case 'photo':
        await _changePhoto(profile);
      case 'banner':
        await _changeBanner(profile);
      case 'removePhoto':
        await profile.removePicture();
      case 'removeBanner':
        await profile.removeBanner();
    }
  }

  Future<void> _changeBanner(ProfileProvider profile) async {
    final navigator = Navigator.of(context);
    // Framed in the shape the banner is shown in, so what is seen is what shows.
    final aspect = _bannerAspect(MediaQuery.sizeOf(context));
    try {
      await profile.changeBanner(
        crop: (path) => cropPhoto(
          navigator,
          path,
          aspectRatio: aspect,
          title: 'Crop banner',
        ),
      );
    } catch (_) {
      if (!mounted) return;
      LiquidGlassToast.show(
        context,
        message: 'Could not open your photos',
        subtitle: 'Check that KURO may read photos, then try again',
        icon: Icons.photo_library_outlined,
      );
    }
  }

  /// The top artist's details when they are not an artist the listener follows.
  ArtistCardDetails _topLookup = ArtistCardDetails.none;
  String? _topLookupFor;
  Map<String, String> _artistImages = const {};
  late final WrappedArtistResolver _wrappedResolver = WrappedArtistResolver(
    filler: _filler,
  );

  @override
  void initState() {
    super.initState();
    unawaited(WrappedShaderStage.warmUp());
    unawaited(StorageService().warmLocalCacheIndex());
    unawaited(_readTaste());
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_loadArtistDetails());
    });
  }

  /// Fills in the followed artists saved without a portrait, then the top
  /// artists for "This week" and Year Wrapped.
  Future<void> _loadArtistDetails() async {
    final library = context.read<LibraryProvider>();
    await library.completeFollowedArtists(_filler);
    if (!mounted) return;
    final top = library.thisWeek.topArtist;
    if (top != null && top.isNotEmpty) {
      final key = primaryArtistKey(top);
      if (!(_followedMatch(library.followedArtists, top)?.hasImage ?? false) &&
          _topLookupFor != key) {
        _topLookupFor = key;
        final found = await _filler.byName(top);
        if (mounted) setState(() => _topLookup = found);
      }
    }
    if (!mounted) return;
    final names = <String>[
      for (final a in library.thisWeek.topArtists) a.name,
      for (final a in library.currentWrapped.topArtists) a.name,
    ];
    if (names.isEmpty) return;
    final resolved = await _wrappedResolver.resolveForNames(
      names,
      followed: library.followedArtists,
    );
    if (!mounted || resolved.isEmpty) return;
    library.rememberArtistPortraits(resolved);
    setState(() {
      _artistImages = {
        for (final e in resolved.entries)
          if (e.value.hasPhoto) e.key: e.value.photoUrl!,
      };
    });
  }

  /// The followed artist with this name, if any.
  FollowedArtist? _followedMatch(List<FollowedArtist> artists, String name) {
    final key = primaryArtistKey(name);
    for (final a in artists) {
      if (primaryArtistKey(a.name) == key) return a;
    }
    return null;
  }

  Future<void> _changePhoto(ProfileProvider profile) async {
    final navigator = Navigator.of(context);
    try {
      await profile.changePicture(
        crop: (path) => cropPhoto(
          navigator,
          path,
          aspectRatio: 1,
          circle: true,
          title: 'Crop photo',
        ),
      );
    } catch (_) {
      if (!mounted) return;
      LiquidGlassToast.show(
        context,
        message: 'Could not open your photos',
        subtitle: 'Check that KURO may read photos, then try again',
        icon: Icons.photo_library_outlined,
      );
    }
  }

  Future<void> _readTaste() async {
    final taste = await StorageService().loadOnboardingProfile();
    if (mounted) setState(() => _taste = taste);
  }

  Future<void> _rename(ProfileProvider profile) async {
    final name = await showEditNameSheet(context, current: profile.name);
    if (name == null) return;
    await profile.setName(name);
  }

  Future<void> _editTaste() async {
    final saved = await showEditTasteSheet(context);
    if (saved != true || !mounted) return;
    await _readTaste();
    if (!mounted) return;
    // Home is made from the taste, so it is made again.
    unawaited(context.read<HomeFeedProvider>().load());
    LiquidGlassToast.show(
      context,
      message: 'Taste saved',
      subtitle: 'Home will follow it',
      icon: Icons.check_circle_rounded,
    );
  }

  void _unfollow(LibraryProvider library, FollowedArtist artist) {
    unawaited(library.toggleFollow(artist));
    LiquidGlassToast.show(
      context,
      message: 'Unfollowed',
      subtitle: artist.name,
      icon: Icons.person_remove_rounded,
      actionLabel: 'Undo',
      onAction: () => unawaited(library.toggleFollow(artist)),
      duration: const Duration(seconds: 5),
    );
  }

  void _openList(PlaylistModel playlist) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => PlaylistDetailScreen(playlist: playlist),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final kuro = context.kuro;
    final profile = context.watch<ProfileProvider>();
    final library = context.watch<LibraryProvider>();
    final artists = library.followedArtists;
    final since = profile.since;
    final bannerPath = profile.bannerPath;
    if (bannerPath != _tintFor) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_readTint(bannerPath));
      });
    }
    final top = library.thisWeek.topArtist;
    final topFollowed = top == null ? null : _followedMatch(artists, top);
    final weekImages = <String, String>{
      for (final e in library.artistPortraits.entries)
        if (e.value.hasPhoto) e.key: e.value.photoUrl!,
      ..._artistImages,
      for (final f in artists)
        if (f.hasImage) primaryArtistKey(f.name): f.imageUrl!,
    };
    final wrapped = library.currentWrapped;
    final topPhoto = (topFollowed?.hasImage ?? false)
        ? topFollowed!.imageUrl
        : (_topLookup.photoUrl ??
              (top == null ? null : weekImages[primaryArtistKey(top)]));
    final topAudience = topFollowed?.audience ?? _topLookup.audience;

    final children = <Widget>[
      // Who: the round photo; the menu on the banner changes everything.
      Padding(
        padding: const EdgeInsets.fromLTRB(4, 4, 4, 8),
        child: Align(
          alignment: Alignment.centerLeft,
          child: Semantics(
            button: true,
            label: 'Edit profile',
            child: ExcludeSemantics(
              child: BouncingWidget(
                onTap: () => _profileMenu(profile),
                scaleFactor: 0.96,
                child: ProfileAvatar(
                  initial: profile.initial,
                  imagePath: profile.picturePath,
                ),
              ),
            ),
          ),
        ),
      ),

      // The week.
      const SettingsCaption('THIS WEEK'),
      WeekStatsRow(
        week: library.thisWeek,
        topArtistPhoto: topPhoto,
        topArtistAudience: topAudience,
      ),
      if (!library.thisWeek.isEmpty) ...[
        WeekChart(
          minutes: library.weekMinutes,
          streak: library.listeningStreak,
          todayWeekday: DateTime.now().weekday,
        ),
        TopArtistsList(
          artists: library.thisWeek.topArtists,
          artistImages: weekImages,
        ),
      ],
      if (wrapped.hasEnoughForBanner)
        Padding(
          padding: const EdgeInsets.only(top: 18),
          child: Builder(
            builder: (cardContext) => WrappedLaunchCard(
              key: const ValueKey('profile_wrapped_card'),
              summary: wrapped,
              headline: wrapped.isRolling
                  ? 'Your Year in Sound'
                  : 'Your ${wrapped.year} in Sound',
              subtitle:
                  '${listenTimeText(wrapped.minutes * 60)} · ${wrapped.persona.title}',
              accent: kuro.accent,
              onTap: () => Navigator.of(context).push(
                WrappedStoryScreen.route(
                  initialYear: wrapped.year,
                  sourceRect: WrappedStoryScreen.rectForContext(cardContext),
                ),
              ),
            ),
          ),
        )
      else if (!wrapped.isEmpty)
        Padding(
          padding: const EdgeInsets.only(top: 18),
          child: WrappedLaunchCard(
            key: const ValueKey('profile_wrapped_warming_up'),
            summary: wrapped,
            badgeOverride: 'WARMING UP',
            headline: 'Your ${wrapped.year} Wrapped',
            subtitle:
                '${wrapped.plays}/5 songs played · Play a little more to unlock your story',
            ctaLabel: '${wrapped.plays.clamp(0, 5)}/5',
            warmingUp: true,
            progressFraction: math.max(
              wrapped.plays / 5,
              wrapped.minutes / 10,
            ),
            accent: kuro.accent,
            onTap: () => LiquidGlassToast.show(
              context,
              message: 'Your Wrapped is warming up',
              subtitle: 'Play at least 5 songs or 10 minutes to unlock',
            ),
          ),
        ),
      if (!library.recap.isEmpty)
        Padding(
          padding: const EdgeInsets.only(top: 12),
          child: SettingsCard(
            children: [
              SettingsRow(
                key: const ValueKey('profile_recap_row'),
                title: 'Your recap',
                icon: Icons.insights_rounded,
                detail: 'Full breakdown & monthly chart',
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(builder: (_) => const RecapScreen()),
                ),
              ),
            ],
          ),
        ),
      TopSongsList(
        songs: library.topPlayed(5),
        playsOf: library.playCount,
        onPlay: (song) => context.read<PlayerProvider>().playSong(
          song,
          newQueue: library.topPlayed(5),
          label: 'Most played',
        ),
      ),
      TopSongsByMonth(
        habits: library.habits,
        onPlay: (song, month) => context.read<PlayerProvider>().playSong(
          song,
          newQueue: month,
          label: 'Top songs of the month',
        ),
      ),
      if (!library.thisWeek.isEmpty) ListeningClock(habits: library.habits),

      // Followed artists.
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 22, 0, 0),
        child: Row(
          children: [
            Expanded(
              child: Text(
                artists.isEmpty
                    ? 'FOLLOWED ARTISTS'
                    : 'FOLLOWED ARTISTS · ${artists.length}',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.6,
                  color: kuro.inkMuted,
                ),
              ),
            ),
            if (artists.isNotEmpty)
              FlatTextButton(
                label: _editingArtists ? 'Done' : 'Edit',
                onTap: () => setState(() => _editingArtists = !_editingArtists),
              ),
          ],
        ),
      ),
      if (artists.isEmpty)
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
          child: Text(
            'Follow an artist from their page and they show up here. Artists you follow shape your Home.',
            style: TextStyle(fontSize: 15, height: 1.35, color: kuro.inkMuted),
          ),
        )
      else
        FollowedArtistsGrid(
          artists: artists,
          editing: _editingArtists,
          onOpen: (artist) => openArtist(
            context,
            browseId: artist.browseId,
            name: artist.name,
            imageUrl: artist.imageUrl,
          ),
          onUnfollow: (artist) => _unfollow(library, artist),
        ),

      // Their music.
      const SettingsCaption('YOUR MUSIC'),
      SettingsCard(
        children: [
          SettingsRow(
            title: 'Favorites',
            icon: Icons.favorite_border_rounded,
            value: HomeExtrasRules.songCount(library.favorites.length),
            onTap: () => _openList(
              PlaylistModel(
                id: 'favorites_all',
                title: 'Favorites',
                description: 'All your favorited songs',
                songs: library.favorites,
              ),
            ),
          ),
          SettingsRow(
            title: 'Downloads',
            icon: Icons.download_done_rounded,
            value: HomeExtrasRules.songCount(library.downloadedSongs.length),
            onTap: () => _openList(
              PlaylistModel(
                id: 'downloads_all',
                title: 'Downloads',
                description: 'Saved on this device',
                songs: library.downloadedSongs,
              ),
            ),
          ),
          SettingsRow(
            title: 'Recently played',
            icon: Icons.history_rounded,
            value: HomeExtrasRules.songCount(library.history.length),
            onTap: () => _openList(
              PlaylistModel(
                id: 'history_all',
                title: 'Recently played',
                description: 'What you listened to lately',
                songs: library.history,
              ),
            ),
          ),
        ],
      ),

      // The signed-in Google account, with its library sync.
      if (context.watch<YtAccountProvider>().signedIn) ...[
        const SettingsCaption('YOUTUBE MUSIC'),
        AccountProfileCard(onOpenAccount: _accountSheet),
      ],

      // Taste and settings.
      const SettingsCaption('YOU'),
      SettingsCard(
        children: [
          SettingsRow(
            title: 'Your taste',
            icon: Icons.auto_awesome_outlined,
            detail: tasteSummary(_taste),
            onTap: _editTaste,
          ),
          if (!context.watch<YtAccountProvider>().signedIn)
            SettingsRow(
              title: 'YouTube Music',
              icon: Icons.account_circle_outlined,
              detail: 'Sign in to bring your library here',
              onTap: _accountSheet,
            ),
          SettingsRow(
            title: 'Settings',
            icon: Icons.tune_rounded,
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(builder: (_) => const SettingsScreen()),
            ),
          ),
        ],
      ),
      const SettingsFooter(
        'Your name, photo, week and taste stay on this phone.',
      ),
    ];

    final theme = Theme.of(context);
    final background = theme.scaffoldBackgroundColor;
    final tint =
        _tint ?? Color.alphaBlend(kuro.accent.withOpacity(0.18), background);
    final expanded = _headerHeight(MediaQuery.sizeOf(context));

    return Scaffold(
      backgroundColor: background,
      body: CustomScrollView(
        physics: const AlwaysScrollableScrollPhysics(
          parent: BouncingScrollPhysics(),
        ),
        slivers: [
          SliverPersistentHeader(
            pinned: true,
            delegate: ArtistHeaderDelegate(
              name: profile.displayName,
              imagePath: profile.bannerPath,
              audience: since == null
                  ? null
                  : 'Listening since ${_months[since.month - 1]} ${since.year}',
              expandedHeight: expanded,
              topInset: MediaQuery.paddingOf(context).top,
              tint: tint,
              background: background,
              textPrimary: kuro.ink,
              nameColor: bannerPath == null ? kuro.ink : Colors.white,
              audienceColor: bannerPath == null
                  ? kuro.inkMuted
                  : Colors.white70,
              onAction: () => _profileMenu(profile),
              actionLabel: 'Edit profile',
            ),
          ),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 80),
            sliver: SliverList(delegate: SliverChildListDelegate(children)),
          ),
        ],
      ),
    );
  }
}
