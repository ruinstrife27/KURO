import 'package:flutter/foundation.dart';
import '../models/similar_recommendation.dart';
import '../services/music_service.dart';

class RecommendationProvider extends ChangeNotifier {
  final MusicService _musicService;

  RecommendationProvider({MusicService? musicService}) : _musicService = musicService ?? MusicService();

  List<SimilarRecommendation> _similar = [];
  List<SimilarRecommendation> get similar => List.unmodifiable(_similar);

  /// Populate similar songs for the given seed track id.
  Future<void> populateSimilar(String seedId) async {
    _similar = await _musicService.fetchSimilarSongs(seedId);
    notifyListeners();
  }

  void clear() {
    _similar = [];
    notifyListeners();
  }
}
