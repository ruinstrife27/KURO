import 'dart:async';

import 'package:flutter/foundation.dart';

import '../models/artist_suggestion.dart';
import '../models/song_model.dart';
import '../services/artist_discovery_service.dart';
import 'library_provider.dart';

/// Holds the "Artists you might like" list for the home screen.
///
/// It follows the library: when the listener's seed artists change (the ones
/// played last are among them), or a new day starts, it fetches a new list, but
/// not more often than [refetchGap]. Otherwise it only drops artists the
/// listener has since come to know (played a few times, favourited or
/// followed), so what is played shows in the row at once. Pull-to-refresh calls
/// [refresh] to fetch regardless.
class ArtistsForYouProvider extends ChangeNotifier {
  ArtistsForYouProvider({ArtistDiscoveryService? service, DateTime Function()? clock})
      : _service = service ?? ArtistDiscoveryService(),
        _clock = clock ?? DateTime.now;

  /// The least time between two fetches made because the taste changed, so a
  /// run of different artists does not fetch for every one.
  static const refetchGap = Duration(minutes: 5);

  final ArtistDiscoveryService _service;
  final DateTime Function() _clock;

  /// When the last fetch was started.
  DateTime? _lastRequestAt;

  /// The calendar day the current list was requested on, as yyyymmdd. The
  /// built-in artists rotate daily, so a new day asks again.
  int? _requestedDay;

  List<ArtistSuggestion> _suggestions = const [];
  bool _isLoading = false;
  bool _disposed = false;

  /// Signature of the taste the current (or in-flight) request was made for.
  String? _requested;

  /// Counts requests, so an older answer never replaces a newer one.
  int _generation = 0;

  List<ArtistSuggestion> get suggestions => _suggestions;
  bool get isLoading => _isLoading;

  bool _findingMore = false;

  /// True while [findMore] is looking.
  bool get isFindingMore => _findingMore;

  /// True while a first list is being fetched for a listener who has taste to
  /// fetch it from, so the home row can show a placeholder. False for a
  /// listener with no history, whose row simply stays hidden.
  bool get showsPlaceholder => _isLoading && _suggestions.isEmpty && (_requested?.isNotEmpty ?? false);

  List<SongModel> _youtubeHistory = const [];

  /// What the listener played on YouTube Music, when they allow it to count
  /// towards their taste. Takes effect at the next [onLibraryChanged].
  void setYoutubeHistory(List<SongModel> songs) => _youtubeHistory = songs;

  /// The plays that make up the taste: those made here, then those on YouTube.
  List<SongModel> _plays(LibraryProvider library) =>
      _youtubeHistory.isEmpty ? library.history : [...library.history, ..._youtubeHistory];

  /// Call whenever the library changes. Loads only when the listener's top
  /// artists are different from the last request's.
  void onLibraryChanged(LibraryProvider library) {
    if (_disposed || library.isLoading) return;
    final signature = _service.signatureFor(
      favorites: library.favorites,
      history: _plays(library),
      followed: library.followedArtists,
      blocklist: library.blocklist,
    );
    final day = _dayKey();
    if (signature == _requested && day == _requestedDay) {
      _dropKnown(library);
      return;
    }
    final last = _lastRequestAt;
    if (_suggestions.isNotEmpty && last != null && _clock().difference(last) < refetchGap) {
      // Too soon after the last fetch. Keep what is shown, and try again at the
      // next change (the signature is not remembered, so it counts as new).
      _dropKnown(library);
      return;
    }
    _requested = signature;
    _requestedDay = day;
    _start(library, force: false);
  }

  int _dayKey() {
    final now = _clock();
    return now.year * 10000 + now.month * 100 + now.day;
  }

