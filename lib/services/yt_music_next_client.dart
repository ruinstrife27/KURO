import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:http/http.dart' as http;

import 'off_thread.dart';
import '../models/artist_hit.dart';
import '../models/artist_profile.dart';
import '../models/playlist_page.dart';
import '../models/radio_page.dart';
import '../models/search_results.dart';
import '../models/song_model.dart';
import '../models/track_info.dart';
import 'debug_log_service.dart';
import 'youtube_access.dart';
import 'page_disk_cache.dart';
import 'playlist_order.dart' show PlaylistMove;
import 'yt_music_browse_parser.dart';
import 'yt_account_info.dart';
import 'yt_music_home_parser.dart';
import 'yt_music_library_parser.dart';
import 'yt_music_playlist_parser.dart';
import 'yt_music_search_parser.dart';
import 'yt_music_next_parser.dart';

/// Raised when YouTube Music's "next" endpoint cannot give us a usable answer.
/// Messages never include request URLs, which carry the API key.
class YtMusicNextException implements Exception {
  const YtMusicNextException(this.message);

  final String message;

  @override
  String toString() => 'YtMusicNextException: $message';
}

class _WebConfig {
  const _WebConfig({required this.apiKey, required this.clientVersion, this.visitorData});

  final String apiKey;
  final String clientVersion;
  final String? visitorData;
}

/// Fetches radio queues ("songs like this one") from YouTube Music without a
/// login. The web client's key and version are read from the public site once
/// per session, so they stay current without shipping them in the app.
class YtMusicNextClient {
  YtMusicNextClient({
    http.Client? httpClient,
    this.timeout = const Duration(seconds: 12),
    this.retryDelay = const Duration(milliseconds: 250),
    PageDiskCache? diskCache,
  })  : _http = httpClient ?? http.Client(),
        _disk = diskCache;

  /// Shared instance so the page config is fetched once per app session.
  static YtMusicNextClient get shared => _shared;
  static YtMusicNextClient _shared = YtMusicNextClient(diskCache: PageDiskCache());

  /// Swaps the shared instance, so screens that use it can be tested without
  /// the network. Pass null to restore a fresh real one.
  @visibleForTesting
  static void replaceSharedForTesting(YtMusicNextClient? client) => _shared = client ?? YtMusicNextClient();

  static const _origin = 'https://music.youtube.com';
  static const _userAgent =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124.0 Safari/537.36';

  final http.Client _http;
  final PageDiskCache? _disk;
  final Duration timeout;
  final Duration retryDelay;

  Future<_WebConfig>? _config;

  /// How long a seed answer is reused, so a radio and a similar-artists lookup
  /// for the same song share one request.
  static const _seedTtl = Duration(minutes: 2);
  static const _seedCacheSize = 8;
  final Map<String, ({Future<YtNextPanel> panel, DateTime at})> _seeds = {};

  /// The answer for the seed song alone. Failures are not kept.
  Future<YtNextPanel> _seedPanel(String videoId) {
    final cached = _seeds[videoId];
    if (cached != null && DateTime.now().difference(cached.at) < _seedTtl) return cached.panel;

    final panel = _next({'videoId': videoId}).then(YtMusicNextParser.parse);
    _seeds[videoId] = (panel: panel, at: DateTime.now());
    if (_seeds.length > _seedCacheSize) _seeds.remove(_seeds.keys.first);
    panel.catchError((Object _) {
      _seeds.remove(videoId);
      return const YtNextPanel(songs: []);
    });
    return panel;
  }

  /// Browse id of the artist credited first on [videoId], or null when the
  /// service gave none.
  Future<String?> seedArtistId(String videoId) async {
    final panel = await _seedPanel(videoId);
    return panel.info[videoId]?.artistId ?? panel.info.values.firstOrNull?.artistId;
  }

  /// The song with [videoId] (title, artist, cover, length), or null when the
  /// service's answer does not hold it. Shares the answer a radio for the same
  /// song asks for.
  Future<SongModel?> song(String videoId) async {
    final panel = await _seedPanel(videoId);
    return panel.songs.where((s) => s.id == videoId).firstOrNull;
  }

