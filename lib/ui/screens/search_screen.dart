import 'dart:async';

import 'package:flutter/material.dart';

import 'package:provider/provider.dart';

import '../../models/playlist_model.dart';
import '../../models/search_results.dart';
import '../../providers/connectivity_provider.dart';
import '../../providers/library_provider.dart';
import '../../providers/search_session.dart';
import '../../services/genre_catalog.dart';
import '../../services/library_search.dart';
import '../../services/music_link.dart';
import '../../services/storage_service.dart';
import '../../services/yt_music_next_client.dart';
import '../../theme/kuro_colors.dart';
import '../glass/glass_kit.dart';
import '../glass/liquid_mode.dart';
import '../glass/liquid_surface.dart';
import '../widgets/bouncing_widget.dart';
import '../home/mood_grid.dart';
import '../library/playlist_pick_scope.dart';
import '../links/open_music_link.dart';
import '../search/search_rows.dart';
import '../widgets/kuro_image.dart';
import '../widgets/skeleton.dart';
import '../widgets/song_tile.dart';
import 'playlist_detail_screen.dart';

/// Search: a field with suggestions as letters are typed, the searches kept
/// from before, and results sorted into songs, artists, albums and playlists.
class SearchScreen extends StatefulWidget {
  const SearchScreen({super.key, this.client, this.storage, this.suggestDelay});

