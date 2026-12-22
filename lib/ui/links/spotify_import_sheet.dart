import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../models/playlist_model.dart';
import '../../models/spotify_playlist_data.dart';
import '../../providers/library_provider.dart';
import '../../services/home_extras_rules.dart';
import '../../services/music_link.dart';
import '../../services/spotify_playlist_fetcher.dart';
import '../../services/spotify_track_matcher.dart';
import '../../theme/kuro_colors.dart';
import '../glass/glass_kit.dart';
import '../library/new_playlist_dialog.dart';
import '../screens/artist_screen.dart' show TintLoader, resolveTintLoader;
import '../screens/playlist_detail_screen.dart';
import '../widgets/kuro_image.dart';
import '../widgets/kuro_loader.dart';

/// Test hooks so link-opening widget tests can run without network requests.
@visibleForTesting
SpotifyPlaylistFetcher? debugSpotifyPlaylistFetcher;

@visibleForTesting
SpotifyTrackMatcher? debugSpotifyTrackMatcher;

/// Opens the frosted-glass Spotify playlist import sheet for [link], and
/// navigates to the imported playlist if the listener chooses "Open Playlist".
Future<void> openSpotifyImportSheet(
  BuildContext context,
  MusicLink link, {
  SpotifyPlaylistFetcher? fetcher,
  SpotifyTrackMatcher? matcher,
  TintLoader? tintLoader,
}) async {
  final navigator = Navigator.of(context);
  final opened = await showGlassSheet<PlaylistModel>(
    context,
    title: 'Import from Spotify',
    builder: (_) => SpotifyImportSheet(
      link: link,
      fetcher: fetcher,
      matcher: matcher,
      tintLoader: tintLoader,
    ),
  );
  if (opened != null && navigator.mounted) {
    unawaited(
      navigator.push(
        MaterialPageRoute<void>(
          builder: (_) => PlaylistDetailScreen(playlist: opened),
        ),
      ),
    );
  }
}

enum _ImportPhase { loading, preview, matching, done, failed }

/// Bottom-sheet body that loads a Spotify playlist, previews its cover and
/// tracks, matches songs on YouTube Music with live progress, and saves the
/// playlist into [LibraryProvider].
class SpotifyImportSheet extends StatefulWidget {
  const SpotifyImportSheet({
    super.key,
    required this.link,
    this.fetcher,
    this.matcher,
    this.tintLoader,
  });

  final MusicLink link;
  final SpotifyPlaylistFetcher? fetcher;
  final SpotifyTrackMatcher? matcher;
  final TintLoader? tintLoader;

  @override
  State<SpotifyImportSheet> createState() => _SpotifyImportSheetState();
}

class _SpotifyImportSheetState extends State<SpotifyImportSheet> {
  _ImportPhase _phase = _ImportPhase.loading;
  SpotifyPlaylistData? _playlist;
  String _customTitle = '';
  Color? _tint;
  String? _tintFor;
  String _errorMessage = '';

  SpotifyImportCancelToken? _cancelToken;
  SpotifyMatchProgress _progress = const SpotifyMatchProgress(
    processed: 0,
    matched: 0,
    total: 0,
    currentTitle: '',
  );
  SpotifyBatchMatchResult? _result;
  PlaylistModel? _savedPlaylist;
  bool _showUnmatched = false;

  SpotifyPlaylistFetcher get _fetcher =>
      widget.fetcher ?? debugSpotifyPlaylistFetcher ?? SpotifyPlaylistFetcher();

  SpotifyTrackMatcher get _matcher =>
      widget.matcher ?? debugSpotifyTrackMatcher ?? SpotifyTrackMatcher();

  @override
  void initState() {
    super.initState();
    unawaited(_loadMetadata());
  }

  @override
  void dispose() {
    _cancelToken?.cancel();
    super.dispose();
  }

  Future<void> _loadMetadata() async {
    setState(() {
      _phase = _ImportPhase.loading;
      _errorMessage = '';
    });
    try {
      final data = await _fetcher.fetchFromLink(widget.link);
      if (!mounted) return;
      setState(() {
        _playlist = data;
        _customTitle = data.title;
        _phase = _ImportPhase.preview;
      });
      unawaited(_ensureTint(data.thumbnailUrl));
    } on SpotifyFetchException catch (e) {
      if (!mounted) return;
      setState(() {
        _errorMessage = e.message;
        _phase = _ImportPhase.failed;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _errorMessage =
            'Could not load this Spotify playlist. Make sure it is public and try again.';
        _phase = _ImportPhase.failed;
      });
    }
  }

