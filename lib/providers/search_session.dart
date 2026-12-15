import 'dart:async';

import 'package:flutter/foundation.dart';

import '../models/search_results.dart';
import '../services/storage_service.dart';
import '../services/yt_music_next_client.dart';

/// Where a search stands, for the page to show.
enum SearchPhase {
  /// Nothing typed or searched: show the recent searches.
  idle,

  /// Letters are being typed: show what could be meant.
  typing,

  /// A search is on its way.
  loading,

  /// Results are in (possibly none).
  done,

  /// The search could not be made.
  failed,
}

/// The state of the search page: what is typed, the suggestions for it, the
/// search run, the kind of result chosen, and the searches kept for next time.
///
/// Suggestions are asked for only after typing pauses, and an answer that
/// arrives after newer letters were typed (or a newer search was started) is
/// dropped, so the page never shows results for something no longer asked.
class SearchSession extends ChangeNotifier {
  SearchSession({
    required YtMusicNextClient client,
    StorageService? storage,
    this.suggestDelay = const Duration(milliseconds: 220),
  })  : _client = client,
        _storage = storage ?? StorageService() {
    _storage.recentSearchesRevision.addListener(_onExternalClear);
  }

  /// Searches kept, newest first.
  static const maxRecents = 5;

  /// Suggestions shown at most.
  static const maxSuggestions = 8;

  final YtMusicNextClient _client;
  final StorageService _storage;
  final Duration suggestDelay;

  SearchPhase _phase = SearchPhase.idle;
  String _input = '';
  String _query = '';
  SearchFilter _filter = SearchFilter.all;
  SearchResults _results = SearchResults.empty;
  List<String> _suggestions = const [];
  List<String> _recents = const [];
  Timer? _debounce;
  int _searchToken = 0;
  int _suggestToken = 0;
  bool _disposed = false;

  SearchPhase get phase => _phase;

  /// What is in the field.
  String get input => _input;

  /// The text the shown results are for.
  String get query => _query;
  SearchFilter get filter => _filter;
  SearchResults get results => _results;
  List<String> get suggestions => _suggestions;
  List<String> get recents => _recents;

  /// Reads the kept searches.
  Future<void> load() async {
    final saved = await _storage.loadRecentSearches();
    if (_disposed) return;
    // A list kept back when more were allowed is cut down to what is shown now.
    _recents = List.unmodifiable(saved.take(maxRecents));
    _notify();
  }

  /// The field changed to [text].
  void onInput(String text) {
    _input = text;
    _debounce?.cancel();
    _suggestToken++;
    final typed = text.trim();
    if (typed.isEmpty) {
      _suggestions = const [];
      // Back to what was there before typing: results if any, else the recents.
      _phase = _query.isEmpty ? SearchPhase.idle : SearchPhase.done;
      _notify();
      return;
    }
    _phase = SearchPhase.typing;
    _suggestions = mergeSuggestions(typed, _recents, const []);
    _notify();
    final token = _suggestToken;
    _debounce = Timer(suggestDelay, () => _fetchSuggestions(typed, token));
  }

  Future<void> _fetchSuggestions(String typed, int token) async {
    try {
      final remote = await _client.searchSuggestions(typed);
      if (_disposed || token != _suggestToken) return;
      _suggestions = mergeSuggestions(typed, _recents, remote);
      _notify();
    } on Exception {
      // The recent searches that match stay; suggestions are a convenience.
    }
  }

  /// Runs a search for [text] (the field's text when null).
  Future<void> submit([String? text]) async {
    final q = (text ?? _input).trim();
    if (q.isEmpty) return;
    _debounce?.cancel();
    _suggestToken++;
    _input = q;
    _query = q;
    _suggestions = const [];
    unawaited(_remember(q));
    await _run();
  }

  /// Chooses the kind of result to list; searches again for it when a search
  /// is showing.
  Future<void> setFilter(SearchFilter filter) async {
    if (filter == _filter) return;
    _filter = filter;
    if (_query.isEmpty) {
      _notify();
      return;
    }
    await _run();
  }

  Future<void> _run() async {
    final token = ++_searchToken;
    _phase = SearchPhase.loading;
    _results = SearchResults.empty;
    _notify();
    try {
      final found = await _client.search(_query, filter: _filter);
      if (_disposed || token != _searchToken) return;
      _results = found;
      _phase = SearchPhase.done;
    } on Exception {
      if (_disposed || token != _searchToken) return;
      _phase = SearchPhase.failed;
    }
    _notify();
  }

  /// Tries the search that failed again.
  Future<void> retry() => _query.isEmpty ? Future.value() : _run();

  /// Empties the field and goes back to the recent searches.
  void clear() {
    _debounce?.cancel();
    _suggestToken++;
    _searchToken++;
    _input = '';
    _query = '';
    _results = SearchResults.empty;
    _suggestions = const [];
    _phase = SearchPhase.idle;
    _notify();
  }

  Future<void> removeRecent(String search) async {
    _recents = List.unmodifiable(_recents.where((r) => r != search));
    _notify();
    await _storage.saveRecentSearches(_recents);
  }

  Future<void> clearRecents() async {
    _recents = const [];
    _notify();
    await _storage.saveRecentSearches(const []);
  }

  Future<void> _remember(String q) async {
    if (!await _storage.getSaveSearchHistory()) return;
    if (_disposed) return;
    _recents = List.unmodifiable(withRecent(_recents, q));
    _notify();
    await _storage.saveRecentSearches(_recents);
  }

  void _onExternalClear() {
    if (_disposed) return;
    _recents = const [];
    _notify();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _storage.recentSearchesRevision.removeListener(_onExternalClear);
    _debounce?.cancel();
    super.dispose();
  }

  /// [recents] with [query] first. A search that differs only in case or
  /// spacing replaces the earlier one rather than repeating it.
  @visibleForTesting
  static List<String> withRecent(List<String> recents, String query, {int max = maxRecents}) {
    final key = _key(query);
    final rest = recents.where((r) => _key(r) != key);
    return [query.trim(), ...rest].take(max).toList();
  }

  /// What to offer for [typed]: kept searches that start with it, then the
  /// service's [remote] suggestions, without repeats.
  @visibleForTesting
  static List<String> mergeSuggestions(String typed, List<String> recents, List<String> remote) {
    final key = _key(typed);
    final seen = <String>{};
    final out = <String>[];
    void add(String s) {
      final k = _key(s);
      if (k.isNotEmpty && seen.add(k)) out.add(s.trim());
    }

    for (final r in recents) {
      if (_key(r).startsWith(key) && _key(r) != key) add(r);
    }
    remote.forEach(add);
    return out.take(maxSuggestions).toList();
  }

  static String _key(String s) => s.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
}