  /// For tests; defaults to the shared client.
  final YtMusicNextClient? client;
  final StorageService? storage;
  final Duration? suggestDelay;

  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen> {
  final _field = TextEditingController();
  final _focus = FocusNode();
  late final SearchSession _session = SearchSession(
    client: widget.client ?? YtMusicNextClient.shared,
    storage: widget.storage,
    suggestDelay: widget.suggestDelay ?? const Duration(milliseconds: 220),
  )..addListener(_onSession);

  /// Search only the music already in the library (it also works offline).
  bool _mine = false;

  /// What is in the field, for the library search, which runs as you type.
  String _typed = '';

  /// The genres the listener picked, shown first on the idle page.
  List<String> _picked = const [];

  @override
  void initState() {
    super.initState();
    _session.load();
    _loadPicks();
  }

  Future<void> _loadPicks() async {
    try {
      final profile = await (widget.storage ?? StorageService())
          .loadOnboardingProfile();
      if (mounted) setState(() => _picked = profile.genres);
    } catch (_) {
      // The genres are shown in their usual order.
    }
  }

  /// Offline, the library is all there is to search.
  bool get _offline {
    try {
      return context.read<ConnectivityProvider?>()?.isOffline ?? false;
    } catch (_) {
      return false;
    }
  }

  void _onTyped(String text, bool mine) {
    setState(() => _typed = text);
    // A pasted link is opened, not searched for.
    if (!mine && MusicLink.find(text) == null) _session.onInput(text);
  }

  void _openLink(MusicLink link) {
    _focus.unfocus();
    unawaited(openMusicLink(context, link));
  }

  /// Switches between searching everywhere and only the library, carrying
  /// what is typed over.
  void _setMine(bool value) {
    if (value == _mine) return;
    setState(() => _mine = value);
    final text = _field.text.trim();
    if (!value && text.isNotEmpty && !_offline) _session.submit(text);
  }

  @override
  void dispose() {
    _session
      ..removeListener(_onSession)
      ..dispose();
    _field.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _onSession() {
    if (mounted) setState(() {});
  }

  void _submit([String? text]) {
    final link = MusicLink.find(text ?? _field.text);
    if (link != null) {
      _openLink(link);
      return;
    }
    if (text != null) {
      _field.value = TextEditingValue(
        text: text,
        selection: TextSelection.collapsed(offset: text.length),
      );
      _typed = text;
    }
    _focus.unfocus();
    if (_mine || _offline) {
      setState(() {});
      return;
    }
    _session.submit(text ?? _field.text);
  }

  void _fill(String text) {
    // Puts a suggestion in the field to keep typing from it.
    _field.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
    _session.onInput(text);
    _focus.requestFocus();
  }

  void _clear() {
    _field.clear();
    _session.clear();
    setState(() => _typed = '');
  }

  @override
  Widget build(BuildContext context) {
    final kuro = context.kuro;
    final session = _session;
    final pick = PlaylistPickScope.maybeOf(context);
    final offline = context.select<ConnectivityProvider?, bool>(
      (c) => c?.isOffline ?? false,
    );
    final mine = _mine || offline;
    final link = MusicLink.find(_typed);
    final idle =
        link == null &&
        (mine ? _typed.trim().isEmpty : session.phase == SearchPhase.idle);
    final showFilters =
        link == null &&
        !mine &&
        session.query.isNotEmpty &&
        session.phase != SearchPhase.typing;

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: SafeArea(
        bottom: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // The big title gives its room back once there is something to read.
            AnimatedSize(
              duration: const Duration(milliseconds: 240),
              curve: Curves.easeOutCubic,
              alignment: Alignment.topLeft,
              child: idle
                  ? Padding(
                      padding: const EdgeInsets.fromLTRB(22, 14, 22, 14),
                      child: Text(
                        pick == null ? 'Search' : 'Add songs',
                        style: TextStyle(
                          color: kuro.ink,
                          fontSize: 34,
                          height: 1,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -1.3,
                        ),
                      ),
                    )
                  : const SizedBox(height: 14, width: double.infinity),
            ),
            Padding(
              padding: const EdgeInsets.only(left: 20, right: 12),
              child: Row(
                children: [
                  Expanded(
                    child: _SearchField(
                      controller: _field,
                      focus: _focus,
                      onChanged: (text) => _onTyped(text, mine),
                      onSubmit: _submit,
                      onClear: _clear,
                    ),
                  ),
                  // Like the system search: a plain word that leaves the search.
                  if (!idle)
                    FlatTextButton(
                      label: 'Cancel',
                      onTap: () {
                        _focus.unfocus();
                        _clear();
                      },
                    ),
                ],
              ),
            ),
            const SizedBox(height: 10),
            _ScopeRow(mine: mine, offline: offline, onMine: _setMine),
            if (showFilters) ...[
              const SizedBox(height: 4),
              _FilterRow(selected: session.filter, onSelect: session.setFilter),
            ],
            const SizedBox(height: 6),
            Expanded(
              child: link != null
                  ? _LinkRow(link: link, onOpen: () => _openLink(link))
                  : mine
                  ? _LibraryResults(query: _typed, offline: offline)
                  : _body(context),
            ),
          ],
        ),
      ),
    );
  }

  Widget _body(BuildContext context) {
    final session = _session;
    switch (session.phase) {
      case SearchPhase.idle:
        return _Idle(
          recents: session.recents,
          genres: GenreShelf.order(_picked),
          onPick: _submit,
          onRemove: session.removeRecent,
          onClear: session.clearRecents,
        );
      case SearchPhase.typing:
        return _Suggestions(
          typed: session.input.trim(),
          suggestions: session.suggestions,
          onPick: _submit,
          onFill: _fill,
        );
      case SearchPhase.loading:
        return const _Loading();
      case SearchPhase.failed:
        return _Message(
          icon: Icons.cloud_off_rounded,
          title: 'Search is not reachable',
          detail: 'Check the connection and try again.',
          action: FlatTextButton(label: 'Try again', onTap: session.retry),
        );
      case SearchPhase.done:
        if (session.results.isEmpty) {
          return _Message(
            icon: Icons.search_off_rounded,
            title: 'Nothing for "${session.query}"',
            detail: session.filter == SearchFilter.all
                ? 'Try another spelling, or fewer words.'
                : 'Try "All" to look through everything.',
            action: session.filter == SearchFilter.all
                ? null
                : FlatTextButton(
                    label: 'Search all',
                    onTap: () => session.setFilter(SearchFilter.all),
                  ),
          );
        }
        return _Results(
          results: session.results,
          filter: session.filter,
          onFilter: session.setFilter,
        );
    }
  }
}

class _SearchField extends StatelessWidget {
  const _SearchField({
    required this.controller,
    required this.focus,
    required this.onChanged,
    required this.onSubmit,
    required this.onClear,
  });

