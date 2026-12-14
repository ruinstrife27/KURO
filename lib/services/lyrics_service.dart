import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:youtube_explode_dart/youtube_explode_dart.dart';

import '../models/lyric_line.dart';
import '../models/lyrics_result.dart';
import 'debug_log_service.dart';
import 'lyrics_matcher.dart';
import 'youtube_access.dart';

/// Finds lyrics for the song that plays.
///
/// The song is looked up on LRCLIB under every title and artist the uploaded
/// title could mean, and a listing is used only when [LyricsMatcher] judges it to
/// be the same song and recording (same artist, close to the same length, so the
/// timing fits). Nothing is invented: when no listing fits there are no lyrics,
/// and the close ones are offered as a choice.
class LyricsService {
  static final LyricsService _instance = LyricsService._internal();
  factory LyricsService() => _instance;
  LyricsService._internal() : _client = null;

  /// A service that talks through [client] (tests).
  LyricsService.withClient(http.Client client) : _client = client;

  final http.Client? _client;
  YoutubeExplode? _yt;
  YoutubeExplode get yt => _yt ??= YoutubeExplode();

  static const _host = 'lrclib.net';
  static const _timeout = Duration(seconds: 8);

  /// Wait before the one retry of a search.
  Duration retryDelay = const Duration(milliseconds: 400);

  /// How many alternatives are offered for a "wrong lyrics?" choice.
  static const maxAlternatives = 8;

  /// How many of the listener's known artists are tried when nothing else fits.
  static const maxHintSearches = 6;

  Future<http.Response> _get(Uri uri) => (_client?.get(uri) ?? http.get(uri)).timeout(_timeout);

  /// Lyrics for a song. [preferredId] is a listing the listener chose before
  /// for this song; it wins when it can still be fetched.
  Future<LyricsResult> fetch({
    required String trackName,
    required String artistName,
    String? songId,
    Duration? duration,
    int? preferredId,
    List<String> hintArtists = const [],
  }) async {
    final query = SongQuery(title: trackName, artist: artistName, duration: duration, hintArtists: hintArtists);

    if (preferredId != null) {
      final chosen = await byId(preferredId);
      if (chosen != null) return _fromCandidate(chosen, query, const []);
    }

    final terms = LyricsMatcher.terms(query);
    final found = <LrcCandidate>[];
    final requests = <Future<List<LrcCandidate>>>[
      for (final pair in terms.pairs.take(3))
        _search({'track_name': pair.title, if (pair.artist.isNotEmpty) 'artist_name': pair.artist}),
      _search({'q': '${LyricsMatcher.tidy(trackName)} ${LyricsMatcher.channelArtist(artistName)}'.trim()}),
    ];
    for (final list in await Future.wait(requests)) {
      found.addAll(list);
    }

    var ranked = LyricsMatcher.rank(query, found);

    // Nothing fits and nothing says who sings it: look under the artists the
    // listener knows, where the song may be.
    if (!ranked.any((s) => s.accepted) && hintArtists.isNotEmpty) {
      final titles = {for (final p in terms.pairs) p.title}.take(2);
      final names = <String>{
        for (final h in hintArtists)
          if (h.trim().isNotEmpty) h.split(',').first.trim(),
      }.take(maxHintSearches);
      final more = await Future.wait([
        for (final t in titles)
          for (final a in names) _search({'track_name': t, 'artist_name': a}),
      ]);
      for (final list in more) {
        found.addAll(list);
      }
      ranked = LyricsMatcher.rank(query, found);
    }

    final alternatives = [for (final s in ranked.take(maxAlternatives)) s.candidate];
    final fitting = [for (final s in ranked) if (s.accepted) s.candidate];

    // The best fitting listing with timings, else the best one without.
    final best = fitting.where((c) => c.hasSynced).firstOrNull ?? fitting.firstOrNull;
    if (best != null) return _fromCandidate(best, query, alternatives);

    // Captions the video's uploader wrote follow that video's own timing.
    if (songId != null && songId.length >= 11) {
      final captions = await _fetchYouTubeCaptions(songId);
      if (captions.isNotEmpty) {
        return LyricsResult(
          lines: captions,
          synced: true,
          sourceNote: 'Captions from the video',
          alternatives: alternatives,
        );
      }
    }
    return LyricsResult(alternatives: alternatives);
  }

