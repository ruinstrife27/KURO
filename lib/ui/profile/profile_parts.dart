import 'dart:io';

import 'package:flutter/material.dart';

import '../../models/followed_artist.dart';
import '../../models/listening_stats.dart';
import '../../models/onboarding_profile.dart';
import '../../services/genre_catalog.dart';
import '../../services/onboarding_rules.dart';
import '../../services/storage_service.dart';
import '../../theme/kuro_colors.dart';
import '../glass/glass_kit.dart';
import '../onboarding/genre_step.dart';
import '../widgets/bouncing_widget.dart';
import '../widgets/kuro_image.dart';

/// The round picture of the listener: their own photo when they chose one, else
/// the first letter of their name, or a plain person mark while they have none.
class ProfileAvatar extends StatelessWidget {
  const ProfileAvatar({
    super.key,
    required this.initial,
    this.size = 84,
    this.imagePath,
  });

  final String initial;
  final double size;

  /// A photo kept on the phone; the letter shows if it cannot be read.
  final String? imagePath;

  @override
  Widget build(BuildContext context) {
    final kuro = context.kuro;
    final letter = initial.isEmpty
        ? Icon(Icons.person_rounded, size: size * 0.5, color: kuro.inkSecondary)
        : Text(
            initial,
            style: TextStyle(
              fontSize: size * 0.42,
              fontWeight: FontWeight.w800,
              color: kuro.ink,
            ),
          );
    final path = imagePath;
    final pixels = (size * MediaQuery.devicePixelRatioOf(context)).ceil();
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: kuro.tint(0.10),
        border: Border.all(color: kuro.glassRim, width: 0.8),
      ),
      child: path == null || path.isEmpty
          ? letter
          : Image(
              key: ValueKey(path),
              image: ResizeImage(FileImage(File(path)), width: pixels),
              width: size,
              height: size,
              fit: BoxFit.cover,
              gaplessPlayback: true,
              excludeFromSemantics: true,
              errorBuilder: (_, _, _) => Center(child: letter),
            ),
    );
  }
}

/// A listening time as words: "45 min", "2 h 5 min", "Under a minute".
String listenTimeText(int seconds) {
  final minutes = (seconds / 60).round();
  if (minutes < 1) return 'Under a minute';
  if (minutes < 60) return '$minutes min';
  final h = minutes ~/ 60;
  final m = minutes % 60;
  return m == 0 ? '$h h' : '$h h $m min';
}

/// This week in three figures: songs, minutes and the artist listened to most.
class WeekStatsRow extends StatelessWidget {
  const WeekStatsRow({
    super.key,
    required this.week,
    this.topArtistPhoto,
    this.topArtistAudience,
  });

  final WeekSummary week;

  /// The portrait and audience of the top artist, once known.
  final String? topArtistPhoto;
  final String? topArtistAudience;

  @override
  Widget build(BuildContext context) {
    final kuro = context.kuro;
    if (week.isEmpty) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
        child: Text(
          'Play something and your week shows up here.',
          style: TextStyle(fontSize: 15, color: kuro.inkMuted),
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: _Figure(
              value: '${week.plays}',
              label: week.plays == 1 ? 'Song' : 'Songs',
            ),
          ),
          Expanded(
            child: _Figure(
              value: '${week.minutes}',
              label: week.minutes == 1 ? 'Minute' : 'Minutes',
            ),
          ),
          Expanded(
            flex: 2,
            child: _TopArtist(
              name: week.topArtist,
              plays: week.topArtistPlays,
              seconds: week.topArtistSeconds,
              photoUrl: topArtistPhoto,
              audience: topArtistAudience,
            ),
          ),
        ],
      ),
    );
  }
}

/// The artist played most: their portrait beside the name, how often this week
/// and how many people listen to them.
class _TopArtist extends StatelessWidget {
  const _TopArtist({
    required this.name,
    required this.plays,
    this.seconds = 0,
    this.photoUrl,
    this.audience,
  });

  final String? name;
  final int plays;

  /// How long they were listened to; shown instead of the plays when known.
  final int seconds;
  final String? photoUrl;
  final String? audience;

