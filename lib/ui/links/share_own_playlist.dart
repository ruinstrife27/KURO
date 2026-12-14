import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../models/playlist_model.dart';
import '../../providers/connectivity_provider.dart';
import '../../providers/library_provider.dart';
import '../../services/playlist_publisher.dart';
import '../../services/yt_account.dart';
import '../../theme/kuro_colors.dart';
import '../account/yt_sign_in_screen.dart';
import '../glass/glass_kit.dart';
import '../library/playlist_feedback.dart';
import '../widgets/liquid_glass_toast.dart';
import 'share_music_link.dart';

/// The song list of [playlist] as plain text, for sharing without a link.
String playlistAsText(PlaylistModel playlist) {
  final lines = <String>[playlist.title.trim()];
  if (playlist.songs.isNotEmpty) lines.add('');
  var n = 0;
  for (final song in playlist.songs) {
    n++;
    final artist = song.artist.trim();
    lines.add(
      artist.isEmpty ? '$n. ${song.title}' : '$n. ${song.title} - $artist',
    );
  }
  return lines.join('\n');
}

/// Shares one of the listener's own playlists.
///
/// A link needs a copy on their YouTube Music account: the first time, they
/// choose who can open it (Unlisted unless they pick Public), and the copy is
/// made; later shares bring the copy up to date first. Signed out, they can
/// sign in, or share the song list as text instead.
Future<void> shareOwnPlaylist(
  BuildContext context,
  PlaylistModel playlist, {
  PlaylistPublisher? publisher,
}) async {
  final pub = publisher ?? PlaylistPublisher();
  if (PlaylistPublisher.songIdsOf(playlist).isEmpty) {
    LiquidGlassToast.show(
      context,
      message: 'Add songs first',
      subtitle: 'An empty playlist has nothing to share',
      icon: Icons.queue_music_rounded,
    );
    return;
  }

  final account = _account(context);
  final published = await pub.publishedFor(playlist.id);
  if (!context.mounted) return;

  var privacy = published?.privacy ?? SharedPrivacy.unlisted;
  if (account == null || !account.signedIn || published == null) {
    final choice = await showGlassSheet<_ShareChoice>(
      context,
      title: 'Share playlist',
      builder: (_) => _ShareSheet(signedIn: account?.signedIn ?? false),
    );
    if (choice == null || !context.mounted) return;
    switch (choice) {
      case _ShareAsText():
        await _shareAsText(context, playlist);
        return;
      case _SignIn():
        final ok = await openYtSignIn(context);
        if (!ok || !context.mounted) return;
        // Now signed in: ask how open the link should be.
        return shareOwnPlaylist(context, playlist, publisher: pub);
      case _ShareLink(:final chosen):
        privacy = chosen;
    }
  }

  if (!context.mounted) return;
  if (_offline(context)) {
    LiquidGlassToast.show(
      context,
      message: 'You are offline',
      subtitle: 'Sharing a link needs a connection',
      icon: Icons.cloud_off_rounded,
    );
    return;
  }
  final auth = await account?.authHeaders();
  if (!context.mounted) return;
  if (auth == null) {
    LiquidGlassToast.show(
      context,
      message: 'Sign in to YouTube Music again',
      subtitle: 'Your sign-in has ended',
      icon: Icons.account_circle_outlined,
    );
    return;
  }

  final first = published == null;
  void progress(int done, int total) {
    if (!context.mounted) return;
    LiquidGlassToast.show(
      context,
      message: first
          ? 'Putting it on YouTube Music'
          : 'Updating on YouTube Music',
      subtitle: total == 0 ? null : '$done of $total songs',
      isLoading: true,
      duration: const Duration(minutes: 2),
    );
  }

  try {
    final link = await pub.publish(
      playlist,
      auth: auth,
      privacy: privacy,
      onProgress: progress,
    );
    LiquidGlassToast.hide();
    if (!context.mounted) return;
    await shareMusicLink(
      context,
      link,
      title: playlist.title,
      by: account?.info?.name,
    );
  } on Exception {
    if (!context.mounted) return;
    LiquidGlassToast.show(
      context,
      message: first
          ? 'Could not put it on YouTube Music'
          : 'Could not update it on YouTube Music',
      subtitle: first
          ? 'Check the connection, then try again'
          : 'It may have been deleted there',
      icon: Icons.cloud_off_rounded,
      duration: const Duration(seconds: 6),
      // The copy on YouTube may be gone: start a new one on request.
      actionLabel: first ? null : 'New link',
      onAction: first
          ? null
          : () async {
              await pub.forget(playlist.id);
              if (context.mounted) {
                await shareOwnPlaylist(context, playlist, publisher: pub);
              }
            },
    );
  }
}

