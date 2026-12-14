import 'dart:async';

import 'package:flutter/foundation.dart';

import '../models/search_results.dart';
import '../services/artist_key.dart';
import '../services/community_playlists.dart';
import '../services/storage_service.dart';
import '../services/yt_music_next_client.dart';
import 'library_provider.dart';

/// The row of community playlists on Home.
///
/// It searches for lists other people made, from the listener's taste (the
/// genres they picked, the artists they follow and play). The row is kept for
/// [CommunityPlaylistRules.cacheTtl] and on the device, so opening the app costs
/// no requests most of the time. A search that fails is left out; if all fail the
/// last row stays.
class CommunityPlaylistsProvider extends ChangeNotifier {
  CommunityPlaylistsProvider({
    Future<SearchResults> Function(String query)? search,
    StorageService? storage,
    DateTime Function()? clock,
  }) : _search =
           search ??
           ((query) => YtMusicNextClient.shared.search(
             query,
             filter: SearchFilter.playlists,
           )),
       _storage = storage ?? StorageService(),
       _clock = clock ?? DateTime.now;

  final Future<SearchResults> Function(String query) _search;
  final StorageService _storage;
  final DateTime Function() _clock;

  List<PlaylistHit> _picks = const [];
  List<PlaylistHit> _all = const [];
  bool _settled = false;
  bool _hydrated = false;
  bool _disposed = false;
  Future<void>? _loading;
  String? _signature;
  DateTime? _fetchedAt;

  /// The playlists on the Home row, in order.
  List<PlaylistHit> get picks => _picks;

  /// Every playlist found, for the "See all" page: the Home row first.
  List<PlaylistHit> get allPicks => _all;

  void _setAll(List<PlaylistHit> hits) {
    _all = hits;
    _picks = hits.take(CommunityPlaylistRules.homeLimit).toList();
  }

  /// True once a first answer (live or saved) has been settled, whatever it was.
  bool get settled => _settled;

  /// True while searches are running.
  bool get isLoading => _loading != null;

  @override
  void notifyListeners() {
    if (!_disposed) super.notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  /// Shows the saved row if it fits the listener's taste and is recent;
  /// otherwise searches. Does nothing while the library is still loading.
  Future<void> ensureLoaded(LibraryProvider library) {
    if (library.isLoading) return Future.value();
    return _loading ??= _run(library, force: false).whenComplete(() {
      _loading = null;
      notifyListeners();
    });
  }

  /// Searches again now, whatever is saved. For pull-to-refresh.
  Future<void> refresh(LibraryProvider library) {
    if (library.isLoading) return Future.value();
    return _loading ??= _run(library, force: true).whenComplete(() {
      _loading = null;
      notifyListeners();
    });
  }

  Future<void> _run(LibraryProvider library, {required bool force}) async {
    final taste = await _taste(library);
    final queries = CommunityPlaylistRules.queries(
      genres: taste.genres,
      artists: taste.artists,
      now: _clock(),
    );
    final signature = CommunityPlaylistRules.signature(queries);
    if (_disposed) return;
    if (queries.isEmpty) {
      _setAll(const []);
      _settled = true;
      return;
    }

    if (!_hydrated) {
      _hydrated = true;
      await _readSaved();
      if (_disposed) return;
    }
    final fresh =
        _fetchedAt != null &&
        _clock().difference(_fetchedAt!) < CommunityPlaylistRules.cacheTtl;
    if (!force && fresh && signature == _signature && _picks.isNotEmpty) {
      _settled = true;
      return;
    }
    // Shown while the new answer comes: what was saved, if there is any.
    if (_picks.isNotEmpty) {
      _settled = true;
      notifyListeners();
    }

    final answers = await Future.wait([
      for (final query in queries)
        _search(query).then<List<PlaylistHit>?>(
          (r) => r.playlists,
          onError: (Object _) => null,
        ),
    ]);
    if (_disposed) return;
    final got = [for (final answer in answers) ?answer];
    _settled = true;
    if (got.isEmpty) return; // Every search failed: keep what there is.

    _setAll(
      CommunityPlaylistRules.merge(
        got,
        limit: CommunityPlaylistRules.pageLimit,
      ),
    );
    _signature = signature;
    _fetchedAt = _clock();
    unawaited(_save());
  }

  /// Genres the listener picked, and the artists they follow and play, the
  /// strongest first.
  Future<({List<String> genres, List<String> artists})> _taste(
    LibraryProvider library,
  ) async {
    final profile = await _storage.loadOnboardingProfile();
    final score = <String, int>{};
    final names = <String, String>{};
    void count(String artist, int weight) {
      final key = primaryArtistKey(artist);
      if (key.isEmpty) return;
      score[key] = (score[key] ?? 0) + weight;
      names.putIfAbsent(key, () => artist.split(',').first.trim());
    }

    for (final followed in library.followedArtists) {
      count(followed.name, 3);
    }
    for (final song in library.history) {
      count(song.artist, 1);
    }
    for (final song in library.favorites) {
      count(song.artist, 1);
    }
    final ranked = score.keys.toList()
      ..sort((a, b) {
        final byScore = score[b]!.compareTo(score[a]!);
        return byScore != 0 ? byScore : a.compareTo(b);
      });
    return (
      genres: profile.genres,
      artists: [for (final key in ranked) names[key]!],
    );
  }

  Future<void> _readSaved() async {
    final saved = await _storage.loadCommunityCache();
    if (saved == null) return;
    final at = saved['at'];
    final sig = saved['signature'];
    final items = saved['items'];
    if (at is! int || sig is! String || items is! List) return;
    final hits = [for (final item in items) ?PlaylistHit.fromMap(item)];
    if (hits.isEmpty) return;
    _setAll(hits);
    _signature = sig;
    _fetchedAt = DateTime.fromMillisecondsSinceEpoch(at);
  }

  Future<void> _save() async {
    final at = _fetchedAt;
    final signature = _signature;
    if (at == null || signature == null) return;
    await _storage.saveCommunityCache({
      'at': at.millisecondsSinceEpoch,
      'signature': signature,
      'items': [for (final hit in _all) hit.toMap()],
    });
  }
}
