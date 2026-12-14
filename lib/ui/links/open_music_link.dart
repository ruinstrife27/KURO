import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../providers/connectivity_provider.dart';
import '../../providers/player_provider.dart';
import '../../services/music_link.dart';
import '../../services/yt_music_next_client.dart';
import '../screens/album_screen.dart';
import '../screens/artist_screen.dart';
import '../screens/playlist_screen.dart';
import '../widgets/liquid_glass_toast.dart';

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
  }
}

/// Says that text handed to the app held nothing it can open.
void showNotAMusicLink(BuildContext context) {
  LiquidGlassToast.show(
    context,
    message: 'KURO cannot open this',
    subtitle: 'Share a YouTube Music link',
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

/// Asks for a YouTube Music link (typed or pasted) and opens it. A playlist
/// opens on its page, where it can be saved to the library.
Future<void> showAddFromLinkDialog(BuildContext context) async {
  final link = await showDialog<MusicLink>(
    context: context,
    builder: (_) => const AddFromLinkDialog(),
  );
  if (link != null && context.mounted) await openMusicLink(context, link);
}

/// A field for a link, a Paste key and Open, which is only on while the field
/// holds a link KURO can open.
class AddFromLinkDialog extends StatefulWidget {
  const AddFromLinkDialog({super.key});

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
  void _changed() => setState(() => _link = MusicLink.find(_controller.text));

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
    final typed = _controller.text.trim().isNotEmpty;
    return AlertDialog(
      title: const Text('Add from a link'),
      content: TextField(
        key: const ValueKey('add_from_link_field'),
        controller: _controller,
        autofocus: true,
        keyboardType: TextInputType.url,
        autocorrect: false,
        textInputAction: TextInputAction.go,
        onSubmitted: (_) => _open(),
        decoration: InputDecoration(
          hintText: 'Paste a YouTube Music link',
          helperText: _link?.kind,
          errorText: typed && _link == null ? 'Not a YouTube Music link' : null,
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
          child: const Text(
            'Open',
            style: TextStyle(fontWeight: FontWeight.w800),
          ),
        ),
      ],
    );
  }
}
