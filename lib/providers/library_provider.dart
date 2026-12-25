import 'dart:async';

import 'package:flutter/foundation.dart';
import '../models/album_metadata.dart';
import '../models/blocked_content.dart';
import '../models/followed_artist.dart';
import '../models/listening_habits.dart';
import '../models/listening_stats.dart';
import '../models/onboarding_profile.dart';
import '../models/play_counts.dart';
import '../models/song_model.dart';
import '../models/playlist_model.dart';
import '../models/year_wrapped.dart';
import '../services/artist_details_filler.dart';
import '../services/artist_key.dart';
import '../services/library_import.dart';
import '../services/offline_lyrics.dart';
import '../services/offline_media.dart';
import '../services/storage_service.dart';
import '../services/debug_log_service.dart';

class LibraryProvider extends ChangeNotifier {
  final StorageService _storage = StorageService();

  List<SongModel> _favorites = [];
  List<PlaylistModel> _playlists = [];
  List<SongModel> _history = [];
  List<SongModel> _downloadedSongs = [];
  List<FollowedArtist> _followed = [];
  List<BlockedArtist> _blockedArtists = [];
  List<BlockedSong> _blockedSongs = [];
  BlocklistSnapshot? _blocklistCache;
  final Set<String> _downloadedSongIds = {};
  final Set<String> _detailsTried = {};
  bool _isLoading = true;
  String? _lastPlaylistId;
  Set<String> _offlineSkipped = {};
  PlayCounts _playCounts = PlayCounts();
  ListeningHabits _habits = ListeningHabits();

  List<SongModel> get favorites => _favorites;
  List<PlaylistModel> get playlists => _playlists;
  List<SongModel> get history => _history;
  List<SongModel> get downloadedSongs => List.unmodifiable(_downloadedSongs);
  Set<String> get downloadedSongIds => _downloadedSongIds;
  bool get isLoading => _isLoading;

  /// Artists the listener follows, newest first.
  List<FollowedArtist> get followedArtists => List.unmodifiable(_followed);

  /// Artists the listener blocked ("Don't play"), newest first.
  List<BlockedArtist> get blockedArtists => List.unmodifiable(_blockedArtists);

  /// Songs the listener blocked ("Don't play"), newest first.
  List<BlockedSong> get blockedSongs => List.unmodifiable(_blockedSongs);

  /// Fast O(1) lookup snapshot for blocked songs and artists.
  BlocklistSnapshot get blocklist =>
      _blocklistCache ??= BlocklistSnapshot.fromItems(
        songs: _blockedSongs,
        artists: _blockedArtists,
      );

  void _invalidateBlocklistCache() {
    _blocklistCache = null;
  }

  bool isSongBlocked(SongModel song) => blocklist.isSongBlocked(song);

  bool isSongIdBlocked(String songId) => blocklist.isSongIdBlocked(songId);

  bool isArtistBlocked({required String name, String? browseId}) =>
      blocklist.isArtistBlocked(name: name, browseId: browseId);

  LibraryProvider({DateTime Function()? clock}) : _clock = clock ?? DateTime.now {
    loadLibraryData();
  }

  final DateTime Function() _clock;
  Map<String, int> _playedAt = {};

  ListeningStats _stats = ListeningStats();

  /// This week's plays, minutes and most played artist.
  WeekSummary get thisWeek => _stats.week(_clock());

  /// The artists played most over the last months (everything the listening
  /// stats keep), most played first. Unlike [thisWeek] this is not limited to
  /// seven days or five artists.
  List<ArtistTime> get topArtistsOverall =>
      _stats.topArtists(now: _clock());

  /// Minutes listened on each of the last seven days, today last.
  List<int> get weekMinutes => _stats.weekMinutes(_clock());

  /// Days in a row something was played.
  int get listeningStreak => _stats.streak(_clock());

  /// The last year in numbers, for the recap page.
  RecapSummary get recap => _stats.recap(_clock());

  Map<int, YearWrappedSummary> _wrappedArchive = {};
  final Map<({int year, int dayKey}), YearWrappedSummary> _wrappedCache = {};
  Map<String, CachedArtistPortrait> _artistPortraits = {};
  String _profileName = '';
  OnboardingProfile _onboardingProfile = OnboardingProfile.empty;
  bool _historyMutatedDuringLoad = false;

  void _invalidateWrappedCache() {
    if (_wrappedCache.isNotEmpty) _wrappedCache.clear();
  }

  /// Cached artist portraits (by primary artist key) loaded from disk.
  Map<String, CachedArtistPortrait> get artistPortraits =>
      Map.unmodifiable(_artistPortraits);

  /// Calendar years that have listening data (live or archived), newest first.
  List<int> get wrappedYears {
    final years = <int>{..._stats.availableYears(), ..._wrappedArchive.keys};
    final list = years.toList()..sort((a, b) => b.compareTo(a));
    return list;
  }

  /// Syncs the listener's display name so Wrapped greets them accurately.
  void syncProfileName(String name) {
    final clean = name.trim();
    if (_profileName == clean) return;
    _profileName = clean;
    _invalidateWrappedCache();
    Future.microtask(notifyListeners);
  }

  /// Year Wrapped for [year] (using archived data once pruned from daily stats).
  YearWrappedSummary wrappedForYear(int year) {
    final now = _clock();
    final dayKey = now.year * 10000 + now.month * 100 + now.day;
    final cacheKey = (year: year, dayKey: dayKey);
    final cached = _wrappedCache[cacheKey];
    if (cached != null) return cached;

    final hasLive = _stats.availableYears().contains(year);
    if (!hasLive && _wrappedArchive.containsKey(year)) {
      final archived = _wrappedArchive[year]!
          .withArtistPortraits(_artistPortraits)
          .withListenerName(_profileName);
      _wrappedCache[cacheKey] = archived;
      return archived;
    }
    var summary = YearWrappedBuilder.build(
      year: year,
      stats: _stats,
      habits: _habits,
      playCounts: _playCounts,
      followed: _followed,
      cachedPortraits: _artistPortraits,
      now: now,
      listenerName: _profileName,
      preferredVibes: _onboardingProfile.vibes,
      playlists: _playlists,
      favorites: _favorites,
    );
    if (summary.isEmpty && year == now.year && !_stats.isEmpty) {
      summary = YearWrappedBuilder.build(
        year: year,
        stats: _stats,
        habits: _habits,
        playCounts: _playCounts,
        followed: _followed,
        cachedPortraits: _artistPortraits,
        now: now,
        rolling: true,
        listenerName: _profileName,
        preferredVibes: _onboardingProfile.vibes,
        playlists: _playlists,
        favorites: _favorites,
      );
    }
    _wrappedCache[cacheKey] = summary;
    return summary;
  }

  /// Latest Year Wrapped summary (falls back to rolling 12 months if early in year).
  YearWrappedSummary get currentWrapped {
    final now = _clock();
    final current = wrappedForYear(now.year);
    if (!current.isEmpty) return current;
    final years = wrappedYears;
    if (years.isNotEmpty) return wrappedForYear(years.first);
    return current;
  }

  /// Merges newly resolved artist portraits into memory and updates archives.
  void rememberArtistPortraits(Map<String, CachedArtistPortrait> portraits) {
    if (portraits.isEmpty) return;
    _artistPortraits = {..._artistPortraits, ...portraits};
    var archiveUpdated = false;
    for (final entry in _wrappedArchive.entries.toList()) {
      final enriched = entry.value.withArtistPortraits(_artistPortraits);
      _wrappedArchive[entry.key] = enriched;
      archiveUpdated = true;
    }
    notifyListeners();
    if (archiveUpdated) {
      unawaited(_storage.saveWrappedArchive(_wrappedArchive));
    }
  }