/// Deletes the YouTube copy of [playlist], so the shared link stops working.
Future<void> stopSharingPlaylist(
  BuildContext context,
  PlaylistModel playlist, {
  PlaylistPublisher? publisher,
}) async {
  final pub = publisher ?? PlaylistPublisher();
  final auth = await _account(context)?.authHeaders();
  if (!context.mounted) return;
  try {
    if (auth == null) {
      // Signed out: the copy cannot be deleted from here, only forgotten.
      await pub.forget(playlist.id);
    } else {
      await pub.unpublish(playlist.id, auth);
    }
    if (!context.mounted) return;
    LiquidGlassToast.show(
      context,
      message: 'Stopped sharing',
      subtitle: auth == null
          ? 'Delete it in YouTube Music to close the link'
          : 'The link no longer opens',
      icon: Icons.link_off_rounded,
    );
  } on Exception {
    if (!context.mounted) return;
    LiquidGlassToast.show(
      context,
      message: 'Could not stop sharing',
      subtitle: 'Check the connection, then try again',
      icon: Icons.cloud_off_rounded,
    );
  }
}

/// Deletes one of the listener's playlists, with Undo. When it was shared as a
/// link and they are signed in, it first asks whether the copy on YouTube
/// Music goes too; that copy is deleted only once Undo is no longer offered.
/// [onDeleted] runs once the playlist is gone from the library (a page may
/// close then).
Future<void> deleteOwnPlaylist(
  BuildContext context,
  LibraryProvider library,
  PlaylistModel playlist, {
  PlaylistPublisher? publisher,
  VoidCallback? onDeleted,
}) async {
  final pub = publisher ?? PlaylistPublisher();
  final account = _account(context);
  final published = account != null && account.signedIn
      ? await pub.publishedFor(playlist.id)
      : null;
  if (!context.mounted) return;

  Map<String, String>? auth;
  if (published != null) {
    final choice = await showGlassSheet<_DeleteChoice>(
      context,
      title: 'Delete playlist',
      builder: (_) => _DeleteSheet(title: playlist.title),
    );
    if (choice == null || !context.mounted) return;
    if (choice == _DeleteChoice.withLink) {
      auth = await account?.authHeaders();
      if (!context.mounted) return;
    }
  }

  var undone = false;
  deletePlaylistWithUndo(
    context,
    library,
    playlist,
    onUndo: () => undone = true,
  );
  final overlay = Overlay.maybeOf(context, rootOverlay: true);
  onDeleted?.call();

  final headers = auth;
  if (headers == null) return;
  // A moment past the Undo toast, so Undo still brings everything back.
  await Future<void>.delayed(playlistUndoTime + const Duration(seconds: 1));
  if (undone) return;
  try {
    await pub.unpublish(playlist.id, headers);
  } on Exception {
    if (overlay == null || !overlay.mounted) return;
    LiquidGlassToast.show(
      overlay.context,
      overlay: overlay,
      message: 'Could not delete it on YouTube Music',
      subtitle: 'The link still opens; delete it there to close it',
      icon: Icons.cloud_off_rounded,
      duration: const Duration(seconds: 6),
    );
  }
}

enum _DeleteChoice { withLink, keepLink }

/// Before deleting a playlist that was shared: does the link go too?
class _DeleteSheet extends StatelessWidget {
  const _DeleteSheet({required this.title});

  final String title;

  @override
  Widget build(BuildContext context) {
    final kuro = context.kuro;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(8, 0, 8, 16),
          child: Text(
            '"${title.trim()}" is shared as a link. Delete its copy on '
            'YouTube Music too? Then the link stops opening.',
            style: TextStyle(
              color: kuro.inkSecondary,
              fontSize: 15,
              height: 1.35,
            ),
          ),
        ),
        GlassButton(
          key: const ValueKey('delete_with_link'),
          label: 'Delete the link too',
          icon: Icons.link_off_rounded,
          danger: true,
          expand: true,
          height: 52,
          onTap: () => Navigator.of(context).pop(_DeleteChoice.withLink),
        ),
        const SizedBox(height: 10),
        GlassButton(
          key: const ValueKey('delete_keep_link'),
          label: 'Keep the link working',
          expand: true,
          height: 52,
          onTap: () => Navigator.of(context).pop(_DeleteChoice.keepLink),
        ),
        const SizedBox(height: 6),
        Center(
          child: FlatTextButton(
            label: 'Cancel',
            onTap: () => Navigator.of(context).pop(),
          ),
        ),
        const SizedBox(height: 6),
      ],
    );
  }
}

