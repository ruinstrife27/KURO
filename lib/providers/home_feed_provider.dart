import 'dart:async';

import 'package:flutter/foundation.dart';

import '../models/song_model.dart';
import '../services/debug_log_service.dart';
import '../services/music_service.dart';
import '../services/recommendation_engine_service.dart';
import '../services/storage_service.dart';

/// The song rows of the home feed.
typedef HomeFeed = ({List<SongModel> quickPicks, List<SongModel> trending, List<SongModel> fresh});

/// Holds the home screen's song rows so they can be loaded before the screen
/// exists (the start-up loader) and shared with it afterwards.
///
/// [hydrate] shows what was saved last time at once; [load] fetches the live
/// rows and keeps the old ones for any row that comes back empty.
class HomeFeedProvider extends ChangeNotifier {
  HomeFeedProvider({Future<HomeFeed> Function()? loader, StorageService? storage, DateTime Function()? clock})
      : _loader = loader ?? _liveFeed,
        _storage = storage ?? StorageService(),
        _clock = clock ?? DateTime.now;

  /// A saved feed this young counts as fresh enough to show before the live one.
  static const cacheFreshness = Duration(minutes: 30);

  final Future<HomeFeed> Function() _loader;
  final StorageService _storage;
  final DateTime Function() _clock;

  List<SongModel> _quickPicks = const [];
  List<SongModel> _trending = const [];
  List<SongModel> _fresh = const [];
  SongModel? _lastPlayed;
  bool _settled = false;
  bool _hydrated = false;
  bool _disposed = false;
  Future<void>? _loading;
  Future<void>? _hydrating;

  List<SongModel> get quickPicks => _quickPicks;
  List<SongModel> get trending => _trending;
  List<SongModel> get fresh => _fresh;

  /// The song the listener last played, for the resume card.
  SongModel? get lastPlayed => _lastPlayed;

  /// False until the first live load has finished, whatever its outcome. The
  /// home screen shows placeholders while this is false and a row is empty.
  bool get settled => _settled;

  /// True while a live load is running.
  bool get isLoading => _loading != null;

  static Future<HomeFeed> _liveFeed() async {
    final recommendations = RecommendationEngineService();
    final music = MusicService();
    // Rows are independent: one failing must not hide the others.
    Future<List<SongModel>> row(Future<List<SongModel>> Function() fetch) async {
      try {
        return await fetch();
      } catch (_) {
        return const [];
      }
    }

    final rows = await Future.wait([
      row(recommendations.getQuickPicks),
      row(music.getTrendingTracks),
      row(recommendations.getNewReleases),
    ]);
    return (quickPicks: rows[0], trending: rows[1], fresh: rows[2]);
  }

  /// Shows the last played song and the saved rows, if they are recent. Safe to
  /// call more than once.
  Future<void> hydrate() => _hydrating ??= _hydrate();

  Future<void> _hydrate() async {
    final lastSong = await _storage.loadLastPlayedSong();
    final cached = await _storage.loadHomeCache();
    final cachedAt = cached?['cachedAt'] as int?;
    final isFresh = cachedAt != null &&
        _clock().difference(DateTime.fromMillisecondsSinceEpoch(cachedAt)) < cacheFreshness;
    if (_disposed) return;

    _hydrated = true;
    if (lastSong != null) _lastPlayed = lastSong;
    // Rows loaded live in the meantime are newer than the saved ones.
    if (cached != null && isFresh && !_settled) {
      _quickPicks = _songsFrom(cached['quickPicks']) ?? _quickPicks;
      _trending = _songsFrom(cached['trending']) ?? _trending;
      _fresh = _songsFrom(cached['newReleases']) ?? _fresh;
    }
    notifyListeners();
  }

  static List<SongModel>? _songsFrom(Object? raw) {
    if (raw is! List) return null;
    try {
      return raw.map((m) => SongModel.fromMap(Map<String, dynamic>.from(m as Map))).toList();
    } catch (_) {
      return null;
    }
  }

  /// Shows what is saved, then loads the live rows unless that has been done.
  /// For screens that need rows but cannot be sure the start-up loader ran.
  Future<void> ensureLoaded() async {
    await hydrate();
    if (!_settled) await load();
  }

  /// Fetches the live rows. Calls made while one is running share it.
  Future<void> load() => _loading ??= _load().whenComplete(() {
        _loading = null;
        if (!_disposed) notifyListeners();
      });

  Future<void> _load() async {
    if (!_hydrated) await hydrate();
    try {
      final feed = await _loader();
      if (_disposed) return;
      if (feed.quickPicks.isNotEmpty) _quickPicks = feed.quickPicks;
      if (feed.trending.isNotEmpty) _trending = feed.trending;
      if (feed.fresh.isNotEmpty) _fresh = feed.fresh;

      final gotAny = feed.quickPicks.isNotEmpty || feed.trending.isNotEmpty || feed.fresh.isNotEmpty;
      if (gotAny) {
        await _storage.saveHomeCache({
          'quickPicks': _quickPicks.map((s) => s.toMap()).toList(),
          'trending': _trending.map((s) => s.toMap()).toList(),
          'newReleases': _fresh.map((s) => s.toMap()).toList(),
          'cachedAt': _clock().millisecondsSinceEpoch,
        });
      }
    } catch (e) {
      DebugLogService().network('HomeFeed', 'Feed could not be loaded (${e.runtimeType})');
    } finally {
      _settled = true;
    }
  }

  @override
  void notifyListeners() {
    if (!_disposed) super.notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