  /// Seconds listened but not saved yet; saved in steps so the phone is not
  /// written to every few seconds.
  int _unsavedSeconds = 0;

  /// How often [songId] was played, and its first and last play when known.
  PlayTally? playTallyOf(String songId) => _playCounts.tallyOf(songId);

  /// The top songs of each month and the hours music is played.
  ListeningHabits get habits => _habits;

  /// Every song counted, with its plays.
  Iterable<PlayTally> get playTallies => _playCounts.tallies;

  /// When [songId] was last played, or null when unknown (history saved
  /// before play times were kept).
  DateTime? playedAt(String songId) {
    final millis = _playedAt[songId];
    return millis == null ? null : DateTime.fromMillisecondsSinceEpoch(millis);
  }

  bool _disposed = false;

  /// A load that finishes after the provider is gone must not notify it.
  @override
  void notifyListeners() {
    _invalidateWrappedCache();
    if (!_disposed) super.notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    // Downloads waiting out their Undo are deleted now, as promised.
    for (final r in _removals) {
      if (!r.pending) continue;
      r._timer?.cancel();
      unawaited(_finishRemoval(r).catchError((_) {}));
    }
    if (_downloadSaveTimer?.isActive ?? false) {
      _downloadSaveTimer!.cancel();
      unawaited(flushDownloadedSongs().catchError((_) {}));
    }
    super.dispose();
  }

  Future<void>? _loadFuture;

  /// Loads everything from storage. Calls made while a load is already running
  /// share it, so an older load can never finish last and overwrite newer
  /// changes such as a song marked as downloaded in the meantime.
  Future<void> loadLibraryData() => _loadFuture ??= _loadAll().whenComplete(() => _loadFuture = null);

  Future<void> _loadAll() async {
    await _flushIfPending(); // a reload must not drop songs still to be saved
    _isLoading = true;
    _historyMutatedDuringLoad = false;
    notifyListeners();

    final favorites = await _storage.loadFavorites();
    final playlists = await _storage.loadPlaylists();
    final history = await _storage.loadHistory();
    final playedAt = await _storage.loadHistoryPlayedAt();
    final stats = await _storage.loadListeningStats();
    final downloadedSongs = await _storage.loadDownloadedSongs();
    final followed = await _storage.loadFollowedArtists();
    final blockedArtists = await _storage.loadBlockedArtists();
    final blockedSongs = await _storage.loadBlockedSongs();
    final lastPlaylistId = await _storage.loadLastPlaylistId();
    final offlineSkipped = await _storage.loadOfflineSkipped();
    final playCounts = await _storage.loadPlayCounts();
    final habits = await _storage.loadListeningHabits();
    final pinned = await _storage.loadPinnedPlaylists();
    final wrappedArchive = await _storage.loadWrappedArchive();
    final artistPortraits = await _storage.loadArtistPortraits();
    final profileName = await _storage.loadProfileName();
    final onboardingProfile = await _storage.loadOnboardingProfile();

    _favorites = favorites;
    _playlists = playlists;
    _downloadedSongs = downloadedSongs;
    _followed = followed;
    _blockedArtists = blockedArtists;
    _blockedSongs = blockedSongs;
    _invalidateBlocklistCache();
    _lastPlaylistId = lastPlaylistId;
    _offlineSkipped = offlineSkipped;
    _pinned = pinned;
    _artistPortraits = artistPortraits;
    _profileName = profileName;
    _onboardingProfile = onboardingProfile;

    if (!_historyMutatedDuringLoad) {
      _history = history;
      _playedAt = playedAt;
      _stats = stats;
      _playCounts = playCounts;
      _habits = habits;
      _wrappedArchive = wrappedArchive;
    } else if (_wrappedArchive.isEmpty && wrappedArchive.isNotEmpty) {
      _wrappedArchive = wrappedArchive;
    }

    if (_backfillFirstSongsFromPlayCounts()) {
      await _storage.saveListeningHabits(_habits);
    }

    if (_archivePriorYearsInMemory()) {
      await _storage.saveWrappedArchive(_wrappedArchive);
    }

    _downloadedSongIds.clear();
    for (final song in _downloadedSongs) {
      _downloadedSongIds.add(song.id);
    }

    _isLoading = false;
    notifyListeners();
  }

  bool isFavorite(String songId) {
    return _favorites.any((s) => s.id == songId);
  }

  Set<String> _pinned = {};

  /// Playlists pinned to the top of the Library (only ones that still exist).
  Set<String> get pinnedPlaylistIds => {
    for (final p in _playlists)
      if (_pinned.contains(p.id)) p.id,
  };

  bool isPinned(String playlistId) => _pinned.contains(playlistId);

  /// Pins [playlistId] to the top of the Library, or unpins it.
  Future<void> togglePin(String playlistId) async {
    if (!_pinned.remove(playlistId)) _pinned.add(playlistId);
    // Forget pins of playlists that are gone, so the list cannot grow for ever.
    final existing = {for (final p in _playlists) p.id};
    _pinned.removeWhere((id) => !existing.contains(id));
    notifyListeners();
    await _storage.savePinnedPlaylists(_pinned);
  }

  /// Takes these songs out of the favourites at once. Returns what was removed
  /// and where, for [restoreFavorites].
  List<RemovedFavorite> removeFavorites(Iterable<String> songIds) {
    final ids = songIds.toSet();
    final removed = <RemovedFavorite>[
      for (var i = 0; i < _favorites.length; i++)
        if (ids.contains(_favorites[i].id)) RemovedFavorite(_favorites[i], i),
    ];
    if (removed.isEmpty) return removed;
    _favorites.removeWhere((s) => ids.contains(s.id));
    notifyListeners();
    for (final r in removed) {
      onFavoriteChanged?.call(r.song, false);
    }
    unawaited(_storage.saveFavorites(_favorites));
    return removed;
  }

  /// Puts removed favourites back where they were (songs liked again in the
  /// meantime are left as they are).
  Future<void> restoreFavorites(List<RemovedFavorite> removed) async {
    var changed = false;
    for (final r in [...removed]..sort((a, b) => a.index - b.index)) {
      if (_favorites.any((s) => s.id == r.song.id)) continue;
      _favorites.insert(r.index.clamp(0, _favorites.length), r.song);
      onFavoriteChanged?.call(r.song, true);
      changed = true;
    }
    if (!changed) return;
    notifyListeners();
    await _storage.saveFavorites(_favorites);
  }

  /// Takes these songs out of a playlist at once. Returns what was removed and
  /// where; [restoreSongs] puts them back. Unlike [removeSongsFromPlaylist] the
  /// list changes before this returns, so a swiped row can go at once.
  List<RemovedSong> takeSongsFromPlaylist(
    String playlistId,
    Iterable<String> songIds,
  ) {
    final index = _playlists.indexWhere((p) => p.id == playlistId);
    if (index == -1) return const [];
    final ids = songIds.toSet();
    final songs = _playlists[index].songs;
    final removed = [
      for (var i = 0; i < songs.length; i++)
        if (ids.contains(songs[i].id)) RemovedSong(playlistId, songs[i], i),
    ];
    if (removed.isEmpty) return removed;
    _playlists[index] = _playlists[index].copyWith(
      songs: [
        for (final s in songs)
          if (!ids.contains(s.id)) s,
      ],
    );
    notifyListeners();
    unawaited(_storage.savePlaylists(_playlists));
    return removed;
  }

