import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../models/playlist_model.dart';
import '../../providers/library_provider.dart';
import '../../providers/player_provider.dart';
import '../../providers/playlist_pick_session.dart';
import '../../theme/kuro_colors.dart';
import '../glass/glass_kit.dart';
import '../nav/app_navigator.dart';
import '../screens/search_screen.dart';
import '../widgets/liquid_glass_toast.dart';
import 'playlist_pick_scope.dart';

/// The one running "add songs" session, if any. It outlives single pages, so
/// the listener can search, open an artist or an album from the results, and
/// keep tapping "+" the whole way.
class PlaylistPickController {
  PlaylistPickController();

  static final PlaylistPickController shared = PlaylistPickController();

  final ValueNotifier<PlaylistPickSession?> session = ValueNotifier(null);

  /// The page "Done" returns to: the one that started the session.
  Route<dynamic>? origin;

  /// Pops back to where the session started. That ends the session, since the
  /// search page that [openAddSongsSearch] pushed completes.
  void finish() {
    final navigator = appNavigatorKey.currentState;
    final home = origin;
    if (navigator == null) return;
    navigator.popUntil((route) => route == home || route.isFirst);
  }

  /// Makes [next] the running session, started from the page [from].
  void start(PlaylistPickSession next, Route<dynamic>? from) {
    session.value = next;
    origin = from;
  }

  /// Back to nothing running.
  void clear() {
    session.value = null;
    origin = null;
  }
}

/// Opens Search in "add songs" mode for [playlist]: every song row on the way
/// (search, artist, album, playlist pages) gets a "+", a tap adds the song, and
/// a bar shows how many went in. Resolves when the listener is done.
Future<void> openAddSongsSearch(
  BuildContext context,
  PlaylistModel playlist,
) async {
  final controller = PlaylistPickController.shared;
  if (controller.session.value != null) return;
  final session = PlaylistPickSession(
    playlistId: playlist.id,
    playlistTitle: playlist.title,
  );
  controller.start(session, ModalRoute.of(context));
  try {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => Scaffold(
          backgroundColor: Theme.of(context).scaffoldBackgroundColor,
          body: const SearchScreen(),
        ),
      ),
    );
  } finally {
    controller.clear();
  }
  final count = session.addedCount;
  final title = session.playlistTitle;
  session.dispose();
  if (count > 0 && context.mounted) {
    LiquidGlassToast.show(
      context,
      message: count == 1 ? 'Added 1 song' : 'Added $count songs',
      subtitle: title,
      icon: Icons.check_circle_rounded,
    );
  }
}

/// Wraps the whole app: hands the running session to every page, and floats
/// the "add songs" bar above them.
class PlaylistPickHost extends StatelessWidget {
  const PlaylistPickHost({super.key, required this.child, this.controller});

  final Widget child;
  final PlaylistPickController? controller;

  @override
  Widget build(BuildContext context) {
    final source = controller ?? PlaylistPickController.shared;
    return ValueListenableBuilder<PlaylistPickSession?>(
      valueListenable: source.session,
      builder: (context, session, _) {
        return PlaylistPickScope(
          session: session,
          child: session == null
              ? child
              : Stack(
                  children: [
                    Positioned.fill(child: child),
                    PlaylistPickBar(session: session, controller: source),
                  ],
                ),
        );
      },
    );
  }
}

/// The floating bar: playlist name, how many went in, Undo and Done.
class PlaylistPickBar extends StatelessWidget {
  const PlaylistPickBar({
    super.key,
    required this.session,
    required this.controller,
  });

  final PlaylistPickSession session;
  final PlaylistPickController controller;

  Future<void> _undo(BuildContext context) async {
    final library = context.read<LibraryProvider>();
    final n = await session.undoAll(library);
    if (!context.mounted || n == 0) return;
    LiquidGlassToast.show(
      context,
      overlay: appNavigatorKey.currentState?.overlay,
      message: n == 1 ? 'Took 1 song back out' : 'Took $n songs back out',
      subtitle: session.playlistTitle,
      icon: Icons.undo_rounded,
    );
  }

  @override
  Widget build(BuildContext context) {
    final kuro = context.kuro;
    final media = MediaQuery.of(context);
    // Clear of the mini player, which floats at the bottom of the pages.
    final hasSong = context.select<PlayerProvider, bool>(
      (p) => p.currentSong != null,
    );
    final bottom = media.viewInsets.bottom > 0
        ? media.viewInsets.bottom + 8
        : 12 + media.padding.bottom + (hasSong ? 76 : 0);
    return Positioned(
      left: 16,
      right: 16,
      bottom: bottom,
      child: Material(
        type: MaterialType.transparency,
        child: ListenableBuilder(
          listenable: session,
          builder: (context, _) {
            final n = session.addedCount;
            return DecoratedBox(
              decoration: BoxDecoration(
                color: kuro.sheetFill,
                borderRadius: BorderRadius.circular(22),
                border: Border.all(color: kuro.tint(0.12)),
              ),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(18, 8, 8, 8),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            session.playlistTitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: kuro.ink,
                              fontSize: 15,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          Text(
                            n == 0
                                ? 'Tap + on a song to add it'
                                : n == 1
                                ? '1 song added'
                                : '$n songs added',
                            style: TextStyle(
                              color: kuro.inkMuted,
                              fontSize: 13,
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (n > 0)
                      FlatTextButton(
                        label: 'Undo',
                        onTap: () => unawaited(_undo(context)),
                        color: kuro.inkMuted,
                      ),
                    GlassButton(
                      label: 'Done',
                      primary: true,
                      onTap: controller.finish,
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}
