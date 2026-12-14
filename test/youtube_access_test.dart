// Telling YouTube blocking us apart from a song being unavailable, and the
// running verdict ("answering", "refused once", "blocked") built from it.
import 'package:flutter_test/flutter_test.dart';
import 'package:kuro_music/services/youtube_access.dart';
import 'package:youtube_explode_dart/youtube_explode_dart.dart';

void main() {
  group('BlockDetector', () {
    test('HTTP 429 is "too many requests", 403 is a refusal', () {
      expect(BlockDetector.fromStatus(429), YoutubeBlockKind.rateLimited);
      expect(BlockDetector.fromStatus(403), YoutubeBlockKind.forbidden);
      expect(BlockDetector.fromStatus(200), isNull);
      expect(BlockDetector.fromStatus(500), isNull);
    });

    test('the bot check is read from YouTube\'s own words', () {
      expect(
        BlockDetector.fromText("Sign in to confirm you're not a bot"),
        YoutubeBlockKind.botCheck,
      );
      expect(
        BlockDetector.fromText('Our systems have detected unusual traffic'),
        YoutubeBlockKind.botCheck,
      );
    });

    test('rate limits and forbidden are read from messages', () {
      expect(
        BlockDetector.fromText('Too many requests'),
        YoutubeBlockKind.rateLimited,
      );
      expect(
        BlockDetector.fromText('search returned HTTP 429'),
        YoutubeBlockKind.rateLimited,
      );
      expect(
        BlockDetector.fromText('next returned HTTP 403'),
        YoutubeBlockKind.forbidden,
      );
    });

    test('a removed or age-restricted song is not a block', () {
      expect(BlockDetector.fromText('Video is unavailable'), isNull);
      expect(BlockDetector.fromText('Sign in to confirm your age'), isNull);
      expect(BlockDetector.fromText('network error (SocketException)'), isNull);
    });

    test('the library\'s own exceptions are understood', () {
      expect(
        BlockDetector.fromError(RequestLimitExceededException('slow down')),
        YoutubeBlockKind.rateLimited,
      );
      expect(
        BlockDetector.fromError(FatalFailureException('failed', 403)),
        YoutubeBlockKind.forbidden,
      );
      expect(
        BlockDetector.fromError(
          VideoUnplayableException("Sign in to confirm you're not a bot"),
        ),
        YoutubeBlockKind.botCheck,
      );
      expect(
        BlockDetector.fromError(VideoUnplayableException('Video is private')),
        isNull,
      );
    });
  });

  group('YoutubeAccessMonitor', () {
    late DateTime now;
    late YoutubeAccessMonitor monitor;

    setUp(() {
      now = DateTime(2026, 1, 1, 12);
      monitor = YoutubeAccessMonitor(clock: () => now);
    });

    test('knows nothing before the first request', () {
      expect(monitor.state, YoutubeAccess.unknown);
      expect(monitor.currentKind, isNull);
    });

    test('answers mean working', () {
      monitor.recordSuccess('Stream lookup');
      expect(monitor.state, YoutubeAccess.working);
      expect(monitor.okCount, 1);
    });

    test('one refusal is only suspected, two in a row are a block', () {
      monitor.recordSuccess('Stream lookup');
      monitor.recordBlock('Stream lookup', YoutubeBlockKind.rateLimited, '429');
      expect(monitor.state, YoutubeAccess.suspected);
      monitor.recordBlock('Stream lookup', YoutubeBlockKind.rateLimited, '429');
      expect(monitor.state, YoutubeAccess.blocked);
      expect(monitor.currentKind, YoutubeBlockKind.rateLimited);
      expect(monitor.blockCount, 2);
    });

    test('an answer after refusals clears the block', () {
      monitor.recordBlock('YouTube Music', YoutubeBlockKind.forbidden, '403');
      monitor.recordBlock('YouTube Music', YoutubeBlockKind.forbidden, '403');
      expect(monitor.state, YoutubeAccess.blocked);
      monitor.recordSuccess('YouTube Music');
      expect(monitor.state, YoutubeAccess.working);
      expect(monitor.currentKind, isNull);
    });

    test('old refusals stop counting', () {
      monitor.recordBlock('Stream lookup', YoutubeBlockKind.botCheck, 'bot');
      monitor.recordBlock('Stream lookup', YoutubeBlockKind.botCheck, 'bot');
      expect(monitor.state, YoutubeAccess.blocked);
      now = now.add(YoutubeAccessMonitor.window + const Duration(minutes: 1));
      expect(monitor.state, YoutubeAccess.unknown);
    });

    test('checkError records only blocks', () {
      expect(monitor.checkError('x', Exception('Video is private')), isNull);
      expect(monitor.blockCount, 0);
      expect(
        monitor.checkError('x', RequestLimitExceededException('limit')),
        YoutubeBlockKind.rateLimited,
      );
      expect(monitor.blockCount, 1);
    });

    test('checkStatus records 429 and 403 only', () {
      expect(monitor.checkStatus('x', 200), isNull);
      expect(monitor.checkStatus('x', 429), YoutubeBlockKind.rateLimited);
      expect(monitor.checkStatus('x', 403), YoutubeBlockKind.forbidden);
      expect(monitor.blockCount, 2);
    });

    test('keeps only the latest events', () {
      for (var i = 0; i < YoutubeAccessMonitor.maxEvents + 10; i++) {
        monitor.recordSuccess('s', '$i');
      }
      expect(monitor.events.length, YoutubeAccessMonitor.maxEvents);
      expect(monitor.okCount, YoutubeAccessMonitor.maxEvents + 10);
    });

    test('tells its listeners and can be cleared', () {
      var calls = 0;
      monitor.addListener(() => calls++);
      monitor.recordSuccess('s');
      monitor.recordBlock('s', YoutubeBlockKind.forbidden, '403');
      monitor.clear();
      expect(calls, 3);
      expect(monitor.events, isEmpty);
      expect(monitor.state, YoutubeAccess.unknown);
    });
  });
}
