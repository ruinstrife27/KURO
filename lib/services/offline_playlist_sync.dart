import 'dart:async';

import 'package:flutter/foundation.dart';

import '../models/song_model.dart';
import '../providers/library_provider.dart';
import '../utils/formatters.dart';
import 'debug_log_service.dart';
import 'download_queue.dart';
import 'download_storage.dart';
import 'free_space.dart';
import 'network_kind.dart';
import 'power_state.dart';
import 'storage_service.dart';

/// A sync that did not run because the phone is short of room, or because the
/// downloads reached the storage limit the listener set.
@immutable
class LowSpaceNotice {
  const LowSpaceNotice({
    required this.songs,
    required this.needed,
    required this.free,
    this.overLimit = false,
  });

  /// How many songs are waiting to be fetched.
  final int songs;

  /// About how much they need, and how much is free (as text).
  final String needed;
  final String free;

  /// True when it is the storage limit in the settings that holds them back,
  /// not the phone's free space.
  final bool overLimit;

  String get message => overLimit
      ? (songs == 1
            ? 'Storage limit reached, 1 song is waiting'
            : 'Storage limit reached, $songs songs are waiting')
      : (songs == 1
            ? 'Not enough space to keep 1 song offline'
            : 'Not enough space to keep $songs songs offline');

  String get detail => overLimit
      ? 'They need about $needed. Raise the limit in Settings, Storage'
      : (free.isEmpty
            ? 'They need about $needed'
            : 'They need about $needed, $free is free');

  @override
  bool operator ==(Object other) =>
      other is LowSpaceNotice &&
      other.songs == songs &&
      other.needed == needed &&
      other.free == free &&
      other.overLimit == overLimit;

  @override
  int get hashCode => Object.hash(songs, needed, free, overLimit);
}

/// Keeps the playlists marked "Keep offline" on the phone, and the most played
/// songs when the listener asked for that: fetches what is missing, now and
/// whenever songs are added, and keeps the downloads under the storage limit.
///
/// It never asks anything, so it only downloads when nothing needs asking: not
/// on mobile data (whatever the Wi-Fi-only setting says), not with no
/// connection, not while on battery when the listener wants the charger, and
/// not when the phone is short of room or the storage limit is reached. It
/// tries again the next time something changes or the app is opened.
class OfflinePlaylistSync {
  OfflinePlaylistSync(
    this.library, {
    DownloadQueue? queue,
    StorageService? storage,
    DownloadStorage? downloads,
    this.delay = const Duration(milliseconds: 600),
  }) : _queue = queue ?? DownloadQueue.shared,
       _storage = storage ?? StorageService(),
       downloads = downloads ?? DownloadStorage(library, storage: storage);

  /// The sync the app runs, once [attach] has been called.
  static OfflinePlaylistSync? shared;

  /// Set while the last sync was held back for lack of room, and cleared by
  /// the next one that is not (or when nothing is left to fetch). The app
  /// tells the listener once per change, and the Downloads tab keeps showing
  /// it. Being a notifier, an unchanged notice does not fire again.
  static final ValueNotifier<LowSpaceNotice?> lowSpace = ValueNotifier(null);

  final StreamController<int> _removedForLimit =
      StreamController<int>.broadcast();

  /// How many least played downloads were deleted to stay under the storage
  /// limit, each time that happens.
  Stream<int> get removedForLimit => _removedForLimit.stream;

  /// Starts following [library]: songs added to a playlist kept offline are
  /// fetched, and the ones missing now are looked for once it has loaded.
  static OfflinePlaylistSync attach(LibraryProvider library) {
    final sync = OfflinePlaylistSync(library);
    shared = sync;
    library.onOfflineWanted = sync.schedule;
    // Each finished run of downloads may push the total over the limit.
    sync._finishedSub = DownloadQueue.shared.finished.listen(
      (_) => unawaited(sync.enforceCap()),
    );
    // Plugging the phone in is not announced, so look again now and then.
    sync._tick = Timer.periodic(
      const Duration(minutes: 20),
      (_) => unawaited(sync.sync()),
    );
    unawaited(
      (library.isLoading ? library.loadLibraryData() : Future<void>.value())
          .then((_) async {
            await sync.enforceCap();
            await sync.sync();
          }),
    );
    return sync;
  }

  final LibraryProvider library;
  final DownloadQueue _queue;
  final StorageService _storage;
  final DownloadStorage downloads;

  /// Changes in a burst (adding ten songs) become one sync.
  final Duration delay;

  Timer? _timer;
  Timer? _tick;
  StreamSubscription<DownloadSummary>? _finishedSub;

