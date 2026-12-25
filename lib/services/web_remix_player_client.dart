import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:youtube_explode_dart/js_challenge.dart';
import 'package:youtube_explode_dart/youtube_explode_dart.dart';

import '../models/audio_stream_spec.dart';
import 'rate_aware_youtube_http_client.dart';
import 'youtube_access.dart';
import 'youtube_ejs_solver.dart';
import 'yt_account.dart';

/// A resolved playable/downloadable stream candidate from YouTube Music's
/// `WEB_REMIX` player API with JS `n`/`sig` challenges already decoded.
class WebRemixStream {
  const WebRemixStream({
    required this.tag,
    required this.url,
    required this.mimeType,
    required this.isMuxed,
    required this.bitrate,
    this.contentLength,
    this.sampleRateHz,
    this.loudnessDb,
  });

  final int tag;
  final Uri url;
  final String mimeType;
  final bool isMuxed;
  final int bitrate;
  final int? contentLength;
  final int? sampleRateHz;
  final double? loudnessDb;

  bool get isAudioOnly => !isMuxed;
  bool get isFullLength => isMuxed;
  String get containerName => mimeType.contains('webm') ? 'webm' : 'mp4';
  bool get isOpus =>
      mimeType.toLowerCase().contains('opus') ||
      mimeType.toLowerCase().contains('webm') ||
      const {249, 250, 251, 774}.contains(tag);

  AudioStreamSpec toSpec({String source = 'Direct'}) =>
      AudioStreamSpec.fromItagAndMime(
        itag: tag,
        mimeType: mimeType,
        bitrateBps: bitrate,
        sampleRateHz: sampleRateHz,
        loudnessDb: loudnessDb,
        isAudioOnly: !isMuxed,
        source: source,
        fileSizeBytes: contentLength,
      );
}

/// Outcome of querying YouTube Music's `WEB_REMIX` player for a video.
class WebRemixLookupResult {
  const WebRemixLookupResult({
    this.muxed = const [],
    this.audioOnly = const [],
    this.isAgeRestricted = false,
    this.isUnavailable = false,
    this.reason,
    this.block,
    this.loudnessDb,
  });

  final List<WebRemixStream> muxed;
  final List<WebRemixStream> audioOnly;
  final bool isAgeRestricted;
  final bool isUnavailable;
  final String? reason;
  final YoutubeBlockKind? block;
  final double? loudnessDb;

  bool get isEmpty => muxed.isEmpty && audioOnly.isEmpty;
}

class _WebRemixSession {
  const _WebRemixSession({
    required this.playerUrl,
    required this.sts,
    this.visitorData,
  });

  final String playerUrl;
  final int sts;
  final String? visitorData;
}

/// Resolves full-length YouTube streams via `WEB_REMIX` + on-device [YoutubeEjsSolver].
///
/// Progressive `formats` (`itag` 18) returned by `WEB_REMIX` once `n`/`sig`
/// parameters are solved stream and download completely (`200`/`206`) without
/// hitting the ~60s adaptive `googlevideo.com` HTTP 403 cutoff.
class WebRemixPlayerClient {
  WebRemixPlayerClient({
    http.Client? httpClient,
    YoutubeEjsSolver? solver,
  }) : _http = httpClient,
       _solver = solver ?? YoutubeEjsSolver.shared;

  static const _origin = 'https://music.youtube.com';
  static const _playerApi =
      'https://music.youtube.com/youtubei/v1/player?prettyPrint=false';
  static const _userAgent =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124.0 Safari/537.36';
  static const _clientVersion = '1.20250312.01.00';
  static const _timeout = Duration(seconds: 12);

  final http.Client? _http;
  final YoutubeEjsSolver _solver;

  _WebRemixSession? _session;
  Future<_WebRemixSession?>? _loadingSession;