  /// Puts several removed songs back, each where it stood.
  Future<void> restoreSongs(List<RemovedSong> removed) async {
    for (final r in [...removed]..sort((a, b) => a.index - b.index)) {
      await restoreSong(r);
    }
  }

  /// Takes these songs off the Downloads list now and deletes their files
  /// after [delay], unless [undoDownloadRemoval] is called first. The list
  /// changes at once, so a row swiped away can go; the files stay long enough
  /// for Undo to cost nothing.
  DownloadRemoval removeDownloadsWithUndo(
    Iterable<String> songIds, {
    Duration delay = const Duration(seconds: 6),
  }) {
    final ids = {
      for (final id in songIds)
        if (_downloadedSongIds.contains(id)) id,
    };
    final removed = [
      for (var i = 0; i < _downloadedSongs.length; i++)
        if (ids.contains(_downloadedSongs[i].id)) (i, _downloadedSongs[i]),
    ];
    final removal = DownloadRemoval._(removed);
    if (removed.isEmpty) return removal..done = true;
    _downloadedSongs.removeWhere((s) => ids.contains(s.id));
    _downloadedSongIds.removeAll(ids);
    notifyListeners();
    removal._timer = Timer(delay, () => unawaited(_finishRemoval(removal)));
    _removals
      ..removeWhere((r) => r.done)
      ..add(removal);
    return removal;
  }

  final List<DownloadRemoval> _removals = [];

  /// Puts back the songs of [removal] when their files are still there.
  void undoDownloadRemoval(DownloadRemoval removal) {
    if (removal.done) return;
    removal._timer?.cancel();
    removal.done = true;
    for (final (index, song) in removal._songs) {
      if (_downloadedSongIds.contains(song.id)) continue;
      _downloadedSongs.insert(index.clamp(0, _downloadedSongs.length), song);
      _downloadedSongIds.add(song.id);
    }
    notifyListeners();
  }

  Future<void> _finishRemoval(DownloadRemoval removal) async {
    if (removal.done) return;
    removal.done = true;
    // A song downloaded again meanwhile keeps its file.
    final ids = [
      for (final (_, song) in removal._songs)
        if (!_downloadedSongIds.contains(song.id)) song.id,
    ];
    if (ids.isEmpty) return;
    await _flushIfPending();
    var skipped = false;
    for (final id in ids) {
      await _storage.deleteCachedTrack(id);
      await OfflineMedia.shared.remove(id);
      await OfflineLyrics.shared.remove(id);
      // As with [deleteDownload]: kept offline or often played, it is not
      // fetched again behind the listener's back.
      if (_playlists.any(
            (p) => p.keepOffline && p.songs.any((s) => s.id == id),
          ) ||
          _playCounts.top(autoRememberLimit).any((s) => s.id == id)) {
        skipped |= _offlineSkipped.add(id);
      }
    }
    if (skipped) await _storage.saveOfflineSkipped(_offlineSkipped);
    await _storage.saveDownloadedSongs(_downloadedSongs);
    DebugLogService().storage(
      'LibraryProvider',
      'Removed ${ids.length} downloads from the offline library',
    );
  }

  /// Told whenever the listener likes ([liked] true) or un-likes a song here.
  /// The app uses it to pass the like on to YouTube when the listener asked for
  /// that. Songs copied in from YouTube do not go through it.
  void Function(SongModel song, bool liked)? onFavoriteChanged;

  Future<void> toggleFavorite(SongModel song) async {
    final exists = _favorites.any((s) => s.id == song.id);
    if (exists) {
      _favorites.removeWhere((s) => s.id == song.id);
    } else {
      _favorites.insert(0, song.copyWith(isFavorite: true));
    }
    notifyListeners();
    onFavoriteChanged?.call(song, !exists);
    await _storage.saveFavorites(_favorites);
  }

  /// Imported playlists carry this prefix in their id, so a later sync updates
  /// them instead of copying them again.
  static const youtubePlaylistPrefix = 'yt_';

  /// Spotify playlists imported by link carry this prefix so re-importing the
  /// same playlist updates it in place instead of making a duplicate.
  static const spotifyPlaylistPrefix = 'sp_';

  /// Copies what was read from the listener's YouTube Music library onto this
  /// phone: liked songs not here yet join the favourites (after the ones liked
  /// here), and each playlist is added, or updated when it was imported before
  /// (songs added to it here are kept). Nothing is removed, and nothing is sent
  /// anywhere. Returns how many songs were new and how many playlists changed.
  Future<({int songs, int playlists})> importYoutube({
    required List<SongModel> songs,
    required List<ImportedPlaylist> playlists,
  }) async {
    final known = {for (final s in _favorites) s.id};
    var newSongs = 0;
    for (final song in songs) {
      if (known.add(song.id)) {
        _favorites.add(song.copyWith(isFavorite: true));
        newSongs++;
      }
    }

    var changedPlaylists = 0;
    for (final imported in playlists) {
      final id = '$youtubePlaylistPrefix${imported.id}';
      final at = _playlists.indexWhere((p) => p.id == id);
      if (at < 0) {
        _playlists.add(
          PlaylistModel(
            id: id,
            title: imported.title,
            thumbnailUrl: imported.thumbnailUrl,
            author: 'YouTube Music',
            songs: [...imported.songs],
          ),
        );
        changedPlaylists++;
        continue;
      }
      final current = _playlists[at];
      final fromYoutube = {for (final s in imported.songs) s.id};
      final merged = [
        ...imported.songs,
        for (final s in current.songs)
          if (!fromYoutube.contains(s.id)) s,
      ];
      final same =
          merged.length == current.songs.length &&
          current.title == imported.title &&
          [for (final s in merged) s.id].join(',') ==
              [for (final s in current.songs) s.id].join(',');
      if (same) continue;
      _playlists[at] = current.copyWith(
        title: imported.title,
        thumbnailUrl: imported.thumbnailUrl ?? current.thumbnailUrl,
        songs: merged,
      );
      changedPlaylists++;
    }

    if (newSongs > 0) await _storage.saveFavorites(_favorites);
    if (changedPlaylists > 0) await _storage.savePlaylists(_playlists);
    if (newSongs > 0 || changedPlaylists > 0) notifyListeners();
    return (songs: newSongs, playlists: changedPlaylists);
  }