  @override
  Widget build(BuildContext context) {
    final kuro = context.kuro;
    final artist = name;
    if (artist == null || artist.isEmpty) {
      return const _Figure(value: '-', label: 'Top artist', small: true);
    }
    const portrait = 52.0;
    final url = photoUrl;
    final notes = [
      if (seconds > 0)
        listenTimeText(seconds)
      else if (plays > 0)
        plays == 1 ? '1 play' : '$plays plays',
      if (audience != null && audience!.isNotEmpty) audience!,
    ];
    return Semantics(
      label: 'Top artist, $artist${notes.isEmpty ? '' : ', ${notes.join(', ')}'}',
      child: ExcludeSemantics(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              key: const ValueKey('top_artist_portrait'),
              width: portrait,
              height: portrait,
              child: ClipOval(
                child: url == null || url.isEmpty
                    ? ColoredBox(
                        color: kuro.tint(0.10),
                        child: Center(
                          child: Text(
                            artist.characters.first.toUpperCase(),
                            style: TextStyle(
                              fontSize: 22,
                              fontWeight: FontWeight.w800,
                              color: kuro.ink,
                            ),
                          ),
                        ),
                      )
                    : KuroImage(
                        url,
                        width: portrait,
                        height: portrait,
                        fallback: ColoredBox(color: kuro.tint(0.10)),
                      ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    artist,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 19,
                      height: 1.15,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.6,
                      color: kuro.ink,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Top artist',
                    style: TextStyle(fontSize: 14, color: kuro.inkMuted),
                  ),
                  for (final note in notes)
                    Text(
                      note,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 13, color: kuro.inkMuted),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Figure extends StatelessWidget {
  const _Figure({required this.value, required this.label, this.small = false});

  final String value;
  final String label;
  final bool small;

  @override
  Widget build(BuildContext context) {
    final kuro = context.kuro;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          value,
          maxLines: small ? 2 : 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: small ? 20 : 30,
            height: small ? 1.15 : 1.1,
            fontWeight: FontWeight.w800,
            letterSpacing: -0.8,
            color: kuro.ink,
          ),
        ),
        const SizedBox(height: 4),
        Text(label, style: TextStyle(fontSize: 14, color: kuro.inkMuted)),
      ],
    );
  }
}

/// The artists the listener follows as round portraits, three to a row. In
/// [editing] a tap stops following; otherwise it opens the artist.
class FollowedArtistsGrid extends StatelessWidget {
  const FollowedArtistsGrid({
    super.key,
    required this.artists,
    required this.editing,
    required this.onOpen,
    required this.onUnfollow,
  });

  final List<FollowedArtist> artists;
  final bool editing;
  final void Function(FollowedArtist artist) onOpen;
  final void Function(FollowedArtist artist) onUnfollow;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      child: GridView.count(
        crossAxisCount: 3,
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        mainAxisSpacing: 14,
        crossAxisSpacing: 12,
        childAspectRatio: 0.72,
        children: [
          for (final artist in artists)
            _ArtistTile(
              key: ValueKey('followed_${artist.browseId}'),
              artist: artist,
              editing: editing,
              onTap: () => editing ? onUnfollow(artist) : onOpen(artist),
            ),
        ],
      ),
    );
  }
}

class _ArtistTile extends StatelessWidget {
  const _ArtistTile({
    super.key,
    required this.artist,
    required this.editing,
    required this.onTap,
  });

