import 'dart:async';

import 'artists_for_you_provider.dart';
import 'connectivity_provider.dart';
import 'home_feed_provider.dart';
import 'library_provider.dart';
import 'player_provider.dart';

/// How the start-up load ended.
enum BootResult {
  /// Everything needed for Home was loaded.
  fresh,

  /// There is no connection: Home opens from what is saved on the device.
  offline,

  /// The time limit passed first; Home opens with what is ready and the rest
  /// keeps loading.
  timedOut,
}

/// Loads what Home needs before it opens, so it appears filled in with fresh
/// rows instead of filling in while the listener watches.
class AppBootstrap {
  const AppBootstrap._();

  /// Longest the listener waits at start-up.
  static const defaultLimit = Duration(seconds: 8);

  /// Runs the start-up load, never longer than [limit]. Never throws.
  static Future<BootResult> run({
    required LibraryProvider library,
    required ConnectivityProvider connectivity,
    required HomeFeedProvider feed,
    required ArtistsForYouProvider artists,
    PlayerProvider? player,
    Duration limit = defaultLimit,
  }) async {
    try {
      return await _load(
        library,
        connectivity,
        feed,
        artists,
        player: player,
      ).timeout(limit);
    } on TimeoutException {
      return BootResult.timedOut;
    } catch (_) {
      return BootResult.timedOut;
    }
  }

  static Future<BootResult> _load(
    LibraryProvider library,
    ConnectivityProvider connectivity,
    HomeFeedProvider feed,
    ArtistsForYouProvider artists, {
    PlayerProvider? player,
  }) async {
    await Future.wait([
      libraryReady(library),
      if (player != null) player.restoreReady,
    ]);
    // What was saved goes first, so an offline or slow start still has rows.
    await feed.hydrate();

    if (!await connectivity.check()) return BootResult.offline;

    artists.onLibraryChanged(library);
    await Future.wait([feed.load(), artists.whenIdle()]);
    return BootResult.fresh;
  }

  /// Completes once [library] has read its saved lists. Anything added before
  /// that can be overwritten by the load.
  static Future<void> libraryReady(LibraryProvider library) async {
    if (!library.isLoading) return;
    final ready = Completer<void>();
    void listener() {
      if (!library.isLoading && !ready.isCompleted) ready.complete();
    }

    library.addListener(listener);
    try {
      await ready.future;
    } finally {
      library.removeListener(listener);
    }
  }
}