Future<void> _shareAsText(BuildContext context, PlaylistModel playlist) async {
  try {
    await shareText(playlistAsText(playlist), playlist.title);
  } catch (_) {
    if (!context.mounted) return;
    LiquidGlassToast.show(
      context,
      message: 'Could not open sharing',
      icon: Icons.error_outline_rounded,
    );
  }
}

YtAccountProvider? _account(BuildContext context) {
  try {
    return context.read<YtAccountProvider?>();
  } catch (_) {
    return null;
  }
}

bool _offline(BuildContext context) {
  try {
    return context.read<ConnectivityProvider?>()?.isOffline ?? false;
  } catch (_) {
    return false;
  }
}

sealed class _ShareChoice {
  const _ShareChoice();
}

final class _ShareLink extends _ShareChoice {
  const _ShareLink(this.chosen);
  final SharedPrivacy chosen;
}

final class _SignIn extends _ShareChoice {
  const _SignIn();
}

final class _ShareAsText extends _ShareChoice {
  const _ShareAsText();
}

/// Before the first share: who can open the link (signed in), or a sign-in
/// (signed out); sharing the song list as text is always there.
class _ShareSheet extends StatefulWidget {
  const _ShareSheet({required this.signedIn});

  final bool signedIn;

  @override
  State<_ShareSheet> createState() => _ShareSheetState();
}

class _ShareSheetState extends State<_ShareSheet> {
  SharedPrivacy _privacy = SharedPrivacy.unlisted;

  @override
  Widget build(BuildContext context) {
    final kuro = context.kuro;
    final note = widget.signedIn
        ? 'KURO puts a copy on your YouTube Music account, so the link opens '
              'for anyone, with or without KURO.'
        : 'A link needs your YouTube Music account: KURO puts a copy of the '
              'playlist there, so the link opens for anyone.';
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(8, 0, 8, 12),
          child: Text(
            note,
            style: TextStyle(
              color: kuro.inkSecondary,
              fontSize: 15,
              height: 1.35,
            ),
          ),
        ),
        if (widget.signedIn) ...[
          _PrivacyRow(
            key: const ValueKey('share_unlisted'),
            title: 'Unlisted',
            detail: 'Anyone with the link can open it',
            selected: _privacy == SharedPrivacy.unlisted,
            onTap: () => setState(() => _privacy = SharedPrivacy.unlisted),
          ),
          _PrivacyRow(
            key: const ValueKey('share_public'),
            title: 'Public',
            detail: 'Anyone can also find it on YouTube',
            selected: _privacy == SharedPrivacy.public,
            onTap: () => setState(() => _privacy = SharedPrivacy.public),
          ),
          const SizedBox(height: 14),
          GlassButton(
            label: 'Share link',
            icon: Icons.ios_share_rounded,
            primary: true,
            expand: true,
            height: 52,
            onTap: () => Navigator.of(context).pop(_ShareLink(_privacy)),
          ),
        ] else
          GlassButton(
            label: 'Sign in to YouTube Music',
            primary: true,
            expand: true,
            height: 52,
            onTap: () => Navigator.of(context).pop(const _SignIn()),
          ),
        const SizedBox(height: 6),
        Center(
          child: FlatTextButton(
            label: 'Share as text',
            onTap: () => Navigator.of(context).pop(const _ShareAsText()),
          ),
        ),
        const SizedBox(height: 6),
      ],
    );
  }
}

class _PrivacyRow extends StatelessWidget {
  const _PrivacyRow({
    super.key,
    required this.title,
    required this.detail,
    required this.selected,
    required this.onTap,
  });

  final String title;
  final String detail;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final kuro = context.kuro;
    return Semantics(
      selected: selected,
      button: true,
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        color: kuro.ink,
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      detail,
                      style: TextStyle(color: kuro.inkSecondary, fontSize: 14),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Icon(
                selected
                    ? Icons.check_circle_rounded
                    : Icons.radio_button_unchecked_rounded,
                color: selected ? kuro.ink : kuro.inkMuted,
                size: 24,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
