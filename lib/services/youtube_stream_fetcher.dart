import 'dart:async';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:youtube_explode_dart/youtube_explode_dart.dart';

/// Fetches YouTube media bytes safely without triggering `youtube_explode_dart`'s
/// internal `/watch` fallback loops on HTTP 403.
///
/// For progressive `itag` 18 streams, performs a direct HTTP GET (with `Range`
/// header when resuming at `start > 0`). For adaptive `googlevideo.com` URLs
/// with a known `clen`, fetches strictly in bounded byte-range chunks (`512 KB`)
/// that YouTube accepts with HTTP 206 instead of returning HTTP 403.
abstract final class YoutubeStreamFetcher {
  /// 512 KB chunks stay well under YouTube's single-range threshold while
  /// keeping request overhead minimal.
  static const int defaultChunkSize = 512 * 1024;

  /// True when [uri] is a non-HLS adaptive `googlevideo.com` URL with a known
  /// `clen` query parameter requiring bounded `Range` requests.
  static bool isChunkedCandidate(Uri uri) {
    final scheme = uri.scheme.toLowerCase();
    if (scheme != 'http' && scheme != 'https') return false;
    final host = uri.host.toLowerCase();
    if (!host.endsWith('googlevideo.com')) return false;
    if (uri.path.toLowerCase().endsWith('.m3u8')) return false;
    if (uri.queryParameters.containsKey('range')) return false;
    final clen = int.tryParse(uri.queryParameters['clen'] ?? '');
    return clen != null && clen > 0;
  }

  /// Opens a byte stream for [uri] starting at byte offset [start].
  static Stream<List<int>> fetchBytes(
    Uri uri, {
    int start = 0,
    int? totalBytes,
    int chunkSize = defaultChunkSize,
    http.Client Function()? clientFactory,
    Map<String, String> headers = const {},
    Duration requestTimeout = const Duration(seconds: 15),
  }) async* {
    final effectiveTotal =
        (totalBytes != null && totalBytes > 0)
            ? totalBytes
            : int.tryParse(uri.queryParameters['clen'] ?? '');

    if (isChunkedCandidate(uri) &&
        effectiveTotal != null &&
        effectiveTotal > 0) {
      yield* _fetchInChunks(
        uri,
        start: start,
        totalBytes: effectiveTotal,
        chunkSize: chunkSize,
        clientFactory: clientFactory ?? http.Client.new,
        headers: headers,
        requestTimeout: requestTimeout,
      );
      return;
    }

    final client = (clientFactory ?? http.Client.new)();
    try {
      final req = http.Request('GET', uri);
      headers.forEach((k, v) => req.headers[k] = v);
      req.headers.putIfAbsent('Accept', () => '*/*');
      if (start > 0) {
        req.headers['Range'] = 'bytes=$start-';
      }

      final res = await client.send(req).timeout(requestTimeout);
      if (res.statusCode == 429) {
        await res.stream.drain<void>();
        throw RequestLimitExceededException('Stream server returned HTTP 429');
      }
      if (res.statusCode == 403 &&
          effectiveTotal != null &&
          effectiveTotal > 0) {
        await res.stream.drain<void>();
        yield* _fetchInChunks(
          uri,
          start: start,
          totalBytes: effectiveTotal,
          chunkSize: chunkSize,
          clientFactory: clientFactory ?? http.Client.new,
          headers: headers,
          requestTimeout: requestTimeout,
        );
        return;
      }
      if (res.statusCode != 200 && res.statusCode != 206) {
        await res.stream.drain<void>();
        throw HttpException(
          'Stream returned HTTP ${res.statusCode}',
          uri: uri,
        );
      }
      if (start > 0 && res.statusCode == 200) {
        await res.stream.drain<void>();
        throw HttpException(
          'Stream ignored resume Range header (HTTP 200)',
          uri: uri,
        );
      }
      final expectedLength = res.contentLength;
      var received = 0;
      await for (final chunk in res.stream) {
        received += chunk.length;
        yield chunk;
      }
      if (expectedLength != null &&
          expectedLength > 0 &&
          received != expectedLength) {
        throw HttpException(
          'Incomplete stream: received $received of $expectedLength bytes',
          uri: uri,
        );
      }
    } finally {
      client.close();
    }
  }

  static Stream<List<int>> _fetchInChunks(
    Uri uri, {
    required int start,
    required int totalBytes,
    required int chunkSize,
    required http.Client Function() clientFactory,
    required Map<String, String> headers,
    required Duration requestTimeout,
  }) async* {
    if (start >= totalBytes) return;
    final client = clientFactory();
    try {
      var pos = start;
      while (pos < totalBytes) {
        final endInclusive =
            (pos + chunkSize > totalBytes ? totalBytes : pos + chunkSize) - 1;
        http.StreamedResponse? res;
        for (var attempt = 0; attempt < 2; attempt++) {
          try {
            final req = http.Request('GET', uri);
            headers.forEach((k, v) => req.headers[k] = v);
            req.headers['Range'] = 'bytes=$pos-$endInclusive';
            req.headers.putIfAbsent('Accept', () => '*/*');
            final opened = await client.send(req).timeout(requestTimeout);
            if (opened.statusCode == 429) {
              await opened.stream.drain<void>();
              throw RequestLimitExceededException(
                'Upstream chunk returned HTTP 429',
              );
            }
            if (opened.statusCode != 200 && opened.statusCode != 206) {
              final status = opened.statusCode;
              await opened.stream.drain<void>();
              throw HttpException(
                'Upstream chunk returned HTTP $status',
                uri: uri,
              );
            }
            res = opened;
            break;
          } on HttpException {
            rethrow;
          } on RequestLimitExceededException {
            rethrow;
          } catch (_) {
            if (attempt == 1) rethrow;
            await Future<void>.delayed(const Duration(milliseconds: 150));
          }
        }
        if (res == null) break;

        var chunkRead = 0;
        await for (final bytes in res.stream) {
          chunkRead += bytes.length;
          pos += bytes.length;
          yield bytes;
        }
        if (res.statusCode == 200 && pos > 0) return;
        if (chunkRead == 0) break;
      }
    } finally {
      client.close();
    }
  }
}