  /// Takes out of the shown list the artists the listener now knows or blocked.
  void _dropKnown(LibraryProvider library) {
    final kept = _service.withoutKnown(
      _suggestions,
      favorites: library.favorites,
      history: _plays(library),
      followed: library.followedArtists,
      blocklist: library.blocklist,
    );
    if (identical(kept, _suggestions) || kept.length == _suggestions.length) return;
    _suggestions = kept;
    notifyListeners();
  }

  /// Completes once no list is being fetched. A fetch requested just before
  /// starts after the current frame, so this first waits one turn of the event
  /// loop to see it.
  Future<void> whenIdle() async {
    await Future<void>.delayed(Duration.zero);
    while (_isLoading && !_disposed) {
      final next = Completer<void>();
      void listener() {
        if (!next.isCompleted) next.complete();
      }

      addListener(listener);
      try {
        await next.future;
      } finally {
        removeListener(listener);
      }
    }
  }

  /// Looks for more artists than the list holds (see
  /// [ArtistDiscoveryService.expand]) and adds them after it, so what Home shows
  /// does not change. Returns how many were added. A fetch of a new list made
  /// meanwhile wins: its answer replaces the list and nothing is added.
  Future<int> findMore(LibraryProvider library) async {
    if (_disposed || _findingMore) return 0;
    final generation = _generation;
    _findingMore = true;
    notifyListeners();
    var added = 0;
    try {
      final more = await _service.expand(
        current: _suggestions,
        favorites: library.favorites,
        history: _plays(library),
        followed: library.followedArtists,
      );
      if (!_disposed && generation == _generation) {
        final known = {for (final s in _suggestions) s.browseId};
        final fresh = [
          for (final s in more)
            if (known.add(s.browseId)) s,
        ];
        if (fresh.isNotEmpty) {
          _suggestions = [..._suggestions, ...fresh];
          added = fresh.length;
          unawaited(_saveExtras(fresh));
        }
      }
    } catch (_) {
      // Nothing is added; the page says there was nothing new.
    } finally {
      _findingMore = false;
      notifyListeners();
    }
    return added;
  }

  /// Keeps what "Find more" found in the saved list. A failure to save only
  /// means it is looked for again next time.
  Future<void> _saveExtras(List<ArtistSuggestion> extras) async {
    try {
      await _service.saveExtras(extras);
    } catch (_) {
      // Not saved; the artists are still on the page.
    }
  }

  /// The artists found by "Find more" in [list]: not from the listener's own
  /// taste but from a suggestion or a genre.
  static List<ArtistSuggestion> _extrasIn(List<ArtistSuggestion> list) => [
    for (final s in list)
      if (s.related || s.topic != null) s,
  ];

  /// Fetches a new list now, ignoring the saved one.
  Future<void> refresh(LibraryProvider library) {
    if (_disposed) return Future.value();
    return _start(library, force: true);
  }

  Future<void> _start(LibraryProvider library, {required bool force}) async {
    _lastRequestAt = _clock();
    final generation = ++_generation;
    // Runs after the current frame's build, so listeners may be notified.
    await Future<void>.value();
    if (_disposed || generation != _generation) return;

    _isLoading = true;
    notifyListeners();
    List<ArtistSuggestion> result;
    try {
      result = await _service.load(
        favorites: library.favorites,
        history: _plays(library),
        followed: library.followedArtists,
        force: force,
      );
    } catch (_) {
      result = _suggestions;
    }
    if (_disposed || generation != _generation) return;

    // What "Find more" found stays after a new list, unless the listener has
    // since come to know the artist or the new list has them already.
    final have = {for (final s in result) s.browseId};
    final carried = _service.withoutKnown(
      [
        for (final s in _extrasIn(_suggestions))
          if (have.add(s.browseId)) s,
      ],
      favorites: library.favorites,
      history: _plays(library),
      followed: library.followedArtists,
      blocklist: library.blocklist,
    );
    _suggestions = carried.isEmpty ? result : [...result, ...carried];
    if (carried.isNotEmpty) unawaited(_saveExtras(carried));
    _isLoading = false;
    notifyListeners();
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
