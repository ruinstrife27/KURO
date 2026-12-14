// What happens when a track will not load: the player moves on, a few times at
// most, and does not stay on a dead track. Loading is scripted per song.
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:kuro_music/models/song_model.dart';
import 'package:kuro_music/providers/player_provider.dart';
import 'package:kuro_music/services/storage_service.dart';

SongModel _song(String id) => SongModel(
      id: id,
      title: 'Song $id',
      artist: 'Artist $id',
      thumbnailUrl: '',
      duration: const Duration(minutes: 3),
    );

/// Scripted loading. A song not mentioned loads fine. A song in [fail] reports
/// failure, one in [hang] never finishes unless the test completes it.
class _Loader {
  final Set<String> fail = {};
  final Map<String, Completer<bool?>> hang = {};
  final Map<String, List<Duration>> progressEvery = {};
  final List<String> calls = [];

  Future<bool?> call(SongModel song, bool Function() isStale, void Function() progress) async {
    calls.add(song.id);
    final pending = hang[song.id];
    if (pending != null) return pending.future;
    final beats = progressEvery[song.id];
    if (beats != null) {
      for (final gap in beats) {
        await Future<void>.delayed(gap);
        progress();
      }
      return true;
    }
    return !fail.contains(song.id);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late _Loader loader;

  setUp(() {
    SharedPreferences.setMockInitialValues({'kuro_smart_radio': false});
    StorageService().resetForTesting();
    loader = _Loader();
  });

  Future<PlayerProvider> make({
    bool online = true,
    bool Function()? onlineNow,
    List<Duration>? recoveryDelays,
    Set<String> saved = const {},
    Duration stall = const Duration(hours: 1),
    int? maxAutoSkips,
  }) async {
    final provider = PlayerProvider(
      hooks: PlayerTestHooks(
        loadAudio: loader.call,
        isOnline: () async => onlineNow?.call() ?? online,
        recoveryDelays: recoveryDelays ?? const [],
        hasLocalCopy: (id) async => saved.contains(id),
        loadStallTimeout: stall,
        maxAutoSkips: maxAutoSkips,
      ),
    );
    addTearDown(provider.dispose);
    await pumpEventQueue();
    for (var i = 1; i <= 6; i++) {
      await provider.addToQueue(_song('$i'));
    }
    return provider;
  }

  group('a song that will not load', () {
    test('is skipped and the next one plays', () async {
      final provider = await make();
      loader.fail.add('1');

      await provider.playAt(0);

      expect(provider.currentSong?.id, '2');
      expect(loader.calls, ['1', '2']);
      expect(provider.failedIds, {'1'});
    });

    test('tells the user it was skipped while the next one loads', () async {
      final provider = await make();
      loader.fail.add('1');
      loader.hang['2'] = Completer<bool?>();

      unawaited(provider.playAt(0));
      await pumpEventQueue();

      expect(provider.currentSong?.id, '2');
      expect(provider.errorMessage, 'Skipped "Song 1": it could not be loaded.');
    });

    test('the notice goes away once the next song plays', () async {
      final provider = await make();
      loader.fail.add('1');

      await provider.playAt(0);

      expect(provider.errorMessage, isNull);
    });

    test('three failures in a row stop the skipping', () async {
      final provider = await make();
      loader.fail.addAll(['1', '2', '3', '4', '5', '6']);

      await provider.playAt(0);

      expect(loader.calls, ['1', '2', '3']);
      expect(provider.currentSong?.id, '3');
      expect(provider.errorMessage, contains('Could not play "Song 3"'));
      expect(provider.isLoading, isFalse);
    });

    test('the limit can be changed', () async {
      final provider = await make(maxAutoSkips: 5);
      loader.fail.addAll(['1', '2', '3', '4', '5', '6']);

      await provider.playAt(0);

      expect(loader.calls, ['1', '2', '3', '4', '5']);
    });

    test('pressing Next after it gave up starts fresh', () async {
      final provider = await make();
      loader.fail.addAll(['1', '2', '3']);
      await provider.playAt(0);
      expect(provider.currentSong?.id, '3');

      await provider.playNext();

      expect(provider.currentSong?.id, '4');
      expect(loader.calls.last, '4');
    });

    test('Next does not offer a song that already failed', () async {
      final provider = await make();
      loader.fail.add('2');
      await provider.playAt(1);
      expect(provider.currentSong?.id, '3');

      await provider.playAt(0);

      expect(provider.nextSong?.id, '3', reason: 'song 2 failed and is passed over');
    });

    test('choosing a failed song yourself tries it again', () async {
      final provider = await make();
      loader.fail.add('2');
      await provider.playAt(1);
      loader.fail.clear();

      await provider.playAt(1);

      expect(provider.currentSong?.id, '2');
      expect(provider.failedIds, isEmpty);
    });

    test('a new search forgets earlier failures', () async {
      final provider = await make();
      loader.fail.add('1');
      await provider.playAt(0);
      expect(provider.failedIds, isNotEmpty);

      await provider.playFromSearch(_song('fresh'));

      expect(provider.failedIds, isEmpty);
    });

    test('with every other song failed there is nothing to skip to', () async {
      final provider = await make();
      await provider.clearQueue();
      await provider.addToQueue(_song('only'));
      loader.fail.add('only');

      await provider.playAt(0);

      expect(loader.calls, ['only']);
      expect(provider.errorMessage, contains('Could not play'));
    });
  });

  group('without a connection', () {
    test('skips ahead to a song saved on the device', () async {
      final provider = await make(online: false, saved: {'4'});
      loader.fail.add('1');

      await provider.playAt(0);

      expect(provider.currentSong?.id, '4');
      expect(loader.calls, ['1', '4']);
    });

    test('stops with a clear message when nothing is saved', () async {
      final provider = await make(online: false);
      loader.fail.add('1');

      await provider.playAt(0);

      expect(loader.calls, ['1']);
      expect(provider.currentSong?.id, '1');
      expect(provider.errorMessage, 'No internet connection. Connect to keep playing.');
    });

    test('does not go through the queue one failure at a time', () async {
      final provider = await make(online: false);
      loader.fail.addAll(['1', '2', '3', '4', '5', '6']);

      await provider.playAt(0);

      expect(loader.calls, hasLength(1));
    });
  });

  group('a load that goes nowhere', () {
    test('counts as failed after the stall time and the next song plays', () async {
      final provider = await make(stall: const Duration(milliseconds: 60));
      loader.hang['1'] = Completer<bool?>();

      unawaited(provider.playAt(0));
      await Future<void>.delayed(const Duration(milliseconds: 250));

      expect(provider.currentSong?.id, '2');
      expect(provider.failedIds, {'1'});
    });

    test('is left alone while it keeps making progress', () async {
      final provider = await make(stall: const Duration(milliseconds: 120));
      loader.progressEvery['1'] = List.filled(5, const Duration(milliseconds: 60));

      await provider.playAt(0);

      expect(loader.calls, ['1']);
      expect(provider.currentSong?.id, '1');
      expect(provider.failedIds, isEmpty);
    });

    test('a late answer from a track the user already left is ignored', () async {
      final provider = await make();
      loader.hang['1'] = Completer<bool?>();
      unawaited(provider.playAt(0));
      await pumpEventQueue();

      await provider.playNext();
      loader.hang['1']!.complete(false);
      await pumpEventQueue();

      expect(provider.currentSong?.id, '2');
      expect(provider.failedIds, isEmpty);
      expect(loader.calls, ['1', '2']);
    });

    test('a stall and a failure for the same track count once', () async {
      final provider = await make(stall: const Duration(milliseconds: 40));
      final slow = Completer<bool?>();
      loader.hang['1'] = slow;

      unawaited(provider.playAt(0));
      await Future<void>.delayed(const Duration(milliseconds: 150));
      slow.complete(false);
      await pumpEventQueue();

      expect(loader.calls, ['1', '2']);
      expect(provider.currentSong?.id, '2');
    });
  });

  // When the queue cannot move on (no connection, or several songs in a row
  // failed) it waits and tries again instead of stopping. Stopping released the
  // foreground service, so a backgrounded app never recovered.
  group('when the queue cannot move on', () {
    const quick = [Duration(milliseconds: 40), Duration(milliseconds: 40)];

    test('waits and says why instead of stopping', () async {
      final provider = await make(online: false, recoveryDelays: quick);
      loader.fail.add('1');

      await provider.playAt(0);

      expect(provider.currentSong?.id, '1');
      expect(provider.recoveryAttempts, 1);
      expect(provider.isLoading, isFalse);
      expect(provider.errorMessage, contains('Playback resumes when you are back online'));
    });

    test('plays again by itself when the connection returns', () async {
      var online = false;
      final provider = await make(onlineNow: () => online, recoveryDelays: quick);
      loader.fail.add('1');
      await provider.playAt(0);

      online = true;
      loader.fail.clear();
      await Future<void>.delayed(const Duration(milliseconds: 150));

      expect(loader.calls, ['1', '1']);
      expect(provider.currentSong?.id, '1');
      expect(provider.errorMessage, isNull);
      expect(provider.recoveryAttempts, 0);
    });

    test('three bad songs in a row are retried, not the end of the queue', () async {
      final provider = await make(recoveryDelays: quick);
      loader.fail.addAll(['1', '2', '3']);
      await provider.playAt(0);
      expect(provider.currentSong?.id, '3');
      expect(provider.errorMessage, contains('Having trouble loading "Song 3"'));

      loader.fail.clear();
      await Future<void>.delayed(const Duration(milliseconds: 150));

      expect(loader.calls, ['1', '2', '3', '3']);
      expect(provider.failedIds, isEmpty, reason: 'earlier failures are forgotten on a retry');
      expect(provider.errorMessage, isNull);
    });

    test('earlier failures do not stop the retry from skipping again', () async {
      final provider = await make(recoveryDelays: quick);
      loader.fail.addAll(['1', '2', '3', '4']);
      await provider.playAt(0);

      loader.fail.remove('4');
      loader.fail.remove('3');
      await Future<void>.delayed(const Duration(milliseconds: 150));

      expect(provider.currentSong?.id, '3');
      expect(provider.errorMessage, isNull);
    });

    test('gives up for good after the last retry', () async {
      final provider = await make(online: false, recoveryDelays: quick);
      loader.fail.addAll(['1']);

      await provider.playAt(0);
      await Future<void>.delayed(const Duration(milliseconds: 250));

      expect(loader.calls, ['1', '1', '1']);
      expect(provider.errorMessage, 'No internet connection. Connect to keep playing.');
      expect(provider.isLoading, isFalse);
    });

    test('choosing another song cancels the waiting retry', () async {
      final provider = await make(online: false, recoveryDelays: const [Duration(milliseconds: 80)]);
      loader.fail.add('1');
      await provider.playAt(0);

      loader.fail.clear();
      await provider.playAt(2);
      await Future<void>.delayed(const Duration(milliseconds: 200));

      expect(loader.calls, ['1', '3']);
      expect(provider.currentSong?.id, '3');
    });

    test('a retry that works resets the count for the next trouble', () async {
      var online = false;
      final provider = await make(onlineNow: () => online, recoveryDelays: quick);
      loader.fail.add('1');
      await provider.playAt(0);
      expect(provider.recoveryAttempts, 1);

      online = true;
      loader.fail.clear();
      await Future<void>.delayed(const Duration(milliseconds: 150));

      expect(provider.recoveryAttempts, 0);
    });
  });

  group('at the end of the queue', () {
    test('a failing smart-radio lookup is not an unhandled error', () async {
      SharedPreferences.setMockInitialValues({'kuro_smart_radio': true});
      StorageService().resetForTesting();
      final provider = PlayerProvider(
        hooks: PlayerTestHooks(
          loadAudio: loader.call,
          isOnline: () async => true,
          recommendNext: (current, queue) async => throw StateError('offline'),
        ),
      );
      addTearDown(provider.dispose);
      await pumpEventQueue();
      await provider.addToQueue(_song('only'));
      await provider.playAt(0);

      await provider.playNext(automatic: true);

      expect(provider.currentSong?.id, 'only');
    });

    test('a smart-radio song that is found still plays', () async {
      SharedPreferences.setMockInitialValues({'kuro_smart_radio': true});
      StorageService().resetForTesting();
      final provider = PlayerProvider(
        hooks: PlayerTestHooks(
          loadAudio: loader.call,
          isOnline: () async => true,
          recommendNext: (current, queue) async => _song('found'),
        ),
      );
      addTearDown(provider.dispose);
      await pumpEventQueue();
      await provider.addToQueue(_song('only'));
      await provider.playAt(0);

      await provider.playNext(automatic: true);

      expect(provider.currentSong?.id, 'found');
    });
  });

  test('a song that loads is not touched', () async {
    final provider = await make();

    await provider.playAt(0);

    expect(provider.currentSong?.id, '1');
    expect(loader.calls, ['1']);
    expect(provider.errorMessage, isNull);
  });
}