  /// Saves or updates an imported Spotify playlist in the local library under
  /// `sp_<spotifyId>`, preserving any extra songs the listener manually added
  /// in KURO.
  Future<({PlaylistModel playlist, bool created, int addedSongs})>
  importSpotifyPlaylist({
    required String spotifyId,
    required String title,
    required List<SongModel> songs,
    String description = '',
    String? thumbnailUrl,
    String? owner,
  }) async {
    final id = '$spotifyPlaylistPrefix$spotifyId';
    final cleanTitle = title.trim().isEmpty ? 'Spotify Playlist' : title.trim();
    final cleanDesc = description.trim();
    final cleanAuthor = (owner != null && owner.trim().isNotEmpty)
        ? owner.trim()
        : 'Spotify';

    final seen = <String>{};
    final uniqueSongs = [
      for (final s in songs)
        if (s.id.isNotEmpty && seen.add(s.id)) s,
    ];

    final at = _playlists.indexWhere((p) => p.id == id);
    if (at < 0) {
      final created = PlaylistModel(
        id: id,
        title: cleanTitle,
        description: cleanDesc,
        thumbnailUrl: thumbnailUrl,
        author: cleanAuthor,
        songs: uniqueSongs,
        createdAt: _clock(),
      );
      _playlists.add(created);
      _invalidateWrappedCache();
      notifyListeners();
      await _storage.savePlaylists(_playlists);
      return (
        playlist: created,
        created: true,
        addedSongs: uniqueSongs.length,
      );
    }

    final current = _playlists[at];
    final existingIds = {for (final s in current.songs) s.id};
    final importedIds = {for (final s in uniqueSongs) s.id};
    final addedSongs = [
      for (final s in uniqueSongs)
        if (!existingIds.contains(s.id)) s,
    ].length;

    final merged = [
      ...uniqueSongs,
      for (final s in current.songs)
        if (!importedIds.contains(s.id)) s,
    ];

    final nextThumb = (thumbnailUrl != null && thumbnailUrl.trim().isNotEmpty)
        ? thumbnailUrl.trim()
        : current.thumbnailUrl;
    final nextDesc = cleanDesc.isNotEmpty ? cleanDesc : current.description;

    final sameSongs =
        merged.length == current.songs.length &&
        [for (final s in merged) s.id].join(',') ==
            [for (final s in current.songs) s.id].join(',');
    final sameMeta =
        current.title == cleanTitle &&
        current.description == nextDesc &&
        current.thumbnailUrl == nextThumb &&
        current.author == cleanAuthor;

    if (sameSongs && sameMeta) {
      return (playlist: current, created: false, addedSongs: 0);
    }

    final updated = current.copyWith(
      title: cleanTitle,
      description: nextDesc,
      thumbnailUrl: nextThumb,
      author: cleanAuthor,
      songs: merged,
    );
    _playlists[at] = updated;
    _invalidateWrappedCache();
    notifyListeners();
    await _storage.savePlaylists(_playlists);
    if (updated.keepOffline && addedSongs > 0) {
      onOfflineWanted?.call();
    }
    return (playlist: updated, created: false, addedSongs: addedSongs);
  }

  /// Fills in the portrait and audience of followed artists saved without them
  /// (those picked in the introduction), three at a time, and keeps them. An
  /// artist the service cannot answer for is asked again the next time.
  Future<void> completeFollowedArtists(ArtistDetailsFiller filler) async {
    final todo = [
      for (final a in _followed)
        if (a.needsDetails && _detailsTried.add(a.browseId)) a,
    ];
    var changed = false;
    Future<void> one(FollowedArtist artist) async {
      final found = await filler.forFollowed(artist);
      if (found.isEmpty) {
        _detailsTried.remove(artist.browseId);
        return;
      }
      final at = _followed.indexWhere((a) => a.browseId == artist.browseId);
      if (at < 0) return; // unfollowed meanwhile
      final now = _followed[at];
      final next = now.copyWith(
        imageUrl: now.hasImage ? null : found.photoUrl,
        audience: found.audience,
      );
      if (next.imageUrl == now.imageUrl && next.audience == now.audience) return;
      _followed[at] = next;
      changed = true;
      notifyListeners();
    }

    for (var i = 0; i < todo.length; i += 3) {
      await Future.wait([for (final a in todo.skip(i).take(3)) one(a)]);
    }
    if (changed) await _storage.saveFollowedArtists(_followed);
  }

  bool isFollowing(String browseId) => _followed.any((a) => a.browseId == browseId);

  /// Follows [artist], or stops following when already followed.
  Future<void> toggleFollow(FollowedArtist artist) async {
    if (isFollowing(artist.browseId)) {
      _followed.removeWhere((a) => a.browseId == artist.browseId);
    } else {
      _followed.insert(0, artist);
    }
    notifyListeners();
    await _storage.saveFollowedArtists(_followed);
  }

  /// Blocks [song] ("Don't play this song"). If the song is currently in Liked
  /// Songs, it is removed from favourites automatically and captured in the
  /// returned [SongBlockUndo] token so an Undo tap restores both states.
  Future<SongBlockUndo> blockSong(SongModel song) async {
    final cleanId = song.id.trim();
    if (cleanId.isEmpty) {
      return const SongBlockUndo(songId: '', wasAlreadyBlocked: false);
    }
    final alreadyBlocked = _blockedSongs.any((s) => s.id == cleanId);
    RemovedFavorite? removedFav;
    final favIndex = _favorites.indexWhere((s) => s.id == cleanId);
    if (favIndex != -1) {
      final favSong = _favorites.removeAt(favIndex);
      removedFav = RemovedFavorite(favSong, favIndex);
      onFavoriteChanged?.call(favSong, false);
    }

    _blockedSongs.removeWhere((s) => s.id == cleanId);
    _blockedSongs.insert(
      0,
      BlockedSong.fromSong(song, blockedAt: _clock()),
    );
    _invalidateBlocklistCache();
    notifyListeners();

    if (removedFav != null) {
      await _storage.saveFavorites(_favorites);
    }
    await _storage.saveBlockedSongs(_blockedSongs);
    return SongBlockUndo(
      songId: cleanId,
      wasAlreadyBlocked: alreadyBlocked,
      removedFavorite: removedFav,
    );
  }

  /// Unblocks the song with [songId].
  Future<void> unblockSong(String songId) async {
    final before = _blockedSongs.length;
    _blockedSongs.removeWhere((s) => s.id == songId);
    if (_blockedSongs.length == before) return;
    _invalidateBlocklistCache();
    notifyListeners();
    await _storage.saveBlockedSongs(_blockedSongs);
  }

  /// Reverts a [blockSong] action, unblocking the song (if newly blocked) and
  /// restoring it to Liked Songs if it was auto-unliked.
  Future<void> undoSongBlock(SongBlockUndo undo) async {
    if (undo.songId.isEmpty) return;
    var blockChanged = false;
    if (!undo.wasAlreadyBlocked) {
      final before = _blockedSongs.length;
      _blockedSongs.removeWhere((s) => s.id == undo.songId);
      blockChanged = _blockedSongs.length != before;
      if (blockChanged) _invalidateBlocklistCache();
    }
    if (undo.removedFavorite != null) {
      await restoreFavorites([undo.removedFavorite!]);
    } else if (blockChanged) {
      notifyListeners();
    }
    if (blockChanged) {
      await _storage.saveBlockedSongs(_blockedSongs);
    }
  }