  final TextEditingController controller;
  final FocusNode focus;
  final ValueChanged<String> onChanged;
  final ValueChanged<String> onSubmit;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    final kuro = context.kuro;
    // A flat tinted field with a small corner, like the system search bar; real
    // liquid glass (Settings > Appearance) turns it into a glass pill.
    final glass = LiquidGlassMode.of(context);
    final field = Row(
        children: [
          Icon(Icons.search_rounded, color: kuro.inkMuted, size: 24),
          const SizedBox(width: 8),
          Expanded(
            child: TextField(
              controller: controller,
              focusNode: focus,
              textInputAction: TextInputAction.search,
              onSubmitted: onSubmit,
              onChanged: onChanged,
              cursorColor: kuro.ink,
              style: TextStyle(
                color: kuro.ink,
                fontSize: 17,
                fontWeight: FontWeight.w500,
              ),
              decoration: InputDecoration(
                filled: false,
                hintText: 'Songs, artists, albums, playlists',
                hintStyle: TextStyle(
                  color: kuro.inkMuted,
                  fontSize: 16,
                  fontWeight: FontWeight.w400,
                ),
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
                contentPadding: const EdgeInsets.symmetric(vertical: 14),
              ),
            ),
          ),
          ValueListenableBuilder<TextEditingValue>(
            valueListenable: controller,
            builder: (_, value, _) => value.text.isEmpty
                ? const SizedBox(width: 12, height: 48)
                : IconButton(
                    tooltip: 'Clear',
                    icon: Icon(
                      Icons.cancel_rounded,
                      color: kuro.inkMuted,
                      size: 20,
                    ),
                    onPressed: onClear,
                  ),
          ),
        ],
    );
    if (glass) {
      return LiquidSurface(
        height: 48,
        borderRadius: 24,
        thickness: 16,
        padding: const EdgeInsets.only(left: 14, right: 2),
        child: field,
      );
    }
    return Container(
      height: 48,
      decoration: BoxDecoration(
        color: kuro.tint(kuro.isLight ? 0.07 : 0.10),
        borderRadius: BorderRadius.circular(12),
      ),
      padding: const EdgeInsets.only(left: 12, right: 2),
      child: field,
    );
  }
}

class _FilterRow extends StatelessWidget {
  const _FilterRow({required this.selected, required this.onSelect});

  final SearchFilter selected;
  final ValueChanged<SearchFilter> onSelect;

  @override
  Widget build(BuildContext context) {
    // Plain words; the chosen one is bold with a line under it.
    return SizedBox(
      height: 46,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        physics: const BouncingScrollPhysics(),
        padding: const EdgeInsets.symmetric(horizontal: 20),
        itemCount: SearchFilter.values.length,
        separatorBuilder: (_, _) => const SizedBox(width: 22),
        itemBuilder: (_, i) {
          final filter = SearchFilter.values[i];
          return _Word(
            label: filter.label,
            on: filter == selected,
            onTap: () => onSelect(filter),
          );
        },
      ),
    );
  }
}

/// A plain word to choose with; the chosen one is bold with a line under it.
class _Word extends StatelessWidget {
  const _Word({
    required this.label,
    required this.on,
    required this.onTap,
    this.enabled = true,
  });