  /// The browse id of the album whose track list is the playlist [playlistId]
  /// (an `OLAK5uy_` id). That page has no header of its own, so the album is
  /// read from its tracks. Throws [YtMusicNextException] when none is named.
  Future<String> albumIdForPlaylist(String playlistId) async {
    final id = playlistId.startsWith('VL') ? playlistId.substring(2) : playlistId;
    final raw = await _call('browse', {'browseId': 'VL$id'});
    final album = albumIdIn(raw);
    if (album == null) throw const YtMusicNextException('album track list named no album');
    return album;
  }

  /// The first album browse id (`MPREb_`) found anywhere in [node].
  @visibleForTesting
  static String? albumIdIn(Object? node) {
    if (node is Map) {
      final endpoint = node['browseEndpoint'];
      if (endpoint is Map) {
        final id = endpoint['browseId'];
        if (id is String && id.startsWith('MPREb_')) return id;
      }
      for (final value in node.values) {
        final found = albumIdIn(value);
        if (found != null) return found;
      }
    } else if (node is List) {
      for (final value in node) {
        final found = albumIdIn(value);
        if (found != null) return found;
      }
    }
    return null;
  }

  /// The home page YouTube Music builds for the signed-in listener, as songs.
  /// [auth] are the sign-in headers (see `YtAuth.headers`); they are sent with
  /// this one request only, never with the radio or search calls.
  Future<List<AccountShelf>> personalHome(Map<String, String> auth) async {
    final json = await _call('browse', {'browseId': 'FEmusic_home'}, extraHeaders: auth);
    final shelves = YtMusicHomeParser.shelves(json);
    final count = shelves.fold<int>(0, (sum, s) => sum + s.songs.length);
    DebugLogService().network(
      'YtMusicNext',
      'Personal home: ${shelves.length} rows, $count songs',
      details: shelves.map((s) => '${s.title}: ${s.songs.length}').join(', '),
    );
    return shelves;
  }

  /// Who the sign-in headers [auth] belong to (name, handle, picture), or null
  /// when the answer does not say. Sent with these headers only.
  Future<YtAccountInfo?> accountInfo(Map<String, String> auth) async {
    final json = await _call('account/account_menu', const {}, extraHeaders: auth);
    final info = YtAccountInfo.fromAccountMenu(json);
    DebugLogService().network(
      'YtMusicNext',
      info == null ? 'Account menu had no account in it' : 'Signed in as ${info.name}',
    );
    return info;
  }

  /// What the signed-in listener played lately on YouTube Music, newest first,
  /// as one list (the page groups it by day). Read only; [auth] are the sign-in
  /// headers and go with this request only.
  Future<List<SongModel>> history(Map<String, String> auth) async {
    final json = await _call('browse', {'browseId': 'FEmusic_history'}, extraHeaders: auth);
    final shelves = YtMusicHomeParser.shelves(json, fallbackTitle: 'Recently played');
    final songs = _unique([for (final s in shelves) ...s.songs]).take(historyLimit).toList();
    DebugLogService().network('YtMusicNext', 'Your history: ${songs.length} songs');
    return songs;
  }

  /// Most songs kept from the history.
  static const historyLimit = 60;

  /// Likes ([like] true) or un-likes the song [videoId] on the signed-in
  /// listener's YouTube account. This is the one call that changes the account,
  /// and KURO makes it only when the listener switched on sending their likes.
  Future<void> rate(String videoId, {required bool like, required Map<String, String> auth}) async {
    await _call(like ? 'like/like' : 'like/removelike', {
      'target': {'videoId': videoId},
    }, extraHeaders: auth);
    DebugLogService().network('YtMusicNext', '${like ? 'Liked' : 'Un-liked'} $videoId on YouTube');
  }

  /// Most songs one request may carry when making or filling a playlist.
  static const playlistBatch = 50;

