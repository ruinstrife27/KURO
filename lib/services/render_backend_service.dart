import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import '../models/song_model.dart';
import '../utils/constants.dart';
import 'debug_log_service.dart';

class RenderBackendService {
  static final RenderBackendService _instance = RenderBackendService._internal();
  factory RenderBackendService() => _instance;
  RenderBackendService._internal();

  /// Converts or extracts stream via user's Render backend
  Future<String?> getStreamUrl(String videoId, String renderBaseUrl) async {
    final trimmed = renderBaseUrl.trim();
    if (trimmed.isEmpty) return null;
    final sanitizedBase = trimmed.endsWith('/')
        ? trimmed.substring(0, trimmed.length - 1)
        : trimmed;

    DebugLogService().network('RenderBackendService', 'Requesting stream from Render for $videoId (Base: $sanitizedBase)');

    // 1. Try instant direct /stream endpoint
    try {
      final streamUri = Uri.parse('$sanitizedBase/stream?id=$videoId');
      final streamRes = await http.get(streamUri).timeout(const Duration(seconds: 30));
      DebugLogService().network('RenderBackendService', 'Render /stream returned HTTP ${streamRes.statusCode}');
      if (streamRes.statusCode == 200) {
        final data = jsonDecode(streamRes.body);
        if (data['success'] == true) {
          // On Web, audio_proxy_url avoids CORS completely on googlevideo.com
          if (kIsWeb && data['audio_proxy_url'] != null) {
            return '$sanitizedBase${data['audio_proxy_url']}';
          }
          if (data['stream_url'] != null) {
            return data['stream_url'].toString();
          }
        }
      }
    } catch (e) {
      DebugLogService().network('RenderBackendService', 'Render /stream request error/timeout: $e');
    }

    // 2. On Web, try direct audio proxy endpoint
    if (kIsWeb) {
      return '$sanitizedBase/audio?id=$videoId';
    }

    // 3. Fallback to /convert endpoint
    try {
      final uri = Uri.parse('$sanitizedBase/convert');
      final response = await http.post(
        uri,
        headers: {
          'Content-Type': 'application/json',
          if (AppConstants.defaultRenderClientKey.isNotEmpty)
            'X-Kuro-Client': AppConstants.defaultRenderClientKey,
        },
        body: jsonEncode({
          'url': 'https://www.youtube.com/watch?v=$videoId',
        }),
      ).timeout(const Duration(seconds: 30));

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        if (data['success'] == true && data['download_url'] != null) {
          final downloadPath = data['download_url'].toString();
          if (downloadPath.startsWith('http')) {
            return downloadPath;
          }
          return '$sanitizedBase$downloadPath';
        }
      }
    } catch (e) {
      DebugLogService().network('RenderBackendService', 'Render /convert request error/timeout: $e');
    }
    return null;
  }

  /// Test connection to user's Render backend
  Future<bool> testConnection(String renderBaseUrl) async {
    try {
      final trimmed = renderBaseUrl.trim();
      if (trimmed.isEmpty) return false;
      final sanitizedBase = trimmed.endsWith('/')
          ? trimmed.substring(0, trimmed.length - 1)
          : trimmed;

      final uri = Uri.parse('$sanitizedBase/health');
      final response = await http.get(uri).timeout(const Duration(seconds: 8));
      return response.statusCode == 200;
    } catch (_) {
      return false;
    }
  }

  /// Search tracks via Render backend (CORS-friendly for Web)
  Future<List<SongModel>> searchTracks(String query, String renderBaseUrl) async {
    try {
      final trimmed = renderBaseUrl.trim();
      if (trimmed.isEmpty) return [];
      final sanitizedBase = trimmed.endsWith('/')
          ? trimmed.substring(0, trimmed.length - 1)
          : trimmed;

      final uri = Uri.parse('$sanitizedBase/search?q=${Uri.encodeComponent(query)}');
      final response = await http.get(uri).timeout(const Duration(seconds: 12));

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        final results = (data['results'] as List<dynamic>? ?? []);
        return results.map((e) {
          final map = Map<String, dynamic>.from(e);
          final durationSec = (map['duration'] is int)
              ? map['duration'] as int
              : int.tryParse(map['duration'].toString()) ?? 180;
          return SongModel(
            id: map['id'] ?? '',
            title: map['title'] ?? '',
            artist: map['author'] ?? 'YouTube Artist',
            thumbnailUrl: map['thumbnail'] ?? 'https://i.ytimg.com/vi/${map['id']}/hqdefault.jpg',
            duration: Duration(seconds: durationSec),
          );
        }).toList();
      }
    } catch (_) {}
    return [];
  }
}
