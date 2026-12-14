// Unit test for RecommendationProvider
import 'package:flutter_test/flutter_test.dart';
import 'package:kuro_music/providers/recommendation_provider.dart';
import 'package:kuro_music/models/song_model.dart';
import 'package:kuro_music/models/similar_recommendation.dart';
import 'package:kuro_music/services/music_service.dart';

// Simple mock MusicService
class MockMusicService extends MusicService {
  MockMusicService() : super.testable();
  @override
  Future<List<SimilarRecommendation>> fetchSimilarSongs(String seedId) async {
    final song = SongModel(
      id: 'test123',
      title: 'Test Song',
      artist: 'Test Artist',
      thumbnailUrl: 'https://example.com/art.jpg',
      duration: const Duration(minutes: 3),
    );
    return [SimilarRecommendation(song: song, reason: 'Mock reason')];
  }
}


void main() {
  test('populateSimilar updates similar list', () async {
    final provider = RecommendationProvider(musicService: MockMusicService());
    expect(provider.similar, isEmpty);
    await provider.populateSimilar('seed-id');
    expect(provider.similar, hasLength(1));
    expect(provider.similar.first.reason, 'Mock reason');
    expect(provider.similar.first.song.id, 'test123');
  });
}
