// A downloaded song keeps its lyrics on the phone: they are looked up with the
// download, written to a file, read before the network when the song plays,
// and deleted with the song.

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:kuro_music/models/lyric_line.dart';
import 'package:kuro_music/models/lyrics_result.dart';
import 'package:kuro_music/models/song_model.dart';
import 'package:kuro_music/providers/player_provider.dart';
import 'package:kuro_music/services/lyrics_service.dart';
import 'package:kuro_music/services/offline_lyrics.dart';
import 'package:kuro_music/services/storage_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

SongModel _song(String id) => SongModel(
  id: id,
  title: 'Pagsamo',
  artist: 'Arthur Nery',
  thumbnailUrl: '',
  duration: const Duration(minutes: 5),
);

LyricsResult _lyrics([String first = 'Una']) => LyricsResult(
  lines: [
    LyricLine(timestamp: const Duration(seconds: 12), text: first),
    LyricLine(
      timestamp: const Duration(seconds: 20, milliseconds: 500),
      text: 'Pangalawa',
    ),
  ],
  synced: true,
  source: const LrcCandidate(
    id: 42,
    trackName: 'Pagsamo',
    artistName: 'Arthur Nery',
    albumName: 'Letters',
    duration: Duration(minutes: 5),
    hasSynced: true,
  ),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory dir;
  late List<String> asked;
  late DateTime clock;
  late bool online;
  LyricsResult answer = _lyrics();

  OfflineLyrics make() => OfflineLyrics(
    directory: () async => dir,
    fetch: (song) async {
      asked.add(song.id);
      return answer;
    },
    now: () => clock,
    reachable: () async => online,
  );

  setUp(() {
    dir = Directory.systemTemp.createTempSync('kuro_lyrics_test');
    asked = [];
    clock = DateTime(2026, 1, 1);
    online = true;
    answer = _lyrics();
    SharedPreferences.setMockInitialValues({'kuro_smart_radio': false});
    StorageService().resetForTesting();
  });
  tearDown(() {
    OfflineLyrics.shared = OfflineLyrics();
    if (dir.existsSync()) dir.deleteSync(recursive: true);
  });

  group('LyricsResult in a file', () {
    test('lines, timing and source survive', () {
      final back = LyricsResult.fromJson(
        jsonDecode(jsonEncode(_lyrics().toJson())),
      )!;
      expect(back.lines.map((l) => l.text), ['Una', 'Pangalawa']);
      expect(
        back.lines.last.timestamp,
        const Duration(seconds: 20, milliseconds: 500),
      );
      expect(back.synced, isTrue);
      expect(back.source?.id, 42);
      expect(back.source?.label, 'Pagsamo · Arthur Nery');
    });

    test('damaged data reads as nothing', () {
      expect(LyricsResult.fromJson(null), isNull);
      expect(LyricsResult.fromJson({'lines': 'x'}), isNull);
      expect(LyricsResult.fromJson({'lines': []}), isNull);
      expect(
        LyricsResult.fromJson({
          'lines': [
            [1, 2],
          ],
        }),
        isNull,
      );
    });
  });

  group('OfflineLyrics', () {
    test('saves, reads back, and a new start finds them', () async {
      final store = make();
      expect(await store.save('a', _lyrics()), isTrue);
      expect(store.has('a'), isTrue);
      expect((await store.read('a'))!.lines.first.text, 'Una');

      final fresh = make();
      expect(fresh.has('a'), isFalse, reason: 'not read yet');
      await fresh.load();
      expect(fresh.has('a'), isTrue);
    });

    test('removing deletes the file', () async {
      final store = make();
      await store.save('a', _lyrics());
      await store.remove('a');
      expect(store.has('a'), isFalse);
      expect(File('${dir.path}/a.json').existsSync(), isFalse);
      expect(await store.read('a'), isNull);
    });

    test('prune keeps the songs still downloaded', () async {
      final store = make();
      await store.save('a', _lyrics());
      await store.save('b', _lyrics());
      await store.prune({'a'});
      expect(File('${dir.path}/a.json').existsSync(), isTrue);
      expect(File('${dir.path}/b.json').existsSync(), isFalse);
      expect(store.has('b'), isFalse);
    });

    test('a damaged file is skipped, not fatal', () async {
      File('${dir.path}/x.json').writeAsStringSync('{not json');
      final store = make();
      await store.load();
      expect(store.has('x'), isFalse);
    });
  });

  group('looking up', () {
    test('found lyrics are kept', () async {
      final store = make();
      expect(await store.fetchAndSave(_song('a')), isTrue);
      expect(store.has('a'), isTrue);
    });

    test('nothing found with a network is written as none', () async {
      answer = LyricsResult.none;
      final store = make();
      expect(await store.fetchAndSave(_song('a')), isFalse);
      expect(store.has('a'), isFalse);
      expect(File('${dir.path}/a.json').readAsStringSync(), contains('none'));
    });

    test('nothing found with no network is not remembered', () async {
      answer = LyricsResult.none;
      online = false;
      final store = make();
      expect(await store.fetchAndSave(_song('a')), isFalse);
      expect(File('${dir.path}/a.json').existsSync(), isFalse);
    });

    test('a lookup that throws does not fail anything', () async {
      final store = OfflineLyrics(
        directory: () async => dir,
        fetch: (_) async => throw StateError('boom'),
      );
      expect(await store.fetchAndSave(_song('a')), isFalse);
    });
  });

  group('backfill', () {
    test('asks only for songs without lyrics', () async {
      final store = make();
      await store.save('a', _lyrics());
      asked.clear();
      final saved = await store.backfill([_song('a'), _song('b'), _song('c')]);
      expect(saved, 2);
      expect(asked.toSet(), {'b', 'c'});
    });

    test('a song found to have none is left alone for two weeks', () async {
      answer = LyricsResult.none;
      final store = make();
      await store.backfill([_song('a')]);
      asked.clear();

      clock = clock.add(const Duration(days: 13));
      await store.backfill([_song('a')]);
      expect(asked, isEmpty);

      clock = clock.add(const Duration(days: 2));
      await store.backfill([_song('a')]);
      expect(asked, ['a']);
    });

    test(
      'at start, songs saved by the last version get their lyrics',
      () async {
        final store = make();
        OfflineLyrics.shared = store;
        OfflineLyrics.attach(
          loaded: Future<void>.value(),
          ids: () => {'old1', 'old2'},
          downloaded: () => [_song('old1'), _song('old2')],
          settle: Duration.zero,
          allowed: () async => true,
        );
        await Future<void>.delayed(const Duration(milliseconds: 200));
        expect(asked.toSet(), {'old1', 'old2'});
        expect(store.has('old1'), isTrue);
      },
    );

    test('on mobile data with Wi-Fi only on, the start waits', () async {
      final store = make();
      OfflineLyrics.shared = store;
      OfflineLyrics.attach(
        loaded: Future<void>.value(),
        ids: () => {'old1'},
        downloaded: () => [_song('old1')],
        settle: Duration.zero,
        allowed: () async => false,
      );
      await Future<void>.delayed(const Duration(milliseconds: 200));
      expect(asked, isEmpty);
    });

    test('the none marker survives a restart', () async {
      answer = LyricsResult.none;
      await make().backfill([_song('a')]);
      asked.clear();
      await make().backfill([_song('a')]);
      expect(asked, isEmpty);
    });
  });

  group('playing a downloaded song', () {
    PlayerProvider player(http.Client client) {
      final p = PlayerProvider(
        lyricsService: LyricsService.withClient(client),
        hooks: PlayerTestHooks(
          loadAudio: (song, isStale, progress) async => true,
          loadStallTimeout: const Duration(hours: 1),
        ),
      );
      addTearDown(p.dispose);
      return p;
    }

    test('its lyrics show with no network at all', () async {
      final store = make();
      OfflineLyrics.shared = store;
      await store.save('v1', _lyrics('Saved line'));
      var calls = 0;
      final p = player(
        MockClient((request) async {
          calls++;
          throw const SocketException('offline');
        }),
      );
      await pumpEventQueue();
      await p.playSong(_song('v1'), newQueue: [_song('v1')]);
      await pumpEventQueue(times: 50);
      expect(p.lyrics.first.text, 'Saved line');
      expect(p.lyricsAreSynced, isTrue);
      expect(calls, 0, reason: 'the phone had them already');
    });

    test('a song with none saved still asks the network', () async {
      OfflineLyrics.shared = make();
      var calls = 0;
      final p = player(
        MockClient((request) async {
          calls++;
          return http.Response('[]', 200);
        }),
      );
      await pumpEventQueue();
      await p.playSong(_song('v2'), newQueue: [_song('v2')]);
      await pumpEventQueue(times: 50);
      expect(calls, greaterThan(0));
      expect(p.lyrics, isEmpty);
    });
  });
}