  /// Resolves streams for [videoId]. Returns an empty result cleanly when
  /// the on-device JS runtime is unavailable (e.g., web or headless unit tests).
  Future<WebRemixLookupResult> resolve(
    String videoId, {
    bool bypassCooldown = false,
    Map<String, String>? authHeaders,
    SolverPriority priority = SolverPriority.playback,
  }) async {
    final httpClient = _http;
    final musicAuth = _normalizeMusicAuth(authHeaders);
    if (musicAuth != null) {
      if (httpClient is RateAwareYoutubeHttpClient &&
          httpClient.isAccountRateLimited) {
        return const WebRemixLookupResult(block: YoutubeBlockKind.rateLimited);
      }
    } else if (!bypassCooldown &&
        httpClient is RateAwareYoutubeHttpClient &&
        httpClient.isAnonymousRateLimited) {
      return const WebRemixLookupResult(block: YoutubeBlockKind.rateLimited);
    }

    if (!await _solver.isAvailable()) {
      return const WebRemixLookupResult();
    }

    for (var attempt = 0; attempt < 2; attempt++) {
      final session = await _ensureSession(
        forceRefresh: attempt > 0,
        bypassCooldown: bypassCooldown || musicAuth != null,
        authHeaders: musicAuth,
      );
      if (session == null) return const WebRemixLookupResult();

      final response = await _postPlayer(
        videoId,
        session,
        bypassCooldown: (bypassCooldown || musicAuth != null) && attempt == 0,
        authHeaders: musicAuth,
      );
      if (response == null) return const WebRemixLookupResult();
      if (response.reloadNeeded && attempt == 0) {
        _session = null;
        continue;
      }
      if (response.block != null ||
          response.isAgeRestricted ||
          response.isUnavailable) {
        return WebRemixLookupResult(
          isAgeRestricted: response.isAgeRestricted,
          isUnavailable: response.isUnavailable,
          reason: response.reason,
          block: response.block,
        );
      }

      return _decodeFormats(
        playerUrl: session.playerUrl,
        formats: response.formats,
        adaptiveFormats: response.adaptiveFormats,
        loudnessDb: response.loudnessDb,
        priority: priority,
      );
    }
    return const WebRemixLookupResult();
  }

  static Map<String, String>? _normalizeMusicAuth(Map<String, String>? raw) {
    if (raw == null || raw.isEmpty) return null;
    final cookie = raw['Cookie'] ?? raw['cookie'];
    if (cookie != null && cookie.isNotEmpty) {
      final rebuilt = YtAuth.headers(cookie, DateTime.now(), origin: _origin);
      if (rebuilt != null) return rebuilt;
    }
    return raw['Authorization'] != null ? raw : null;
  }

  /// Resolves the byte length of [uri] using `HEAD`, falling back to a single
  /// byte `Range: bytes=0-0` GET (`Content-Range`) when `HEAD` returns 403.
  Future<int?> probeContentLength(Uri uri) async {
    final ownsClient = _http == null;
    final client = _http ?? http.Client();
    try {
      final headReq = http.Request('HEAD', uri)
        ..headers['User-Agent'] = _userAgent
        ..headers['Accept'] = '*/*';
      final headRes = await client.send(headReq).timeout(_timeout);
      await headRes.stream.drain<void>();
      if (headRes.statusCode >= 200 && headRes.statusCode < 300) {
        final cl = int.tryParse(headRes.headers['content-length'] ?? '');
        if (cl != null && cl > 0) return cl;
      }
      if (headRes.statusCode == 403 || headRes.statusCode == 405) {
        final rangeReq = http.Request('GET', uri)
          ..headers['User-Agent'] = _userAgent
          ..headers['Range'] = 'bytes=0-0';
        final rangeRes = await client.send(rangeReq).timeout(_timeout);
        await rangeRes.stream.drain<void>();
        final cr = rangeRes.headers['content-range'];
        if (cr != null) {
          final slash = cr.lastIndexOf('/');
          if (slash != -1) {
            final total = int.tryParse(cr.substring(slash + 1).trim());
            if (total != null && total > 0) return total;
          }
        }
      }
    } catch (_) {
      return null;
    } finally {
      if (ownsClient) client.close();
    }
    return null;
  }

  Future<_WebRemixSession?> _ensureSession({
    required bool forceRefresh,
    required bool bypassCooldown,
    Map<String, String>? authHeaders,
  }) async {
    if (!forceRefresh && _session != null) return _session;
    final existing = _loadingSession;
    if (existing != null) return existing;

    final pending = _fetchSession(
      bypassCooldown: bypassCooldown,
      authHeaders: authHeaders,
    ).whenComplete(
      () => _loadingSession = null,
    );
    _loadingSession = pending;
    return pending;
  }

