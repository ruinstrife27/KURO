import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../providers/connectivity_provider.dart';
import '../../providers/player_provider.dart';
import '../../services/music_link.dart';
import '../../services/yt_music_next_client.dart';
import '../../theme/kuro_colors.dart';
import '../screens/album_screen.dart';
import '../screens/artist_screen.dart';
import '../screens/playlist_screen.dart';
import '../widgets/liquid_glass_toast.dart';
import 'spotify_import_sheet.dart';

/// Opens [link] in the app: a playlist, album or artist gets its page, and a
/// song plays. What has to be looked up first (a song, an album known only by
/// its track list) shows a short "Opening" note while it loads.
Future<void> openMusicLink(
  BuildContext context,
  MusicLink link, {
  YtMusicNextClient? client,
}) async {
  if (_offline(context)) {
    LiquidGlassToast.show(
      context,
      message: 'You are offline',
      subtitle: 'Links open once you are back online',
      icon: Icons.cloud_off_rounded,
    );
    return;
  }
  final service = client ?? YtMusicNextClient.shared;
  final navigator = Navigator.of(context);

  switch (link) {
    case PlaylistLink(isAlbum: false):
      navigator.push(
        MaterialPageRoute<void>(
          builder: (_) => RemotePlaylistScreen(playlistId: link.id, title: ''),
        ),
      );
    case AlbumLink():
      navigator.push(_albumRoute(link.id));
    case PlaylistLink():
      _opening(context, 'Opening album');
      try {
        final albumId = await service.albumIdForPlaylist(link.id);
        LiquidGlassToast.hide();
        navigator.push(_albumRoute(albumId));
      } on Exception {
        if (context.mounted) _failed(context);
      }
    case ArtistLink():
      openArtist(context, browseId: link.id, name: '');
    case SongLink():
      final player = context.read<PlayerProvider>();
      _opening(context, 'Opening song');
      try {
        final song = await service.song(link.id);
        if (!context.mounted) return;
        if (song == null) {
          _failed(context);
          return;
        }
        LiquidGlassToast.show(
          context,
          message: 'Playing',
          subtitle: song.title,
          icon: Icons.play_arrow_rounded,
        );
        unawaited(player.playFromSearch(song));
      } on Exception {
        if (context.mounted) _failed(context);
      }
    case SpotifyPlaylistLink():
    case SpotifyShortLink():
      await openSpotifyImportSheet(context, link);
  }
}

/// Says that text handed to the app held nothing it can open.
void showNotAMusicLink(BuildContext context) {
  LiquidGlassToast.show(
    context,
    message: 'KURO cannot open this',
    subtitle: 'Share a YouTube Music or Spotify playlist link',
    icon: Icons.link_off_rounded,
  );
}

Route<void> _albumRoute(String browseId) => MaterialPageRoute<void>(
  builder: (_) => AlbumScreen(browseId: browseId, title: ''),
);

bool _offline(BuildContext context) {
  try {
    return context.read<ConnectivityProvider?>()?.isOffline ?? false;
  } catch (_) {
    return false;
  }
}

void _opening(BuildContext context, String message) {
  LiquidGlassToast.show(
    context,
    message: message,
    isLoading: true,
    duration: const Duration(seconds: 15),
  );
}

void _failed(BuildContext context) {
  LiquidGlassToast.show(
    context,
    message: 'Could not open this link',
    subtitle: 'Check the connection and try again',
    icon: Icons.link_off_rounded,
  );
}

/// Asks for a YouTube Music or Spotify link (typed or pasted) and opens it.
Future<void> showAddFromLinkDialog(BuildContext context) async {
  final link = await showDialog<MusicLink>(
    context: context,
    builder: (_) => const AddFromLinkDialog(),
  );
  if (link != null && context.mounted) await openMusicLink(context, link);
}

/// Asks specifically for a public Spotify playlist link and opens the importer.
Future<void> showImportSpotifyDialog(BuildContext context) async {
  final link = await showDialog<MusicLink>(
    context: context,
    builder: (_) => const AddFromLinkDialog(spotifyOnly: true),
  );
  if (link != null && context.mounted) await openMusicLink(context, link);
}

