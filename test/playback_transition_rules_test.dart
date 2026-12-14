import 'package:flutter_test/flutter_test.dart';
import 'package:just_audio/just_audio.dart';
import 'package:kuro_music/services/playback_transition_rules.dart';

void main() {
  group('shouldSilence', () {
    test('pauses audio that is sounding or loading', () {
      for (final state in [ProcessingState.ready, ProcessingState.buffering, ProcessingState.loading]) {
        expect(PlaybackTransitionRules.shouldSilence(playing: true, state: state), isTrue, reason: state.name);
      }
    });

    test('leaves a finished track alone, so the service stays in the foreground', () {
      expect(PlaybackTransitionRules.shouldSilence(playing: true, state: ProcessingState.completed), isFalse);
    });

    test('has nothing to pause when not playing', () {
      for (final state in ProcessingState.values) {
        expect(PlaybackTransitionRules.shouldSilence(playing: false, state: state), isFalse, reason: state.name);
      }
    });
  });

  group('shouldHandleCompletion', () {
    test('advances once per track generation', () {
      expect(PlaybackTransitionRules.shouldHandleCompletion(handledFor: -1, generation: 4), isTrue);
      expect(PlaybackTransitionRules.shouldHandleCompletion(handledFor: 4, generation: 4), isFalse);
      expect(PlaybackTransitionRules.shouldHandleCompletion(handledFor: 4, generation: 5), isTrue);
    });
  });

  group('recoveryDelay', () {
    test('grows with each attempt', () {
      final waits = [for (var i = 0; i < PlaybackTransitionRules.recoveryDelays.length; i++) PlaybackTransitionRules.recoveryDelay(i)!];
      for (var i = 1; i < waits.length; i++) {
        expect(waits[i], greaterThan(waits[i - 1]));
      }
    });

    test('runs out, and never answers for a negative attempt', () {
      expect(PlaybackTransitionRules.recoveryDelay(PlaybackTransitionRules.recoveryDelays.length), isNull);
      expect(PlaybackTransitionRules.recoveryDelay(-1), isNull);
    });
  });
}