  Future<_WebRemixSession?> _fetchSession({
    required bool bypassCooldown,
    Map<String, String>? authHeaders,
  }) async {
    final ownsClient = _http == null;
    final client = _http ?? http.Client();
    try {
      if (bypassCooldown &&
          authHeaders == null &&
          client is RateAwareYoutubeHttpClient) {
        client.allowOneFreshAnonymousProbe();
      }
      final pageRes = await client
          .get(
            Uri.parse('$_origin/'),
            headers: {
              'User-Agent': _userAgent,
              if (authHeaders != null) ...authHeaders,
            },
          )
          .timeout(_timeout);
      if (pageRes.statusCode != 200) return null;

      final jsRel = RegExp(r'"jsUrl"\s*:\s*"([^"]+)"')
          .firstMatch(pageRes.body)
          ?.group(1)
          ?.replaceAll(r'\/', '/');
      if (jsRel == null || jsRel.isEmpty) return null;
      final playerUrl = jsRel.startsWith('http')
          ? jsRel
          : 'https://www.youtube.com$jsRel';
      final visitorData = RegExp(r'"visitorData"\s*:\s*"([^"]+)"')
          .firstMatch(pageRes.body)
          ?.group(1);

      final htmlSts = RegExp(r'signatureTimestamp["\x27]?\s*:\s*(\d+)')
          .firstMatch(pageRes.body)
          ?.group(1);
      var sts = htmlSts != null ? int.tryParse(htmlSts) : null;

      if (sts == null) {
        final jsBody = await _solver.loadPlayerScript(
          playerUrl,
          client: client,
        );
        if (jsBody == null || jsBody.isEmpty) return null;
        final jsSts = RegExp(r'signatureTimestamp\s*:\s*(\d+)')
            .firstMatch(jsBody)
            ?.group(1);
        sts = jsSts != null ? int.tryParse(jsSts) : null;
      }
      if (sts == null) return null;

      final session = _WebRemixSession(
        playerUrl: playerUrl,
        sts: sts,
        visitorData: visitorData,
      );
      _session = session;
      return session;
    } on HttpClientClosedException {
      return null;
    } on RequestLimitExceededException {
      return null;
    } catch (_) {
      return null;
    } finally {
      if (ownsClient) client.close();
    }
  }