  final FollowedArtist artist;
  final bool editing;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final kuro = context.kuro;
    final url = artist.imageUrl;
    // "68.1M monthly listeners" is too long for a third of the screen.
    final audience = artist.audience?.replaceFirst(' monthly', '');
    final initial = artist.name.isEmpty
        ? ''
        : artist.name.characters.first.toUpperCase();
    return Semantics(
      button: true,
      label: editing ? 'Unfollow ${artist.name}' : artist.name,
      child: ExcludeSemantics(
        child: BouncingWidget(
          onTap: onTap,
          scaleFactor: 0.96,
          child: Column(
            children: [
              Expanded(
                child: AspectRatio(
                  aspectRatio: 1,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      ClipOval(
                        child: url == null || url.isEmpty
                            ? ColoredBox(
                                color: kuro.tint(0.10),
                                child: Center(
                                  child: Text(
                                    initial,
                                    style: TextStyle(
                                      fontSize: 28,
                                      fontWeight: FontWeight.w800,
                                      color: kuro.ink,
                                    ),
                                  ),
                                ),
                              )
                            : KuroImage(
                                url,
                                fallback: ColoredBox(color: kuro.tint(0.10)),
                              ),
                      ),
                      if (editing)
                        Align(
                          alignment: Alignment.topRight,
                          child: Container(
                            width: 26,
                            height: 26,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: kuro.danger,
                            ),
                            child: Icon(
                              Icons.remove_rounded,
                              size: 18,
                              color: kuro.background,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                artist.name,
                maxLines: 2,
                textAlign: TextAlign.center,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 14,
                  height: 1.15,
                  fontWeight: FontWeight.w600,
                  color: kuro.ink,
                ),
              ),
              if (audience != null && audience.isNotEmpty)
                Text(
                  audience,
                  maxLines: 1,
                  textAlign: TextAlign.center,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12, height: 1.2, color: kuro.inkMuted),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Asks for a name. Gives back what was typed (possibly empty, which clears
/// the name), or null when the sheet was closed.
Future<String?> showEditNameSheet(
  BuildContext context, {
  required String current,
}) {
  return showGlassSheet<String>(
    context,
    title: 'Your name',
    builder: (_) => _NameSheet(current: current),
  );
}

class _NameSheet extends StatefulWidget {
  const _NameSheet({required this.current});

  final String current;

  @override
  State<_NameSheet> createState() => _NameSheetState();
}

class _NameSheetState extends State<_NameSheet> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.current,
  );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 0, 4, 10),
            child: Text(
              'Only on this phone. Nothing is sent anywhere.',
              style: TextStyle(fontSize: 14, color: context.kuro.inkMuted),
            ),
          ),
          TextField(
            controller: _controller,
            autofocus: true,
            maxLength: 24,
            textCapitalization: TextCapitalization.words,
            textInputAction: TextInputAction.done,
            onSubmitted: (value) => Navigator.of(context).pop(value),
            decoration: const InputDecoration(
              hintText: 'What should KURO call you?',
              counterText: '',
            ),
          ),
          const SizedBox(height: 14),
          GlassButton(
            label: 'Save',
            primary: true,
            expand: true,
            onTap: () => Navigator.of(context).pop(_controller.text),
          ),
          const SizedBox(height: 8),
        ],
      ),
    );
  }
}

/// A line that sums up the genres, for the taste row.
String tasteSummary(OnboardingProfile profile) {
  if (profile.genres.isEmpty) return 'Not set yet';
  const shown = 3;
  final first = profile.genres.take(shown).join(', ');
  final more = profile.genres.length - shown;
  return more > 0 ? '$first and $more more' : first;
}

/// Lets the listener change the genres picked in the introduction. Saves them
/// and gives back true; null when closed without saving. The artists and
/// moments picked then are kept as they were.
Future<bool?> showEditTasteSheet(BuildContext context) {
  return showGlassSheet<bool>(
    context,
    title: 'Your taste',
    builder: (_) => const _TasteSheet(),
  );
}

class _TasteSheet extends StatefulWidget {
  const _TasteSheet();

  @override
  State<_TasteSheet> createState() => _TasteSheetState();
}

class _TasteSheetState extends State<_TasteSheet> {
  OnboardingProfile? _saved;
  final _genres = <String>{};
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _read();
  }

  Future<void> _read() async {
    final profile = await StorageService().loadOnboardingProfile();
    if (!mounted) return;
    setState(() {
      _saved = profile;
      _genres.addAll(profile.genres);
    });
  }

  bool get _ready =>
      _saved != null && _genres.length >= OnboardingRules.minGenres && !_busy;

  Future<void> _save() async {
    final saved = _saved;
    if (saved == null || !_ready) return;
    setState(() => _busy = true);
    await StorageService().saveOnboardingProfile(
      OnboardingProfile(
        // Kept in the order of the catalogue, so the list is steady.
        genres: [
          for (final genre in GenreCatalog.items)
            if (_genres.contains(genre.name)) genre.name,
        ],
        moods: saved.moods,
        artists: saved.artists,
      ),
    );
    if (!mounted) return;
    Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    final kuro = context.kuro;
    final missing = OnboardingRules.minGenres - _genres.length;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 0, 4, 10),
          child: Text(
            'Pick at least ${OnboardingRules.minGenres}. They shape your Home.',
            style: TextStyle(fontSize: 14, color: kuro.inkMuted),
          ),
        ),
        Flexible(
          child: SingleChildScrollView(
            child: Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                for (final genre in GenreCatalog.items)
                  GenreCard(
                    genre: genre,
                    selected: _genres.contains(genre.name),
                    onTap: () => setState(() {
                      if (!_genres.remove(genre.name)) _genres.add(genre.name);
                    }),
                  ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 14),
        GlassButton(
          label: missing > 0 ? 'Pick $missing more' : 'Save',
          primary: true,
          expand: true,
          onTap: _ready ? _save : null,
        ),
        const SizedBox(height: 8),
      ],
    );
  }
}