  /// Blocks an artist ("Don't play this artist"). If the artist is currently
  /// followed, they are unfollowed automatically and captured in the returned
  /// [ArtistBlockUndo] token so Undo restores the follow.
  Future<ArtistBlockUndo> blockArtist({
    required String name,
    String? browseId,
    String? imageUrl,
  }) async {
    final cleanName = name.trim();
    final key = normalizeArtistKey(cleanName);
    final cleanBrowseId = (browseId != null && browseId.trim().isNotEmpty)
        ? browseId.trim()
        : null;
    if (key.isEmpty && cleanBrowseId == null) {
      return const ArtistBlockUndo(key: '', wasAlreadyBlocked: false);
    }

    bool matchesBlocked(BlockedArtist a) =>
        (key.isNotEmpty && a.key == key) ||
        (cleanBrowseId != null && a.browseId == cleanBrowseId);

    final existing = _blockedArtists.where(matchesBlocked).firstOrNull;
    final alreadyBlocked = existing != null;

    FollowedArtist? removedFollow;
    var removedFollowIndex = 0;
    final followIndex = _followed.indexWhere(
      (a) =>
          (cleanBrowseId != null && a.browseId == cleanBrowseId) ||
          (key.isNotEmpty && normalizeArtistKey(a.name) == key),
    );
    if (followIndex != -1) {
      removedFollowIndex = followIndex;
      removedFollow = _followed.removeAt(followIndex);
    }

    final cachedPortrait = _artistPortraits[primaryArtistKey(cleanName)];
    final resolvedBrowseId =
        cleanBrowseId ??
        removedFollow?.browseId ??
        existing?.browseId ??
        cachedPortrait?.browseId;
    final resolvedImage = (imageUrl != null && imageUrl.trim().isNotEmpty)
        ? imageUrl.trim()
        : (removedFollow?.imageUrl ??
              existing?.imageUrl ??
              cachedPortrait?.photoUrl);

    _blockedArtists.removeWhere(matchesBlocked);
    _blockedArtists.insert(
      0,
      BlockedArtist(
        key: key,
        name: cleanName.isNotEmpty ? cleanName : (removedFollow?.name ?? 'Artist'),
        browseId: resolvedBrowseId,
        imageUrl: resolvedImage,
        blockedAt: _clock(),
      ),
    );
    _invalidateBlocklistCache();
    notifyListeners();

    if (removedFollow != null) {
      await _storage.saveFollowedArtists(_followed);
    }
    await _storage.saveBlockedArtists(_blockedArtists);
    return ArtistBlockUndo(
      key: key,
      browseId: resolvedBrowseId,
      wasAlreadyBlocked: alreadyBlocked,
      removedFollow: removedFollow,
      removedFollowIndex: removedFollowIndex,
    );
  }

  /// Unblocks an artist matching [key], [browseId], or [name].
  Future<void> unblockArtist({
    String? key,
    String? browseId,
    String? name,
  }) async {
    final normKey = key != null && key.trim().isNotEmpty
        ? normalizeArtistKey(key)
        : (name != null && name.trim().isNotEmpty
              ? normalizeArtistKey(name)
              : '');
    final alphaKey = normKey.isNotEmpty ? alphanumericArtistKey(normKey) : '';
    final cleanBrowse = browseId != null && browseId.trim().isNotEmpty
        ? browseId.trim()
        : null;
    if (normKey.isEmpty && cleanBrowse == null) return;

    final before = _blockedArtists.length;
    _blockedArtists.removeWhere((a) {
      if (cleanBrowse != null && a.browseId == cleanBrowse) return true;
      if (normKey.isNotEmpty && a.key == normKey) return true;
      if (alphaKey.length >= 4 && alphanumericArtistKey(a.key) == alphaKey) {
        return true;
      }
      return false;
    });
    if (_blockedArtists.length == before) return;
    _invalidateBlocklistCache();
    notifyListeners();
    await _storage.saveBlockedArtists(_blockedArtists);
  }

  /// Reverts a [blockArtist] action, unblocking the artist (if newly blocked)
  /// and restoring their follow state if they were auto-unfollowed.
  Future<void> undoArtistBlock(ArtistBlockUndo undo) async {
    if (undo.key.isEmpty && undo.browseId == null) return;
    var blockChanged = false;
    if (!undo.wasAlreadyBlocked) {
      final before = _blockedArtists.length;
      _blockedArtists.removeWhere(
        (a) =>
            (undo.key.isNotEmpty && a.key == undo.key) ||
            (undo.browseId != null && a.browseId == undo.browseId),
      );
      blockChanged = _blockedArtists.length != before;
      if (blockChanged) _invalidateBlocklistCache();
    }
    var followRestored = false;
    final follow = undo.removedFollow;
    if (follow != null && !isFollowing(follow.browseId)) {
      _followed.insert(
        undo.removedFollowIndex.clamp(0, _followed.length),
        follow,
      );
      followRestored = true;
    }
    if (blockChanged || followRestored) {
      notifyListeners();
    }
    if (followRestored) {
      await _storage.saveFollowedArtists(_followed);
    }
    if (blockChanged) {
      await _storage.saveBlockedArtists(_blockedArtists);
    }
  }

  SongModel _enrichSongMetadata(SongModel song) {
    if (AlbumMetadata.isRealTitle(song.album)) return song;
    final fromCount = _playCounts.tallyOf(song.id)?.song;
    var enriched = AlbumMetadata.mergeRicher(song, fromCount);
    if (AlbumMetadata.isRealTitle(enriched.album)) return enriched;
    for (final list in [
      _history,
      _favorites,
      for (final p in _playlists) p.songs,
    ]) {
      for (final candidate in list) {
        if (candidate.id == song.id && AlbumMetadata.isRealTitle(candidate.album)) {
          enriched = AlbumMetadata.mergeRicher(enriched, candidate);
          return enriched;
        }
      }
    }
    return enriched;
  }

  /// Repairs missing `'Single'` / empty album names on stored history, tallies,
  /// and listening habits using newly resolved [albumBySongId].
  Future<bool> repairSongAlbums(Map<String, String> albumBySongId) async {
    if (albumBySongId.isEmpty) return false;
    var historyChanged = false;
    for (var i = 0; i < _history.length; i++) {
      final song = _history[i];
      final clean = AlbumMetadata.cleanTitle(albumBySongId[song.id]);
      if (clean != null && !AlbumMetadata.isRealTitle(song.album)) {
        _history[i] = song.copyWith(album: clean);
        historyChanged = true;
      }
    }
    final countsChanged = _playCounts.repairAlbums(albumBySongId);
    final habitsChanged = _habits.repairAlbums(albumBySongId);
    if (!historyChanged && !countsChanged && !habitsChanged) return false;
    notifyListeners();
    if (historyChanged) await _storage.saveHistory(_history);
    if (countsChanged) await _storage.savePlayCounts(_playCounts);
    if (habitsChanged) await _storage.saveListeningHabits(_habits);
    return true;
  }

  Future<void> addToHistory(SongModel song, {String? queueLabel}) async {
    if (await _storage.getPauseListeningHistory()) return;
    final enriched = _enrichSongMetadata(song);
    _historyMutatedDuringLoad = true;
    _history.removeWhere((s) => s.id == enriched.id);
    _history.insert(0, enriched);
    if (_history.length > 50) {
      _history = _history.sublist(0, 50);
    }
    _playedAt[enriched.id] = _clock().millisecondsSinceEpoch;
    final archivedNewYear = _archivePriorYearsInMemory();
    final playlistLabel = _playlistTrackLabel(queueLabel, enriched.artist);
    _stats.recordPlay(
      enriched.artist,
      _clock(),
      playlistTitle: playlistLabel,
    );
    _playCounts.record(enriched, at: _clock());
    _habits.recordPlay(enriched, _clock());
    // Times are kept only for songs still in the history.
    final kept = {for (final s in _history) s.id};
    _playedAt.removeWhere((id, _) => !kept.contains(id));
    notifyListeners();
    await _storage.saveHistory(_history);
    await _storage.saveHistoryPlayedAt(_playedAt);
    await _storage.saveListeningStats(_stats);
    await _storage.savePlayCounts(_playCounts);
    await _storage.saveListeningHabits(_habits);
    if (archivedNewYear) {
      await _storage.saveWrappedArchive(_wrappedArchive);
    }
  }