  /// Makes a playlist on the signed-in listener's account with [videoIds] (at
  /// most [playlistBatch]) and gives back its id. [privacy] is `UNLISTED`,
  /// `PUBLIC` or `PRIVATE`. Not tried twice: a request that timed out may
  /// still have made it. Throws [YtMusicNextException].
  Future<String> createPlaylist({
    required String title,
    required String privacy,
    required Map<String, String> auth,
    String description = '',
    List<String> videoIds = const [],
  }) async {
    final raw = await _call(
      'playlist/create',
      {
        'title': title,
        'description': description,
        'privacyStatus': privacy,
        if (videoIds.isNotEmpty) 'videoIds': videoIds.take(playlistBatch).toList(),
      },
      extraHeaders: auth,
      retry: false,
    );
    final id = raw['playlistId'];
    if (id is! String || id.isEmpty) throw const YtMusicNextException('no playlist was made');
    DebugLogService().network('YtMusicNext', 'Made playlist $id with ${videoIds.length} songs');
    return id;
  }

  /// Adds [videoIds] to the end of the listener's playlist [playlistId], at
  /// most [playlistBatch] per request. Songs already in it are not doubled.
  Future<void> addToPlaylist(String playlistId, List<String> videoIds, Map<String, String> auth) async {
    for (var i = 0; i < videoIds.length; i += playlistBatch) {
      await _editPlaylist(playlistId, [
        for (final id in videoIds.skip(i).take(playlistBatch))
          {'action': 'ACTION_ADD_VIDEO', 'addedVideoId': id, 'dedupeOption': 'DEDUPE_OPTION_SKIP'},
      ], auth);
    }
  }

  /// Takes [items] out of the listener's playlist [playlistId]. Each is named
  /// by the place it holds in the list, which [myPlaylistItems] gives.
  Future<void> removeFromPlaylist(
    String playlistId,
    List<PlaylistItem> items,
    Map<String, String> auth,
  ) async {
    for (var i = 0; i < items.length; i += playlistBatch) {
      await _editPlaylist(playlistId, [
        for (final item in items.skip(i).take(playlistBatch))
          {'action': 'ACTION_REMOVE_VIDEO', 'setVideoId': item.setVideoId, 'removedVideoId': item.videoId},
      ], auth);
    }
  }

  /// Moves songs of the listener's playlist [playlistId], each right before
  /// another, in the order given, at most [playlistBatch] per request.
  Future<void> movePlaylistItems(String playlistId, List<PlaylistMove> moves, Map<String, String> auth) async {
    for (var i = 0; i < moves.length; i += playlistBatch) {
      await _editPlaylist(playlistId, [
        for (final move in moves.skip(i).take(playlistBatch))
          {
            'action': 'ACTION_MOVE_VIDEO_BEFORE',
            'setVideoId': move.setVideoId,
            'movedSetVideoIdSuccessor': move.beforeSetVideoId,
          },
      ], auth);
    }
  }

  /// Gives the listener's playlist [playlistId] a new name.
  Future<void> renamePlaylist(String playlistId, String title, Map<String, String> auth) =>
      _editPlaylist(playlistId, [
        {'action': 'ACTION_SET_PLAYLIST_NAME', 'playlistName': title},
      ], auth);

  /// Deletes the listener's playlist [playlistId] from their account.
  Future<void> deletePlaylist(String playlistId, Map<String, String> auth) async {
    await _call('playlist/delete', {'playlistId': _bare(playlistId)}, extraHeaders: auth);
    DebugLogService().network('YtMusicNext', 'Deleted playlist $playlistId');
  }

  /// What the listener's playlist [playlistId] holds, in order, with the place
  /// of each song (needed to remove one). Reads at most [maxPages] pages.
  Future<List<PlaylistItem>> myPlaylistItems(
    String playlistId,
    Map<String, String> auth, {
    int maxPages = 40,
  }) async {
    final items = <PlaylistItem>[];
    var raw = await _call('browse', {'browseId': 'VL${_bare(playlistId)}'}, extraHeaders: auth);
    final first = YtMusicPlaylistParser.parse(raw, playlistId: _bare(playlistId));
    if (first == null) throw const YtMusicNextException('your playlist was not found');
    var token = first.continuation;
    items.addAll(playlistItemsIn(raw));
    for (var page = 1; token != null && page < maxPages; page++) {
      raw = await _call('browse', {'continuation': token}, extraHeaders: auth);
      items.addAll(playlistItemsIn(raw));
      token = YtMusicPlaylistParser.parseContinuation(raw).continuation;
    }
    return items;
  }

