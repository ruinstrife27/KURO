import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/playlist_model.dart';
import '../utils/constants.dart';
import 'music_link.dart';
import 'playlist_order.dart';
import 'yt_music_next_client.dart';

/// Who can open a playlist put on YouTube Music. A private one would not open
/// for anyone the link is sent to, so it is not offered.
enum SharedPrivacy {
  /// Anyone with the link can open it; it is not listed anywhere.
  unlisted('UNLISTED'),

  /// Anyone can find it on YouTube.
  public('PUBLIC');

  const SharedPrivacy(this.wire);

  /// The name the service knows it by.
  final String wire;

  static SharedPrivacy fromWire(String? wire) => SharedPrivacy.values
      .firstWhere((p) => p.wire == wire, orElse: () => SharedPrivacy.unlisted);
}

/// A playlist of the library that was put on the listener's YouTube Music
/// account to be shared: its id there, and what it held the last time.
class PublishedPlaylist {
  const PublishedPlaylist({
    required this.youtubeId,
    required this.privacy,
    required this.title,
    required this.songIds,
  });

  final String youtubeId;
  final SharedPrivacy privacy;
  final String title;

  /// The songs on YouTube, in the order they were sent.
  final List<String> songIds;

  PlaylistLink get link => PlaylistLink(youtubeId);

  Map<String, Object?> toJson() => {
    'youtubeId': youtubeId,
    'privacy': privacy.wire,
    'title': title,
    'songIds': songIds,
  };

  static PublishedPlaylist? fromJson(Object? json) {
    if (json is! Map) return null;
    final id = json['youtubeId'];
    if (id is! String || id.isEmpty) return null;
    final songs = json['songIds'];
    return PublishedPlaylist(
      youtubeId: id,
      privacy: SharedPrivacy.fromWire(json['privacy'] as String?),
      title: json['title'] is String ? json['title'] as String : '',
      songIds: [
        if (songs is List)
          for (final s in songs)
            if (s is String) s,
      ],
    );
  }
}

/// Keeps, per library playlist id, the YouTube copy made of it.
class PublishedPlaylistStore {
  const PublishedPlaylistStore();

  static const _key = AppConstants.keyPublishedPlaylists;

  /// Goes up whenever a playlist is shared, updated or stops being shared,
  /// so pages showing that can look again.
  static final ValueNotifier<int> changes = ValueNotifier<int>(0);

  Future<Map<String, PublishedPlaylist>> _all() async {
    final prefs = await SharedPreferences.getInstance();
    final text = prefs.getString(_key);
    if (text == null) return {};
    try {
      final map = jsonDecode(text);
      if (map is! Map) return {};
      return {
        for (final e in map.entries)
          e.key as String: ?PublishedPlaylist.fromJson(e.value),
      };
    } on FormatException {
      return {};
    }
  }

  Future<void> _save(Map<String, PublishedPlaylist> all) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _key,
      jsonEncode({for (final e in all.entries) e.key: e.value.toJson()}),
    );
    changes.value++;
  }

  Future<PublishedPlaylist?> get(String playlistId) async =>
      (await _all())[playlistId];

  Future<void> put(String playlistId, PublishedPlaylist published) async {
    final all = await _all();
    all[playlistId] = published;
    await _save(all);
  }

  Future<void> remove(String playlistId) async {
    final all = await _all();
    if (all.remove(playlistId) != null) await _save(all);
  }
}

/// How far a playlist being put on YouTube has got: [done] of [total] songs.
typedef PublishProgress = void Function(int done, int total);

/// What changed since a playlist was last put on YouTube.
class PlaylistChanges {
  const PlaylistChanges({
    required this.added,
    required this.removed,
    required this.renamed,
    this.reordered = false,
  });

  /// Songs to add, in the playlist's order.
  final List<String> added;

  /// Songs to take out.
  final Set<String> removed;
  final bool renamed;

  /// True when adding the new songs at the end would not give the playlist's
  /// order: songs were moved, or new ones put somewhere other than the end.
  final bool reordered;

  bool get isEmpty =>
      added.isEmpty && removed.isEmpty && !renamed && !reordered;

  /// Compares [songIds] and [title] now with what [before] sent.
  static PlaylistChanges between(
    PublishedPlaylist before,
    List<String> songIds,
    String title,
  ) {
    final was = before.songIds.toSet();
    final now = songIds.toSet();
    final added = [
      for (final id in songIds)
        if (!was.contains(id)) id,
    ];
    final removed = was.difference(now);
    final after = [
      for (final id in before.songIds)
        if (!removed.contains(id)) id,
      ...added,
    ];
    return PlaylistChanges(
      added: added,
      removed: removed,
      renamed: before.title != title,
      reordered: !listEquals(after, songIds),
    );
  }
}

/// Puts a library playlist on the listener's YouTube Music account so its
/// link can be shared, and brings that copy up to date before each later
/// share: new songs are added, removed ones taken out, a new name is sent.
class PlaylistPublisher {
  PlaylistPublisher({
    YtMusicNextClient? client,
    PublishedPlaylistStore store = const PublishedPlaylistStore(),
  }) : _client = client,
       _store = store;

  final YtMusicNextClient? _client;
  final PublishedPlaylistStore _store;

  YtMusicNextClient get _youtube => _client ?? YtMusicNextClient.shared;

  static final _videoId = RegExp(r'^[A-Za-z0-9_-]{11}$');

  /// The songs of [playlist] YouTube can hold: each once, in order. Songs
  /// that only exist on this phone are left out.
  static List<String> songIdsOf(PlaylistModel playlist) {
    final seen = <String>{};
    return [
      for (final song in playlist.songs)
        if (_videoId.hasMatch(song.id) && seen.add(song.id)) song.id,
    ];
  }