  String? _playlistTrackLabel(String? queueLabel, String? artist) {
    if (queueLabel == null) return null;
    final clean = queueLabel.trim();
    if (clean.isEmpty) return null;
    final isSavedPlaylist = _playlists.any(
      (p) => p.title.trim().toLowerCase() == clean.toLowerCase(),
    );
    if (isSavedPlaylist || clean.toLowerCase() == 'favorites') return clean;
    if (ListeningStats.isTrackablePlaylistLabel(clean, songArtist: artist)) {
      return clean;
    }
    return null;
  }

  bool _backfillFirstSongsFromPlayCounts() {
    var changed = false;
    for (final tally in _playCounts.tallies) {
      final first = tally.first;
      if (first != null &&
          _habits.backfillFirstSong(first.year, tally.song, first)) {
        changed = true;
      }
    }
    return changed;
  }

  bool _archivePriorYearsInMemory() {
    final currentYear = _clock().year;
    var changed = false;
    for (final year in _stats.availableYears()) {
      if (year >= currentYear) continue;
      if (_wrappedArchive.containsKey(year)) continue;
      final summary = YearWrappedBuilder.build(
        year: year,
        stats: _stats,
        habits: _habits,
        playCounts: _playCounts,
        followed: _followed,
        cachedPortraits: _artistPortraits,
        now: _clock(),
        listenerName: _profileName,
        preferredVibes: _onboardingProfile.vibes,
        playlists: _playlists,
        favorites: _favorites,
      );
      if (!summary.isEmpty) {
        _wrappedArchive[year] = summary;
        changed = true;
      }
    }
    return changed;
  }

  /// Adds time spent listening to this week's count. Called as the song plays;
  /// the count is saved after about a minute, and with each song played.
  Future<void> addListened(
    Duration listened, {
    String? artist,
    String? queueLabel,
  }) async {
    if (await _storage.getPauseListeningHistory()) return;
    _historyMutatedDuringLoad = true;
    final playlistLabel = _playlistTrackLabel(queueLabel, artist);
    _stats.recordListened(
      listened,
      _clock(),
      artist: artist,
      playlistTitle: playlistLabel,
    );
    _habits.recordListened(listened, _clock());
    _invalidateWrappedCache();
    _unsavedSeconds += listened.inSeconds;
    if (_unsavedSeconds < 60) return;
    _unsavedSeconds = 0;
    await _storage.saveListeningStats(_stats);
    await _storage.saveListeningHabits(_habits);
  }

  /// Forgets what was played: the recent list and when each song was played.
  Future<void> clearHistory() async {
    _historyMutatedDuringLoad = true;
    _history = [];
    _playedAt = {};
    _playCounts = PlayCounts();
    _stats = ListeningStats();
    _habits = ListeningHabits();
    _wrappedArchive = {};
    _unsavedSeconds = 0;
    notifyListeners();
    await _storage.saveHistory(_history);
    await _storage.saveHistoryPlayedAt(_playedAt);
    await _storage.saveListeningStats(_stats);
    await _storage.savePlayCounts(_playCounts);
    await _storage.saveListeningHabits(_habits);
    await _storage.saveWrappedArchive(_wrappedArchive);
    await _storage.clearWrappedNotifiedYear();
  }

  /// Makes an empty playlist and returns its id.
  Future<String> createPlaylist(String title, {String description = ''}) async {
    final newPlaylist = PlaylistModel(
      id: _newPlaylistId(),
      title: title,
      description: description,
    );
    _playlists.add(newPlaylist);
    notifyListeners();
    await _storage.savePlaylists(_playlists);
    return newPlaylist.id;
  }

  /// An id no other playlist has, even for two made in the same moment.
  String _newPlaylistId() {
    var stamp = DateTime.now().microsecondsSinceEpoch;
    while (_playlists.any((p) => p.id == stamp.toString())) {
      stamp++;
    }
    return stamp.toString();
  }

  /// Makes a new playlist from the songs of [sourceIds], in their order, each
  /// song once. The playlists it is made from are not touched. Returns the new
  /// id, or null when fewer than two of them exist.
  Future<String?> combinePlaylists({
    required String title,
    required List<String> sourceIds,
  }) async {
    final sources = [
      for (final id in sourceIds)
        for (final p in _playlists)
          if (p.id == id) p,
    ];
    if (sources.length < 2) return null;
    final id = _newPlaylistId();
    _playlists.add(
      PlaylistModel(
        id: id,
        title: title,
        description: 'Combined from ${sources.map((p) => p.title).join(', ')}',
        songs: combineSongs(sources),
      ),
    );
    notifyListeners();
    await _storage.savePlaylists(_playlists);
    return id;
  }

  /// Saves a playlist from the service as the listener's own, with its tracks.
  /// Returns the new playlist's id.
  Future<String> importPlaylist({
    required String title,
    required List<SongModel> songs,
    String description = '',
    String? thumbnailUrl,
    String? author,
  }) async {
    final id = DateTime.now().microsecondsSinceEpoch.toString();
    final seen = <String>{};
    _playlists.add(PlaylistModel(
      id: id,
      title: title,
      description: description,
      thumbnailUrl: thumbnailUrl,
      author: author ?? 'You',
      songs: [for (final s in songs) if (seen.add(s.id)) s],
    ));
    notifyListeners();
    await _storage.savePlaylists(_playlists);
    return id;
  }

  /// Saves (or skips duplicating) a "Your Top Songs [year]" playlist from
  /// Wrapped. Returns the playlist id and whether a new playlist was created.
  Future<({String id, bool created})> saveWrappedPlaylist({
    required int year,
    required List<SongModel> songs,
    bool isRolling = false,
  }) async {
    if (songs.isEmpty) return (id: '', created: false);
    final title = isRolling ? 'Your Top Songs' : 'Your Top Songs $year';
    for (final p in _playlists) {
      if (p.title.toLowerCase() == title.toLowerCase()) {
        return (id: p.id, created: false);
      }
    }
    final cover = songs
        .firstWhere((s) => s.thumbnailUrl.isNotEmpty, orElse: () => songs.first)
        .thumbnailUrl;
    final id = await importPlaylist(
      title: title,
      description: isRolling
          ? 'Your most played tracks on KURO over the last 12 months.'
          : 'Your top soundtrack of $year, saved from KURO Wrapped.',
      songs: songs,
      thumbnailUrl: cover.isEmpty ? null : cover,
      author: 'KURO Wrapped',
    );
    return (id: id, created: true);
  }

  /// Deletes a playlist. Returns what was removed, so it can be put back with
  /// [restorePlaylist], or null when there was no such playlist.
  Future<RemovedPlaylist?> deletePlaylist(String playlistId) async {
    final index = _playlists.indexWhere((p) => p.id == playlistId);
    if (index == -1) return null;
    final removed = RemovedPlaylist(_playlists.removeAt(index), index);
    notifyListeners();
    await _storage.savePlaylists(_playlists);
    return removed;
  }

  /// Puts a deleted playlist back where it was, with its songs.
  Future<void> restorePlaylist(RemovedPlaylist removed) async {
    if (_playlists.any((p) => p.id == removed.playlist.id)) return;
    _playlists.insert(removed.index.clamp(0, _playlists.length), removed.playlist);
    notifyListeners();
    await _storage.savePlaylists(_playlists);
  }

  /// Renames an existing playlist. Returns true if renamed, false if the title is empty
  /// or the playlist was not found.
  Future<bool> renamePlaylist(String playlistId, String newTitle) async {
    final title = newTitle.trim();
    if (title.isEmpty) return false;
    final index = _playlists.indexWhere((p) => p.id == playlistId);
    if (index == -1) return false;
    _playlists[index] = _playlists[index].copyWith(title: title);
    notifyListeners();
    await _storage.savePlaylists(_playlists);
    return true;
  }