  /// Every song of a playlist page in [node] with its place in the list.
  @visibleForTesting
  static List<PlaylistItem> playlistItemsIn(Object? node) {
    final found = <PlaylistItem>[];
    void walk(Object? value) {
      if (value is Map) {
        final data = value['playlistItemData'];
        if (data is Map) {
          final videoId = data['videoId'];
          final setVideoId = data['playlistSetVideoId'];
          if (videoId is String && setVideoId is String) {
            found.add(PlaylistItem(videoId: videoId, setVideoId: setVideoId));
          }
        }
        value.values.forEach(walk);
      } else if (value is List) {
        value.forEach(walk);
      }
    }

    walk(node);
    return found;
  }

  Future<void> _editPlaylist(String playlistId, List<Map<String, String>> actions, Map<String, String> auth) async {
    final raw = await _call('browse/edit_playlist', {
      'playlistId': _bare(playlistId),
      'actions': actions,
    }, extraHeaders: auth);
    // The service answers 200 with a status that may say it failed.
    final status = raw['status'];
    if (status is String && status != 'STATUS_SUCCEEDED') {
      throw YtMusicNextException('playlist edit said $status');
    }
    DebugLogService().network('YtMusicNext', 'Edited playlist $playlistId: ${actions.length} changes');
  }

  static String _bare(String playlistId) => playlistId.startsWith('VL') ? playlistId.substring(2) : playlistId;

  /// The artist page for [browseId]: top songs and similar artists.
  Future<ArtistPage> artist(String browseId) async {
    final page = YtMusicBrowseParser.parseArtist(await _call('browse', {'browseId': browseId}));
    DebugLogService().network(
      'YtMusicNext',
      'Artist page: ${page.topSongs.length} songs, ${page.similarArtists.length} similar',
    );
    return page;
  }

  /// Pages that rarely change are reused for a while, so opening an artist,
  /// going back and opening it again costs one request.
  static const _pageTtl = Duration(minutes: 30);
  static const _pageCacheSize = 40;
  final Map<String, ({Future<Object> value, DateTime at})> _pages = {};

  Future<T> _cachedPage<T extends Object>(String key, Future<T> Function() load) {
    final cached = _pages[key];
    if (cached != null && DateTime.now().difference(cached.at) < _pageTtl) return cached.value as Future<T>;

    final entry = (value: load() as Future<Object>, at: DateTime.now());
    _pages[key] = entry;
    if (_pages.length > _pageCacheSize) _pages.remove(_pages.keys.first);
    // A failure is not kept, so the next call tries again.
    entry.value.then<void>((_) {}, onError: (Object _) {
      if (identical(_pages[key], entry)) _pages.remove(key);
    });
    return entry.value as Future<T>;
  }

  /// A saved page this young is used without asking the service.
  static const _diskFresh = Duration(hours: 6);

  /// A browse page: from the disk copy when it is fresh, else from the service
  /// (and saved), else from an older disk copy when the service cannot be
  /// reached. [parse] gives null for a response that does not hold the page.
  Future<T> _browsePage<T extends Object>(
    String kind,
    String browseId,
    T? Function(Map<String, dynamic> raw) parse,
    String missing,
  ) async {
    final key = '$kind:$browseId';
    final disk = _disk;

    if (disk != null) {
      final saved = await disk.read(key, maxAge: _diskFresh);
      final page = saved == null ? null : parse(saved);
      if (page != null) return page;
    }

    final Map<String, dynamic> raw;
    try {
      raw = await _call('browse', {'browseId': browseId});
    } on YtMusicNextException {
      final old = disk == null ? null : await disk.read(key);
      final page = old == null ? null : parse(old);
      if (page == null) rethrow;
      DebugLogService().network('YtMusicNext', 'Service unreachable; showing the saved $kind page');
      return page;
    }

    final page = parse(raw);
    if (page == null) throw YtMusicNextException(missing);
    if (disk != null) unawaited(disk.write(key, raw));
    return page;
  }