  /// Lines only, as before: [fetch] without the details.
  Future<List<LyricLine>> fetchLyrics({
    required String trackName,
    required String artistName,
    String? songId,
    Duration? duration,
  }) async =>
      (await fetch(trackName: trackName, artistName: artistName, songId: songId, duration: duration)).lines;

  /// Listings for text typed by the listener, with no filtering: they choose.
  Future<List<LrcCandidate>> searchListings(String text) async {
    final clean = text.trim();
    if (clean.isEmpty) return const [];
    final list = await _search({'q': clean});
    return [for (final c in list) if (c.hasLyrics && !c.instrumental) c].take(20).toList();
  }

  /// One listing with its lyrics, or null when it is gone or cannot be reached.
  Future<LrcCandidate?> byId(int id) async {
    try {
      final response = await _get(Uri.https(_host, '/api/get/$id'));
      if (response.statusCode != 200) return null;
      final data = jsonDecode(response.body);
      if (data is! Map<String, dynamic>) return null;
      final c = LrcCandidate.fromJson(data);
      return c.hasLyrics ? c : null;
    } catch (_) {
      return null;
    }
  }

  /// The lyrics of a listing the listener picked, as a result.
  LyricsResult resultFor(LrcCandidate c, {Duration? duration, List<LrcCandidate> alternatives = const []}) =>
      _fromCandidate(c, SongQuery(title: c.trackName, artist: c.artistName, duration: duration), alternatives);

  /// The lyrics of [c] as a result; [query] gives the length for plain lyrics.
  LyricsResult _fromCandidate(LrcCandidate c, SongQuery query, List<LrcCandidate> alternatives) {
    if (c.syncedLyrics != null) {
      final parsed = parseLrc(c.syncedLyrics!);
      if (parsed.isNotEmpty) return LyricsResult(lines: parsed, synced: true, source: c, alternatives: alternatives);
    }
    final plain = c.plainLyrics;
    if (plain != null) {
      final lines = _parsePlainLyrics(plain, query.knownDuration ?? c.duration ?? const Duration(minutes: 3, seconds: 30));
      if (lines.isNotEmpty) return LyricsResult(lines: lines, source: c, alternatives: alternatives);
    }
    return LyricsResult(alternatives: alternatives);
  }

  /// One search. A request that fails or is turned away for a moment is tried
  /// once more; after that the answer is no listings.
  Future<List<LrcCandidate>> _search(Map<String, String> params) async {
    for (var attempt = 0; attempt < 2; attempt++) {
      try {
        final response = await _get(Uri.https(_host, '/api/search', params));
        if (response.statusCode == 429 || response.statusCode >= 500) {
          await Future<void>.delayed(retryDelay);
          continue;
        }
        if (response.statusCode != 200) return const [];
        final data = jsonDecode(response.body);
        if (data is! List) return const [];
        return [
          for (final item in data)
            if (item is Map<String, dynamic>) LrcCandidate.fromJson(item),
        ];
      } catch (e) {
        DebugLogService().network('LyricsService', 'Lyrics search failed (${e.runtimeType})');
        if (attempt == 0) await Future<void>.delayed(retryDelay);
      }
    }
    return const [];
  }

  /// Parses standard LRC formatted strings: `[mm:ss.xx] Lyric text`
  /// Supports `[offset:+/-N]` tags, multiple timestamps per line, and 2 or 3 digit fractions.
  List<LyricLine> parseLrc(String lrc) {
    final lines = lrc.split('\n');
    final parsed = <LyricLine>[];
    final offsetRegex = RegExp(r'\[offset:\s*([+-]?\d+)\]', caseSensitive: false);
    final timeRegex = RegExp(r'\[(\d{1,2}):(\d{2})(?:[\.:](\d{2,3}))?\]');

    var offsetMs = 0;
    // Timestamps of lines with no words: a long one is a gap in the song.
    final gaps = <int>[];

    // First pass: extract global offset tag if present
    for (final line in lines) {
      final match = offsetRegex.firstMatch(line.trim());
      if (match != null) {
        offsetMs = int.tryParse(match.group(1)!) ?? 0;
        break;
      }
    }

    // Second pass: extract all timestamped lines
    for (final line in lines) {
      final trimmed = line.trim();
      if (trimmed.isEmpty || offsetRegex.hasMatch(trimmed)) continue;

      final matches = timeRegex.allMatches(trimmed).toList();
      if (matches.isNotEmpty) {
        // Text is everything following the last timestamp tag
        final text = trimmed.substring(matches.last.end).trim();
        if (text.isEmpty && matches.length == 1) {
          final m = matches.single;
          final ms = int.parse(m.group(1)!) * 60000 + int.parse(m.group(2)!) * 1000;
          final frac = m.group(3);
          final fraction = frac == null ? 0 : (frac.length == 3 ? int.parse(frac) : int.parse(frac) * 10);
          gaps.add(ms + fraction + offsetMs);
          continue;
        }

        for (final match in matches) {
          final minutes = int.parse(match.group(1)!);
          final seconds = int.parse(match.group(2)!);
          final fracStr = match.group(3);

          var fractionMs = 0;
          if (fracStr != null) {
            fractionMs = fracStr.length == 3 ? int.parse(fracStr) : int.parse(fracStr) * 10;
          }

          final calculatedMs = (minutes * 60 * 1000) + (seconds * 1000) + fractionMs + offsetMs;
          parsed.add(LyricLine(
            timestamp: Duration(milliseconds: calculatedMs.clamp(0, 86400000)),
            text: text,
          ));
        }
      }
    }

    parsed.sort((a, b) => a.milliseconds.compareTo(b.milliseconds));
    _keepLongGaps(parsed, gaps);
    return parsed;
  }

