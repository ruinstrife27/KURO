import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../services/debug_log_service.dart';
import '../services/library_import.dart';
import '../services/yt_account.dart';
import '../services/yt_music_next_client.dart';
import 'library_provider.dart';

enum LibrarySyncState { idle, syncing, done, failed }

/// Copies the signed-in listener's YouTube Music library (liked songs and saved
/// playlists) onto this phone. Reading only: nothing is ever changed in the
/// account, and the copy is kept here whatever happens to the sign-in later.
///
/// It runs by itself once after signing in and then at most once a day when the
/// app opens, and on request ("Sync now").
class LibrarySyncProvider extends ChangeNotifier {
  LibrarySyncProvider({
    LibrarySource Function(Map<String, String> auth)? sourceFor,
    YoutubeLibraryImporter importer = const YoutubeLibraryImporter(),
    DateTime Function()? clock,
    this.every = const Duration(hours: 24),
  }) : _sourceFor =
           sourceFor ??
           ((auth) => ClientLibrarySource(YtMusicNextClient.shared, auth)),
       _importer = importer,
       _clock = clock ?? DateTime.now {
    unawaited(_restore());
  }

  final LibrarySource Function(Map<String, String> auth) _sourceFor;
  final YoutubeLibraryImporter _importer;
  final DateTime Function() _clock;

  /// How long a sync stays fresh before the app opens it again by itself.
  final Duration every;

  static const _timeKey = 'kuro_yt_library_synced_at';
  static const _summaryKey = 'kuro_yt_library_summary';

  LibrarySyncState _state = LibrarySyncState.idle;
  String _progress = '';
  String _summary = '';
  String? _error;
  DateTime? _lastSync;
  bool _autoTried = false;
  bool _restored = false;
  bool _disposed = false;

  LibrarySyncState get state => _state;
  bool get syncing => _state == LibrarySyncState.syncing;

  /// What the sync is doing now, in words.
  String get progress => _progress;

  /// What the last sync found: "120 liked songs, 6 playlists".
  String get summary => _summary;

  /// Why the last sync failed, or null.
  String? get error => _error;

  DateTime? get lastSync => _lastSync;

  @override
  void notifyListeners() {
    if (!_disposed) super.notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  Future<void> _restore() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final millis = prefs.getInt(_timeKey);
      if (millis != null) {
        _lastSync = DateTime.fromMillisecondsSinceEpoch(millis);
      }
      _summary = prefs.getString(_summaryKey) ?? '';
    } catch (_) {
      // No storage here: the first sync simply runs.
    }
    _restored = true;
    if (_lastSync != null && _state == LibrarySyncState.idle) {
      _state = LibrarySyncState.done;
    }
    notifyListeners();
  }

  /// Follows the sign-in: syncs by itself once per app run after signing in,
  /// when the last sync is old. Signing out stops it and keeps the copy.
  void follow(YtAccountProvider account, LibraryProvider library) {
    if (!account.signedIn) {
      _autoTried = false;
      if (_state != LibrarySyncState.syncing) {
        _state = LibrarySyncState.idle;
        _progress = '';
      }
      return;
    }
    if (_autoTried || syncing) return;
    _autoTried = true;
    scheduleMicrotask(() => unawaited(_auto(account, library)));
  }

  Future<void> _auto(YtAccountProvider account, LibraryProvider library) async {
    // The saved time is read before deciding whether the last sync is fresh.
    for (var i = 0; i < 20 && !_restored; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
    final last = _lastSync;
    if (last != null && _clock().difference(last) < every) return;
    await sync(account, library);
  }

  /// Reads the library now. Does nothing while a sync is already running.
  Future<void> sync(YtAccountProvider account, LibraryProvider library) async {
    if (syncing) return;
    final headers = await account.authHeaders();
    if (headers == null) {
      _state = LibrarySyncState.failed;
      _error = 'Not signed in';
      notifyListeners();
      return;
    }
    _state = LibrarySyncState.syncing;
    _progress = 'Starting…';
    _error = null;
    notifyListeners();
    try {
      final result = await _importer.run(
        _sourceFor(headers),
        onProgress: (text) {
          _progress = text;
          notifyListeners();
        },
      );
      final added = await library.importYoutube(
        songs: result.songs,
        playlists: result.playlists,
      );
      _lastSync = _clock();
      _summary = _describe(result, added.songs);
      _state = LibrarySyncState.done;
      _progress = '';
      await _save();
      DebugLogService().network('LibrarySync', 'Synced: $_summary');
    } catch (e) {
      _state = LibrarySyncState.failed;
      _error = _short(e);
      _progress = '';
      DebugLogService().network('LibrarySync', 'Sync failed: $e');
    }
    notifyListeners();
  }

  static String _describe(LibraryImport result, int newSongs) {
    final parts = <String>[
      '${result.songs.length} liked song${result.songs.length == 1 ? '' : 's'}',
      '${result.playlists.length} playlist${result.playlists.length == 1 ? '' : 's'}',
    ];
    final text = parts.join(', ');
    final extra = <String>[
      if (newSongs > 0) '$newSongs new',
      if (result.cut) 'the biggest lists were cut short',
      if (result.errors.isNotEmpty)
        '${result.errors.length} part${result.errors.length == 1 ? '' : 's'} could not be read',
    ];
    return extra.isEmpty ? text : '$text (${extra.join(', ')})';
  }

  Future<void> _save() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt(_timeKey, _lastSync!.millisecondsSinceEpoch);
      await prefs.setString(_summaryKey, _summary);
    } catch (_) {}
  }

  static String _short(Object e) {
    final text = e.toString().split('\n').first;
    return text.length > 120 ? '${text.substring(0, 120)}…' : text;
  }
}