  /// Everything the artist page shows. Throws [YtMusicNextException] on failure
  /// or when the response has no artist in it. A page opened before is kept on
  /// the device: reused for a few hours, and shown if the service cannot be
  /// reached later.
  Future<ArtistProfile> artistProfile(String browseId) => _cachedPage('artist:$browseId', () async {
        final profile = await _browsePage<ArtistProfile>(
          'artist',
          browseId,
          (raw) => YtMusicBrowseParser.parseArtistProfile(raw, browseId: browseId),
          'artist page had no header',
        );
        DebugLogService().network(
          'YtMusicNext',
          'Artist profile: ${profile.topSongs.length} songs, ${profile.albums.length} albums, '
              '${profile.singles.length} singles, ${profile.similar.length} similar',
        );
        return profile;
      });

  /// The songs by [profile], either from its dedicated "All songs" playlist
  /// when available, or from a song search for the artist's name, or falling
  /// back to [ArtistProfile.topSongs].
  Future<({List<SongModel> songs, PlaylistPage? playlist})> artistSongs(
    ArtistProfile profile,
  ) async {
    final browseId = profile.allSongsBrowseId;
    if (browseId != null && browseId.isNotEmpty) {
      try {
        final page = await playlist(browseId);
        if (page.tracks.isNotEmpty) {
          return (songs: page.tracks, playlist: page);
        }
      } catch (e) {
        DebugLogService().network('YtMusicNext', 'artistSongs playlist error: $e');
      }
    }

    try {
      final searchResults = await search(profile.name, filter: SearchFilter.songs);
      if (searchResults.songs.isNotEmpty) {
        return (songs: searchResults.songs, playlist: null);
      }
    } catch (e) {
      DebugLogService().network('YtMusicNext', 'artistSongs search error: $e');
    }

    return (songs: profile.topSongs, playlist: null);
  }

  /// Artists matching [query], as the service's artist-only search lists them.
  /// Throws [YtMusicNextException] on failure. Kept for a while like other pages.
  Future<List<ArtistHit>> searchArtists(String query) {
    final text = query.trim();
    if (text.isEmpty) return Future.value(const []);
    return _cachedPage('artist-search:${text.toLowerCase()}', () async {
      final raw = await _call('search', {'query': text, 'params': _artistsOnly});
      return YtMusicBrowseParser.parseArtistSearch(raw);
    });
  }

  /// The search filter that lists only artists.
  static const _artistsOnly = 'EgWKAQIgAWoMEA4QChADEAQQCRAF';

  /// What a search for [query] finds. [SearchFilter.all] asks for the service's
  /// mixed answer (a top result, artists, albums, playlists) and for songs on
  /// their own, which carry the artist and album the mixed answer leaves out.
  /// Throws [YtMusicNextException] when nothing can be fetched; a part that
  /// fails alone is left out. Kept for a while like other pages.
  Future<SearchResults> search(String query, {SearchFilter filter = SearchFilter.all}) {
    final text = query.trim();
    if (text.isEmpty) return Future.value(SearchResults.empty);
    return _cachedPage('search:${filter.name}:${text.toLowerCase()}', () async {
      switch (filter) {
        case SearchFilter.all:
          final mixed = _searchPart(text, null);
          final songs = _searchPart(text, _songsFilter).then<SearchResults?>((r) => r, onError: (Object _) => null);
          final results = await mixed;
          final onlySongs = await songs;
          if (onlySongs == null || onlySongs.songs.isEmpty) return results;
          return results.copyWith(songs: onlySongs.songs);
        case SearchFilter.songs:
          return _searchPart(text, _songsFilter);
        case SearchFilter.videos:
          return _searchPart(text, _videosFilter);
        case SearchFilter.artists:
          return _searchPart(text, _artistsOnly);
        case SearchFilter.albums:
          return _searchPart(text, _albumsFilter);
        case SearchFilter.playlists:
          final community = _searchPart(text, _communityPlaylistsFilter);
          final featured = _searchPart(text, _featuredPlaylistsFilter).then<SearchResults?>((r) => r, onError: (Object _) => null);
          final first = await community;
          final more = await featured;
          final seen = {for (final p in first.playlists) p.playlistId};
          final extra = more?.playlists ?? const <PlaylistHit>[];
          return SearchResults(playlists: [
            ...first.playlists,
            for (final p in extra)
              if (seen.add(p.playlistId)) p,
          ]);
      }
    });
  }