  Future<void> _ensureTint(String? url) async {
    if (!mounted || url == null || url.isEmpty || url == _tintFor) return;
    _tintFor = url;
    final isLight = Theme.of(context).brightness == Brightness.light;
    try {
      final color = await resolveTintLoader(widget.tintLoader)(url, isLight);
      if (mounted && _tintFor == url && color != null) {
        setState(() => _tint = color);
      }
    } catch (_) {
      // Keep the default theme accent when cover palette extraction fails.
    }
  }

  Future<void> _renameTitle() async {
    final renamed = await showRenamePlaylistDialog(
      context,
      currentTitle: _customTitle,
    );
    if (!mounted || renamed == null) return;
    setState(() => _customTitle = renamed);
  }

  Future<void> _startMatching() async {
    final data = _playlist;
    if (data == null || _phase == _ImportPhase.matching) return;

    final library = context.read<LibraryProvider>();
    final token = SpotifyImportCancelToken();
    _cancelToken = token;

    setState(() {
      _phase = _ImportPhase.matching;
      _showUnmatched = false;
      _progress = SpotifyMatchProgress(
        processed: 0,
        matched: 0,
        total: data.tracks.length,
        currentTitle: data.tracks.isEmpty ? '' : data.tracks.first.title,
      );
    });

    final result = await _matcher.matchTracks(
      data.tracks,
      cancelToken: token,
      onProgress: (next) {
        if (mounted) setState(() => _progress = next);
      },
      onPartialSongs: (partial) {
        if (partial.isEmpty) return;
        unawaited(
          library.importSpotifyPlaylist(
            spotifyId: data.id,
            title: _customTitle,
            description: data.description,
            thumbnailUrl: data.thumbnailUrl,
            owner: data.owner,
            songs: partial,
          ),
        );
      },
    );

    PlaylistModel? saved;
    if (result.songs.isNotEmpty) {
      final outcome = await library.importSpotifyPlaylist(
        spotifyId: data.id,
        title: _customTitle,
        description: data.description,
        thumbnailUrl: data.thumbnailUrl,
        owner: data.owner,
        songs: result.songs,
      );
      saved = outcome.playlist;
    }

    if (!mounted) return;
    setState(() {
      _result = result;
      _savedPlaylist = saved;
      _phase = _ImportPhase.done;
    });
  }

  void _stopMatching() {
    _cancelToken?.cancel();
  }