  /// Told when songs may need fetching for a playlist kept offline (one was
  /// switched on, or songs were added to one). The app answers by downloading
  /// them when the connection allows.
  VoidCallback? onOfflineWanted;

  /// Whether the playlist [playlistId] is kept on the phone.
  bool isKeptOffline(String playlistId) {
    for (final p in _playlists) {
      if (p.id == playlistId) return p.keepOffline;
    }
    return false;
  }

  /// Switches "Keep offline" for a playlist. Switching it on forgets any
  /// earlier "don't fetch this one again" for its songs: asking for the whole
  /// playlist is asking for all of it. Does not download by itself; the caller
  /// does, so it can ask about mobile data and space first.
  Future<void> setKeepOffline(String playlistId, bool keep) async {
    final index = _playlists.indexWhere((p) => p.id == playlistId);
    if (index == -1 || _playlists[index].keepOffline == keep) return;
    if (keep) {
      final before = _offlineSkipped.length;
      _offlineSkipped.removeAll(_playlists[index].songs.map((s) => s.id));
      if (_offlineSkipped.length != before) {
        await _storage.saveOfflineSkipped(_offlineSkipped);
      }
    }
    _playlists[index] = _playlists[index].copyWith(keepOffline: keep);
    notifyListeners();
    await _storage.savePlaylists(_playlists);
  }

  /// Songs of the playlists kept offline that are not on the phone yet, each
  /// once, leaving out the ones the listener deleted on purpose.
  List<SongModel> songsToKeepOffline() {
    final seen = <String>{};
    final blocked = blocklist;
    return [
      for (final p in _playlists)
        if (p.keepOffline)
          for (final s in p.songs)
            if (s.id.isNotEmpty &&
                !_downloadedSongIds.contains(s.id) &&
                !_offlineSkipped.contains(s.id) &&
                !blocked.isSongBlocked(s) &&
                seen.add(s.id))
              s,
    ];
  }

  /// The playlists kept offline that still have songs to fetch.
  List<PlaylistModel> get keptOfflineWithMissing {
    final blocked = blocklist;
    return [
      for (final p in _playlists)
        if (p.keepOffline &&
            p.songs.any(
              (s) =>
                  !_downloadedSongIds.contains(s.id) &&
                  !_offlineSkipped.contains(s.id) &&
                  !blocked.isSongBlocked(s),
            ))
          p,
    ];
  }

  /// The playlist songs were last added to, when it still exists.
  PlaylistModel? get lastUsedPlaylist {
    final id = _lastPlaylistId;
    if (id == null) return null;
    final index = _playlists.indexWhere((p) => p.id == id);
    return index == -1 ? null : _playlists[index];
  }

  /// Remembers [playlistId] as the target of the one-tap "add" button.
  Future<void> rememberPlaylist(String playlistId) async {
    if (_lastPlaylistId == playlistId) return;
    if (!_playlists.any((p) => p.id == playlistId)) return;
    _lastPlaylistId = playlistId;
    notifyListeners();
    await _storage.saveLastPlaylistId(playlistId);
  }

  /// Whether the playlist [playlistId] holds the song [songId].
  bool playlistHasSong(String playlistId, String songId) {
    for (final p in _playlists) {
      if (p.id == playlistId) return p.songs.any((s) => s.id == songId);
    }
    return false;
  }

  /// Adds [songs] to the playlist in one save and one rebuild, skipping any it
  /// already holds (and repeats within [songs]). Returns the songs added.
  Future<List<SongModel>> addSongsToPlaylist(
    String playlistId,
    List<SongModel> songs,
  ) async {
    final index = _playlists.indexWhere((p) => p.id == playlistId);
    if (index == -1) return const [];
    final current = List<SongModel>.from(_playlists[index].songs);
    final have = {for (final s in current) s.id};
    final added = <SongModel>[];
    for (final song in songs) {
      if (song.id.isEmpty || !have.add(song.id)) continue;
      current.add(song);
      added.add(song);
    }
    if (added.isEmpty) return const [];
    _playlists[index] = _playlists[index].copyWith(songs: current);
    notifyListeners();
    await _storage.savePlaylists(_playlists);
    if (_playlists[index].keepOffline) onOfflineWanted?.call();
    return added;
  }

  /// Takes the songs with these ids out of the playlist in one save.
  Future<void> removeSongsFromPlaylist(
    String playlistId,
    Set<String> songIds,
  ) async {
    final index = _playlists.indexWhere((p) => p.id == playlistId);
    if (index == -1 || songIds.isEmpty) return;
    final current = List<SongModel>.from(_playlists[index].songs)
      ..removeWhere((s) => songIds.contains(s.id));
    if (current.length == _playlists[index].songs.length) return;
    _playlists[index] = _playlists[index].copyWith(songs: current);
    notifyListeners();
    await _storage.savePlaylists(_playlists);
  }

  Future<void> addSongToPlaylist(String playlistId, SongModel song) async {
    final index = _playlists.indexWhere((p) => p.id == playlistId);
    if (index != -1) {
      final currentSongs = List<SongModel>.from(_playlists[index].songs);
      if (!currentSongs.any((s) => s.id == song.id)) {
        currentSongs.add(song);
        _playlists[index] = _playlists[index].copyWith(songs: currentSongs);
        notifyListeners();
        await _storage.savePlaylists(_playlists);
        if (_playlists[index].keepOffline) onOfflineWanted?.call();
      }
    }
  }

  Future<void> removeSongFromPlaylist(String playlistId, String songId) async {
    await removeSongAt(playlistId, songId);
  }

  /// Takes one song out of a playlist. Returns what was removed and where it
  /// stood, so [restoreSong] can put it back, or null when the playlist or the
  /// song is not there.
  ///
  /// The list changes before the first await, so a caller may rely on it right
  /// away (a swiped row has to leave the tree at once).
  Future<RemovedSong?> removeSongAt(String playlistId, String songId) async {
    final index = _playlists.indexWhere((p) => p.id == playlistId);
    if (index == -1) return null;
    final current = List<SongModel>.from(_playlists[index].songs);
    final at = current.indexWhere((s) => s.id == songId);
    if (at == -1) return null;
    final removed = RemovedSong(playlistId, current.removeAt(at), at);
    _playlists[index] = _playlists[index].copyWith(songs: current);
    notifyListeners();
    await _storage.savePlaylists(_playlists);
    return removed;
  }

  /// Puts a removed song back where it was. Does nothing when the playlist is
  /// gone or the song is already in it.
  Future<void> restoreSong(RemovedSong removed) async {
    final index = _playlists.indexWhere((p) => p.id == removed.playlistId);
    if (index == -1) return;
    final current = List<SongModel>.from(_playlists[index].songs);
    if (current.any((s) => s.id == removed.song.id)) return;
    current.insert(removed.index.clamp(0, current.length), removed.song);
    _playlists[index] = _playlists[index].copyWith(songs: current);
    notifyListeners();
    await _storage.savePlaylists(_playlists);
    if (_playlists[index].keepOffline) onOfflineWanted?.call();
  }