  Future<SearchResults> _searchPart(String text, String? params) async {
    final raw = await _call('search', {'query': text, 'params': ?params});
    return YtMusicSearchParser.parse(raw);
  }

  /// Searches people commonly make that start with [input], for suggesting as
  /// it is typed. Throws [YtMusicNextException] on failure.
  Future<List<String>> searchSuggestions(String input) async {
    final text = input.trim();
    if (text.isEmpty) return const [];
    final raw = await _call('music/get_search_suggestions', {'input': text});
    return YtMusicSearchParser.parseSuggestions(raw);
  }

  // The service's filters for a search, as it names them.
  static const _songsFilter = 'EgWKAQIIAWoMEA4QChADEAQQCRAF';
  static const _videosFilter = 'EgWKAQIQAWoMEA4QChADEAQQCRAF';
  static const _albumsFilter = 'EgWKAQIYAWoMEA4QChADEAQQCRAF';
  static const _communityPlaylistsFilter = 'EgeKAQQoAEABagwQDhAKEAMQBBAJEAU=';
  static const _featuredPlaylistsFilter = 'EgeKAQQoADgBagwQDhAKEAMQBBAJEAU=';

  /// An album, single or EP with its tracks. Throws [YtMusicNextException] on
  /// failure or when the response has no album in it. Kept on the device like
  /// artist pages.
  Future<AlbumPage> album(String browseId) => _cachedPage('album:$browseId', () async {
        final page = await _browsePage<AlbumPage>(
          'album',
          browseId,
          (raw) {
            final parsed = YtMusicBrowseParser.parseAlbum(raw, browseId: browseId);
            return parsed == null || parsed.tracks.isEmpty ? null : parsed;
          },
          'album page had no tracks',
        );
        DebugLogService().network('YtMusicNext', 'Album: ${page.tracks.length} tracks');
        return page;
      });

  /// A playlist with its first tracks. [playlistId] may carry the `VL` that
  /// browsing adds. Throws [YtMusicNextException] on failure or when the
  /// response holds no playlist. Longer ones continue with [playlistMore].
  Future<PlaylistPage> playlist(String playlistId) {
    final id = playlistId.startsWith('VL') ? playlistId.substring(2) : playlistId;
    return _cachedPage('playlist:$id', () async {
      final raw = await _call('browse', {'browseId': 'VL$id'});
      final page = YtMusicPlaylistParser.parse(raw, playlistId: id);
      if (page == null) throw const YtMusicNextException('playlist page had no header');
      if (page.tracks.isEmpty && !page.hasMore) throw const YtMusicNextException('playlist page had no tracks');
      DebugLogService().network('YtMusicNext', 'Playlist: ${page.tracks.length} tracks');
      return page;
    });
  }

  /// A playlist of the signed-in listener (the liked songs are `LM`), asked
  /// with their sign-in headers [auth]. Never kept in the page cache: it is
  /// personal and changes as they listen. Throws [YtMusicNextException].
  Future<PlaylistPage> myPlaylist(String playlistId, Map<String, String> auth) async {
    final id = playlistId.startsWith('VL') ? playlistId.substring(2) : playlistId;
    final raw = await _call('browse', {'browseId': 'VL$id'}, extraHeaders: auth);
    final page = YtMusicPlaylistParser.parse(raw, playlistId: id);
    if (page == null) throw const YtMusicNextException('your playlist page had no header');
    DebugLogService().network('YtMusicNext', 'Your playlist $id: ${page.tracks.length} tracks');
    return page;
  }

  /// The tracks after those of [page], appended to it, for a personal playlist.
  Future<PlaylistPage> myPlaylistMore(PlaylistPage page, Map<String, String> auth) async {
    final token = page.continuation;
    if (token == null) return page;
    final raw = await _call('browse', {'continuation': token}, extraHeaders: auth);
    final next = YtMusicPlaylistParser.parseContinuation(raw);
    return page.withMore(next.tracks, continuation: next.continuation);
  }

