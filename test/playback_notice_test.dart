// What the listener is told when a song cannot be played, or plays from another
// upload, and the toast that shows it.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:kuro_music/models/song_model.dart';
import 'package:kuro_music/providers/player_provider.dart';
import 'package:kuro_music/services/music_service.dart';
import 'package:kuro_music/services/storage_service.dart';
import 'package:kuro_music/ui/widgets/playback_feedback.dart';

SongModel _song(String id) => SongModel(
  id: id,
  title: 'Song $id',
  artist: 'Artist $id',
  thumbnailUrl: '',
  duration: const Duration(minutes: 3),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final failing = <String>{};
  final ageBlocked = <String>{};
  final alternates = <String, SongModel>{};

  setUp(() {
    SharedPreferences.setMockInitialValues({'kuro_smart_radio': false});
    StorageService().resetForTesting();
    failing.clear();
    ageBlocked.clear();
    alternates.clear();
  });

  Future<PlayerProvider> make({
    bool online = true,
    int? maxAutoSkips,
    List<Duration> recoveryDelays = const [],
  }) async {
    final provider = PlayerProvider(
      hooks: PlayerTestHooks(
        loadAudio: (song, isStale, progress) async => !failing.contains(song.id),
        isOnline: () async => online,
        recoveryDelays: recoveryDelays,
        hasLocalCopy: (id) async => false,
        loadStallTimeout: const Duration(hours: 1),
        maxAutoSkips: maxAutoSkips,
        failureFor: (id) => ageBlocked.contains(id)
            ? const StreamFailure(StreamFailureKind.ageRestricted, 'age')
            : null,
        alternateOf: (id) => alternates[id],
      ),
    );
    addTearDown(provider.dispose);
    await pumpEventQueue();
    for (var i = 1; i <= 4; i++) {
      await provider.addToQueue(_song('$i'));
    }
    return provider;
  }

  group('notices', () {
    test('a song that plays says nothing', () async {
      final provider = await make();
      await provider.playAt(0);
      expect(provider.notice, isNull);
    });

    test('a skipped song says so', () async {
      final provider = await make();
      failing.add('1');
      await provider.playAt(0);

      final notice = provider.notice!;
      expect(notice.message, 'Could not play "Song 1"');
      expect(notice.detail, 'Skipped to the next song.');
      expect(notice.problem, isTrue);
      expect(provider.currentSong?.id, '2');
    });

    test('a song with nowhere to go says it could not be played', () async {
      final provider = await make(maxAutoSkips: 0);
      failing.add('1');
      await provider.playAt(0);

      expect(provider.notice?.message, 'Could not play "Song 1"');
      expect(provider.errorMessage, contains('Could not play'));
    });

    test('offline says there is no connection', () async {
      final provider = await make(online: false);
      failing.add('1');
      await provider.playAt(0);

      expect(provider.notice?.message, 'No internet connection');
    });

    test('a retry is announced', () async {
      final provider = await make(
        maxAutoSkips: 0,
        recoveryDelays: const [Duration(hours: 1)],
      );
      failing.add('1');
      await provider.playAt(0);

      expect(provider.notice?.message, 'Having trouble loading "Song 1"');
      expect(provider.notice?.detail, 'Trying again shortly.');
    });

    test('an age-restricted song is named, skipped and not retried', () async {
      final provider = await make(
        maxAutoSkips: 0,
        recoveryDelays: const [Duration(milliseconds: 10)],
      );
      failing.add('1');
      ageBlocked.add('1');
      await provider.playAt(0);

      expect(provider.notice?.message, 'Age-restricted on YouTube');
      expect(provider.recoveryAttempts, 0);
    });

    test('an age-restricted song in the middle of a queue is skipped with a reason', () async {
      final provider = await make();
      failing.add('1');
      ageBlocked.add('1');
      await provider.playAt(0);

      expect(provider.notice?.message, 'Age-restricted on YouTube');
      expect(provider.notice?.detail, contains('Skipped "Song 1"'));
      expect(provider.currentSong?.id, '2');
    });

    test('a song played from another upload says so', () async {
      final provider = await make();
      ageBlocked.add('1');
      alternates['1'] = _song('video');
      await provider.playAt(0);

      final notice = provider.notice!;
      expect(notice.message, 'Playing the video version');
      expect(notice.detail, contains('age-restricted'));
      expect(notice.problem, isFalse);
      expect(provider.currentSong?.id, '1');
    });

    test('two alike in a row are two notices', () async {
      final provider = await make();
      failing.addAll(['1', '3']);
      await provider.playAt(0);
      final first = provider.notice!.id;
      provider.clearNotice();
      await provider.playAt(2);
      expect(provider.notice!.id, greaterThan(first));
    });
  });

  group('PlaybackFeedback', () {
    testWidgets('shows a notice once as a toast', (tester) async {
      late PlayerProvider provider;
      await tester.runAsync(() async {
        provider = await make();
      });
      failing.add('1');
      ageBlocked.add('1');

      await tester.pumpWidget(
        ChangeNotifierProvider<PlayerProvider>.value(
          value: provider,
          child: const MaterialApp(
            home: PlaybackFeedback(child: Scaffold(body: SizedBox())),
          ),
        ),
      );
      expect(find.text('Age-restricted on YouTube'), findsNothing);

      await tester.runAsync(() => provider.playAt(0));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));

      expect(find.text('Age-restricted on YouTube'), findsOneWidget);
      expect(provider.notice, isNull);

      // It goes away on its own.
      await tester.pump(const Duration(seconds: 8));
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('Age-restricted on YouTube'), findsNothing);
    });
  });
}