  final String label;
  final bool on;
  final VoidCallback onTap;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final kuro = context.kuro;
    return Semantics(
      button: true,
      selected: on,
      enabled: enabled,
      label: label,
      child: ExcludeSemantics(
        child: BouncingWidget(
          onTap: enabled ? onTap : null,
          scaleFactor: 0.94,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              border: Border(
                bottom: BorderSide(
                  color: on ? kuro.ink : Colors.transparent,
                  width: 2,
                ),
              ),
            ),
            child: Text(
              label,
              style: TextStyle(
                color: !enabled
                    ? kuro.inkMuted.withValues(alpha: 0.5)
                    : on
                    ? kuro.ink
                    : kuro.inkMuted,
                fontSize: 16,
                fontWeight: on ? FontWeight.w800 : FontWeight.w600,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Before anything is typed: the searches kept, genres, then moods to start
/// from.
class _Idle extends StatelessWidget {
  const _Idle({
    required this.recents,
    required this.genres,
    required this.onPick,
    required this.onRemove,
    required this.onClear,
  });

  final List<String> recents;
  final List<GenreOption> genres;
  final ValueChanged<String> onPick;
  final ValueChanged<String> onRemove;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    final kuro = context.kuro;
    return ListView(
      padding: const EdgeInsets.only(bottom: 160),
      physics: const BouncingScrollPhysics(),
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      children: [
        if (recents.isNotEmpty) ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(22, 14, 8, 6),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    'Recent',
                    style: TextStyle(
                      color: kuro.ink,
                      fontSize: 22,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.7,
                    ),
                  ),
                ),
                FlatTextButton(
                  label: 'Clear all',
                  onTap: onClear,
                  color: kuro.inkMuted,
                  fontSize: 15,
                ),
              ],
            ),
          ),
          for (final search in recents)
            _RecentChip(
              key: ValueKey('recent:$search'),
              search: search,
              onPick: onPick,
              onRemove: onRemove,
            ),
          const SizedBox(height: 14),
        ],
        Padding(
          padding: const EdgeInsets.fromLTRB(22, 12, 22, 12),
          child: Text(
            'Genres',
            style: TextStyle(
              color: kuro.ink,
              fontSize: 22,
              fontWeight: FontWeight.w800,
              letterSpacing: -0.7,
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final genre in genres)
                GlassChip(
                  key: ValueKey('genrePill:${genre.name}'),
                  label: genre.name,
                  selected: false,
                  onTap: () => onPick(genre.query),
                ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        Padding(
          padding: const EdgeInsets.fromLTRB(22, 12, 22, 14),
          child: Text(
            'Moods & Moments',
            style: TextStyle(
              color: kuro.ink,
              fontSize: 22,
              fontWeight: FontWeight.w800,
              letterSpacing: -0.7,
            ),
          ),
        ),
        const MoodGrid(limit: 12),
      ],
    );
  }
}

/// A kept search as a flat row: tap it to search again, the cross to forget it.
class _RecentChip extends StatelessWidget {
  const _RecentChip({
    super.key,
    required this.search,
    required this.onPick,
    required this.onRemove,
  });

  final String search;
  final ValueChanged<String> onPick;
  final ValueChanged<String> onRemove;

