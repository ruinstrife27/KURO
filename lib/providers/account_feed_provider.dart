import 'dart:async';

import 'package:flutter/foundation.dart';

import '../models/song_model.dart';
import '../services/debug_log_service.dart';
import '../services/yt_account.dart';
import '../services/yt_music_home_parser.dart';
import '../services/yt_music_next_client.dart';

/// What YouTube Music recommends to the signed-in listener: the rows of its
/// home page ("Quick picks", "Listen again"...), shown on Home. Empty while
/// signed out; a failure just leaves it empty, and Home carries on without it.
class AccountFeedProvider extends ChangeNotifier {
  AccountFeedProvider({
    Future<List<AccountShelf>> Function(YtAccountProvider account)? loader,
    Future<List<SongModel>> Function(YtAccountProvider account)? historyLoader,
  }) : _loader = loader ?? _live,
       _historyLoader = historyLoader ?? _liveHistory;

  final Future<List<AccountShelf>> Function(YtAccountProvider account) _loader;
  final Future<List<SongModel>> Function(YtAccountProvider account)
  _historyLoader;

  /// Most songs of the history shown as a row on Home.
  static const historyRowSongs = 20;

  List<AccountShelf> _feed = const [];
  List<SongModel> _history = const [];
  bool _useHistory = true;
  bool _historyLoaded = false;
  String _historyStatus = 'Not loaded';
  bool _loading = false;
  bool _loadedForSignIn = false;
  bool _disposed = false;
  String _status = 'Not loaded';

  /// The rows, in the order YouTube Music gives them, then a row of what was
  /// played lately when the listener allows their history to be used.
  List<AccountShelf> get shelves => [
    // Also filtered here, for a feed saved before a row was hidden.
    for (final shelf in _feed)
      if (!YtMusicHomeParser.isHidden(shelf.title)) shelf,
    if (_useHistory && _history.isNotEmpty)
      AccountShelf(
        title: 'Recently played on YouTube',
        songs: _history.take(historyRowSongs).toList(),
      ),
  ];

  /// Every song of every row, in order.
  List<SongModel> get songs => [for (final s in shelves) ...s.songs];

  /// What the listener played lately on YouTube Music, newest first. Empty
  /// while signed out or when they do not allow it to be used.
  List<SongModel> get history => _useHistory ? _history : const [];

  /// What the last read of the history found or why it failed.
  String get historyStatus => _historyStatus;
  bool get loading => _loading;

  /// What the last load found or why it failed, for the debug screen.
  String get status => _status;

  static Future<List<SongModel>> _liveHistory(YtAccountProvider account) async {
    final headers = await account.authHeaders();
    if (headers == null) return const [];
    return YtMusicNextClient.shared.history(headers);
  }

  static Future<List<AccountShelf>> _live(YtAccountProvider account) async {
    final headers = await account.authHeaders();
    if (headers == null) return const [];
    return YtMusicNextClient.shared.personalHome(headers);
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

  /// Follows the sign-in: loads once when the listener signs in, and empties
  /// when they sign out.
  ///
  /// [useHistory] is the listener's choice to let their YouTube history shape
  /// the picks; turning it off hides the history at once and forgets it.
  void sync(YtAccountProvider account, {bool useHistory = true}) {
    final changed = _useHistory != useHistory;
    _useHistory = useHistory;
    if (!account.signedIn) {
      if (_loadedForSignIn || _feed.isNotEmpty || _history.isNotEmpty) {
        _loadedForSignIn = false;
        _historyLoaded = false;
        _feed = const [];
        _history = const [];
        _status = 'Not signed in';
        _historyStatus = 'Not signed in';
        notifyListeners();
      }
      return;
    }
    if (changed) {
      if (!useHistory) {
        _history = const [];
        _historyLoaded = false;
        _historyStatus = 'Switched off';
      } else if (_loadedForSignIn && !_loading) {
        unawaited(_refreshHistory(account));
      }
      notifyListeners();
    }
    if (_loadedForSignIn || _loading) return;
    _loadedForSignIn = true;
    refresh(account);
  }

  Future<void> _refreshHistory(YtAccountProvider account) async {
    if (!_useHistory) {
      _history = const [];
      _historyLoaded = false;
      _historyStatus = 'Switched off';
      return;
    }
    try {
      final songs = await _historyLoader(account);
      if (account.signedIn && _useHistory) {
        _history = songs;
        _historyLoaded = true;
      }
      _historyStatus = songs.isEmpty
          ? 'YouTube Music returned no history'
          : '${songs.length} songs';
    } catch (e) {
      _historyStatus = 'Failed: $e';
      DebugLogService().network(
        'AccountFeed',
        'Could not read the history: $e',
      );
    }
    notifyListeners();
  }

  Future<void> refresh(YtAccountProvider account) async {
    if (_loading) return;
    _loading = true;
    notifyListeners();
    try {
      final shelves = await _loader(account);
      if (account.signedIn) _feed = shelves;
      final count = shelves.fold<int>(0, (sum, s) => sum + s.songs.length);
      _status = shelves.isEmpty
          ? 'YouTube Music returned no songs'
          : '${shelves.length} rows, $count songs';
    } catch (e) {
      _status = 'Failed: $e';
      DebugLogService().network('AccountFeed', 'Could not load: $e');
    } finally {
      _loading = false;
      notifyListeners();
    }
    if (_useHistory && !_historyLoaded) await _refreshHistory(account);
  }
}