  /// Syncs soon; several calls close together make one.
  void schedule() {
    _timer?.cancel();
    _timer = Timer(delay, () => unawaited(sync()));
  }

  /// A download setting changed (the limit, charging only, most played):
  /// apply the limit and look again for what to fetch.
  Future<void> settingsChanged() async {
    await enforceCap();
    await sync();
  }

  /// Deletes the least played downloads while the total is over the limit.
  Future<int> enforceCap() async {
    try {
      final removed = await downloads.enforceCap();
      if (removed.isNotEmpty && !_removedForLimit.isClosed) {
        _removedForLimit.add(removed.length);
      }
      return removed.length;
    } catch (_) {
      return 0;
    }
  }

  /// Puts the missing songs of the playlists kept offline, and of the most
  /// played songs when that is on, in the download queue, when that can be
  /// done without asking. Returns how many were added.
  Future<int> sync() async {
    final kept = library.songsToKeepOffline();
    try {
      final autoCount = await _storage.getAutoDownloadCount();
      final keptIds = {for (final s in kept) s.id};
      bool wanted(SongModel s) =>
          !library.downloadedSongIds.contains(s.id) &&
          !library.isSkippedOffline(s.id) &&
          !keptIds.contains(s.id);
      // Liked songs come first, so they get the room under the storage limit
      // before the most played do.
      final favorites = <SongModel>[
        if (await _storage.getKeepFavorites())
          for (final s in library.favorites)
            if (wanted(s)) s,
      ];
      final favoriteIds = {for (final s in favorites) s.id};
      final auto = <SongModel>[
        ...favorites,
        if (autoCount > 0)
          for (final s in library.topPlayed(autoCount))
            if (wanted(s) && !favoriteIds.contains(s.id)) s,
      ];
      if (kept.isEmpty && auto.isEmpty) {
        lowSpace.value = null;
        return 0;
      }
      if (await NetworkType.current() == NetworkKind.none) return 0;
      if (await _storage.downloadGate() != DownloadGate.go) return 0;
      if (await _storage.getChargingOnly() &&
          await PowerState.charging() == false) {
        return 0;
      }

      final quality = await _storage.getEffectiveDownloadQuality();
      var autoTodo = auto;

      // The storage limit: what is kept offline must fit, the rest is trimmed
      // to what is left.
      final capMB = await _storage.getDownloadCapMB();
      if (capMB > 0) {
        final room = capMB * 1024 * 1024 - await downloads.usedBytes();
        final keptNeed = FreeSpace.estimate(kept, quality);
        if (kept.isNotEmpty && keptNeed > room) {
          lowSpace.value = LowSpaceNotice(
            songs: kept.length,
            needed: Formatters.formatBytes(keptNeed),
            free: '',
            overLimit: true,
          );
          return 0;
        }
        var left = room - keptNeed;
        final fitting = <SongModel>[];
        for (final s in auto) {
          final need = FreeSpace.estimate([s], quality);
          if (need > left) break;
          left -= need;
          fitting.add(s);
        }
        autoTodo = fitting;
      }
      final todo = [...kept, ...autoTodo];
      if (todo.isEmpty) return 0;

      final space = await FreeSpace.check(todo, storage: _storage);
      if (space.low) {
        DebugLogService().storage(
          'OfflinePlaylistSync',
          'Not fetching ${todo.length} songs for playlists kept offline: '
              'they need about ${space.neededText}, ${space.freeText} is free',
        );
        // Only what the listener asked to keep is worth a warning.
        if (kept.isNotEmpty) {
          lowSpace.value = LowSpaceNotice(
            songs: todo.length,
            needed: space.neededText,
            free: space.freeText,
          );
        }
        return 0;
      }
      lowSpace.value = null;

      final keptPlaylists = library.keptOfflineWithMissing;
      final label = kept.isEmpty
          ? (autoTodo.every((s) => favoriteIds.contains(s.id))
                ? 'Favourites'
                : autoTodo.any((s) => favoriteIds.contains(s.id))
                ? 'Favourites and most played'
                : 'Most played')
          : (autoTodo.isEmpty && keptPlaylists.length == 1
                ? keptPlaylists.first.title
                : null);
      return _queue.enqueue(
        todo,
        label: label,
        skip: library.downloadedSongIds,
      );
    } catch (_) {
      return 0;
    }
  }

  void dispose() {
    _timer?.cancel();
    _tick?.cancel();
    _finishedSub?.cancel();
    _removedForLimit.close();
    if (library.onOfflineWanted == schedule) library.onOfflineWanted = null;
    if (identical(shared, this)) shared = null;
  }
}