  /// Moves the song at [from] so it ends up at index [to] (an index in the
  /// list as it is after the move). Out-of-range or no-op moves do nothing.
  Future<void> moveSong(String playlistId, int from, int to) async {
    final index = _playlists.indexWhere((p) => p.id == playlistId);
    if (index == -1) return;
    final current = List<SongModel>.from(_playlists[index].songs);
    if (from < 0 || from >= current.length) return;
    if (to < 0 || to >= current.length || to == from) return;
    current.insert(to, current.removeAt(from));
    _playlists[index] = _playlists[index].copyWith(songs: current);
    notifyListeners();
    await _storage.savePlaylists(_playlists);
  }

  /// How many songs a hand-deleted download is remembered for: the most played
  /// ones, which "Download my most played" would otherwise fetch again.
  static const int autoRememberLimit = 100;

  /// Times [songId] was played.
  int playCount(String songId) => _playCounts.countOf(songId);

  /// The [limit] most played songs (at least [minPlays] plays each).
  List<SongModel> topPlayed(int limit, {int minPlays = 2}) =>
      _playCounts.top(limit, minPlays: minPlays);

  /// Whether the listener deleted this download by hand (or it was removed to
  /// stay under the storage limit), so the sync leaves it alone.
  bool isSkippedOffline(String songId) => _offlineSkipped.contains(songId);

  /// Ids of the songs in playlists kept offline.
  Set<String> get keptOfflineSongIds => {
    for (final p in _playlists)
      if (p.keepOffline)
        for (final s in p.songs) s.id,
  };

  /// The downloaded songs of [playlistId] that "Remove downloads" would delete:
  /// those no other playlist kept offline needs.
  Set<String> removableDownloads(String playlistId) {
    final index = _playlists.indexWhere((p) => p.id == playlistId);
    if (index == -1) return const {};
    final others = {
      for (final p in _playlists)
        if (p.id != playlistId && p.keepOffline)
          for (final s in p.songs) s.id,
    };
    return {
      for (final s in _playlists[index].songs)
        if (_downloadedSongIds.contains(s.id) && !others.contains(s.id)) s.id,
    };
  }

  /// Deletes these downloads in one go. With [remember], songs of a playlist
  /// kept offline are not fetched again by the sync. Returns how many went.
  Future<int> deleteDownloads(
    Iterable<String> songIds, {
    bool remember = false,
  }) async {
    final ids = {
      for (final id in songIds)
        if (_downloadedSongIds.contains(id)) id,
    };
    if (ids.isEmpty) return 0;
    await Future.wait([
      _storage.removeDownloadedStreamSpecs(ids),
      for (final id in ids) ...[
        _storage.deleteCachedTrack(id),
        OfflineMedia.shared.remove(id),
        OfflineLyrics.shared.remove(id),
      ],
    ]);
    _downloadedSongIds.removeAll(ids);
    _downloadedSongs.removeWhere((s) => ids.contains(s.id));
    if (remember) {
      _offlineSkipped.addAll(ids);
      await _storage.saveOfflineSkipped(_offlineSkipped);
    }
    notifyListeners();
    await _storage.saveDownloadedSongs(_downloadedSongs);
    DebugLogService().storage(
      'LibraryProvider',
      'Removed ${ids.length} downloads from the offline library',
    );
    return ids.length;
  }

  /// Deletes the downloads of [playlistId] that nothing else needs, and turns
  /// "Keep offline" off for it (it would only fetch them again). Returns how
  /// many were deleted.
  Future<int> removePlaylistDownloads(String playlistId) async {
    final ids = removableDownloads(playlistId);
    final index = _playlists.indexWhere((p) => p.id == playlistId);
    if (index != -1 && _playlists[index].keepOffline) {
      await setKeepOffline(playlistId, false);
    }
    return deleteDownloads(ids);
  }

  Timer? _downloadSaveTimer;

  /// How long saving the downloaded list waits for more songs to finish.
  static const downloadSaveDelay = Duration(seconds: 1);

  /// Writes the downloaded list now (a save that was waiting is done by it).
  Future<void> _flushIfPending() async {
    if (_downloadSaveTimer?.isActive ?? false) await flushDownloadedSongs();
  }

  Future<void> flushDownloadedSongs() {
    _downloadSaveTimer?.cancel();
    _downloadSaveTimer = null;
    return _storage.saveDownloadedSongs(_downloadedSongs);
  }

  /// Lists [song] under Downloads. With [deferSave] the list is written a
  /// moment later, once, however many songs finish meanwhile: writing the whole
  /// list for every song of a big batch froze the app. The list in memory is
  /// updated and listeners told at once either way.
  Future<void> markDownloaded(SongModel song, {bool deferSave = false}) async {
    _downloadedSongIds.add(song.id);
    if (_offlineSkipped.remove(song.id)) {
      unawaited(_storage.saveOfflineSkipped(_offlineSkipped));
    }
    _downloadedSongs.removeWhere((s) => s.id == song.id);
    _downloadedSongs.insert(0, song.copyWith(isDownloaded: true));
    notifyListeners();
    // The list in memory is the truth; re-reading and re-checking every file on disk for each song made big batches slow.
    if (deferSave) {
      _downloadSaveTimer?.cancel();
      _downloadSaveTimer = Timer(
        downloadSaveDelay,
        () => unawaited(flushDownloadedSongs().catchError((_) {})),
      );
    } else {
      await flushDownloadedSongs();
    }
    DebugLogService().storage('LibraryProvider', 'Added track "${song.title}" to offline library');
  }

  Future<void> deleteDownload(String songId) async {
    await _flushIfPending(); // storage must hold every song before one leaves
    await Future.wait([
      _storage.removeDownloadedSong(songId),
      OfflineMedia.shared.remove(songId),
      OfflineLyrics.shared.remove(songId),
    ]);
    _downloadedSongIds.remove(songId);
    // A song of a playlist kept offline that the listener deletes by hand stays
    // deleted; it is not fetched again at the next sync.
    if (_playlists.any(
          (p) => p.keepOffline && p.songs.any((s) => s.id == songId),
        ) ||
        _playCounts.top(autoRememberLimit).any((s) => s.id == songId)) {
      _offlineSkipped.add(songId);
      await _storage.saveOfflineSkipped(_offlineSkipped);
    }
    _downloadedSongs.removeWhere((s) => s.id == songId);
    notifyListeners();
    DebugLogService().storage('LibraryProvider', 'Removed track $songId from offline library');
  }
}

/// Downloads taken off the list whose files are deleted a moment later (see
/// [LibraryProvider.removeDownloadsWithUndo]).
class DownloadRemoval {
  DownloadRemoval._(this._songs);

  /// Each song with the place it had in the list.
  final List<(int, SongModel)> _songs;
  Timer? _timer;

  /// Deleted for good, or put back: nothing more can happen.
  bool done = false;

  List<SongModel> get songs => [for (final (_, s) in _songs) s];

  /// For a shutdown: delete now instead of waiting.
  bool get pending => !done && (_timer?.isActive ?? false);
}

/// Captures state needed to revert [LibraryProvider.blockSong].
class SongBlockUndo {
  const SongBlockUndo({
    required this.songId,
    required this.wasAlreadyBlocked,
    this.removedFavorite,
  });

  final String songId;
  final bool wasAlreadyBlocked;
  final RemovedFavorite? removedFavorite;
}

/// Captures state needed to revert [LibraryProvider.blockArtist].
class ArtistBlockUndo {
  const ArtistBlockUndo({
    required this.key,
    this.browseId,
    required this.wasAlreadyBlocked,
    this.removedFollow,
    this.removedFollowIndex = 0,
  });

  final String key;
  final String? browseId;
  final bool wasAlreadyBlocked;
  final FollowedArtist? removedFollow;
  final int removedFollowIndex;
}