  Future<
    ({
      bool reloadNeeded,
      bool isAgeRestricted,
      bool isUnavailable,
      String? reason,
      YoutubeBlockKind? block,
      double? loudnessDb,
      List<Map<String, dynamic>> formats,
      List<Map<String, dynamic>> adaptiveFormats,
    })?
  > _postPlayer(
    String videoId,
    _WebRemixSession session, {
    required bool bypassCooldown,
    Map<String, String>? authHeaders,
  }) async {
    final ownsClient = _http == null;
    final client = _http ?? http.Client();
    try {
      if (bypassCooldown &&
          authHeaders == null &&
          client is RateAwareYoutubeHttpClient) {
        client.allowOneFreshAnonymousProbe();
      }
      final body = {
        'context': {
          'client': {
            'clientName': 'WEB_REMIX',
            'clientVersion': _clientVersion,
            'hl': 'en',
            'gl': 'US',
            if (session.visitorData != null && authHeaders == null)
              'visitorData': session.visitorData,
          },
        },
        'videoId': videoId,
        'contentCheckOk': true,
        'racyCheckOk': true,
        'playbackContext': {
          'contentPlaybackContext': {
            'html5Preference': 'HTML5_PREF_WANTS',
            'signatureTimestamp': session.sts,
          },
        },
      };

      final res = await client
          .post(
            Uri.parse(_playerApi),
            headers: {
              'Content-Type': 'application/json',
              'Origin': _origin,
              'Referer': '$_origin/',
              'User-Agent': _userAgent,
              if (authHeaders != null) ...authHeaders,
            },
            body: jsonEncode(body),
          )
          .timeout(_timeout);

      final httpBlock = BlockDetector.fromStatus(res.statusCode);
      if (httpBlock != null) {
        return (
          reloadNeeded: false,
          isAgeRestricted: false,
          isUnavailable: false,
          reason: 'HTTP ${res.statusCode}',
          block: httpBlock,
          loudnessDb: null,
          formats: const <Map<String, dynamic>>[],
          adaptiveFormats: const <Map<String, dynamic>>[],
        );
      }
      if (res.statusCode != 200) return null;

      final root = jsonDecode(res.body);
      if (root is! Map<String, dynamic>) return null;
      final ps = root['playabilityStatus'];
      final status = ps is Map ? '${ps['status'] ?? ''}'.toUpperCase() : '';
      final reason = ps is Map ? ps['reason']?.toString() : null;

      if (status != 'OK') {
        final lower = (reason ?? '').toLowerCase();
        if (lower.contains('page needs to be reloaded')) {
          return (
            reloadNeeded: true,
            isAgeRestricted: false,
            isUnavailable: false,
            reason: reason,
            block: null,
            loudnessDb: null,
            formats: const <Map<String, dynamic>>[],
            adaptiveFormats: const <Map<String, dynamic>>[],
          );
        }
        final block = reason == null ? null : BlockDetector.fromText(reason);
        if (block != null) {
          return (
            reloadNeeded: false,
            isAgeRestricted: false,
            isUnavailable: false,
            reason: reason,
            block: block,
            loudnessDb: null,
            formats: const <Map<String, dynamic>>[],
            adaptiveFormats: const <Map<String, dynamic>>[],
          );
        }
        final isAge =
            lower.contains('inappropriate') ||
            RegExp(r'\bage\b').hasMatch(lower) ||
            status == 'LOGIN_REQUIRED';
        return (
          reloadNeeded: false,
          isAgeRestricted: isAge,
          isUnavailable: !isAge,
          reason: reason,
          block: null,
          loudnessDb: null,
          formats: const <Map<String, dynamic>>[],
          adaptiveFormats: const <Map<String, dynamic>>[],
        );
      }

      double? loudnessDb;
      final pc = root['playerConfig'];
      if (pc is Map) {
        final ac = pc['audioConfig'];
        if (ac is Map) {
          final rawLoudness = ac['loudnessDb'];
          if (rawLoudness is num) {
            loudnessDb = rawLoudness.toDouble();
          } else if (rawLoudness != null) {
            loudnessDb = double.tryParse('$rawLoudness');
          }
        }
      }

      final sd = root['streamingData'];
      if (sd is! Map) return null;
      List<Map<String, dynamic>> asList(Object? raw) {
        if (raw is! List) return const [];
        return [
          for (final item in raw)
            if (item is Map) Map<String, dynamic>.from(item),
        ];
      }

      return (
        reloadNeeded: false,
        isAgeRestricted: false,
        isUnavailable: false,
        reason: null,
        block: null,
        loudnessDb: loudnessDb,
        formats: asList(sd['formats']),
        adaptiveFormats: asList(sd['adaptiveFormats']),
      );
    } on RequestLimitExceededException {
      return (
        reloadNeeded: false,
        isAgeRestricted: false,
        isUnavailable: false,
        reason: 'Rate limited',
        block: YoutubeBlockKind.rateLimited,
        loudnessDb: null,
        formats: const <Map<String, dynamic>>[],
        adaptiveFormats: const <Map<String, dynamic>>[],
      );
    } on HttpClientClosedException {
      return null;
    } catch (_) {
      return null;
    } finally {
      if (ownsClient) client.close();
    }
  }