  /// The playlists the signed-in listener saved or made, without their songs.
  Future<List<LibraryPlaylistRef>> libraryPlaylists(Map<String, String> auth) async {
    final raw = await _call('browse', {'browseId': 'FEmusic_liked_playlists'}, extraHeaders: auth);
    final list = YtMusicLibraryParser.playlists(raw);
    DebugLogService().network('YtMusicNext', 'Your library: ${list.length} playlists');
    return list;
  }

  /// The tracks after those of [page], appended to it. Throws
  /// [YtMusicNextException] on failure; returns [page] when nothing follows.
  Future<PlaylistPage> playlistMore(PlaylistPage page) async {
    final token = page.continuation;
    if (token == null) return page;
    final raw = await _call('browse', {'continuation': token});
    final next = YtMusicPlaylistParser.parseContinuation(raw);
    return page.withMore(next.tracks, continuation: next.continuation);
  }

  /// The radio for [videoId]: the seed song first, then similar songs, with a
  /// token for more. Throws [YtMusicNextException] on failure.
  Future<RadioPage> radio(String videoId) async {
    final seedPanel = await _seedPanel(videoId);
    final endpoint = seedPanel.radioEndpoint;
    if (endpoint == null) {
      return RadioPage(songs: seedPanel.songs, continuation: seedPanel.continuation, info: seedPanel.info);
    }

    final radioPanel = YtMusicNextParser.parse(await _next({
      'videoId': endpoint['videoId'] ?? videoId,
      if (endpoint['playlistId'] != null) 'playlistId': endpoint['playlistId'],
      if (endpoint['params'] != null) 'params': endpoint['params'],
      if (endpoint['index'] != null) 'index': endpoint['index'],
    }));

    DebugLogService().network(
      'YtMusicNext',
      'Radio ready: ${radioPanel.songs.length} songs, more=${radioPanel.continuation != null}',
    );
    return RadioPage(
      songs: _unique([...seedPanel.songs, ...radioPanel.songs]),
      continuation: radioPanel.continuation,
      info: {...seedPanel.info, ...radioPanel.info},
    );
  }

  /// The list behind an artist's "Mix" button: songs by the artist and by
  /// similar ones, in the service's own order. Podcasts and fan uploads are
  /// left out. Throws [YtMusicNextException] on failure or when nothing is left.
  Future<RadioPage> mix(WatchSeed seed) async {
    final panel = YtMusicNextParser.parse(await _next({
      'videoId': seed.videoId,
      if (seed.playlistId != null) 'playlistId': seed.playlistId,
      if (seed.params != null) 'params': seed.params,
    }));
    final songs = _unique([
      for (final song in panel.songs)
        if (panel.info[song.id]?.kind != TrackKind.podcast && panel.info[song.id]?.kind != TrackKind.userUpload) song,
    ]);
    if (songs.isEmpty) throw const YtMusicNextException('mix had no songs');
    DebugLogService().network('YtMusicNext', 'Mix ready: ${songs.length} songs, more=${panel.continuation != null}');
    return RadioPage(songs: songs, continuation: panel.continuation, info: panel.info);
  }

  /// The page that follows an earlier one.
  Future<RadioPage> continuation(String token) async {
    final panel = YtMusicNextParser.parse(await _next({'continuation': token}));
    DebugLogService().network(
      'YtMusicNext',
      'Continuation: ${panel.songs.length} songs, more=${panel.continuation != null}',
    );
    return RadioPage(songs: panel.songs, continuation: panel.continuation, info: panel.info);
  }

  void close() => _http.close();

  static List<SongModel> _unique(Iterable<SongModel> songs) {
    final seen = <String>{};
    return [
      for (final song in songs)
        if (seen.add(song.id)) song,
    ];
  }

  Future<Map<String, dynamic>> _next(Map<String, Object?> fields) => _call('next', fields);