  @override
  Widget build(BuildContext context) {
    final kuro = context.kuro;
    return Container(
      constraints: const BoxConstraints(minHeight: 52),
      margin: const EdgeInsets.symmetric(horizontal: 20),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: kuro.divider, width: 0.8)),
      ),
      child: Row(
        children: [
          Expanded(
            child: InkWell(
              onTap: () => onPick(search),
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 52),
                child: Row(
                  children: [
                    Icon(Icons.history_rounded, size: 22, color: kuro.inkMuted),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Text(
                        search,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: kuro.ink,
                          fontSize: 17,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          IconButton(
            tooltip: 'Remove "$search"',
            constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
            padding: EdgeInsets.zero,
            icon: Icon(Icons.close_rounded, size: 20, color: kuro.inkMuted),
            onPressed: () => onRemove(search),
          ),
        ],
      ),
    );
  }
}

/// While typing: what could be meant. The part already typed is quiet and the
/// rest is bold; the arrow puts a suggestion in the field to carry on from it.
class _Suggestions extends StatelessWidget {
  const _Suggestions({
    required this.typed,
    required this.suggestions,
    required this.onPick,
    required this.onFill,
  });

  final String typed;
  final List<String> suggestions;
  final ValueChanged<String> onPick;
  final ValueChanged<String> onFill;

  @override
  Widget build(BuildContext context) {
    final kuro = context.kuro;
    final items = suggestions.isEmpty ? [typed] : suggestions;
    return ListView(
      padding: const EdgeInsets.only(bottom: 160),
      physics: const BouncingScrollPhysics(),
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      children: [
        for (final s in items)
          InkWell(
            key: ValueKey('suggestion:$s'),
            onTap: () => onPick(s),
            child: SizedBox(
              height: 58,
              child: Row(
                children: [
                  const SizedBox(width: 22),
                  Icon(Icons.search_rounded, size: 21, color: kuro.inkMuted),
                  const SizedBox(width: 14),
                  Expanded(
                    child: _Highlighted(text: s, typed: typed),
                  ),
                  IconButton(
                    tooltip: 'Use "$s"',
                    icon: Icon(
                      Icons.north_west_rounded,
                      size: 19,
                      color: kuro.inkMuted,
                    ),
                    onPressed: () => onFill(s),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

/// A YouTube Music link in the field: one row that opens it.
class _LinkRow extends StatelessWidget {
  const _LinkRow({required this.link, required this.onOpen});

  final MusicLink link;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final kuro = context.kuro;
    return ListView(
      padding: const EdgeInsets.only(bottom: 160),
      physics: const BouncingScrollPhysics(),
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      children: [
        InkWell(
          key: const ValueKey('search_open_link'),
          onTap: onOpen,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Row(
              children: [
                const SizedBox(width: 22),
                Icon(Icons.link_rounded, size: 21, color: kuro.inkMuted),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        link.isSpotify
                            ? 'Import Spotify playlist'
                            : 'Open ${link.kind.toLowerCase()}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: kuro.ink,
                          fontSize: 17,
                          fontWeight: FontWeight.w700,
                          letterSpacing: -0.2,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        link.isSpotify
                            ? 'From a Spotify link'
                            : 'From a YouTube Music link',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: kuro.inkSecondary,
                          fontSize: 14,
                        ),
                      ),
                    ],
                  ),
                ),
                Icon(
                  Icons.arrow_forward_rounded,
                  size: 20,
                  color: kuro.inkMuted,
                ),
                const SizedBox(width: 22),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _Highlighted extends StatelessWidget {
  const _Highlighted({required this.text, required this.typed});

  final String text;
  final String typed;

  @override
  Widget build(BuildContext context) {
    final kuro = context.kuro;
    final starts = text.toLowerCase().startsWith(typed.toLowerCase());
    final head = starts ? text.substring(0, typed.length) : '';
    final tail = starts ? text.substring(typed.length) : text;
    return Text.rich(
      TextSpan(
        children: [
          TextSpan(
            text: head,
            style: TextStyle(
              color: kuro.inkSecondary,
              fontWeight: FontWeight.w500,
            ),
          ),
          TextSpan(
            text: tail,
            style: TextStyle(color: kuro.ink, fontWeight: FontWeight.w700),
          ),
        ],
      ),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: const TextStyle(fontSize: 17, letterSpacing: -0.2),
    );
  }
}

class _Loading extends StatelessWidget {
  const _Loading();

  @override
  Widget build(BuildContext context) {
    return SkeletonPulse(
      child: ListView(
        physics: const NeverScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
        children: [
          const SkeletonBlock(height: 110, radius: 10),
          const SizedBox(height: 24),
          for (var i = 0; i < 6; i++)
            const Padding(
              padding: EdgeInsets.only(bottom: 16),
              child: Row(
                children: [
                  SkeletonBlock(width: 56, height: 56, radius: 6),
                  SizedBox(width: 14),
                  Expanded(child: SkeletonBlock(height: 14)),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _Message extends StatelessWidget {
  const _Message({
    required this.icon,
    required this.title,
    required this.detail,
    this.action,
  });

  final IconData icon;
  final String title;
  final String detail;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final kuro = context.kuro;
    return Center(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(32, 0, 32, 120),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 48, color: kuro.inkMuted),
            const SizedBox(height: 14),
            Text(
              title,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: kuro.ink,
                fontSize: 17,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              detail,
              textAlign: TextAlign.center,
              style: TextStyle(color: kuro.inkMuted, fontSize: 14),
            ),
            if (action != null) ...[const SizedBox(height: 18), action!],
          ],
        ),
      ),
    );
  }
}

/// The results: sections on "All", one long list for a chosen kind.
class _Results extends StatelessWidget {
  const _Results({
    required this.results,
    required this.filter,
    required this.onFilter,
  });

  final SearchResults results;
  final SearchFilter filter;
  final ValueChanged<SearchFilter> onFilter;

  /// Songs shown on "All" before "See all".
  static const _previewSongs = 5;
  static const _previewVideos = 3;

  @override
  Widget build(BuildContext context) {
    final children = switch (filter) {
      SearchFilter.all => _all(context),
      SearchFilter.songs => [
        for (final s in results.songs) SongResultRow(song: s),
      ],
      SearchFilter.videos => [
        for (final s in results.videos) VideoResultRow(song: s),
      ],
      SearchFilter.artists => [
        for (final a in results.artists) ArtistResultRow(artist: a),
      ],
      SearchFilter.albums => [
        for (final a in results.albums) AlbumResultRow(album: a),
      ],
      SearchFilter.playlists => [
        for (final p in results.playlists) PlaylistResultRow(playlist: p),
      ],
    };
    if (children.isEmpty) {
      return _Message(
        icon: Icons.search_off_rounded,
        title: 'No ${filter.label.toLowerCase()} found',
        detail: 'Try another kind, or "All".',
      );
    }
    return ListView(
      key: ValueKey('results:${filter.name}'),
      padding: const EdgeInsets.only(bottom: 160, top: 4),
      physics: const BouncingScrollPhysics(),
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      children: children,
    );
  }

  List<Widget> _all(BuildContext context) {
    final r = results;
    final songs = [...r.topSongs, ...r.songs];
    final top = r.top;
    return [
      if (top != null) TopResultCard(top: top),
      if (songs.isNotEmpty) ...[
        SectionHeader(
          'Songs',
          onSeeAll: r.songs.length > _previewSongs
              ? () => onFilter(SearchFilter.songs)
              : null,
        ),
        for (final s in songs.take(_previewSongs)) SongResultRow(song: s),
      ],
      if (r.artists.isNotEmpty) ...[
        SectionHeader(
          'Artists',
          onSeeAll: r.artists.length > 4
              ? () => onFilter(SearchFilter.artists)
              : null,
        ),
        ArtistStrip(artists: r.artists),
      ],
      if (r.albums.isNotEmpty) ...[
        SectionHeader('Albums', onSeeAll: () => onFilter(SearchFilter.albums)),
        CoverStrip(
          items: [
            for (final a in r.albums)
              CoverItem(
                title: a.title,
                subtitle: a.subtitle,
                imageUrl: a.thumbnailUrl,
                onTap: () => openAlbumHit(context, a),
              ),
          ],
        ),
      ],
      if (r.playlists.isNotEmpty) ...[
        SectionHeader(
          'Playlists',
          onSeeAll: () => onFilter(SearchFilter.playlists),
        ),
        CoverStrip(
          items: [
            for (final p in r.playlists)
              CoverItem(
                title: p.title,
                subtitle: p.subtitle,
                imageUrl: p.thumbnailUrl,
                onTap: () => openPlaylistHit(context, p),
              ),
          ],
        ),
      ],
      if (r.videos.isNotEmpty) ...[
        SectionHeader(
          'Videos',
          onSeeAll: r.videos.length > _previewVideos
              ? () => onFilter(SearchFilter.videos)
              : null,
        ),
        for (final v in r.videos.take(_previewVideos)) VideoResultRow(song: v),
      ],
    ];
  }
}

/// The genres on the idle page: the listener's picks first, then the rest in
/// their usual order.
abstract final class GenreShelf {
  static List<GenreOption> order(List<String> picked) {
    final first = [
      for (final name in picked) ?GenreCatalog.byName(name),
    ];
    final names = {for (final g in first) g.name};
    return [
      ...first,
      for (final g in GenreCatalog.items)
        if (!names.contains(g.name)) g,
    ];
  }
}

/// Where to search: everywhere, or only the music already in the library.
/// Offline only the library can be searched, and it says so.
class _ScopeRow extends StatelessWidget {
  const _ScopeRow({
    required this.mine,
    required this.offline,
    required this.onMine,
  });

  final bool mine;
  final bool offline;
  final ValueChanged<bool> onMine;

  @override
  Widget build(BuildContext context) {
    final kuro = context.kuro;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          height: 40,
          child: ListView(
            scrollDirection: Axis.horizontal,
            physics: const BouncingScrollPhysics(),
            padding: const EdgeInsets.symmetric(horizontal: 20),
            children: [
              _Word(
                label: 'Everywhere',
                on: !mine,
                enabled: !offline,
                onTap: () => onMine(false),
              ),
              const SizedBox(width: 22),
              _Word(label: 'My library', on: mine, onTap: () => onMine(true)),
            ],
          ),
        ),
        if (offline)
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 6, 20, 0),
            child: Text(
              'Offline: songs on this phone',
              style: TextStyle(color: kuro.inkMuted, fontSize: 13),
            ),
          ),
      ],
    );
  }
}

/// The library search: playlists and songs as you type. Offline, only songs
/// saved on the phone, the ones that can play.
class _LibraryResults extends StatelessWidget {
  const _LibraryResults({required this.query, required this.offline});

  final String query;
  final bool offline;

  @override
  Widget build(BuildContext context) {
    final kuro = context.kuro;
    final library = context.watch<LibraryProvider?>();
    final typed = query.trim();
    if (typed.isEmpty || library == null) {
      return _Message(
        icon: Icons.library_music_outlined,
        title: 'Search your library',
        detail: offline
            ? 'You are offline. Songs saved on this phone can still be found and played.'
            : 'Liked songs, playlists, downloads and what you played, found as you type.',
      );
    }
    final found = LibrarySearch.find(
      typed,
      favorites: library.favorites,
      downloads: library.downloadedSongs,
      history: library.history,
      playlists: library.playlists,
      downloadedIds: library.downloadedSongIds,
      offline: offline,
    );
    if (found.isEmpty) {
      return _Message(
        icon: Icons.search_off_rounded,
        title: 'Nothing in your library for "$typed"',
        detail: offline
            ? 'Only songs saved on this phone can be found offline.'
            : 'Try "Everywhere" to search all of YouTube Music.',
      );
    }
    Widget heading(String text) => Padding(
      padding: const EdgeInsets.fromLTRB(22, 14, 22, 8),
      child: Text(
        text,
        style: TextStyle(
          color: kuro.ink,
          fontSize: 22,
          fontWeight: FontWeight.w800,
          letterSpacing: -0.7,
        ),
      ),
    );
    return ListView(
      padding: const EdgeInsets.only(bottom: 160),
      physics: const BouncingScrollPhysics(),
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      children: [
        if (found.playlists.isNotEmpty) ...[
          heading('Playlists'),
          for (final p in found.playlists) _LibraryPlaylistRow(playlist: p),
        ],
        if (found.songs.isNotEmpty) ...[
          heading('Songs'),
          for (final song in found.songs)
            SongTile(
              key: ValueKey('mine:${song.id}'),
              song: song,
              queueContext: found.songs,
              queueLabel: 'Your library',
            ),
        ],
      ],
    );
  }
}

class _LibraryPlaylistRow extends StatelessWidget {
  const _LibraryPlaylistRow({required this.playlist});

  final PlaylistModel playlist;

  @override
  Widget build(BuildContext context) {
    final kuro = context.kuro;
    final cover =
        playlist.thumbnailUrl ??
        (playlist.songs.isEmpty ? null : playlist.songs.first.thumbnailUrl);
    final count = playlist.songs.length;
    return Semantics(
      button: true,
      label: '${playlist.title}, playlist, $count songs',
      excludeSemantics: true,
      child: InkWell(
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => PlaylistDetailScreen(playlist: playlist),
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 6),
          child: Row(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: SizedBox(
                  width: 52,
                  height: 52,
                  child: cover == null || cover.isEmpty
                      ? ColoredBox(
                          color: kuro.tint(0.1),
                          child: Icon(
                            Icons.queue_music_rounded,
                            color: kuro.inkMuted,
                          ),
                        )
                      : KuroImage(cover, width: 52, height: 52),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      playlist.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: kuro.ink,
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      count == 1 ? '1 song' : '$count songs',
                      style: TextStyle(color: kuro.inkMuted, fontSize: 13),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