  Future<WebRemixLookupResult> _decodeFormats({
    required String playerUrl,
    required List<Map<String, dynamic>> formats,
    required List<Map<String, dynamic>> adaptiveFormats,
    double? loudnessDb,
    SolverPriority priority = SolverPriority.playback,
  }) async {
    final pending = <
      ({
        int tag,
        Uri uri,
        String? sigParam,
        String? sigValue,
        String? nValue,
        String mimeType,
        bool isMuxed,
        int bitrate,
        int? contentLength,
        int? sampleRateHz,
      })
    >[];
    final nChallenges = <String>[];
    final sigChallenges = <String>[];

    void collect(List<Map<String, dynamic>> rawList, bool isMuxed) {
      for (final fmt in rawList) {
        final mime = '${fmt['mimeType'] ?? ''}';
        if (!isMuxed && !mime.startsWith('audio/')) continue;
        final itag = fmt['itag'] is int
            ? fmt['itag'] as int
            : int.tryParse('${fmt['itag'] ?? ''}');
        if (itag == null) continue;

        Uri? uri;
        String? sigParam;
        String? sigValue;
        final rawUrl = fmt['url']?.toString();
        if (rawUrl != null && rawUrl.isNotEmpty) {
          uri = Uri.tryParse(rawUrl);
        } else {
          final cipher =
              (fmt['signatureCipher'] ?? fmt['cipher'])?.toString();
          if (cipher != null && cipher.isNotEmpty) {
            final parsed = Uri.splitQueryString(cipher);
            final baseUrl = parsed['url'];
            sigValue = parsed['s'];
            sigParam = parsed['sp'] ?? 'signature';
            if (baseUrl != null && baseUrl.isNotEmpty) {
              uri = Uri.tryParse(baseUrl);
            }
          }
        }
        if (uri == null) continue;

        final nValue = uri.queryParameters['n'];
        if (nValue != null &&
            nValue.isNotEmpty &&
            !nChallenges.contains(nValue)) {
          nChallenges.add(nValue);
        }
        if (sigValue != null &&
            sigValue.isNotEmpty &&
            !sigChallenges.contains(sigValue)) {
          sigChallenges.add(sigValue);
        }

        final rawAvg = fmt['averageBitrate'];
        final avgBitrate = rawAvg is int
            ? rawAvg
            : int.tryParse('${rawAvg ?? ''}');
        final rawBitrate = fmt['bitrate'] is int
            ? fmt['bitrate'] as int
            : int.tryParse('${fmt['bitrate'] ?? ''}') ?? 0;
        final bitrate = (avgBitrate != null && avgBitrate > 0)
            ? avgBitrate
            : rawBitrate;
        final contentLength = fmt['contentLength'] is int
            ? fmt['contentLength'] as int
            : int.tryParse('${fmt['contentLength'] ?? ''}');
        final sampleRateHz = fmt['audioSampleRate'] is int
            ? fmt['audioSampleRate'] as int
            : int.tryParse('${fmt['audioSampleRate'] ?? ''}');
        pending.add((
          tag: itag,
          uri: uri,
          sigParam: sigParam,
          sigValue: sigValue,
          nValue: nValue,
          mimeType: mime,
          isMuxed: isMuxed,
          bitrate: bitrate,
          contentLength: contentLength,
          sampleRateHz: sampleRateHz,
        ));
      }
    }

    collect(formats, true);
    collect(adaptiveFormats, false);
    if (pending.isEmpty) return const WebRemixLookupResult();

    final solved = (nChallenges.isEmpty && sigChallenges.isEmpty)
        ? const <String, String?>{}
        : await _solver.solveBulk(
            playerUrl,
            {
              if (nChallenges.isNotEmpty) JSChallengeType.n: nChallenges,
              if (sigChallenges.isNotEmpty) JSChallengeType.sig: sigChallenges,
            },
            priority: priority,
          );

    final muxed = <WebRemixStream>[];
    final audioOnly = <WebRemixStream>[];

    for (final item in pending) {
      var qp = Map<String, String>.from(item.uri.queryParameters);
      if (item.nValue != null && item.nValue!.isNotEmpty) {
        final decodedN = solved[item.nValue!];
        if (decodedN == null || decodedN.isEmpty) continue;
        qp['n'] = decodedN;
      }
      if (item.sigValue != null && item.sigValue!.isNotEmpty) {
        final decodedSig = solved[item.sigValue!];
        if (decodedSig == null || decodedSig.isEmpty) continue;
        qp[item.sigParam ?? 'signature'] = decodedSig;
      }

      final resolved = WebRemixStream(
        tag: item.tag,
        url: item.uri.replace(queryParameters: qp),
        mimeType: item.mimeType,
        isMuxed: item.isMuxed,
        bitrate: item.bitrate,
        contentLength: item.contentLength,
        sampleRateHz: item.sampleRateHz,
        loudnessDb: loudnessDb,
      );
      if (item.isMuxed) {
        muxed.add(resolved);
      } else {
        audioOnly.add(resolved);
      }
    }

    return WebRemixLookupResult(
      muxed: muxed,
      audioOnly: audioOnly,
      loudnessDb: loudnessDb,
    );
  }
}
