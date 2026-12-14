import 'dart:async';
import 'dart:io' show HttpException;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:http/http.dart' as http;
import 'package:just_audio/just_audio.dart';

import 'youtube_stream_fetcher.dart';

/// Streams adaptive YouTube `googlevideo.com` media through `just_audio`'s
/// local loopback proxy in bounded byte-range chunks.
///
/// YouTube rejects plain `GET`, `Range: bytes=0-`, and full-length `Range`
/// requests on adaptive audio streams (`itag` 140, 251, 139, 249) with HTTP
/// 403, while accepting bounded chunk ranges (`206 Partial Content`).
class ChunkedYoutubeAudioSource extends StreamAudioSource {
  ChunkedYoutubeAudioSource(
    this.uri, {
    required this.totalBytes,
    required this.contentType,
    this.chunkSize = defaultChunkSize,
    http.Client Function()? clientFactory,
    super.tag,
  }) : _clientFactory = clientFactory ?? http.Client.new;

  factory ChunkedYoutubeAudioSource.fromUri(
    Uri uri, {
    Object? tag,
    int chunkSize = defaultChunkSize,
    http.Client Function()? clientFactory,
  }) {
    final clen = int.parse(uri.queryParameters['clen']!);
    final mime = (uri.queryParameters['mime'] ?? '').trim();
    return ChunkedYoutubeAudioSource(
      uri,
      totalBytes: clen,
      contentType: mime.isNotEmpty ? mime : 'audio/mp4',
      chunkSize: chunkSize,
      clientFactory: clientFactory,
      tag: tag,
    );
  }

  /// 512 KB per upstream request keeps start latency low while staying well
  /// below YouTube's single-range cap.
  static const int defaultChunkSize = YoutubeStreamFetcher.defaultChunkSize;

  final Uri uri;
  final int totalBytes;
  final String contentType;
  final int chunkSize;
  final http.Client Function() _clientFactory;

  /// True when [uri] points to a non-HLS `googlevideo.com` stream with a known
  /// `clen` byte length that needs bounded range chunking.
  static bool isChunkedCandidate(Uri uri) =>
      YoutubeStreamFetcher.isChunkedCandidate(uri);

  /// Builds a [ChunkedYoutubeAudioSource] for adaptive `googlevideo.com` URLs
  /// on native platforms, and falls back to [AudioSource.uri] elsewhere.
  static AudioSource audioSourceFor(
    String streamUrl, {
    Object? tag,
    bool isWeb = kIsWeb,
  }) {
    final uri = Uri.parse(streamUrl);
    if (!isWeb && isChunkedCandidate(uri)) {
      return ChunkedYoutubeAudioSource.fromUri(uri, tag: tag);
    }
    return AudioSource.uri(uri, tag: tag);
  }

  @override
  Future<StreamAudioResponse> request([int? start, int? end]) async {
    final from = (start ?? 0).clamp(0, totalBytes);
    final toExclusive = (end ?? totalBytes).clamp(from, totalBytes);
    final remaining = toExclusive - from;
    if (remaining <= 0) {
      return StreamAudioResponse(
        rangeRequestsSupported: true,
        sourceLength: totalBytes,
        contentLength: 0,
        offset: start == null ? null : from,
        stream: const Stream<List<int>>.empty(),
        contentType: contentType,
      );
    }

    // Open chunk 0 before answering the player so an upstream 403/404 fails
    // setAudioSource fast and lets PlayerProvider try the next candidate URL.
    final client = _clientFactory();
    final firstEnd = (from + chunkSize).clamp(from, toExclusive) - 1;
    final http.StreamedResponse firstResponse;
    try {
      firstResponse = await _openChunk(client, from, firstEnd);
    } catch (_) {
      client.close();
      rethrow;
    }

    return StreamAudioResponse(
      rangeRequestsSupported: true,
      sourceLength: totalBytes,
      contentLength: remaining,
      offset: start == null ? null : from,
      stream: _streamChunks(
        client: client,
        from: from,
        firstResponse: firstResponse,
        toExclusive: toExclusive,
      ),
      contentType: contentType,
    );
  }

  Future<http.StreamedResponse> _openChunk(
    http.Client client,
    int start,
    int endInclusive,
  ) async {
    final req = http.Request('GET', uri);
    req.headers['Range'] = 'bytes=$start-$endInclusive';
    req.headers['Accept'] = '*/*';
    final res = await client.send(req).timeout(const Duration(seconds: 15));
    if (res.statusCode != 200 && res.statusCode != 206) {
      await res.stream.drain<void>();
      throw HttpException(
        'Upstream chunk returned HTTP ${res.statusCode}',
        uri: uri,
      );
    }
    return res;
  }

  Stream<List<int>> _streamChunks({
    required http.Client client,
    required int from,
    required http.StreamedResponse firstResponse,
    required int toExclusive,
  }) async* {
    try {
      var pos = from;
      await for (final bytes in firstResponse.stream) {
        pos += bytes.length;
        yield bytes;
      }
      if (firstResponse.statusCode == 200 && from == 0) return;

      while (pos < toExclusive) {
        final chunkEnd = (pos + chunkSize).clamp(pos, toExclusive) - 1;
        http.StreamedResponse? res;
        for (var attempt = 0; attempt < 2; attempt++) {
          try {
            res = await _openChunk(client, pos, chunkEnd);
            break;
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
        if (chunkRead == 0) break;
      }
    } finally {
      client.close();
    }
  }
}
