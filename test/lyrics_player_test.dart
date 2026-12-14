// The player and the lyrics: what the current song shows, switching to another
// listing, the timing shift, and that both are remembered per song.

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:kuro_music/models/lyrics_result.dart';
import 'package:kuro_music/models/song_model.dart';
import 'package:kuro_music/providers/player_provider.dart';
import 'package:kuro_music/services/lyrics_service.dart';
import 'package:kuro_music/services/storage_service.dart';

final _listings = [
  for (final item in jsonDecode(File('test/fixtures/lrclib_pagsamo.json').readAsStringSync()) as List)
    item as Map<String, dynamic>,
];

SongModel _song(String id, {String title = 'Pagsamo', String artist = 'Arthur Nery', int seconds = 302}) =>
    SongModel(id: id, title: title, artist: artist, thumbnailUrl: '', duration: Duration(seconds: seconds));

MockClient _lrclib() => MockClient((request) async {
      http.Response ok(Object body) =>
          http.Response(jsonEncode(body), 200, headers: {'content-type': 'application/json; charset=utf-8'});
      if (request.url.path == '/api/search') return ok(_listings);
      if (request.url.path.startsWith('/api/get/')) {
        final id = int.tryParse(request.url.path.split('/').last);
        final found = _listings.where((l) => l['id'] == id).firstOrNull;
        return found == null ? http.Response('{}', 404) : ok(found);
      }
      return http.Response('', 404);
    });

Future<PlayerProvider> _provider() async {
  final provider = PlayerProvider(
    lyricsService: LyricsService.withClient(_lrclib()),
    hooks: PlayerTestHooks(
      loadAudio: (song, isStale, progress) async => true,
      loadStallTimeout: const Duration(hours: 1),
    ),
  );
  await pumpEventQueue();
  return provider;
}

Future<void> _play(PlayerProvider p, SongModel song) async {
  await p.playSong(song, newQueue: [song]);
  await pumpEventQueue(times: 50);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({'kuro_smart_radio': false});
    StorageService().resetForTesting();
  });

  test('shows the lyrics of the listing that fits, and says whose they are', () async {
    final provider = await _provider();
    await _play(provider, _song('v1'));
    expect(provider.lyrics, isNotEmpty);
    expect(provider.lyricsAreSynced, isTrue);
    expect(provider.lyricsSourceLabel, 'Pagsamo · Arthur Nery');
    expect(provider.lyricsResult.source?.duration, const Duration(seconds: 302));
    expect(provider.lyricsAlternatives, isNotEmpty);
    provider.dispose();
  });

  test('a song with another length gets the listing of that length', () async {
    final provider = await _provider();
    await _play(provider, _song('v2', seconds: 354));
    expect(provider.lyricsResult.source?.duration, const Duration(seconds: 354));
    provider.dispose();
  });

  test('switching to another listing replaces the lyrics and is remembered for the song', () async {
    final provider = await _provider();
    await _play(provider, _song('v1'));
    final other = provider.lyricsAlternatives.firstWhere((c) => c.id != provider.lyricsResult.source!.id);

    await provider.chooseLyrics(other);
    expect(provider.lyricsResult.source?.id, other.id);

    expect((await StorageService().loadLyricsPref('v1')).listingId, other.id);
    expect((await StorageService().loadLyricsPref('someone-else')).listingId, isNull);

    // The next time the song plays, the choice is used.
    final again = await _provider();
    await _play(again, _song('v1'));
    expect(again.lyricsResult.source?.id, other.id);
    provider.dispose();
    again.dispose();
  });

  test('the timing shift moves which line is current, within limits, and is remembered', () async {
    final provider = await _provider();
    await _play(provider, _song('v1'));
    expect(provider.lyricsOffset, Duration.zero);

    final lines = provider.lyrics;
    final target = lines[1];
    // Just before the second line, with the usual small lead, it is still the first.
    provider.setPositionForTesting(target.timestamp - const Duration(milliseconds: 800));
    await provider.setLyricsOffset(Duration.zero);
    final before = provider.activeLyricIndex;

    await provider.setLyricsOffset(const Duration(seconds: 1));
    expect(provider.activeLyricIndex, greaterThanOrEqualTo(before));
    expect(provider.activeLyricIndex, 1, reason: 'a second earlier brings the line in');
    expect(provider.lyricsOffset, const Duration(seconds: 1));
    expect((await StorageService().loadLyricsPref('v1')).offsetMs, 1000);

    await provider.setLyricsOffset(const Duration(seconds: 60));
    expect(provider.lyricsOffset, PlayerProvider.lyricsOffsetLimit);
    await provider.setLyricsOffset(const Duration(seconds: -60));
    expect(provider.lyricsOffset, -PlayerProvider.lyricsOffsetLimit);
    provider.dispose();
  });

  test('a new song starts with no shift and no choice', () async {
    final provider = await _provider();
    await _play(provider, _song('v1'));
    await provider.setLyricsOffset(const Duration(seconds: 2));

    await _play(provider, _song('v9', title: 'Pagsamo', seconds: 297));
    expect(provider.lyricsOffset, Duration.zero);
    provider.dispose();
  });

  test('a song with no fitting lyrics shows none', () async {
    final provider = await _provider();
    await _play(provider, _song('v3', title: 'Nothing Like It', artist: 'Nobody', seconds: 200));
    expect(provider.lyrics, isEmpty);
    expect(provider.lyricsSourceLabel, isNull);
    provider.dispose();
  });

  group('the saved choice', () {
    test('is kept per song, a default clears it, and old ones are forgotten', () async {
      final storage = StorageService();
      await storage.saveLyricsPref('a', const LyricsPref(listingId: 5, offsetMs: -300));
      final loaded = await storage.loadLyricsPref('a');
      expect(loaded.listingId, 5);
      expect(loaded.offsetMs, -300);

      await storage.saveLyricsPref('a', LyricsPref.none);
      expect((await storage.loadLyricsPref('a')).isDefault, isTrue);

      for (var i = 0; i < StorageService.lyricsPrefsLimit + 10; i++) {
        await storage.saveLyricsPref('s$i', LyricsPref(listingId: i + 1));
      }
      expect((await storage.loadLyricsPref('s0')).isDefault, isTrue, reason: 'the oldest is forgotten');
      expect((await storage.loadLyricsPref('s${StorageService.lyricsPrefsLimit + 9}')).listingId, isNotNull);
    });
  });
}