  @override
  Widget build(BuildContext context) {
    final kuro = context.kuro;
    final accent = _tint ?? kuro.accent;

    return switch (_phase) {
      _ImportPhase.loading => _buildLoading(kuro),
      _ImportPhase.failed => _buildFailed(kuro),
      _ImportPhase.preview => _buildPreview(context, kuro, accent),
      _ImportPhase.matching => PopScope(
        canPop: false,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) _stopMatching();
        },
        child: _buildMatching(kuro, accent),
      ),
      _ImportPhase.done => _buildDone(kuro, accent),
    };
  }

  Widget _buildLoading(KuroColors kuro) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 14, 8, 8),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const KuroLoader(size: 46),
          const SizedBox(height: 12),
          Text(
            'Reading Spotify playlist…',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: kuro.inkSecondary,
              fontSize: 15,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 12),
          Center(
            child: FlatTextButton(
              label: 'Cancel',
              bold: false,
              color: kuro.inkMuted,
              onTap: () => Navigator.of(context).pop(),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFailed(KuroColors kuro) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(6, 6, 6, 8),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.link_off_rounded, size: 36, color: kuro.inkMuted),
          const SizedBox(height: 10),
          Text(
            _errorMessage,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: kuro.ink,
              fontSize: 15,
              fontWeight: FontWeight.w600,
              height: 1.35,
            ),
          ),
          const SizedBox(height: 18),
          GlassButton(
            key: const ValueKey('spotify_retry_fetch'),
            label: 'Try Again',
            icon: Icons.refresh_rounded,
            primary: true,
            expand: true,
            onTap: _loadMetadata,
          ),
          const SizedBox(height: 4),
          Center(
            child: FlatTextButton(
              label: 'Close',
              bold: false,
              color: kuro.inkMuted,
              onTap: () => Navigator.of(context).pop(),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPreview(BuildContext context, KuroColors kuro, Color accent) {
    final data = _playlist!;
    final existingId = '${LibraryProvider.spotifyPlaylistPrefix}${data.id}';
    final alreadyInLibrary = context.select<LibraryProvider, bool>(
      (lib) => lib.playlists.any((p) => p.id == existingId),
    );

    final previewTracks = data.tracks.take(3).toList();
    final remaining = data.tracks.length - previewTracks.length;

    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 4, 4, 6),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _PlaylistHeaderCard(
            title: _customTitle,
            owner: data.owner,
            thumbnailUrl: data.thumbnailUrl,
            countLabel: data.truncated && data.totalCount > data.tracks.length
                ? 'First ${data.tracks.length} of ${data.totalCount} songs'
                : HomeExtrasRules.songCount(data.tracks.length),
            accent: accent,
            onRename: _renameTitle,
          ),
          if (previewTracks.isNotEmpty) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                color: kuro.tint(kuro.isLight ? 0.045 : 0.07),
                borderRadius: BorderRadius.circular(16),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (var i = 0; i < previewTracks.length; i++) ...[
                    if (i > 0) const SizedBox(height: 6),
                    Row(
                      children: [
                        Icon(
                          Icons.music_note_rounded,
                          size: 15,
                          color: kuro.inkMuted,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            previewTracks[i].displayLabel,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: kuro.inkSecondary,
                              fontSize: 13.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                  if (remaining > 0) ...[
                    const SizedBox(height: 6),
                    Text(
                      '+ $remaining more songs to match on YouTube Music',
                      style: TextStyle(
                        color: kuro.inkMuted,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
          const SizedBox(height: 16),
          GlassButton(
            key: const ValueKey('spotify_start_import'),
            label: alreadyInLibrary ? 'Update in Library' : 'Import to Library',
            icon: Icons.playlist_add_check_rounded,
            primary: true,
            expand: true,
            onTap: _startMatching,
          ),
          const SizedBox(height: 4),
          Center(
            child: FlatTextButton(
              label: 'Cancel',
              bold: false,
              color: kuro.inkMuted,
              onTap: () => Navigator.of(context).pop(),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMatching(KuroColors kuro, Color accent) {
    final data = _playlist!;
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 4, 4, 8),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _PlaylistHeaderCard(
            title: _customTitle,
            owner: data.owner,
            thumbnailUrl: data.thumbnailUrl,
            countLabel: '${_progress.matched} matched',
            accent: accent,
          ),
          const SizedBox(height: 16),
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: LinearProgressIndicator(
              value: _progress.total > 0 ? _progress.fraction : null,
              minHeight: 7,
              backgroundColor: kuro.tint(kuro.isLight ? 0.08 : 0.12),
              valueColor: AlwaysStoppedAnimation<Color>(accent),
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: Text(
                  'Matching ${_progress.processed} of ${_progress.total} songs…',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: kuro.ink,
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                '${(_progress.fraction * 100).round()}%',
                style: TextStyle(
                  color: kuro.inkMuted,
                  fontSize: 13.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
          if (_progress.currentTitle.isNotEmpty) ...[
            const SizedBox(height: 3),
            Text(
              _progress.currentTitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: kuro.inkMuted,
                fontSize: 13,
              ),
            ),
          ],
          const SizedBox(height: 16),
          GlassButton(
            key: const ValueKey('spotify_stop_import'),
            label: 'Stop',
            expand: true,
            onTap: _stopMatching,
          ),
        ],
      ),
    );
  }

  Widget _buildDone(KuroColors kuro, Color accent) {
    final data = _playlist!;
    final res = _result!;
    final saved = _savedPlaylist;
    final matchedCount = saved?.songs.length ?? res.songs.length;

    final String headline;
    if (saved == null || matchedCount == 0) {
      headline = res.cancelled
          ? 'Import stopped before any songs were matched.'
          : 'No matching songs were found on YouTube Music.';
    } else if (res.cancelled) {
      headline = 'Saved ${HomeExtrasRules.songCount(matchedCount)} before stopping.';
    } else {
      headline =
          'Imported $matchedCount of ${HomeExtrasRules.songCount(data.tracks.length)}.';
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 4, 4, 6),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _PlaylistHeaderCard(
            title: _customTitle,
            owner: data.owner,
            thumbnailUrl: data.thumbnailUrl,
            countLabel: HomeExtrasRules.songCount(matchedCount),
            accent: accent,
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Icon(
                matchedCount > 0
                    ? Icons.check_circle_rounded
                    : Icons.info_outline_rounded,
                size: 20,
                color: matchedCount > 0 ? accent : kuro.inkMuted,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  headline,
                  style: TextStyle(
                    color: kuro.ink,
                    fontSize: 14.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          if (res.unmatched.isNotEmpty) ...[
            const SizedBox(height: 10),
            InkWell(
              key: const ValueKey('spotify_toggle_unmatched'),
              borderRadius: BorderRadius.circular(12),
              onTap: () => setState(() => _showUnmatched = !_showUnmatched),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        '${res.unmatched.length} unmatched '
                        '${res.unmatched.length == 1 ? 'track' : 'tracks'}',
                        style: TextStyle(
                          color: kuro.inkMuted,
                          fontSize: 13.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    Icon(
                      _showUnmatched
                          ? Icons.expand_less_rounded
                          : Icons.expand_more_rounded,
                      size: 20,
                      color: kuro.inkMuted,
                    ),
                  ],
                ),
              ),
            ),
            if (_showUnmatched)
              Container(
                constraints: const BoxConstraints(maxHeight: 140),
                margin: const EdgeInsets.only(top: 4),
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  color: kuro.tint(kuro.isLight ? 0.045 : 0.07),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: ListView.separated(
                  shrinkWrap: true,
                  itemCount: res.unmatched.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 5),
                  itemBuilder: (_, index) => Text(
                    res.unmatched[index].displayLabel,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: kuro.inkSecondary,
                      fontSize: 13,
                    ),
                  ),
                ),
              ),
          ],
          const SizedBox(height: 16),
          if (saved != null) ...[
            GlassButton(
              key: const ValueKey('spotify_open_playlist'),
              label: 'Open Playlist',
              icon: Icons.arrow_forward_rounded,
              primary: true,
              expand: true,
              onTap: () => Navigator.of(context).pop(saved),
            ),
            const SizedBox(height: 4),
            Center(
              child: FlatTextButton(
                label: 'Done',
                bold: false,
                color: kuro.inkMuted,
                onTap: () => Navigator.of(context).pop(),
              ),
            ),
          ] else
            GlassButton(
              label: 'Close',
              expand: true,
              onTap: () => Navigator.of(context).pop(),
            ),
        ],
      ),
    );
  }
}

class _PlaylistHeaderCard extends StatelessWidget {
  const _PlaylistHeaderCard({
    required this.title,
    required this.owner,
    required this.thumbnailUrl,
    required this.countLabel,
    required this.accent,
    this.onRename,
  });

  final String title;
  final String? owner;
  final String? thumbnailUrl;
  final String countLabel;
  final Color accent;
  final VoidCallback? onRename;

  @override
  Widget build(BuildContext context) {
    final kuro = context.kuro;
    final subtitleParts = [
      if (owner != null && owner!.trim().isNotEmpty) owner!.trim(),
      countLabel,
    ];

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(18),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            accent.withValues(alpha: kuro.isLight ? 0.16 : 0.22),
            kuro.tint(kuro.isLight ? 0.04 : 0.07),
          ],
        ),
        border: Border.all(
          color: kuro.tint(kuro.isLight ? 0.09 : 0.14),
          width: 0.8,
        ),
      ),
      child: Row(
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: KuroImage(
              thumbnailUrl,
              width: 68,
              height: 68,
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: kuro.ink,
                    fontSize: 17,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.3,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  subtitleParts.join(' · '),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: kuro.inkSecondary,
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
          if (onRename != null)
            GlassIconButton(
              key: const ValueKey('spotify_rename_playlist'),
              icon: Icons.edit_outlined,
              label: 'Rename playlist',
              iconSize: 20,
              liquid: false,
              onTap: onRename,
            ),
        ],
      ),
    );
  }
}
