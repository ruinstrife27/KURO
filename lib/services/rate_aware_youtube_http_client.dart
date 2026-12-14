import 'package:http/http.dart' as http;
import 'package:youtube_explode_dart/youtube_explode_dart.dart';

/// Tracks YouTube rate-limit cooldowns separately for anonymous and signed-in
/// requests so an HTTP 429 or `/sorry/` redirect stops retry storms before they
/// hit the network again.
class RateAwareYoutubeHttpClient extends YoutubeHttpClient {
  RateAwareYoutubeHttpClient({
    http.Client? inner,
    DateTime Function()? clock,
    this.cooldown = const Duration(seconds: 60),
    RateAwareYoutubeHttpClient? inheritFrom,
  }) : _clock = clock ?? DateTime.now,
       _anonymousUntil = inheritFrom?._anonymousUntil,
       _accountUntil = inheritFrom?._accountUntil,
       super(inner);

  final DateTime Function() _clock;

  /// How long a lane stays quiet after YouTube answers with HTTP 429 or
  /// redirects to `/sorry/`.
  final Duration cooldown;

  DateTime? _anonymousUntil;
  DateTime? _accountUntil;
  bool _bypassNextAnonymousPrecheck = false;

  /// True while anonymous YouTube requests are cooling down after a 429.
  bool get isAnonymousRateLimited {
    final until = _anonymousUntil;
    return until != null && _clock().isBefore(until);
  }

  /// True while authenticated account requests are cooling down after a 429.
  bool get isAccountRateLimited {
    final until = _accountUntil;
    return until != null && _clock().isBefore(until);
  }

  /// Lets the very next anonymous request reach YouTube (e.g. for manual Debug
  /// screen probes or user-initiated network retries); any internal retry after
  /// a 429 response still honors the cooldown.
  void allowOneFreshAnonymousProbe() {
    _bypassNextAnonymousPrecheck = true;
  }

  /// Arms the anonymous cooldown without making a request.
  void armAnonymousCooldown([Duration? duration]) {
    final next = _clock().add(duration ?? cooldown);
    if (_anonymousUntil == null || next.isAfter(_anonymousUntil!)) {
      _anonymousUntil = next;
    }
  }

  /// Clears active cooldowns (e.g. after switching networks or resetting).
  void clearCooldowns() {
    _anonymousUntil = null;
    _accountUntil = null;
    _bypassNextAnonymousPrecheck = false;
  }

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final isAccount = request.headers.containsKey('Authorization');
    final host = request.url.host.toLowerCase();
    final now = _clock();

    if (!isAccount) {
      if (_bypassNextAnonymousPrecheck) {
        _bypassNextAnonymousPrecheck = false;
      } else if (_anonymousUntil != null && now.isBefore(_anonymousUntil!)) {
        throw RequestLimitExceededException(
          'Skipped anonymous YouTube request during rate-limit cooldown.',
        );
      }
    } else if (_accountUntil != null && now.isBefore(_accountUntil!)) {
      throw RequestLimitExceededException(
        'Skipped authenticated YouTube request during rate-limit cooldown.',
      );
    }

    if (request.method == 'HEAD' && host.endsWith('googlevideo.com')) {
      return _headViaRangeProbe(request);
    }

    final response = await super.send(request);
    final finalUrl = response.request?.url ?? request.url;
    final finalHost = finalUrl.host.toLowerCase();
    final isSorry =
        finalHost.endsWith('.google.com') && finalUrl.path.startsWith('/sorry/');
    if (response.statusCode == 429 || isSorry) {
      final until = _clock().add(cooldown);
      if (isAccount) {
        _accountUntil = until;
      } else {
        _anonymousUntil = until;
      }
    } else if (response.statusCode >= 200 &&
        response.statusCode < 300 &&
        (finalHost.endsWith('youtube.com') || finalHost.endsWith('youtu.be'))) {
      if (isAccount) {
        _accountUntil = null;
      } else {
        _anonymousUntil = null;
      }
    }
    return response;
  }

  /// YouTube's googlevideo CDN rejects plain HEAD probes with HTTP 403 even on
  /// valid streams; probe byte 0 with a bounded GET Range instead so
  /// StreamClient.getManifest sees HTTP 200 on playable streams.
  Future<http.StreamedResponse> _headViaRangeProbe(
    http.BaseRequest original,
  ) async {
    final probe = http.Request('GET', original.url)
      ..followRedirects = original.followRedirects
      ..maxRedirects = original.maxRedirects
      ..persistentConnection = original.persistentConnection;
    original.headers.forEach((k, v) {
      if (k.toLowerCase() != 'range') probe.headers[k] = v;
    });
    probe.headers['Range'] = 'bytes=0-0';

    final res = await super.send(probe);
    await res.stream.drain<void>();

    final headers = Map<String, String>.from(res.headers);
    final contentRange = headers['content-range'];
    if (contentRange != null) {
      final slash = contentRange.lastIndexOf('/');
      if (slash != -1) {
        final total = int.tryParse(contentRange.substring(slash + 1).trim());
        if (total != null && total > 0) {
          headers['content-length'] = '$total';
        }
      }
    }
    final mappedStatus = res.statusCode == 206 ? 200 : res.statusCode;
    return http.StreamedResponse(
      const Stream<List<int>>.empty(),
      mappedStatus,
      contentLength: 0,
      request: original,
      headers: headers,
      isRedirect: res.isRedirect,
      persistentConnection: res.persistentConnection,
      reasonPhrase: res.reasonPhrase,
    );
  }
}
