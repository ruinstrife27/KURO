import 'dart:async';

import 'package:youtube_explode_dart/youtube_explode_dart.dart';

import '../models/song_model.dart';
import '../providers/library_provider.dart';
import 'download_failure.dart';
import 'music_service.dart';
import 'offline_lyrics.dart';
import 'offline_media.dart';
import 'storage_service.dart';
import 'youtube_ejs_solver.dart';
import '../utils/constants.dart';

/// Fetches [song] and keeps it on the phone, then lists it under Downloads.
/// True when it was saved (or already was). No toasts and no mobile-data
/// question: the download queue and its callers do those.
///
/// The song's own streams are tried first, so the (slower) search for other
/// addresses only runs when they fail. [onProgress] gets 0..1 as bytes arrive;
/// [isCancelled] is checked as they do; [client] is a connection to reuse.
/// [onFailure] is told why, when it was not saved. [httpClient] is the
/// connection under [client]; with it, a song cut off part-way carries on from
/// where it stopped at the next try.
Future<bool> saveSongOffline(
  SongModel song,
  LibraryProvider library, {
  void Function(double fraction)? onProgress,
  bool Function()? isCancelled,
  YoutubeExplode? client,
  YoutubeHttpClient? httpClient,
  void Function(DownloadFailure reason)? onFailure,
  StorageService? storage,
  OfflineMedia? media,
  OfflineLyrics? lyrics,
  bool replaceExisting = false,
}) async {
  if (!replaceExisting && library.downloadedSongIds.contains(song.id)) {
    return true;
  }
  final store = storage ?? StorageService();

  Future<String> backend() async {
    final renderUrl = await store.getRenderUrl();
    return (renderUrl != null && renderUrl.isNotEmpty)
        ? renderUrl
        : AppConstants.defaultRenderUrl;
  }

  final path = await store.downloadSong(
    songId: song.id,
    onProgress: onProgress,
    isCancelled: isCancelled,
    client: client,
    httpClient: httpClient,
    onFailure: onFailure,
    replaceExisting: replaceExisting,
    fallbackUrls: () async {
      final base = await backend();
      final candidates = await MusicService().resolveStreamCandidates(
        song.id,
        renderBaseUrl: base,
        title: song.title,
        artist: song.artist,
        duration: song.duration,
        bypassCache: true,
        priority: SolverPriority.background,
      );
      // Only full-length fallback URLs (skip capped c=ANDROID adaptive URLs);
      // the optional backend's proxy is the last resort.
      final trimmedBase = base.trim();
      final cleanBase = trimmedBase.endsWith('/')
          ? trimmedBase.substring(0, trimmedBase.length - 1)
          : trimmedBase;
      return [
        for (final c in candidates)
          if (!c.isLocal && c.isFullLength) c.url,
        if (cleanBase.isNotEmpty) '$cleanBase/audio?id=${song.id}',
      ];
    },
  );
  if (path == null) return false;
  await library.markDownloaded(song, deferSave: true);
  // The cover and the details go with the sound, so the song looks right with no
  // network. A picture that will not load never fails the download; it is
  // fetched again at the next start.
  await (media ?? OfflineMedia.shared).save(song);
  // The lyrics go with it too, looked up while the next song downloads. Not
  // waited for: a slow lookup must not hold the queue, and one that fails is
  // tried again at the next start.
  unawaited((lyrics ?? OfflineLyrics.shared).fetchAndSave(song));
  return true;
}
