// Queue manipulation unit tests for PlayerProvider
import 'package:flutter_test/flutter_test.dart';
import 'package:kuro_music/providers/player_provider.dart';
import 'package:kuro_music/models/song_model.dart';
import 'package:kuro_music/services/storage_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  // Helper to create a simple SongModel
  SongModel makeSong(String id, String title, String artist) =>
      SongModel(id: id, title: title, artist: artist, thumbnailUrl: '', duration: Duration.zero);

  setUp(() async {
    // Reset SharedPreferences before each test to prevent state bleed.
    // StorageService is a singleton that caches its handle, so reset that too.
    SharedPreferences.setMockInitialValues({});
    StorageService().resetForTesting();
  });

  tearDown(() async {
    // Clear prefs after each test for isolation
    SharedPreferences.setMockInitialValues({});
  });

  test('addToQueue persists song', () async {
    final provider = PlayerProvider();
    final song = makeSong('1', 'Test Song', 'Test Artist');
    await provider.addToQueue(song);
    expect(provider.queue.length, 1);
    expect(provider.queue.first.id, '1');
    // Create a new provider to verify persistence
    final provider2 = PlayerProvider();
    // Allow async loadQueue to complete
    await Future.delayed(Duration.zero);
    expect(provider2.queue.length, 1);
    expect(provider2.queue.first.id, '1');
  });

  test('removeFromQueueAt updates index and persists', () async {
    final provider = PlayerProvider();
    // await all adds to ensure they complete before removal
    await provider.addToQueue(makeSong('1', 'A', 'Artist'));
    await provider.addToQueue(makeSong('2', 'B', 'Artist'));
    await provider.addToQueue(makeSong('3', 'C', 'Artist'));
    // Remove middle song
    await provider.removeFromQueueAt(1);
    expect(provider.queue.length, 2);
    expect(provider.queue.map((s) => s.id).toList(), ['1', '3']);
    // Verify persistence by creating new provider
    final provider2 = PlayerProvider();
    await Future.delayed(Duration.zero);
    expect(provider2.queue.length, 2);
  });

  test('moveInQueue reorders correctly and persists', () async {
    final provider = PlayerProvider();
    await provider.addToQueue(makeSong('1', 'A', 'Artist'));
    await provider.addToQueue(makeSong('2', 'B', 'Artist'));
    await provider.addToQueue(makeSong('3', 'C', 'Artist'));
    // Move first song to last position
    await provider.moveInQueue(0, 2);
    expect(provider.queue.map((s) => s.id).toList(), ['2', '3', '1']);
    // Verify persistence
    final provider2 = PlayerProvider();
    await Future.delayed(Duration.zero);
    expect(provider2.queue.map((s) => s.id).toList(), ['2', '3', '1']);
  });

  test('clearQueue empties queue and persists', () async {
    final provider = PlayerProvider();
    await provider.addToQueue(makeSong('1', 'A', 'Artist'));
    await provider.addToQueue(makeSong('2', 'B', 'Artist'));
    await provider.clearQueue();
    expect(provider.queue, isEmpty);
    final provider2 = PlayerProvider();
    await Future.delayed(Duration.zero);
    expect(provider2.queue, isEmpty);
  });
}