  /// The shortest silence that is kept as a gap row between two sung lines.
  static const Duration minGap = Duration(seconds: 6);

  /// Adds a wordless line for each of [gaps] that sits between two sung lines
  /// and lasts at least [minGap]; the lyrics page shows it as dots that fill.
  void _keepLongGaps(List<LyricLine> parsed, List<int> gaps) {
    if (gaps.isEmpty || parsed.isEmpty) return;
    var added = false;
    for (final at in gaps) {
      final ms = at.clamp(0, 86400000);
      if (ms <= parsed.first.milliseconds) continue;
      final next = parsed.where((l) => l.milliseconds > ms && l.text.isNotEmpty).firstOrNull;
      if (next == null || next.milliseconds - ms < minGap.inMilliseconds) continue;
      if (parsed.any((l) => l.milliseconds == ms)) continue;
      parsed.add(LyricLine(timestamp: Duration(milliseconds: ms), text: ''));
      added = true;
    }
    if (added) parsed.sort((a, b) => a.milliseconds.compareTo(b.milliseconds));
  }

  /// Lyrics without timings, spread evenly over the song. An estimate only: the
  /// result is marked as not synced.
  List<LyricLine> _parsePlainLyrics(String text, Duration totalDuration) {
    final rawLines = text
        .split('\n')
        .map((l) => l.trim())
        .where((l) => l.isNotEmpty && !l.startsWith('[') && !l.endsWith(']'))
        .toList();

    if (rawLines.isEmpty) return [];

    // Distribute lines evenly across total duration, reserving initial 5s for intro
    final totalMs = totalDuration.inMilliseconds;
    final startMs = (totalMs > 15000) ? 5000 : 0;
    final usableMs = totalMs - startMs - 5000;
    final stepMs = usableMs > 0 ? (usableMs / rawLines.length).round() : 3000;

    return [
      for (var i = 0; i < rawLines.length; i++)
        LyricLine(timestamp: Duration(milliseconds: startMs + (i * stepMs)), text: rawLines[i]),
    ];
  }

  /// Captions a person wrote for the video. Automatic captions are speech
  /// recognition, not lyrics, so they are never used.
  Future<List<LyricLine>> _fetchYouTubeCaptions(String videoId) async {
    if (YoutubeAccessMonitor.instance.state == YoutubeAccess.blocked) {
      return const [];
    }
    try {
      final manifest = await yt.videos.closedCaptions.getManifest(videoId);
      final written = manifest.tracks.where((t) => !t.isAutoGenerated).toList();
      if (written.isEmpty) return const [];
      final info = written.where((t) => t.language.code.startsWith('en')).firstOrNull ?? written.first;
      final track = await yt.videos.closedCaptions.get(info);
      final lines = <LyricLine>[
        for (final item in track.captions)
          if (item.text.trim().isNotEmpty) LyricLine(timestamp: item.offset, text: item.text.trim()),
      ];
      // A handful of lines is a title card or a credit, not the lyrics.
      return lines.length >= 8 ? lines : const [];
    } catch (e) {
      YoutubeAccessMonitor.instance.checkError('YouTube captions', e);
      DebugLogService().error('LyricsService', 'Video captions unavailable (${e.runtimeType})');
      return const [];
    }
  }
}