  Future<Map<String, dynamic>> _call(
    String endpoint,
    Map<String, Object?> fields, {
    Map<String, String>? extraHeaders,
    bool retry = true,
  }) async {
    for (var attempt = 0;; attempt++) {
      final config = await _loadConfig();
      final canRetry = retry && attempt == 0;
      try {
        final response = await _http
            .post(
              Uri.parse('$_origin/youtubei/v1/$endpoint?key=${config.apiKey}&prettyPrint=false'),
              headers: {
                'User-Agent': _userAgent,
                'Content-Type': 'application/json',
                'Origin': _origin,
                'Referer': '$_origin/',
                if (config.visitorData != null) 'X-Goog-Visitor-Id': config.visitorData!,
                ...?extraHeaders,
              },
              body: jsonEncode({
                'context': {
                  'client': {
                    'clientName': 'WEB_REMIX',
                    'clientVersion': config.clientVersion,
                    'hl': 'en',
                    'gl': 'US',
                    if (config.visitorData != null) 'visitorData': config.visitorData,
                  },
                },
                ...fields,
              }),
            )
            .timeout(timeout);

        if (response.statusCode == 200) {
          final decoded = await OffThread.decodeJson(response.bodyBytes);
          if (decoded is Map<String, dynamic>) {
            YoutubeAccessMonitor.instance.recordSuccess('YouTube Music');
            return decoded;
          }
          throw const YtMusicNextException('unexpected response shape');
        }
        YoutubeAccessMonitor.instance.checkStatus('YouTube Music', response.statusCode);
        if (response.statusCode == 400 || response.statusCode == 403) {
          // The scraped config may be stale; read it again on the next call.
          _config = null;
        }
        if (response.statusCode >= 500 && canRetry) {
          await Future<void>.delayed(retryDelay);
          continue;
        }
        throw YtMusicNextException('$endpoint returned HTTP ${response.statusCode}');
      } on YtMusicNextException {
        rethrow;
      } on TimeoutException {
        if (canRetry) {
          await Future<void>.delayed(retryDelay);
          continue;
        }
        throw YtMusicNextException('$endpoint timed out');
      } on FormatException {
        throw const YtMusicNextException('response was not valid JSON');
      } on Exception catch (e) {
        // Network errors can carry the request URL (and the key) in their
        // text, so only the type is kept.
        if (canRetry) {
          await Future<void>.delayed(retryDelay);
          continue;
        }
        throw YtMusicNextException('network error (${e.runtimeType})');
      }
    }
  }

  Future<_WebConfig> _loadConfig() async {
    var pending = _config;
    if (pending == null) {
      pending = _fetchConfig();
      _config = pending;
      // Attach an error observer in the creating zone so sharing this future
      // across error zones never raises an unhandled async error.
      unawaited(
        pending.then<void>(
          (_) {},
          onError: (Object _) {
            if (identical(_config, pending)) _config = null;
          },
        ),
      );
    }
    try {
      return await pending;
    } catch (_) {
      if (identical(_config, pending)) _config = null;
      rethrow;
    }
  }

  Future<_WebConfig> _fetchConfig() async {
    final http.Response response;
    try {
      response = await _http.get(
        Uri.parse('$_origin/'),
        headers: {'User-Agent': _userAgent, 'Accept-Language': 'en-US,en;q=0.9'},
      ).timeout(timeout);
    } on TimeoutException {
      throw const YtMusicNextException('config page timed out');
    } on Exception catch (e) {
      throw YtMusicNextException('config page unreachable (${e.runtimeType})');
    }
    if (response.statusCode != 200) {
      YoutubeAccessMonitor.instance.checkStatus('YouTube Music', response.statusCode);
      throw YtMusicNextException('config page returned HTTP ${response.statusCode}');
    }

    final html = utf8.decode(response.bodyBytes, allowMalformed: true);
    final key = _find(html, r'"INNERTUBE_API_KEY":"([^"]+)"');
    final version = _find(html, r'"INNERTUBE_CONTEXT_CLIENT_VERSION":"([^"]+)"');
    if (key == null || version == null) {
      throw const YtMusicNextException('web client config not found on the page');
    }
    return _WebConfig(
      apiKey: key,
      clientVersion: version,
      visitorData: _find(html, r'"VISITOR_DATA":"([^"]+)"'),
    );
  }

  static String? _find(String text, String pattern) => RegExp(pattern).firstMatch(text)?.group(1);
}

/// A song in the listener's own playlist, with the id of the place it holds
/// (the same song may hold two places).
class PlaylistItem {
  const PlaylistItem({required this.videoId, required this.setVideoId});

  final String videoId;
  final String setVideoId;
}
