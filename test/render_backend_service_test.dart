import 'package:flutter_test/flutter_test.dart';
import 'package:kuro_music/services/render_backend_service.dart';
import 'package:kuro_music/utils/constants.dart';

void main() {
  group('RenderBackendService without configured URL', () {
    test('compile-time defaults are empty when no dart-define is supplied', () {
      expect(AppConstants.defaultRenderUrl, isEmpty);
      expect(AppConstants.defaultRenderClientKey, isEmpty);
    });

    test('skips network calls immediately when renderBaseUrl is empty or blank', () async {
      final service = RenderBackendService();
      expect(await service.getStreamUrl('dQw4w9WgXcQ', ''), isNull);
      expect(await service.getStreamUrl('dQw4w9WgXcQ', '   '), isNull);
      expect(await service.testConnection(''), isFalse);
      expect(await service.testConnection('  '), isFalse);
      expect(await service.searchTracks('hello', ''), isEmpty);
      expect(await service.searchTracks('hello', '  '), isEmpty);
    });
  });
}