/// A field for a link, a Paste key and Open, which is only on while the field
/// holds a link KURO can open.
class AddFromLinkDialog extends StatefulWidget {
  const AddFromLinkDialog({super.key, this.spotifyOnly = false});

  final bool spotifyOnly;

  @override
  State<AddFromLinkDialog> createState() => _AddFromLinkDialogState();
}

class _AddFromLinkDialogState extends State<AddFromLinkDialog> {
  final _controller = TextEditingController();
  MusicLink? _link;

  @override
  void initState() {
    super.initState();
    _controller.addListener(_changed);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  // Also rebuilds while the link stays the same, so the note under the field
  // follows what is typed.
  void _changed() {
    final found = MusicLink.find(_controller.text);
    setState(() {
      _link = (widget.spotifyOnly && found != null && !found.isSpotify)
          ? null
          : found;
    });
  }

  Future<void> _paste() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text?.trim();
    if (!mounted || text == null || text.isEmpty) return;
    _controller.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
  }

  void _open() {
    final link = _link;
    if (link != null) Navigator.of(context).pop(link);
  }

  @override
  Widget build(BuildContext context) {
    final kuro = context.kuro;
    final typed = _controller.text.trim().isNotEmpty;
    final spotifyOnly = widget.spotifyOnly;
    return AlertDialog(
      title: const Text(
        'Import Spotify Playlist',
        style: TextStyle(fontWeight: FontWeight.w800, letterSpacing: -0.4),
      ),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'How to import from Spotify:',
                style: TextStyle(
                  color: kuro.ink,
                  fontSize: 13.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 8),
              _InstructionStep(
                number: '1',
                text: 'Open Spotify and make sure the playlist is set to Public.',
                kuro: kuro,
              ),
              const SizedBox(height: 6),
              _InstructionStep(
                number: '2',
                text: 'Tap ⋯ on the playlist → Share → Copy link.',
                kuro: kuro,
              ),
              const SizedBox(height: 6),
              _InstructionStep(
                number: '3',
                text:
                    'Tap Paste below, then tap ${spotifyOnly ? 'Import' : 'Open'} to match songs into your Library.',
                kuro: kuro,
              ),
              if (!spotifyOnly) ...[
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 11,
                    vertical: 9,
                  ),
                  decoration: BoxDecoration(
                    color: kuro.tint(kuro.isLight ? 0.055 : 0.08),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(
                        Icons.library_music_outlined,
                        size: 17,
                        color: kuro.inkSecondary,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'You can also import from YouTube Music — paste any YouTube Music playlist, album, song, or artist link here.',
                          style: TextStyle(
                            color: kuro.inkSecondary,
                            fontSize: 12.5,
                            height: 1.35,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 14),
              TextField(
                key: const ValueKey('add_from_link_field'),
                controller: _controller,
                autofocus: true,
                keyboardType: TextInputType.url,
                autocorrect: false,
                textInputAction: TextInputAction.go,
                onSubmitted: (_) => _open(),
                decoration: InputDecoration(
                  hintText: spotifyOnly
                      ? 'Paste a Spotify playlist link'
                      : 'Paste Spotify or YouTube Music link',
                  helperText: _link?.kind,
                  errorText: typed && _link == null
                      ? (spotifyOnly
                            ? 'Not a Spotify playlist link'
                            : 'Not a supported music link')
                      : null,
                ),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: _paste, child: const Text('Paste')),
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        TextButton(
          onPressed: _link == null ? null : _open,
          child: Text(
            spotifyOnly ? 'Import' : 'Open',
            style: const TextStyle(fontWeight: FontWeight.w800),
          ),
        ),
      ],
    );
  }
}

class _InstructionStep extends StatelessWidget {
  const _InstructionStep({
    required this.number,
    required this.text,
    required this.kuro,
  });

  final String number;
  final String text;
  final KuroColors kuro;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 20,
          height: 20,
          alignment: Alignment.center,
          margin: const EdgeInsets.only(top: 1),
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: kuro.tint(kuro.isLight ? 0.08 : 0.12),
          ),
          child: Text(
            number,
            style: TextStyle(
              color: kuro.ink,
              fontSize: 11.5,
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            text,
            style: TextStyle(
              color: kuro.inkSecondary,
              fontSize: 13,
              height: 1.35,
            ),
          ),
        ),
      ],
    );
  }
}