  /// The YouTube copy of [playlistId], or null when it was never shared.
  Future<PublishedPlaylist?> publishedFor(String playlistId) =>
      _store.get(playlistId);

  /// Makes or updates the YouTube copy of [playlist] and gives back its link.
  /// [privacy] is used only when the copy is first made. Throws
  /// [YtMusicNextException] when the service refuses; what was saved before
  /// stays as it was.
  Future<PlaylistLink> publish(
    PlaylistModel playlist, {
    required Map<String, String> auth,
    SharedPrivacy privacy = SharedPrivacy.unlisted,
    PublishProgress? onProgress,
  }) async {
    final songs = songIdsOf(playlist);
    final title = playlist.title.trim().isEmpty
        ? 'Playlist'
        : playlist.title.trim();
    final before = await _store.get(playlist.id);

    if (before == null) {
      onProgress?.call(0, songs.length);
      final first = songs.take(YtMusicNextClient.playlistBatch).toList();
      final id = await _youtube.createPlaylist(
        title: title,
        description: playlist.description,
        privacy: privacy.wire,
        videoIds: first,
        auth: auth,
      );
      // Kept at once, so a failure while filling it does not make a second
      // copy next time; the songs still missing are added then.
      await _store.put(
        playlist.id,
        PublishedPlaylist(
          youtubeId: id,
          privacy: privacy,
          title: title,
          songIds: first,
        ),
      );
      await _fill(
        playlist.id,
        id,
        privacy,
        title,
        songs,
        first,
        auth,
        onProgress,
      );
      return PlaylistLink(id);
    }

    final changes = PlaylistChanges.between(before, songs, title);
    if (changes.isEmpty) return before.link;
    final id = before.youtubeId;
    if (changes.removed.isNotEmpty) {
      final items = await _youtube.myPlaylistItems(id, auth);
      final gone = [
        for (final item in items)
          if (changes.removed.contains(item.videoId)) item,
      ];
      if (gone.isNotEmpty) await _youtube.removeFromPlaylist(id, gone, auth);
    }
    if (changes.renamed) await _youtube.renamePlaylist(id, title, auth);
    final kept = [
      for (final s in before.songIds)
        if (!changes.removed.contains(s)) s,
    ];
    await _store.put(
      playlist.id,
      PublishedPlaylist(
        youtubeId: id,
        privacy: before.privacy,
        title: title,
        songIds: kept,
      ),
    );
    await _fill(
      playlist.id,
      id,
      before.privacy,
      title,
      songs,
      kept,
      auth,
      onProgress,
    );
    if (changes.reordered) {
      await _reorder(id, songs, auth);
      await _store.put(
        playlist.id,
        PublishedPlaylist(
          youtubeId: id,
          privacy: before.privacy,
          title: title,
          songIds: songs,
        ),
      );
    }
    return before.link;
  }

  /// Puts the songs of the YouTube copy [youtubeId] in the order of [songs],
  /// reading what it holds first, so changes made on YouTube are allowed for.
  Future<void> _reorder(
    String youtubeId,
    List<String> songs,
    Map<String, String> auth,
  ) async {
    var moves = PlaylistOrder.moves(
      await _youtube.myPlaylistItems(youtubeId, auth),
      songs,
    );
    if (moves.isEmpty) return;
    await _youtube.movePlaylistItems(youtubeId, moves, auth);
    // The moves are sent several to a request. Should the service not take
    // them one after another, whatever is still out of place goes one per
    // request, which it always takes in order.
    moves = PlaylistOrder.moves(
      await _youtube.myPlaylistItems(youtubeId, auth),
      songs,
    );
    for (final move in moves) {
      await _youtube.movePlaylistItems(youtubeId, [move], auth);
    }
  }

  /// Adds the songs of [songs] not in [sent] yet, a batch at a time, saving
  /// after each batch.
  Future<void> _fill(
    String playlistId,
    String youtubeId,
    SharedPrivacy privacy,
    String title,
    List<String> songs,
    List<String> sent,
    Map<String, String> auth,
    PublishProgress? onProgress,
  ) async {
    final have = sent.toSet();
    final missing = [
      for (final s in songs)
        if (!have.contains(s)) s,
    ];
    final total = songs.length;
    var done = total - missing.length;
    onProgress?.call(done, total);
    final now = List.of(sent);
    for (var i = 0; i < missing.length; i += YtMusicNextClient.playlistBatch) {
      final batch = missing
          .skip(i)
          .take(YtMusicNextClient.playlistBatch)
          .toList();
      await _youtube.addToPlaylist(youtubeId, batch, auth);
      now.addAll(batch);
      done += batch.length;
      await _store.put(
        playlistId,
        PublishedPlaylist(
          youtubeId: youtubeId,
          privacy: privacy,
          title: title,
          songIds: now,
        ),
      );
      onProgress?.call(done, total);
    }
  }

  /// Deletes the YouTube copy of [playlistId], so its link stops working, and
  /// forgets it. The playlist in the library stays.
  Future<void> unpublish(String playlistId, Map<String, String> auth) async {
    final before = await _store.get(playlistId);
    if (before == null) return;
    await _youtube.deletePlaylist(before.youtubeId, auth);
    await _store.remove(playlistId);
  }

  /// Forgets the YouTube copy of [playlistId] without touching it, so the
  /// next share makes a new one (for a copy deleted on YouTube).
  Future<void> forget(String playlistId) => _store.remove(playlistId);
}
